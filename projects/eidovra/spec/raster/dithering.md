# Dithering: ordered (Bayer) and error diffusion

Owner: RAS. Dithering is the conversion of Rgba or Grayscale pixels to an Indexed buffer when the colours of the
source cannot be represented exactly by the palette. This file defines the options, the Bayer matrices, the error
diffusion kernels and the integer arithmetic of each. The nearest-colour search used by every option is
`colour-modes.md` §8.5.

## 6. Data structures

### type:DitherMode

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DitherMode {
    None,
    Ordered { matrix: BayerSize, strength: u8 },   // strength 0..=255, 0 gives plain nearest colour
    OrderedMatrix { matrix: ContentRef, strength: u8 },   // an extension matrix (editor/pixel-editor/parity-gaps/extensions.md section 5.1, ADR-1241); the arithmetic of section 8.2 runs with the rank matrix
    ErrorDiffusion { kernel: DiffusionKernel },
}
```

### type:BayerSize

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BayerSize { B2, B4, B8 }
```

### type:BandDither

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BandDither {
    Bayer(BayerSize),
    Hash { seed: u32 },
}
```

`BandDither` is the procedural dither of a shading-band transition (ADR-0363). It is not a palette conversion: it
decides, for one surface position and one blend level, which of two bands a pixel takes.

### type:DiffusionKernel

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DiffusionKernel { FloydSteinberg, Atkinson }
```

```rust
pub const DITHER_MAX_WIDTH: u32 = 65_535;   // pixels; wider bounds return raster.dimension_limit
```

Default for the conversion UI: `DitherMode::None`. the pixel editor's Dithering options page names ordered and error
diffusion dithering; the Eidovra defaults and the set of kernels are recorded as ADR-0357.

### type:ConvertOptions

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ConvertOptions {
    pub dither: DitherMode,
}

impl ConvertOptions {
    pub const PLAIN: ConvertOptions = ConvertOptions { dither: DitherMode::None };
}
```

The options apply only to conversions whose target is Indexed. They are ignored by every other conversion.

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `dither_ordered(buf, palette, transparent, matrix, strength)` | `&PixelBuffer` (Rgba or Grayscale), `&Palette`, `PaletteIndex`, `BayerSize`, `u8` | Indexed `PixelBuffer` over the bounds of `buf` | `raster.dimension_limit`, `raster.no_opaque_entry`, `raster.tile_limit_exceeded` |
| `dither_diffuse(buf, palette, transparent, kernel)` | as above with `DiffusionKernel` | Indexed `PixelBuffer` | as above |
| `dither_select(pattern, x, y, level)` | `BandDither`, `i32`, `i32`, `u8` | `bool`: true when the pixel takes the upper band (§8.6) | none |
| `bayer_threshold(size, x, y)` | `BayerSize`, `u32`, `u32` | `u8`: `M_n[y mod n][x mod n]` (§8.1), in `0..N` | none |

Called from `convert_buffer` (`colour-modes.md` §8.6) when `opts.dither != None`.

## 8. Functional transformations and algorithms

### 8.1 Bayer matrices

The matrices are defined by recursion from `M_2`:

```
M_2 = [[0, 2],
       [3, 1]]

M_{2n}[y][x] = 4 * M_n[y mod n][x mod n] + M_2[y div n][x div n]     for n = 2 and n = 4
```

Results:

```
M_4 = [[ 0,  8,  2, 10],
       [12,  4, 14,  6],
       [ 3, 11,  1,  9],
       [15,  7, 13,  5]]

M_8 = the 8 x 8 matrix with M_8[y][x] = 4 * M_4[y mod 4][x mod 4] + M_2[y div 4][x div 4]
```

`M_8` holds every integer `0..=63` exactly once (checked in AC-RAS-040.1). The matrices are the Bayer ordered-dither
threshold matrices (B. E. Bayer, 1973), in the standard recursive construction.

The block states the side `n` of each `BayerSize` and the entry `M_n[y][x]` of the recursion above, for `0 <= x, y < n`
(`dither.bayer_matrix_entry(size, x, y)`):

```noema dither.bayer
def dither.side :: bayer_size -> int.
dither.side(B2()) := 2.
dither.side(B4()) := 4.
dither.side(B8()) := 8.

