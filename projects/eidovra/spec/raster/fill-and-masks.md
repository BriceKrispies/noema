# Flood fill, magic wand, RasterMask and boolean operations

Owner: RAS. The pixel selection primitives: the tolerance metric, the flood fill set (contiguous and global), the
magic wand (which is the same set), the `RasterMask` value and its boolean operations. The selection commands
(`mask.*`, owned by ASE) hold `RasterMask` values in document state; RAS defines the value and the operations.

## 6. Data structures

### type:RasterMask

- **Owner:** RAS

A set of pixels, stored as one bit per pixel in 64 by 64 tiles. Absent tiles are empty. Immutable and shared like
`PixelBuffer` tiles.

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RasterMask {
    tiles: imbl::OrdMap<TileCoord, Arc<MaskTile>>,   // only tiles with at least one set bit are present (INV-RAS-060)
}
```

### type:MaskTile

- **Owner:** RAS

One 64 by 64 bit tile. Row `ly` is `rows[ly]`; pixel `(lx, ly)` is set when bit `lx` of `rows[ly]` is 1, so bit 0 (value `1 << 0`) is
column 0 of the tile, least significant bit first. This is the bit order of the logical value. It is not a byte layout: RAS
defines no byte form of a `RasterMask`. A byte form, such as the MSB-first 1-bit collision mask of `export/raster-maps.md` §8,
is packed by the caller from `contains` (`export/_interfaces.md` Contract issue 5, DEF-RAS-R1-040).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MaskTile {
    pub rows: Box<[u64; 64]>,   // 512 bytes
}
```

### type:FillRegion

- **Owner:** RAS

The inputs of a flood fill or magic wand selection.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FillRegion {
    pub seed: (i32, i32),            // pixel coordinates; must lie inside clip
    pub tolerance: u8,               // 0..=255; 0 matches only the seed colour exactly (§8.1)
    pub connectivity: Connectivity,  // raster-algorithms.md §6; used when contiguous
    pub contiguous: bool,            // true: connected region; false: every pixel of clip matching the seed colour
    pub clip: RasterRect,            // the region is limited to clip (for a sprite, the canvas)
}
```

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `RasterMask::empty()` | none | empty mask | none |
| `RasterMask::from_rect(r)` | `RasterRect` | mask of the rectangle (§8.5) | `raster.invalid_rect`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |
| `RasterMask::from_pixels(iter)` | `(i32, i32)` values | mask | `raster.coord_out_of_range`, `raster.tile_limit_exceeded` |
| `flood_mask(source, region)` | `&PixelBuffer`, `FillRegion` | `RasterMask` (§8.2) | `raster.fill_out_of_bounds`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded`, `raster.coord_out_of_range`, `raster.invalid_rect` |
| `magic_wand(source, region)` | `&PixelBuffer`, `FillRegion` | `RasterMask` (the same set as `flood_mask`, §8.3) | as `flood_mask` |
| `union(a, b)`, `intersect(a, b)`, `subtract(a, b)`, `xor(a, b)` | `&RasterMask` x2 | `RasterMask` | `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |
| `invert(a, clip)` | `&RasterMask`, `RasterRect` | `RasterMask` of `clip \ a` | `raster.invalid_rect`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |
| `shift(a, dx, dy)` | `&RasterMask`, `i32`, `i32` | `RasterMask` translated by `(dx, dy)` (§8.6) | `raster.coord_out_of_range`, `raster.tile_limit_exceeded` |
| `clip_to(a, r)` | `&RasterMask`, `RasterRect` | `RasterMask` `a` intersected with `r` (§8.7) | `raster.invalid_rect` |
| `area(a)`, `bounds(a)`, `contains(a, x, y)` | `&RasterMask` | `u64`, `Option<RasterRect>`, `bool` | none (`contains` is infallible, §8.4) |

Each function of this table whose first argument is a `&RasterMask` is also a method of the same name taking `self`
for that argument. `count()` is the method form of `area` and returns the same value (DEF-RAS-R11-206): `count(a) == area(a)`.

## 8. Functional transformations and algorithms

### 8.1 Tolerance metric

For a buffer of mode Rgba, the distance between two canonical values is the channel maximum over all four channels:

```
d_rgba(p, q) = max(|p.r - q.r|, |p.g - q.g|, |p.b - q.b|, |p.a - q.a|)
```

For Grayscale, `d_gray(p, q) = max(|p.v - q.v|, |p.a - q.a|)`. For Indexed, `d_idx(p, q) = 0` if the indices are equal and
`255` otherwise. Tolerance `0..=254` therefore matches exactly equal indices, and tolerance 255 matches every index.

A value `p` matches the seed value `t` when `d(p, t) <= tolerance`. The seed value is the source value at `region.seed`
and is fixed for the whole fill: a pixel is compared with the seed value, never with a neighbour, so a gradual change of
colour cannot creep across the region.

Tolerance 0 selects exactly the pixels whose canonical value equals the seed value.

The metric of this section over canonical values, as a block. `raster.tol_dist(p, q)` is `d(p, q)` above; the callers (the
bucket of `fill-gradient-effects.md` §1.3) pass values of one mode. A mismatch of variants is refused by the callers; if one reaches `raster.tol_dist`, the distance of mixed modes is 255, the maximal distance.

```noema raster.tolerance
def raster.max2 :: int -> int -> int.
raster.max2(A, B) := ( A > B -> A ; B ).