def dither.m2 :: int -> int -> int.
dither.m2(X, Y) := array.at(array.at([[0, 2], [3, 1]], Y), X).

def dither.bayer_matrix_entry :: bayer_size -> int -> int -> int.
dither.bayer_matrix_entry(B2(), X, Y) := dither.m2(X, Y).
dither.bayer_matrix_entry(B4(), X, Y) := 4 * dither.m2(X rem 2, Y rem 2) + dither.m2(ras.floor_div(X, 2), ras.floor_div(Y, 2)).
dither.bayer_matrix_entry(B8(), X, Y) := 4 * dither.bayer_matrix_entry(B4(), X rem 4, Y rem 4) + dither.m2(ras.floor_div(X, 4), ras.floor_div(Y, 4)).
```

### 8.2 Ordered dithering

Input: source buffer `buf` with mode Rgba or Grayscale, `palette`, `transparent`, `matrix` of size `N = n^2`
(`n = 2, 4, 8`), `strength S` in `0..=255`. Let `bounds = buf.bounds()`; for `None` the result is the empty
Indexed buffer.

Only the stored pixels of `bounds` are visited: the pixels of the stored tiles, tile by tile in ascending `TileCoord`
order. An absent pixel has the empty value (alpha 0), so it produces `transparent` and nothing else (step 1), and the
output keeps the empty `Indexed(transparent)` value there. Ordered dithering reads each pixel alone, so the visiting order
does not change any result. For each visited pixel `(x, y)` with source value `p`:

1. If the source alpha is below 128, the result is `transparent`. (The alpha threshold is `colour-modes.md` §8.5 step 1.)
2. Let `M = M_n[y mod n][x mod n]`. The threshold `t = (M + 0.5) / N - 0.5` equals `(2M + 1 - N) / (2N)`. Let
   `D = 2N` (at most 128) and `k = 2M + 1 - N` (an integer in `-(N - 1)..=N - 1`).
3. For each colour channel `c` (for Grayscale the single `v` channel; for Rgba `r, g, b`), in integers (ADR-0016):
   `X_c = D * c + S * k` (an `i32`; `|S * k| <= 255 * 63`). Let `q = floor(X_c / D)` and `r = X_c - q * D`, so
   `0 <= r < D`. The rounded value is `q` when `2r < D`, `q + 1` when `2r > D`, and on a tie (`2r == D`) it is `q` when
   `q` is even and `q + 1` when `q` is odd (round half to even, contracts.md §10 rule 7). Then
   `adj_c = clamp(rounded, 0, 255)`. This equals `clamp(c + S * t, 0, 255)` rounded half to even, with no f64 operation.
4. The adjusted colour is `Rgba8 { r: adj_r, g: adj_g, b: adj_b, a: p.a }`, or for Grayscale `gray_to_rgba(adj_v, p.a)`.
5. The result index is `nearest_index(lut, adjusted, transparent)` (`colour-modes.md` §8.5). Alpha is the original alpha,
   so it selects the transparent index only through step 1.

With `S = 0` every pixel maps to the nearest colour of the unadjusted value.

### 8.3 Error diffusion

Input and output as §8.2. The pass visits the stored pixels of `bounds` in row-major order of the whole grid: ascending `y`, then ascending `x`,
with rows that hold no stored pixel skipped. No serpentine scan. Errors are integers in units of 1/16 of an 8-bit channel,
held in an ordered map keyed by `(x, y)` that contains only positions of stored pixels, for the rows in progress.

Per pixel `(x, y)`:

1. If the source alpha is below 128, the result is `transparent`, the pixel's error is zero, and incoming error at this
   position is discarded. Its neighbours receive nothing from it.
2. Otherwise, for each colour channel `k` (Rgba: `r, g, b`; Grayscale: the single `v` channel):
   `work_k = clamp(16 * c_k + err_k, 0, 16 * 255)`, where `err_k` is the accumulated error at `(x, y)` (an `i32`).
3. Let `adj_k = (work_k + 8) >> 4` (round half up, arithmetic shift on a non-negative value). The result index is
   `nearest_index(lut, Rgba8 { r: adj_r, g: adj_g, b: adj_b, a: p.a }, transparent)` for Rgba. For Grayscale the search
   value is `gray_to_rgba(Gray8 { v: adj_v, a: p.a })`, that is the triple `(adj_v, adj_v, adj_v)` with alpha `p.a`.
4. Let `P` be the chosen index's colour as one channel value. For Rgba, `P_k` is the palette entry's RGB channel `k`.
   For Grayscale, `P` is the entry's luminance `Y` of colour-modes.md §8.2 (`rgba_to_gray` of the entry, value `v`),
   so the grey residual is always one channel against one channel. The residual is `e_k = work_k - 16 * P_k`, clamped to
   `-2048..=2048` (that is, to ±128 channel units).
5. Diffuse `e_k` with the kernel of §8.4: for each `(dx, dy, w)` of the kernel, add
   `(e_k * w + 8) >> 4` (Floyd-Steinberg, weights in sixteenths) or `(e_k + 4) >> 3` (Atkinson, weight one eighth)
   to `err_k` at `(x + dx, y + dy)` when that position is inside `bounds`. Positions outside `bounds` are dropped, and so are
positions of absent pixels: an absent pixel is transparent, discards its incoming error (step 1) and never diffuses, so the
visit of §8.3 skips it without any change to the output.

The arithmetic right shift `>>` on a negative `i32` is floor division. Every operation is an integer operation, so the
result is independent of platform.

### 8.4 Kernels

| Kernel | Offsets `(dx, dy)` and weights | Weight sum |
|---|---|---|
| FloydSteinberg | `(+1, 0): 7/16`, `(-1, +1): 3/16`, `(0, +1): 5/16`, `(+1, +1): 1/16` | 16/16 |
| Atkinson | `(+1, 0)`, `(+2, 0)`, `(-1, +1)`, `(0, +1)`, `(+1, +1)`, `(0, +2)`: each `1/8` | 6/8 |

Atkinson deliberately keeps a quarter of the error out of the diffusion (the Atkinson dither design, cited in
References). Its rule in §8.3 step 5 gives each neighbour `(e + 4) >> 3`.

### 8.5 Dither and the transparent index

Transparent pixels (alpha below 128) produce the transparent index with no error, before any diffusion. No dithered
pixel can therefore become visible where the source is transparent (INV-RAS-040).

### 8.6 Procedural dithering of shading bands

`dither_select(pattern, x, y, level)` is a pure function of the surface position `(x, y)` and a blend level `level` in
`0..=255` (0 is entirely the lower band, 255 entirely the upper band). The caller supplies `(x, y)` in the coordinates of
the surface it is shading (for the pixel art lattice of a surface, its lattice coordinates; ART supplies them), so the
pattern is anchored to the surface and does not move with the camera or the frame. RAS never derives a position from
screen space. The threshold `T` is a `u8`:

- `Bayer(n)`: let `M = M_n[ry][rx]` with `rx = x.rem_euclid(n)` and `ry = y.rem_euclid(n)`, and `N = n^2`. Then
  `T = ((2 * M + 1) * 128) div N` (integer division; `T` in `0..=254`).
- `Hash { seed }`: with all arithmetic in `u32` wrapping, `h = (x as u32) * 0x9E3779B1 ^ (y as u32) * 0x85EBCA77 ^ seed`;
  then `h = h ^ (h >> 16)`, `h = h * 0x85EBCA6B`, `h = h ^ (h >> 13)`, `h = h * 0xC2B2AE35`, `h = h ^ (h >> 16)`
  (the MurmurHash3 finaliser); `T = ((h >> 24) * 255) >> 8` (at most 254). Negative `x` and `y` convert by two's complement.

The result is `level > T`. `T <= 254` for both patterns, so level 0 selects the lower band at every position and level 255
selects the upper band at every position. Over one `n x n` period of `Bayer`, the number of positions that select the upper band is
`count(T < level)`, which is non-decreasing in `level`, so the dither is monotone: raising `level` never turns an upper
pixel lower. All operations are integer (ADR-0016), so the result is identical on every platform.

## 9. Algorithms

- `dither_select`: O(1), no allocation.

- Ordered: O(stored tiles × 4096) pixels, each with one nearest search (O(256)). Matrix lookup is O(1). No cost depends
  on the extent of `bounds`, which can reach about 2^30 rows.
- Error diffusion: O(stored pixels × log(stored pixels)) with an ordered map of error state over stored positions. The
  state holds only the positions of the rows in progress, at most about two rows of at most 65 535 pixels, so memory is
  about 2 × 65 535 entries of one position and three `i32` errors.
- A nearest-colour cache keyed by `(work_k)` values may be used; it must not change any result.

## 10. State transitions

Dithering is a pure conversion. It produces a new Indexed buffer and leaves the source unchanged.

## 11. Mathematical semantics

- Ordered dithering adds a bias `S * t` with `t` in `(-0.5, 0.5)` before the nearest search, computed exactly as the
  integer quotient of §8.2 step 3. The bias has the mean zero over one tile of the matrix.
- Error diffusion keeps the running error of every pixel in units of 1/16 of a channel unit. The total error of the
  region is conserved up to the rounding of §8.3 step 5 and the clamp of step 4.

## 12. Invariants

#### INV-RAS-040 — Dithering respects transparency
- **Statement:** For every option, a source pixel with alpha below 128 maps to the transparent index, and no non-transparent index is produced in an empty region of the source.
- **Verification:** property

```formal
statement := all(Q, ras.dither_case, all(O, dither_mode, all(X, int, all(Y, int,
        holds(0 =< X and X < pixel_buffer.width(source_buffer(Q)) and 0 =< Y and Y < pixel_buffer.height(source_buffer(Q)))
        => ((holds(colour.pixel_alpha(ras.pixel_at(source_buffer(Q), X, Y)) < 128)
             => holds(ras.pixel_at(result.ok(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O))), X, Y)
                      == Indexed(PaletteIndex(transparent(Q)))))
            & (holds(ras.pixel_at(source_buffer(Q), X, Y) == color_mode.empty_value(mode(source_buffer(Q))))
               => holds(ras.pixel_at(result.ok(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O))), X, Y)
                        == Indexed(PaletteIndex(transparent(Q)))))))))).
evidence := universal.
```

## 13. Error behaviour

Dithering returns `raster.dimension_limit` when `bounds.w` exceeds `DITHER_MAX_WIDTH`, `raster.no_opaque_entry` as §8.2 step 5
requires, and `raster.tile_limit_exceeded` when the output exceeds the tile limit. It never returns a partial buffer.

## 14. Edge cases

- `S = 0`: ordered dithering equals nearest colour.
- `S = 255`: the bias `S * t` ranges over the matrix's t range times 255. The t ranges are: B2 `-0.375..0.375`
  (`t` in `{-0.375, -0.125, 0.125, 0.375}`), so the bias is `-95.625..95.625`; B4 `-0.46875..0.46875`, bias
  `-119.53125..119.53125`; B8 `-0.4921875..0.4921875`, bias `-125.4609375..125.4609375`. The clamp of §8.2 step 3
  applies to the sum with the channel value, not to the bias.
- A source with a single opaque colour and a palette with that colour: every pixel maps to that index for every option
  (zero error for diffusion, because `P` equals the source colour).
- Error diffusion across a transparent gap: the error is discarded, so the pixels after the gap start with zero error.

## 15. Resource constraints

| Resource | Limit | Enforced by |
|---|---|---|
| `DITHER_MAX_WIDTH` | 65 535 pixels | §13 |
| Error state | the errors of at most two rows of stored pixels, `i32` per channel | §9 |
| Strength `S` | `0..=255` | `u8` type |

## 16. Platform considerations

Every dithering stage is integer arithmetic (ADR-0016, ADR-0361), so the result is identical on every platform and on the
GPU. The nearest search uses the fixed-point OKLab path of `colour-modes.md` §8.4 and §8.5.

## 17. Security considerations

Dither inputs are bounded by the dimension limit before any row buffer is allocated.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. The dithering options are a conversion dialogue in ASE/UI that sets
`ConvertOptions`.

## 19. Testing requirements

`TEST-RAS-040` to `TEST-RAS-042` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-040 — Bayer matrices

- **Statement:** The Bayer matrices B2, B4 and B8 are the matrices of §8.1, each holding every integer `0..N-1` once.
- **Priority:** must

#### AC-RAS-040.1 — Matrix values

- **Criterion:** `bayer_threshold` for B2, B4 and B8 returns, at every `(x, y)` in `0..N x 0..N`, the entries of the matrices of §8.1, and the values over one period contain every integer from 0 to N-1 exactly once.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(S, bayer_size, all(X, u8, all(Y, u8,
            holds(X < dither.side(S) * dither.side(S) and Y < dither.side(S) * dither.side(S))
            => holds(dither.bayer_threshold(S, X, Y) == dither.bayer_matrix_entry(S, X rem dither.side(S), Y rem dither.side(S)))))))
    & (all(S, bayer_size, all(X, u8, all(Y, u8, all(X2, u8, all(Y2, u8,
            holds(X < dither.side(S) and Y < dither.side(S) and X2 < dither.side(S) and Y2 < dither.side(S)
                  and dither.bayer_threshold(S, X, Y) =< dither.side(S) * dither.side(S) - 1
                  and (dither.bayer_threshold(S, X, Y) == dither.bayer_threshold(S, X2, Y2) => (X == X2 and Y == Y2))))))))).
evidence := [exhaustive, exhaustive].
```