def raster.max4 :: int -> int -> int -> int -> int.
raster.max4(A, B, C, D) := raster.max2(raster.max2(A, B), raster.max2(C, D)).

def raster.tol_dist :: pixel_value -> pixel_value -> int.
raster.tol_dist(P, Q) :=
    case(P, [ Rgba(A) => case(Q, [ Rgba(B) => raster.max4(raster.iabs(r(A) - r(B)), raster.iabs(g(A) - g(B)),
                                                           raster.iabs(b(A) - b(B)), raster.iabs(a(A) - a(B))),
                                   _ => 255 ]),
              Gray(A) => case(Q, [ Gray(B) => raster.max2(raster.iabs(v(A) - v(B)), raster.iabs(a(A) - a(B))),
                                   _ => 255 ]),
              Indexed(A) => case(Q, [ Indexed(B) => ( A == B -> 0 ; 255 ),
                                      _ => 255 ]) ]).
```

### 8.2 Flood fill set

`flood_mask(source, region)`:

0. Check the cost before any tile is visited or any span pushed, in this order:
   - `clip` is a valid rectangle (`raster.invalid_rect`), and `area(clip) = w * h` (computed in `u64`) is at most
     `MAX_RASTER_AREA`, else `raster.area_limit_exceeded`. A clip of 2^31 x 2^31 pixels therefore returns the error with no
     work (AC-RAS-055.4).
   - The number of tiles that intersect `clip`, computed in `u64` from the clip bounds, is at most `MAX_TILES_PER_BUFFER`,
     else `raster.tile_limit_exceeded`. Every pixel of the mask lies in `clip` (INV-RAS-061), so the mask stores no more
     tiles than this count (INV-RAS-063).
   - The fill stack bound of §9 is at most `FILL_STACK_MAX_BYTES`, else `raster.area_limit_exceeded`.
1. Check `seed` inside `clip` (else `raster.fill_out_of_bounds`).
2. Let `t` be the canonical source value at `seed`.
3. If `contiguous == false`, the mask is `{ p in clip : d(source(p), t) <= tolerance }`. Computed by visiting the stored tiles
   of `source` intersecting `clip` and the empty value's positions in `clip` (the empty value is matched when `d(empty, t) <= tolerance`).
4. If `contiguous == true`, the mask is the set of pixels `p` in `clip` for which a path of pixels inside `clip` exists from
   `seed` to `p`, every pixel of which matches `t`, where each step moves to a neighbour in `connectivity` (Four: up, down,
   left, right; Eight: also diagonals). The seed itself matches by definition.
5. The area of the mask is at most `area(clip) <= MAX_RASTER_AREA` by step 0, so the mask always fits its limit; the mask is
   never returned with an area above `MAX_RASTER_AREA`.

Algorithm (one correct realisation for step 4): scanline fill with marking on push. A pixel is marked when the span that
contains it is pushed, not when it is popped. Maintain a stack of spans `(y, x_left, x_right)`, each a maximal run of
matching pixels in row `y` that were unmarked when pushed, and mark every pixel of the span at push time. Pop a span, extend
it left and right over matching unmarked pixels, mark the extension, and push the runs of the rows `y - 1` and `y + 1`
(for Eight, the columns extend by one) that are matching and unmarked. The mask is written as bits per tile. Complexity
O(area + spans). The result is the connected component: every matching pixel reached by a 4- or 8-path from the seed is
reached by a span.

The stack bound of step 0 is the pixel bound. Each pixel is marked when the span containing it is pushed, so no pixel
belongs to two pending spans, and every span holds at least one pixel. The pending spans are therefore at most `H * W`,
where `H` and `W` are the clip dimensions. (Two pending spans of one row can be adjacent: a run pushed from a parent span
stops at the parent's column extent, so the next run may start at the next pixel. An earlier bound of `H * ceil(W / 2)`
assumed they are separated and is withdrawn, DEF-RAS-R7-213.) Each span entry is three `i32` (12 bytes), so the stack holds
at most `12 * H * W` bytes. The check `12 * H * W <= FILL_STACK_MAX_BYTES` (`FILL_STACK_MAX_BYTES = 2^28`, 256 MiB, within
the wasm32 budget of contracts.md §16) is made in `u64` before the fill starts; it fails with `raster.area_limit_exceeded`
(AC-RAS-055.5). It refuses a clip above `2^28 / 12` (22 369 621) pixels, so every clip of area at most 2^24 pixels passes
(`12 * 2^24 = 201 326 592`), and the cel area limit of ASE is never refused by it.

### 8.3 Magic wand

`magic_wand(source, region)` is `flood_mask(source, region)`: the same set, with the same tolerance metric and connectivity.
The magic wand's options are the `FillRegion` fields; "global" selects `contiguous: false`. The source is the buffer the
caller chooses (ASE passes the layer's cel or the visible composite, `colour.md` §2 `SampleSource`). RAS does not choose the source.

### 8.4 RasterMask boolean operations

Each operation works tile by tile on the union of the two tile key sets, in ascending `TileCoord` order, with 64 `u64`
row operations per tile:

| Operation | Per row |
|---|---|
| union | `a | b` |
| intersect | `a & b` |
| subtract | `a & !b` |
| xor | `a ^ b` |
| invert(a, clip) | `(clip-bits) & !a`, where `clip-bits` is the set of `clip` built by `from_rect` |

A result tile with no set bit is dropped. A result tile that the operation does not write is the same tile value as the
input tile at that `TileCoord` (equal content, so the same canonical hash; INV-RAS-004 extended to masks). An emitted
representation may store it once and share it (ADR-0015). `invert` and `from_rect` use the tile map of `clip`; no bit outside `clip` is set in an inverted mask.

Tile limit of the operations. Each operand stores at most `MAX_TILES_PER_BUFFER` tiles (INV-RAS-063). Before a union,
xor, or any operation that builds tiles, the number of distinct tile keys of the result is bounded in `u64` from the operand
key sets without building a tile: union and xor use `|keys(a) ∪ keys(b)|`, which is an upper bound on the stored result
(a key present in both operands may cancel to an empty tile, so the count is conservative). If it exceeds
`MAX_TILES_PER_BUFFER`, the call returns `raster.tile_limit_exceeded`. Intersect and subtract store at most `|keys(a)|`
tiles and need no check.

`area(a)` is the sum of `count_ones` over all rows. `bounds(a)` is the rectangle of the lowest and highest set coordinates,
`None` when empty. `contains(a, x, y)` is the bit test; it returns false for coordinates outside the coordinate range.

Area limit of the operations (INV-RAS-062: every `RasterMask` value has area at most `MAX_RASTER_AREA`). Before a union or
xor builds any tile, the result area is computed without allocation: `area(a) + area(b) - area(a & b)` for union, and
`area(a) + area(b) - 2 * area(a & b)` for xor, where `area(a & b)` is the popcount of the intersection row by row. If it
exceeds `MAX_RASTER_AREA`, the call returns `raster.area_limit_exceeded`. Intersect and subtract have a result area no
larger than an input and need no check. Invert has area `area(clip) - area(a & clip)`, at most `area(clip) <= MAX_RASTER_AREA`
because `clip` is checked by `from_rect`. AC-RAS-057.3 checks a union of two masks near the limit.

`contains` as a block. The coordinate test is the stated range; the bit test reads bit `lx` of row `ly` of the tile at `(tx, ty)`
of §8.1 of `pixel-buffer.md` (`ras.tile_x`, `ras.rem_euclid`), and an absent tile holds no set bit.

```noema raster.mask_contains
def raster.coord_in :: int -> bool.
raster.coord_in(V) := V >= -1073741824 and V < 1073741824.

def raster.mask_bit :: u64 -> int -> bool.
raster.mask_bit(W, Lx) := ((W >> Lx) /\ 1) == 1.

def raster.mask_contains :: raster_mask -> int -> int -> bool.
raster.mask_contains(A, X, Y) :=
    ( raster.coord_in(X) and raster.coord_in(Y) ) and
    case(map.find(tiles(A), TileCoord(ras.tile_x(X), ras.tile_y(Y))),
         [ None() => false
         , Some(R) => raster.mask_bit(array.at(rows(R), ras.rem_euclid(Y, 64)), ras.rem_euclid(X, 64)) ]).
```

### 8.5 Mask from a rectangle

`from_rect(r)` sets exactly the pixels of `r`. It fills full tiles with `u64::MAX` rows and partial tiles with the bit ranges of the
covered columns and rows. Cost O(tiles covered * 64). Checks, in order, before any tile is built: `r` is valid
(`raster.invalid_rect`); `area(r) <= MAX_RASTER_AREA` (`raster.area_limit_exceeded`); the tiles covered by `r`, counted in `u64`,
are at most `MAX_TILES_PER_BUFFER` (`raster.tile_limit_exceeded`). A thin rectangle such as `{ x: 0, y: 0, w: 1, h: 2^28 }`
passes the area check and covers 2^22 tiles, so it is refused.

### 8.6 Shift

`shift(a, dx, dy)` moves every set pixel `(x, y)` to `(x + dx, y + dy)`; no pixel is clipped.

1. If `a` is empty, the result is empty for every offset.
2. Otherwise, with `bounds(a) = (x0, y0, x1, y1)` and arithmetic in `i64`, if `x0 + dx < PIXEL_COORD_MIN`, `x1 + dx > PIXEL_COORD_MAX`,
   or the same on the y axis, return `raster.coord_out_of_range` with no tile built. Clipping to a canvas is `clip_to` on the
   result, which the caller chooses.
3. Let `qx = dx.div_euclid(64)`, `rx = dx.rem_euclid(64)` (and `qy`, `ry`). A set bit at column `lx` of tile `(tx, ty)` moves
   to column `lx + rx` of tile column `tx + qx` when `lx + rx < 64`, otherwise to column `lx + rx - 64` of tile column
   `tx + qx + 1`; rows move in the same way with `ly + ry` and tile row `ty + qy`. Per row word `w`, the destination word
   of tile column `tx + qx` is `w << rx`, and the destination word of tile column `tx + qx + 1` is `w >> (64 - rx)` (zero when
   `rx == 0`). A row that wraps to tile row `ty + qy + 1` takes the same rule.
4. Pass 1: form the set of candidate destination keys (at most four per stored tile, held as keys without payload). Assemble
   each candidate into one reusable scratch tile and count the candidates with at least one set bit. If the count exceeds
   `MAX_TILES_PER_BUFFER`, return `raster.tile_limit_exceeded`; no tile has been stored.
5. Pass 2: assemble the non-empty candidates again and store them in ascending `TileCoord` order.

Cost: O(stored tiles × 4 × 64) row operations in each pass, with a key set of at most `4 × MAX_TILES_PER_BUFFER` keys.
Shift by a multiple of 64 in both axes moves whole tiles and makes no split.

### 8.7 Clip to a rectangle

`clip_to(a, r)` is `intersect(a, from_rect(r))`, computed without building `from_rect(r)`. `r` must be valid
(`raster.invalid_rect`, the validity rule of §8.5 without the area check). For each stored tile of `a` that meets `r`, in
ascending `TileCoord` order, the row words are ANDed with the bit mask of the covered columns and rows of `r` for that tile;
tiles that become empty are dropped. The result is a subset of `a`, so it stores no more tiles than `a` and needs no tile
check. Cost O(stored tiles × 64).

## 9. Algorithms

- Flood fill: scanline with an explicit stack, no recursion. The stack holds at most `H * W` spans, that is at most `12 * H * W`
  bytes (derivation in the algorithm paragraph of §8.2); the bound is checked against `FILL_STACK_MAX_BYTES` before the fill
  starts (§8.2 step 0). The former cap of `2 * area` entries is withdrawn: it allowed about 6.4 GB on wasm32.
- Boolean operations: O(tiles * 64).
- `area`: O(tiles * 64) with hardware population count.

## 10. State transitions

Masks are values. A selection change is a `mask.*` command (ASE) that stores a new `RasterMask` in document state and is
undoable through PER. RAS holds no selection state.

## 11. Mathematical semantics

- A `RasterMask` is a finite subset of the coordinate range. The operations are the set operations on that subset.
- The flood fill set of §8.2 is the connected component of the seed in the subgraph of `clip` induced by the matching pixels
  (contiguous), or the set of matching pixels of `clip` (global).
- The tolerance relation of §8.1 is reflexive and symmetric, not transitive; the fill compares with the seed, so it is a
  relation to a fixed value and is not chained.

## 12. Invariants

#### INV-RAS-060 — Canonical masks
- **Statement:** A `RasterMask` stores no tile with zero set bits, and every stored tile has 64 rows of `u64`.
- **Verification:** property

```formal
statement := all(M, raster_mask, all(TC, tile_coord,
        holds(map.has(tiles(M), TC))
        => holds(mask.tile_popcount(map.get(tiles(M), TC)) > 0 and array.len(rows(map.get(tiles(M), TC))) == 64))).