### REQ-RAS-041 — Ordered and error-diffusion dithering

- **Statement:** Ordered dithering and error diffusion produce the indices of §8.2 and §8.3 exactly, with transparency preserved.
- **Priority:** must

#### AC-RAS-041.1 — Ordered result equals the definition

- **Criterion:** For 500 random Rgba buffers and each (matrix, strength) pair in {B2, B4, B8} x {0, 32, 255}, the output equals the §8.2 result computed by a direct evaluation of the definition, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.dither_case, all(M, bayer_size, all(S, u8,
        holds(S == 0 or S == 32 or S == 255)
        => holds(raster.dither_ordered(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), M, S)
                 == dither.ordered_reference(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), M, S))))).
evidence := sampled(gen.RgbaDitherCase, 500).
```

#### AC-RAS-041.2 — Error diffusion result equals the definition

- **Criterion:** For 500 random Rgba buffers and 500 random Grayscale buffers, and each kernel, the output equals the §8.3 result computed by a direct evaluation of the definition (Grayscale per §8.3 steps 3 and 4), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(Q, ras.dither_case, all(K, diffusion_kernel,
            holds(raster.dither_diffuse(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), K)
                  == dither.diffuse_reference(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), K)))))
    & (all(Q, ras.dither_case, all(K, diffusion_kernel,
            holds(raster.dither_diffuse(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), K)
                  == dither.diffuse_reference(source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)), K))))).
evidence := [sampled(gen.RgbaDitherCase, 500), sampled(gen.GrayscaleDitherCase, 500)].
```

#### AC-RAS-041.3 — Transparency

- **Criterion:** For every option and 500 random buffers with alpha below 128 in 50% of pixels, every such pixel maps to the transparent index, and the output has no stored tile where the source has none.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.dither_case, all(O, dither_mode,
        all(X, int, all(Y, int,
            (holds(0 =< X and X < pixel_buffer.width(source_buffer(Q)) and 0 =< Y and Y < pixel_buffer.height(source_buffer(Q))
                   and colour.pixel_alpha(ras.pixel_at(source_buffer(Q), X, Y)) < 128))
            => holds(ras.pixel_at(result.ok(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O))), X, Y)
                     == Indexed(PaletteIndex(transparent(Q))))))
        & all(TC, tile_coord,
            (holds(\+ map.has(tiles(source_buffer(Q)), TC)))
            => holds(\+ map.has(tiles(result.ok(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O)))), TC))))).
evidence := sampled(gen.HalfTransparentDitherCase, 500).
```

#### AC-RAS-041.4 — Sparse input at the extremes of the coordinate range

- **Criterion:** For a Grayscale buffer with two stored tiles, both at tile column 0 (so `bounds.w` is 64), one at the tile row that holds `PIXEL_COORD_MIN` and one at the tile row that holds `PIXEL_COORD_MAX` (so `bounds.h` is about 2^31), where each stored source tile holds at least one pixel with alpha >= 128, `dither_ordered` (every matrix, strength 255) and `dither_diffuse` (both kernels) return, in 100% of cases, the output of the definition restricted to stored pixels, store exactly two tiles, and visit exactly 2 × 4096 pixels (instrumented count). A second case uses stored tiles in which every pixel has alpha 1..127: the output stores 0 tiles (all-empty converted tiles are dropped, REQ-RAS-002), and the number of stored output tiles in every case equals the number of non-empty output tiles. The same buffers with an Rgba source are also tested.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.dither_case, all(O, dither_mode,
        (holds((mode(source_buffer(Q)) == Grayscale() or mode(source_buffer(Q)) == Rgba())
               and map.size(tiles(source_buffer(Q))) == 2
               and map.has(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_min)))
               and map.has(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_max)))
               and ras.tile_has_alpha_at_least_128(map.get(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_min))))
               and ras.tile_has_alpha_at_least_128(map.get(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_max))))
               and (O == ErrorDiffusion(FloydSteinberg()) or O == ErrorDiffusion(Atkinson()) or O == Ordered(B2(), 255) or O == Ordered(B4(), 255) or O == Ordered(B8(), 255))))
         => holds(dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))) == dither.reference_on_stored_pixels(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)))
                  and pixel_buffer.stored_tile_count(result.ok(dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))))) == 2
                  and raster.dither_visited_pixel_count(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))) == 2 * 4096)
        & ((holds((mode(source_buffer(Q)) == Grayscale() or mode(source_buffer(Q)) == Rgba()) and ras.stored_alpha_within(source_buffer(Q), 1, 127) and (O == ErrorDiffusion(FloydSteinberg()) or O == ErrorDiffusion(Atkinson()) or O == Ordered(B2(), 255) or O == Ordered(B4(), 255) or O == Ordered(B8(), 255))))
           => holds(pixel_buffer.stored_tile_count(result.ok(dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))))) == 0))
        & ((holds((O == ErrorDiffusion(FloydSteinberg()) or O == ErrorDiffusion(Atkinson()) or O == Ordered(B2(), 255) or O == Ordered(B4(), 255) or O == Ordered(B8(), 255))))
           => holds(pixel_buffer.stored_tile_count(result.ok(dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))))) == pixel_buffer.non_empty_tile_count(result.ok(dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q))))))))).
evidence := universal.
```