evidence := universal.
```

#### INV-RAS-061 — Flood fill is bounded by clip
- **Statement:** Every pixel of `flood_mask(source, region)` lies inside `region.clip`, and the mask is a subset of the matching set of §8.1.
- **Verification:** property

```formal
statement := all(Q, ras.fill_case,
        holds(result.is_ok(fill.flood_mask(source_buffer(Q), region(Q))))
        => all(X, int, all(Y, int,
            holds(mask.contains(result.ok(fill.flood_mask(source_buffer(Q), region(Q))), X, Y))
            => holds(x(clip(region(Q))) =< X and X < x(clip(region(Q))) + w(clip(region(Q)))
                     and y(clip(region(Q))) =< Y and Y < y(clip(region(Q))) + h(clip(region(Q)))
                     and raster.tol_dist(ras.pixel_at(source_buffer(Q), X, Y),
                                         ras.pixel_at(source_buffer(Q), seed_x(region(Q)), seed_y(region(Q)))) =< tolerance(region(Q)))))).
evidence := universal.
```

#### INV-RAS-062 — Mask area limit
- **Statement:** Every `RasterMask` value returned by a function of this file has area at most `MAX_RASTER_AREA`.
- **Verification:** property

```formal
statement := all(M, ras.returned_mask,
        holds(mask.area(M) =< limit.max_raster_area)).
evidence := universal.
```

#### INV-RAS-063 — Mask tile limit
- **Statement:** Every `RasterMask` value returned by a function of this file stores at most `MAX_TILES_PER_BUFFER` tiles.
- **Verification:** property

```formal
statement := all(M, ras.returned_mask,
        holds(map.size(tiles(M)) =< limit.max_tiles_per_buffer)).
evidence := universal.
```

## 13. Error behaviour

Codes are those of §7. A selection request that would exceed the area or tile limit fails as a whole; no partial mask is
returned. A seed outside `clip` is `raster.fill_out_of_bounds`, not an empty mask, so the caller can distinguish a click
outside the canvas from a match with no pixels.

## 14. Edge cases

- Seed outside `clip`: `raster.fill_out_of_bounds`.
- `clip` of width or height 0: `raster.invalid_rect`.
- Tolerance 255 on Rgba: every pixel of `clip` matches (channel differences are at most 255), so contiguous and global fills
  both select all of `clip`.
- A seed in an absent tile of a sparse buffer: the seed colour is the empty value and matches every absent pixel within
  tolerance.
- Empty mask operations: `union(empty, a) == a`; `intersect(empty, a) == empty`; `invert(empty, clip) == from_rect(clip)`.
- A mask equal to `clip` inverted: empty.

## 15. Resource constraints

| Resource | Limit | Enforced by |
|---|---|---|
| Mask and fill area | `MAX_RASTER_AREA` = 2^28 pixels | §8.2 step 0, §8.4 (union, xor, invert) |
| Fill stack | `FILL_STACK_MAX_BYTES` = 2^28 bytes, span entries of 12 bytes | §8.2 step 0 |
| Tiles per mask | `MAX_TILES_PER_BUFFER` = 65 536 | §8.2 step 0 (tiles of `clip`), §8.4 (union, xor key count), §8.5 (`from_rect`), §8.6 step 4 (shift candidates), §7 (`from_pixels`) |
| Tile payload | 512 bytes per `MaskTile` | fixed by type |

## 16. Platform considerations

Integer operations only; identical results on all platforms. The `u64` row operations are portable.

## 17. Security considerations

Seeds and rectangles from commands are range-checked before any arithmetic. Fill work is bounded by the area limit, so a
single command cannot exhaust memory on a large canvas.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. The wand and bucket cursor, the tolerance slider and the global toggle are
ASE and UI concerns; they set `FillRegion` fields.

## 19. Testing requirements

`TEST-RAS-055` to `TEST-RAS-057` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-055 — Flood fill set

- **Statement:** `flood_mask` returns the contiguous or global set of §8.2 for the tolerance metric of §8.1, limited to `clip`.
- **Priority:** must

#### AC-RAS-055.1 — Contiguous set equals the connected component

- **Criterion:** For 1 000 random Rgba buffers of 64 by 64 pixels with random values from a palette of 4 colours and random seeds, tolerance 0, Four and Eight connectivity, the mask equals the connected component of the seed in the matching subgraph computed by a breadth-first search, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.fill_case, all(C, connectivity,
        holds(fill.flood_mask(source_buffer(Q), FillRegion((seed_x(region(Q)), seed_y(region(Q))), 0, C, true, clip(region(Q))))
              == Ok(fill.bfs_component(source_buffer(Q), seed_x(region(Q)), seed_y(region(Q)), clip(region(Q)), C))))).
evidence := sampled(gen.Rgba64FillCase, 1000).
```

#### AC-RAS-055.2 — Global set equals every matching pixel of clip

- **Criterion:** For 1 000 random buffers and seeds, with `contiguous: false`, the mask equals `{ p in clip : d(source(p), seed) <= tolerance }` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.fill_case,
        holds(result.is_ok(fill.flood_mask(source_buffer(Q), FillRegion((seed_x(region(Q)), seed_y(region(Q))), tolerance(region(Q)), connectivity(region(Q)), false, clip(region(Q))))))
        => all(X, int, all(Y, int,
            holds(mask.contains(result.ok(fill.flood_mask(source_buffer(Q), FillRegion((seed_x(region(Q)), seed_y(region(Q))), tolerance(region(Q)), connectivity(region(Q)), false, clip(region(Q))))), X, Y)
                  == (x(clip(region(Q))) =< X and X < x(clip(region(Q))) + w(clip(region(Q)))
                      and y(clip(region(Q))) =< Y and Y < y(clip(region(Q))) + h(clip(region(Q)))
                      and raster.tol_dist(ras.pixel_at(source_buffer(Q), X, Y),
                                          ras.pixel_at(source_buffer(Q), seed_x(region(Q)), seed_y(region(Q)))) =< tolerance(region(Q))))))).
evidence := sampled(gen.FillCase, 1000).
```

#### AC-RAS-055.4 — Clip area is checked before any work

- **Criterion:** `flood_mask` with `clip = RasterRect { x: -2^30, y: -2^30, w: 2^31, h: 2^31 }` (valid, since `x + w - 1 = 2^30 - 1` is inside the range; area 2^62) returns `raster.area_limit_exceeded`, with zero tiles visited (instrumented source) and no allocation. A `clip` of 2^14 x 2^14 (area 2^28, which passes the area check) is rejected by the fill stack bound of step 0 (`12 * 2^28 = 3 221 225 472 > 2^28`), also with zero tiles visited. A `clip` of 4 096 x 4 096 passes both checks of step 0.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.fill_case,
        holds(x(clip(region(Q))) == -1073741824 and y(clip(region(Q))) == -1073741824
              and w(clip(region(Q))) == 2147483648 and h(clip(region(Q))) == 2147483648)
        => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.area_limit_exceeded")
                 and fill.flood_mask_tiles_visited(source_buffer(Q), region(Q)) == 0
                 and fill.flood_mask_allocations(source_buffer(Q), region(Q)) == 0))
    & all(Q, ras.fill_case,
        holds(w(clip(region(Q))) == 16384 and h(clip(region(Q))) == 16384)
        => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.area_limit_exceeded")
                 and fill.flood_mask_tiles_visited(source_buffer(Q), region(Q)) == 0))
    & all(Q, ras.fill_case,
        holds(w(clip(region(Q))) == 4096 and h(clip(region(Q))) == 4096)
        => holds(fill.flood_mask(source_buffer(Q), region(Q)) \== Err("raster.area_limit_exceeded"))).
evidence := [universal, universal, universal].
```

#### AC-RAS-055.5 — Fill stack bound is checked before the fill starts