### REQ-RAS-043 — Procedural dithering of shading bands

- **Statement:** `dither_select` returns `level > T` with the threshold `T` of §8.6 for `Bayer` and `Hash` patterns, anchored to the caller's surface position, and is monotone in `level`.
- **Priority:** must

#### AC-RAS-043.1 — Threshold values and monotonicity

- **Criterion:** For each `BayerSize`, every `(x, y)` in `-16..16 x -16..16` and every `level` in `0..=255`, `dither_select` equals `level > T` with `T` of §8.6 (evaluated directly), and for every position `dither_select(p, x, y, l)` implies `dither_select(p, x, y, l + 1)`, in 100% of cases. For `level = 0` no position selects the upper band, and for `level = 255` every position does.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, bayer_size, all(X, int, all(Y, int,
        holds(-16 =< X and X < 16 and -16 =< Y and Y < 16)
        => all(L, u8,
            holds(raster.dither_select(Bayer(S), X, Y, L) == (L > dither.band_threshold(Bayer(S), X, Y)))
            & (holds(L < 255 and raster.dither_select(Bayer(S), X, Y, L))
               => holds(raster.dither_select(Bayer(S), X, Y, L + 1)))
            & (holds(L == 0) => holds(raster.dither_select(Bayer(S), X, Y, L) == false))
            & (holds(L == 255) => holds(raster.dither_select(Bayer(S), X, Y, L) == true)))))).
evidence := exhaustive.
```

#### AC-RAS-043.2 — Hash pattern is fixed

- **Criterion:** For `Hash { seed: 0 }` and `Hash { seed: 0xDEADBEEF }`, the thresholds `T` at the 64 positions `(0..8) x (0..8)` equal the values of a direct evaluation of the §8.6 formula, and the same call repeated gives the same result; two seeds differ at at least one of the 64 positions.
- **Verification:** unit
- **Class:** exact

```formal
statement := (all(X, u8, all(Y, u8,
            holds(X < 8 and Y < 8)
            => holds(dither.band_threshold(Hash(0), X, Y) == dither.hash_threshold_reference(0, X, Y)
                     and dither.band_threshold(Hash(3735928559), X, Y) == dither.hash_threshold_reference(3735928559, X, Y)))))
    & holds(array.any(array.range(0, 64), dither.hash_seeds_differ_at(0, 3735928559))).