- **Criterion:** For a clip of 32 768 x 8 192 (area 2^28, `12 * H * W = 12 * 2^28 = 3 221 225 472 > 2^28`), `flood_mask` returns `raster.area_limit_exceeded` before the first span is pushed. For a clip of 4 096 x 4 096 the same check passes (`12 * 4 096 * 4 096 = 201 326 592 <= 2^28`). For a clip of 4 730 x 4 730 (`12 * 4 730^2 = 268 474 800 > 2^28`) the check fails, and for 4 729 x 4 729 (`12 * 4 729^2 = 268 361 292 <= 2^28`) it passes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.fill_case,
        (holds(w(clip(region(Q))) == 32768 and h(clip(region(Q))) == 8192)
         => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.area_limit_exceeded")
                  and fill.flood_mask_spans_pushed(source_buffer(Q), region(Q)) == 0))
        & (holds(w(clip(region(Q))) == 4096 and h(clip(region(Q))) == 4096)
           => holds(fill.flood_mask(source_buffer(Q), region(Q)) \== Err("raster.area_limit_exceeded")))
        & (holds(w(clip(region(Q))) == 4730 and h(clip(region(Q))) == 4730)
           => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.area_limit_exceeded")))
        & (holds(w(clip(region(Q))) == 4729 and h(clip(region(Q))) == 4729)
           => holds(fill.flood_mask(source_buffer(Q), region(Q)) \== Err("raster.area_limit_exceeded")))).
evidence := universal.
```

#### AC-RAS-055.3 — Seed outside clip

- **Criterion:** A seed outside `clip` returns `raster.fill_out_of_bounds` for 10 000 random seeds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.fill_case,
        holds(raster.fill_clip_passes_cost_checks(clip(region(Q)))
              and (seed_x(region(Q)) < x(clip(region(Q))) or seed_x(region(Q)) >= x(clip(region(Q))) + w(clip(region(Q)))
                   or seed_y(region(Q)) < y(clip(region(Q))) or seed_y(region(Q)) >= y(clip(region(Q))) + h(clip(region(Q)))))
        => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.fill_out_of_bounds"))).
evidence := sampled(gen.SeedOutsideClipCase, 10000).
```

### REQ-RAS-056 — Tolerance metric and magic wand

- **Statement:** The tolerance metric is the channel maximum of §8.1, and the magic wand returns the flood mask of the same region.
- **Priority:** must

#### AC-RAS-056.1 — Metric

- **Criterion:** For 1 000 000 random pairs of Rgba values, `d_rgba` equals the maximum of the four absolute differences; a pair matches at tolerance `t` if and only if `d <= t`, checked for every `t` in `0..=255` over 10 000 pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.rgba_pair,
        holds(raster.d_rgba(first(P), second(P))
              == int.max(int.max(raster.iabs(r(first(P)) - r(second(P))), raster.iabs(g(first(P)) - g(second(P)))),
                         int.max(raster.iabs(b(first(P)) - b(second(P))), raster.iabs(a(first(P)) - a(second(P)))))))
    & all(P, ras.rgba_pair, all(T, u8,
        holds(raster.tolerance_matches(first(P), second(P), T) == (raster.d_rgba(first(P), second(P)) =< T)))).
evidence := [sampled(gen.RgbaPair, 1000000), sampled(gen.RgbaPair, 10000)].
```

#### AC-RAS-056.2 — Wand equals flood

- **Criterion:** For 1 000 random regions, `magic_wand(s, r) == flood_mask(s, r)` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.fill_case,
        holds(fill.magic_wand(source_buffer(Q), region(Q)) == fill.flood_mask(source_buffer(Q), region(Q)))).
evidence := sampled(gen.FillCase, 1000).
```

### REQ-RAS-057 — RasterMask representation and boolean operations

- **Statement:** A `RasterMask` stores one bit per pixel in canonical sparse 64 by 64 tiles, and union, intersect, subtract, xor and invert follow set semantics.
- **Priority:** must

#### AC-RAS-057.1 — Set algebra

- **Criterion:** For 1 000 random mask pairs, every boolean operation equals the pixel-wise set operation computed by a reference on explicit pixel sets, in 100% of cases; `area(union) + area(intersect) == area(a) + area(b)` holds for all pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.mask_pair,
        (holds(result.is_ok(mask.union(mask_a(P), mask_b(P))))
         => all(X, int, all(Y, int,
              holds(limit.pixel_coord_min =< X and X =< limit.pixel_coord_max and limit.pixel_coord_min =< Y and Y =< limit.pixel_coord_max)
              => holds(mask.contains(result.ok(mask.union(mask_a(P), mask_b(P))), X, Y)
                       == (mask.contains(mask_a(P), X, Y) or mask.contains(mask_b(P), X, Y))))))
        & (holds(result.is_ok(mask.xor(mask_a(P), mask_b(P))))
           => all(X, int, all(Y, int,
              holds(limit.pixel_coord_min =< X and X =< limit.pixel_coord_max and limit.pixel_coord_min =< Y and Y =< limit.pixel_coord_max)
              => holds(mask.contains(result.ok(mask.xor(mask_a(P), mask_b(P))), X, Y)
                       == (mask.contains(mask_a(P), X, Y) \== mask.contains(mask_b(P), X, Y))))))
        & all(X, int, all(Y, int,
              holds(limit.pixel_coord_min =< X and X =< limit.pixel_coord_max and limit.pixel_coord_min =< Y and Y =< limit.pixel_coord_max)
              => holds(mask.contains(result.ok(mask.intersect(mask_a(P), mask_b(P))), X, Y)
                       == (mask.contains(mask_a(P), X, Y) and mask.contains(mask_b(P), X, Y))
                       and mask.contains(result.ok(mask.subtract(mask_a(P), mask_b(P))), X, Y)
                       == (mask.contains(mask_a(P), X, Y) and (\+ mask.contains(mask_b(P), X, Y))))))
        & (holds(result.is_ok(mask.union(mask_a(P), mask_b(P))))
           => holds(mask.area(result.ok(mask.union(mask_a(P), mask_b(P)))) + mask.area(result.ok(mask.intersect(mask_a(P), mask_b(P))))
                    == mask.area(mask_a(P)) + mask.area(mask_b(P))))).
evidence := sampled(gen.MaskPair, 1000).
```

#### AC-RAS-057.3 — Union area limit is checked before tiles are built

- **Criterion:** Two masks `a` and `b`, each of area `2^28 - 1` and with disjoint tile supports, make `union(a, b)` return `raster.area_limit_exceeded` (area `2^29 - 2`), with zero tile payloads allocated. Two masks of area `2^28 - 1` that overlap in 2^27 pixels give `union` area `2 * (2^28 - 1) - 2^27 = 3 * 2^27 - 2`, also above the limit, so it is rejected; with `a == b` the union has area `2^28 - 1` and is returned.
- **Verification:** unit
- **Class:** exact

```formal
statement := (all(A, raster_mask, all(B, raster_mask,
        ((holds(mask.area(A) == 268435455 and mask.area(B) == 268435455))
         & all(TC, tile_coord, holds(map.has(tiles(A), TC)) => holds(\+ map.has(tiles(B), TC))))
        => holds(mask.union_area(A, B) == 536870910
                 and mask.union(A, B) == Err("raster.area_limit_exceeded")
                 and mask.union_allocated_payloads(A, B) == 0))))
    & (all(A, raster_mask, all(B, raster_mask,
        holds(mask.area(A) == 268435455 and mask.area(B) == 268435455 and mask.intersection_area(A, B) == 134217728)
        => holds(mask.union_area(A, B) == 3 * 134217728 - 2
                 and mask.union(A, B) == Err("raster.area_limit_exceeded")))))
    & (all(A, raster_mask,
        holds(mask.area(A) == 268435455)
        => holds(mask.union(A, A) == Ok(A)))).
evidence := [universal, universal, universal].
```

#### AC-RAS-057.4 — Containment is infallible

- **Criterion:** For 10 000 random masks and coordinates drawn from `{ i32::MIN, PIXEL_COORD_MIN - 1, PIXEL_COORD_MAX + 1, i32::MAX }` in either axis and from inside the range, `contains(a, x, y)` returns `bool` (no `Result`): `false` for every coordinate outside `[PIXEL_COORD_MIN, PIXEL_COORD_MAX]` on either axis, and the bit value for every inside coordinate (§8.4).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.mask_coordinate_case,
        (holds(cx(Q) < limit.pixel_coord_min or cx(Q) > limit.pixel_coord_max or cy(Q) < limit.pixel_coord_min or cy(Q) > limit.pixel_coord_max)
         => holds(mask.contains(mask_of(Q), cx(Q), cy(Q)) == false))
        & (holds(limit.pixel_coord_min =< cx(Q) and cx(Q) =< limit.pixel_coord_max and limit.pixel_coord_min =< cy(Q) and cy(Q) =< limit.pixel_coord_max)
           => holds(mask.contains(mask_of(Q), cx(Q), cy(Q)) == mask.tile_bit(mask_of(Q), cx(Q), cy(Q))))).
evidence := sampled(gen.MaskCoordinateCase, 10000).
```

#### AC-RAS-057.5 — Tile limit is checked before tiles are built

- **Criterion:** `from_rect({ x: 0, y: 0, w: 1, h: 2^28 })` (area 2^28, 2^22 tiles), and `flood_mask` and `invert(empty, clip)` with `clip` equal to that rectangle, each return `raster.tile_limit_exceeded` with zero tiles allocated and zero source tiles visited. `from_rect({ x: 0, y: 0, w: 16 384, h: 16 384 })` (65 536 tiles) succeeds. Two masks of area 40 000 each, with 40 000 disjoint tile keys each, make `union` return `raster.tile_limit_exceeded` (80 000 keys) with zero payloads retained.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(mask.from_rect(RasterRect(0, 0, 1, 268435456)) == Err("raster.tile_limit_exceeded")
                   and mask.from_rect_allocated_tiles(RasterRect(0, 0, 1, 268435456)) == 0)
    & all(Q, ras.fill_case,
        holds(x(clip(region(Q))) == 0 and y(clip(region(Q))) == 0 and w(clip(region(Q))) == 1 and h(clip(region(Q))) == 268435456)
        => holds(fill.flood_mask(source_buffer(Q), region(Q)) == Err("raster.tile_limit_exceeded")
                 and fill.flood_mask_tiles_visited(source_buffer(Q), region(Q)) == 0
                 and fill.flood_mask_allocations(source_buffer(Q), region(Q)) == 0))
    & holds(mask.invert(mask.empty(), RasterRect(0, 0, 1, 268435456)) == Err("raster.tile_limit_exceeded")
            and mask.invert_allocated_tiles(mask.empty(), RasterRect(0, 0, 1, 268435456)) == 0)
    & holds(result.is_ok(mask.from_rect(RasterRect(0, 0, 16384, 16384))))
    & all(A, raster_mask, all(B, raster_mask,
        (holds(mask.area(A) == 40000 and mask.area(B) == 40000 and map.size(tiles(A)) == 40000 and map.size(tiles(B)) == 40000)
         & all(TC, tile_coord, holds(map.has(tiles(A), TC)) => holds(\+ map.has(tiles(B), TC))))
        => holds(mask.union(A, B) == Err("raster.tile_limit_exceeded")
                 and mask.union_retained_payloads(A, B) == 0))).