evidence := [exhaustive, concrete].
```

### REQ-RAS-042 — Dither options in conversion

- **Statement:** `ConvertOptions` selects the dither applied by `convert_buffer` to Indexed targets, and is ignored by other targets.
- **Priority:** must

#### AC-RAS-042.1 — Plain conversion unchanged

- **Criterion:** `convert_buffer` with `ConvertOptions::PLAIN` equals the per-pixel conversion of `colour-modes.md` §8.6 and §8.7 steps 3 and 4 (exact RGBA match first, then the nearest search of §8.5) in 100% of 500 random buffers, including the two-entry case of AC-RAS-014.1.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(Q, ras.dither_case, all(X, int, all(Y, int,
            holds(0 =< X and X < pixel_buffer.width(source_buffer(Q)) and 0 =< Y and Y < pixel_buffer.height(source_buffer(Q)))
            => holds(ras.pixel_at(result.ok(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), convert_options.plain())), X, Y)
                     == result.ok(colour.convert_colour(ras.pixel_at(source_buffer(Q), X, Y), mode(source_buffer(Q)), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))))))))
    & holds(colour.convert_colour(Rgba(Rgba8(10, 10, 10, 255)), Rgba(), Indexed(PaletteIndex(5)),
                                  Some(palette.of_rgba([Rgba8(10, 10, 10, 128), Rgba8(10, 10, 10, 255)])))
            == Ok(Indexed(PaletteIndex(1)))).
evidence := [sampled(gen.PlainDitherCase, 500), concrete].
```

#### AC-RAS-042.2 — Options ignored for non-Indexed targets

- **Criterion:** For 500 random buffers and every option, `convert_buffer` to Rgba and to Grayscale returns the same buffer `==` as with `PLAIN`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.dither_case, all(O, dither_mode,
        holds(colour.convert_buffer(source_buffer(Q), Rgba(), Some(pal(Q)), ConvertOptions(O))
              == colour.convert_buffer(source_buffer(Q), Rgba(), Some(pal(Q)), convert_options.plain())
              and colour.convert_buffer(source_buffer(Q), Grayscale(), Some(pal(Q)), ConvertOptions(O))
                  == colour.convert_buffer(source_buffer(Q), Grayscale(), Some(pal(Q)), convert_options.plain())))).
evidence := sampled(gen.PlainDitherCase, 500).
```

#### AC-RAS-042.3 — Sparse dithered conversion

- **Criterion:** `convert_buffer` of the sparse buffer of AC-RAS-041.4 (Rgba and Grayscale sources) to Indexed with every ordered and error-diffusion option returns the output of AC-RAS-041.4 for the same function (tiles at the `PIXEL_COORD_MIN` and `PIXEL_COORD_MAX` rows, the same stored-tile-count rule), visits only the stored pixels, and has no cost that depends on `bounds.h`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.dither_case, all(O, dither_mode,
        (holds(( mode(source_buffer(Q)) == Grayscale() or mode(source_buffer(Q)) == Rgba() )
               and map.size(tiles(source_buffer(Q))) == 2
               and map.has(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_min)))
               and map.has(tiles(source_buffer(Q)), TileCoord(0, ras.tile_y(limit.pixel_coord_max)))
               and (O == ErrorDiffusion(FloydSteinberg()) or O == ErrorDiffusion(Atkinson())
                    or O == Ordered(B2(), 255) or O == Ordered(B4(), 255) or O == Ordered(B8(), 255))))
        => holds(colour.convert_buffer(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O))
                 == dither.apply_option(O, source_buffer(Q), pal(Q), PaletteIndex(transparent(Q)))
                 and raster.convert_buffer_visited_pixel_count(source_buffer(Q), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)), ConvertOptions(O))
                     == 4096 * pixel_buffer.stored_tile_count(source_buffer(Q))))).
evidence := universal.
```

## Provides / depends

See `_interfaces.md`. `DitherMode` and `ConvertOptions` are consumed by ASE's conversion command.

## References

- B. E. Bayer, "An optimum method for two-level rendition of continuous-tone pictures" (1973), ordered threshold matrices.
- R. W. Floyd and L. Steinberg, "An adaptive algorithm for spatial greyscale" (1976), error diffusion weights 7, 3, 5, 1 over 16.
- Bill Atkinson, Macintosh dithering (Atkinson kernel, one eighth to six neighbours).
- pixel editor documentation, Dithering and Color Mode pages, https://www.pixel-editor.org/docs/ (read 2026-12-07; the pages reached do not give the matrix or kernel definitions).
- ADR-0357 in `spec/decisions/`.