evidence := [concrete, universal, concrete, concrete, universal].
```

#### AC-RAS-057.6 — Shift

- **Criterion:** For 1 000 random masks of area at most 2^16 and offsets `(dx, dy)` drawn from `[-200, 200]` on each axis and from multiples of 64, `shift(a, dx, dy)` equals the explicit pixel-wise translation of `a` in 100% of cases. An offset that takes `bounds(a)` outside `[PIXEL_COORD_MIN, PIXEL_COORD_MAX]` returns `raster.coord_out_of_range`; the empty mask shifts to the empty mask for every offset; `shift(shift(a, dx, dy), -dx, -dy) == a` whenever the first shift succeeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.mask_offset_case,
        holds(mask.area(mask_of(Q)) =< 65536
              and ((-200 =< dx(Q) and dx(Q) =< 200) or dx(Q) rem 64 == 0)
              and ((-200 =< dy(Q) and dy(Q) =< 200) or dy(Q) rem 64 == 0))
        => ((holds(result.is_ok(mask.shift(mask_of(Q), dx(Q), dy(Q))))
             => all(X, int, all(Y, int,
                  holds(limit.pixel_coord_min =< X and X =< limit.pixel_coord_max and limit.pixel_coord_min =< Y and Y =< limit.pixel_coord_max)
                  => holds(mask.contains(result.ok(mask.shift(mask_of(Q), dx(Q), dy(Q))), X, Y)
                           == mask.contains(mask_of(Q), X - dx(Q), Y - dy(Q))))))
            & (holds(option.is_some(mask.bounds(mask_of(Q)))
                     and (x(option.value(mask.bounds(mask_of(Q)))) + dx(Q) < limit.pixel_coord_min
                          or x(option.value(mask.bounds(mask_of(Q)))) + w(option.value(mask.bounds(mask_of(Q)))) - 1 + dx(Q) > limit.pixel_coord_max
                          or y(option.value(mask.bounds(mask_of(Q)))) + dy(Q) < limit.pixel_coord_min
                          or y(option.value(mask.bounds(mask_of(Q)))) + h(option.value(mask.bounds(mask_of(Q)))) - 1 + dy(Q) > limit.pixel_coord_max))
               => holds(mask.shift(mask_of(Q), dx(Q), dy(Q)) == Err("raster.coord_out_of_range")))
            & holds(mask.shift(mask.empty(), dx(Q), dy(Q)) == Ok(mask.empty()))
            & (holds(result.is_ok(mask.shift(mask_of(Q), dx(Q), dy(Q))))
               => holds(mask.shift(result.ok(mask.shift(mask_of(Q), dx(Q), dy(Q))), 0 - dx(Q), 0 - dy(Q)) == Ok(mask_of(Q)))))).
evidence := sampled(gen.MaskOffsetCase, 1000).
```

#### AC-RAS-057.7 — Clip to a rectangle

- **Criterion:** For 1 000 random masks and valid rectangles of area at most 2^28, `clip_to(a, r) == intersect(a, from_rect(r))` in 100% of cases. `clip_to` with a rectangle of width 0 returns `raster.invalid_rect`. For every mask, `count(a) == area(a)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.mask_rect_case,
        holds(w(rect(Q)) > 0 and h(rect(Q)) > 0 and w(rect(Q)) * h(rect(Q)) =< 268435456)
        => holds(mask.clip_to(mask_of(Q), rect(Q)) == Ok(mask.intersect(mask_of(Q), result.ok(mask.from_rect(rect(Q)))))))
    & all(M, raster_mask, all(Rc, raster_rect,
        holds(w(Rc) == 0) => holds(mask.clip_to(M, Rc) == Err("raster.invalid_rect"))))
    & all(M, raster_mask, holds(mask.count(M) == mask.area(M))).
evidence := [sampled(gen.MaskRectCase, 1000), universal, universal].
```

#### AC-RAS-057.2 — Canonical and shared

- **Criterion:** For 1 000 random operations, no result stores a tile with zero set bits (INV-RAS-060), and every result tile that is not written by the operation has the same content hash as the input tile at its `TileCoord`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, ras.mask_operation, all(TC, tile_coord,
        (holds(map.has(tiles(mask.operation_result(O)), TC))
         => holds(mask.tile_popcount(map.get(tiles(mask.operation_result(O)), TC)) > 0))
        & (holds(map.has(tiles(mask.operation_result(O)), TC) and map.has(tiles(mask.operation_input(O)), TC) and (\+ mask.operation_writes_tile(O, TC)))
           => holds(mask.tile_hash(map.get(tiles(mask.operation_result(O)), TC)) == mask.tile_hash(map.get(tiles(mask.operation_input(O)), TC)))))).
evidence := sampled(gen.MaskOperation, 1000).
```

## Provides / depends

See `_interfaces.md`. `RasterMask` is consumed by ASE's `mask.*` commands and by the EDIT area for selection-bounded edits.

## References

- Scanline flood fill: the span-fill method of the computer graphics literature (cited as method, no code copied).
- ADR-0009, ADR-0358, ADR-0359 in `spec/decisions/`.
