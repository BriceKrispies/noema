# Colour modes, value types and conversions

Owner: RAS. Covers the three colour modes of pixel data (contracts.md §11), their value types, the
canonical form of values, the exact conversions between modes, nearest-colour selection in OKLab,
and the single conversion function used when a session colour enters a sprite of another mode.
Dithering is in `dithering.md`. Palettes are in `palette.md`.

## 6. Data structures

### type:Rgba8

- **Owner:** RAS

8-bit sRGB-encoded colour with straight (non-premultiplied) alpha. Field order is the order of the
derived `Ord`, which is used only for deterministic tie-breaks.

```rust
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Rgba8 {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: u8,
}

impl Rgba8 {
    pub const TRANSPARENT: Rgba8 = Rgba8 { r: 0, g: 0, b: 0, a: 0 };
}
```

### type:Rgb8

- **Owner:** RAS

```rust
/// 8-bit sRGB-encoded colour without alpha: the colour of a light, the three bytes of a custom `Rgb8` channel.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Rgb8 {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}
```

### type:Gray8

- **Owner:** RAS

8-bit encoded grey value with 8-bit straight alpha. `v` is the grey level, where 0 is black and 255 is
white (the pixel editor's documented Grayscale channel meaning).

```rust
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Gray8 {
    pub v: u8,
    pub a: u8,
}
```

### type:PaletteIndex

- **Owner:** RAS

Index into a palette. Every value `0..=255` is representable. An index at or beyond the length of the
palette it is used with is not renderable and is rejected by `indexed_to_rgba` with
`palette.index_out_of_range`.

```rust
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct PaletteIndex(pub u8);
```

### type:ColorMode

- **Owner:** RAS

The colour mode of a `PixelBuffer`. Every tile of the buffer uses it. The `Indexed` variant carries the
transparent index: every empty pixel of an Indexed buffer has that index as its value. The transparent
index is the value of the pixel editor "Transparent Color" setting (pixel editor color-mode page: "Generally this
index is 0", changeable in Sprite Properties).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ColorMode {
    Rgba,
    Grayscale,
    Indexed { transparent: PaletteIndex },
}

impl ColorMode {
    /// Bytes per pixel in raw layouts: Rgba 4, Grayscale 2, Indexed 1.
    pub const fn bytes_per_pixel(self) -> usize {
        match self {
            ColorMode::Rgba => 4,
            ColorMode::Grayscale => 2,
            ColorMode::Indexed { .. } => 1,
        }
    }

    /// The value of every empty pixel of this mode (§8.1).
    pub const fn empty_value(self) -> PixelValue {
        match self {
            ColorMode::Rgba => PixelValue::Rgba(Rgba8::TRANSPARENT),
            ColorMode::Grayscale => PixelValue::Gray(Gray8 { v: 0, a: 0 }),
            ColorMode::Indexed { transparent } => PixelValue::Indexed(transparent),
        }
    }
}
```

`PixelValue` is defined in `pixel-buffer.md` §6.

### type:PaletteLut

- **Owner:** RAS

Derived, read-only nearest-colour data: the fixed-point OKLab coordinates (§8.4, in Q12) of every palette entry,
computed from the entry's RGB (the entry's alpha is ignored by the search). It is a pure function of the `Palette`
value (`palette.md`), is never persisted, and may be cached in `DerivedStore` keyed by the palette's content hash.

```rust
pub struct PaletteLut {
    pub lab: Vec<[i32; 3]>,   // lab[i] is the Q12 OKLab (L, a, b) of palette entry i; lab.len() == palette length
}
```

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `canonical(mode, value)` | `ColorMode`, `PixelValue` | canonical `PixelValue` (§8.1) | `raster.mode_mismatch` |
| `rgba_to_gray(p)` | `Rgba8` | `Gray8` | none |
| `gray_to_rgba(g)` | `Gray8` | `Rgba8` | none |
| `indexed_to_rgba(i, palette, transparent)` | `PaletteIndex`, `&Palette`, `PaletteIndex` | canonical `Rgba8` | `palette.index_out_of_range` |
| `oklab(p)` | `Rgba8` (alpha ignored) | `[i32; 3]`, Q12 (§8.4) | none |
| `nearest_index(lut, p, transparent)` | `&PaletteLut`, `Rgba8`, `PaletteIndex` | `PaletteIndex` | `raster.no_opaque_entry` |
| `convert_colour(value, from, to, palette)` | `PixelValue`, `ColorMode` (the mode `value` is in), `ColorMode` (target), `Option<&Palette>` | `PixelValue` in `to` (§8.7) | `raster.palette_required`, `palette.index_out_of_range`, `raster.no_opaque_entry`, `raster.use_remap` |
| `convert_buffer(buf, target, palette, opts)` | `&PixelBuffer`, `ColorMode`, `Option<&Palette>`, `ConvertOptions` | `PixelBuffer` (§8.6) | `raster.palette_required`, `raster.use_remap`, `raster.no_opaque_entry`, `palette.index_out_of_range`, `raster.tile_limit_exceeded` |

`ConvertOptions` and `DitherMode` are defined in `dithering.md` §6.

## 8. Functional transformations and algorithms

### 8.1 Canonical pixel values

A value is canonical when:

- Rgba: `a == 0` implies `r == g == b == 0`.
- Grayscale: `a == 0` implies `v == 0`.
- Indexed: every index is canonical. A pixel is transparent exactly when its index equals the buffer's
  transparent index.

`canonical` rewrites a non-canonical Rgba or Grayscale value with zero alpha to zero colour and returns
every other value unchanged. The colour under zero alpha is never visible in composition, export, PNG
output or a hash, so the canonical form loses no visible information. Writers (`set`, `from_raw`, every
conversion) always return canonical values; readers may assume canonical input. Rationale: ADR-0351.

```noema colour.canonicalise
def colour.canonicalise :: rgba8 -> rgba8.
colour.canonicalise(Rgba8(R, G, B, A)) :=
    (   A == 0 -> Rgba8(0, 0, 0, 0)
    ;   Rgba8(R, G, B, A) ).
```

The writers' canonical form of a `PixelValue` (the rule above applied per variant; Indexed values are returned unchanged) is
the function below. It is the canonicalisation step of `pixel_buffer.set` (`pixel-buffer.md` §8.2).

```noema colour.canonical
def colour.canonical_gray :: gray8 -> gray8.
colour.canonical_gray(G) := case(G, [ Gray8(V, A) => ( A == 0 -> Gray8(0, 0) ; Gray8(V, A) ) ]).

def colour.canonical_pixel :: pixel_value -> pixel_value.
colour.canonical_pixel(V) :=
    case(V, [ Rgba(C) => Rgba(colour.canonicalise(C)),
              Gray(G) => Gray(colour.canonical_gray(G)),
              Indexed(I) => Indexed(I) ]).
```

### 8.2 Rgba and Grayscale

Luminance weights are integers summing to 256 (ADR-0353):

```
Y(r, g, b) = (54 * r + 183 * g + 19 * b + 128) >> 8        // 0..=255, round half up
rgba_to_gray(Rgba8 { r, g, b, a }) = canonical(Gray8 { v: Y(r, g, b), a })
gray_to_rgba(Gray8 { v, a })       = canonical(Rgba8 { r: v, g: v, b: v, a })
```

Range: `54 + 183 + 19 = 256`, so `Y(255, 255, 255) = (65280 + 128) >> 8 = 255`. Because
`Y(v, v, v) = (256 v + 128) >> 8 = v` for `v` in `0..=255`, grey input converts to itself exactly, which
is the property the session colour conversion of §8.7 relies on.

```noema colour.gray_to_rgba
def colour.gray_to_rgba :: gray8 -> rgba8.
colour.gray_to_rgba(G) := colour.canonicalise(Rgba8(v(G), v(G), v(G), a(G))).
```

### 8.3 Indexed to Rgba

```
indexed_to_rgba(i, P, t) =
    if i.0 as usize >= P.len()  : err palette.index_out_of_range
    else if i == t             : Rgba8::TRANSPARENT
    else                       : canonical(P.entries[i].rgba)
```

The `canonical` of the last line makes an entry with alpha 0 and non-zero colour return the zero
colour (INV-RAS-010). The order of the tests is normative: first `i == t` returns `TRANSPARENT`, so
the transparent index is valid even when it lies beyond the palette length (§14); then `i >= P.len()`
returns `Rgba8::TRANSPARENT` (the reader is total, WG-6877; its precondition is that no stored or written index lies beyond the palette, which
the commands guarantee by refusing it first: `err:draw.palette_index_out_of_range` for a payload colour, `err:color.index_out_of_range` for a session colour and `err:palette.entry_in_use` for a palette change that would leave a used index; the transparent value is what the total reader gives where a decision row has already ruled the case out); then `canonical(P.entries[i].rgba)` is returned. An `Indexed` pixel read in a non-indexed
mode (`colour.buffer_rgba`) also reads as transparent black; the precondition is that the mode matches the buffer, which `err:draw.color_mode_mismatch` and `err:override.pixel_mode_mismatch` refuse first.

```noema colour.indexed_to_rgba
def colour.index_value :: palette_index -> int.
colour.index_value(I) := case(I, [ PaletteIndex(N) => N ]).

def colour.indexed_to_rgba :: palette_index -> palette -> palette_index -> rgba8.
colour.indexed_to_rgba(I, P, T) :=
    ( I == T
      -> Rgba8(0, 0, 0, 0)
      ;  ( colour.index_value(I) >= array.len(entries(P))
           -> Rgba8(0, 0, 0, 0)
           ;  colour.canonicalise(rgba(array.at(entries(P), colour.index_value(I)))) ) ).

def colour.buffer_rgba :: pixel_buffer -> int -> int -> palette -> color_mode -> rgba8.
colour.buffer_rgba(Buf, X, Y, P, M) :=
    case(ras.pixel_at(Buf, X, Y),
         [ Rgba(Px) => Px
         , Gray(G) => colour.gray_to_rgba(G)
         , Indexed(I) => case(M, [ Indexed(T) => colour.indexed_to_rgba(I, P, T)
                                 , _ => Rgba8(0, 0, 0, 0) ]) ]).
```

### 8.4 OKLab coordinates in fixed point

The OKLab coordinates used for nearest-colour selection, palette sort keys and the canonical renderer's palette
quantization are integers (ADR-0016, ADR-0361; contracts.md §11 and ADR-0017 record the integer nearest-colour path as a
contract amendment). The run-time path uses integer arithmetic and two generated
tables only; no `f64`, `cbrt`, `pow` or `sqrt` is evaluated at run time.

**Reference (generation only).** Björn Ottosson's OKLab (2021 revision) defines the values below in f64. They are
evaluated once, when the tables are generated, with round-half-to-even. They are not evaluated by the run-time path:

```
c   = c8 / 255.0;   lin = c / 12.92 if c <= 0.04045, else lin = ((c + 0.055) / 1.055)^2.4
l = 0.4122214708 R + 0.5363325363 G + 0.0514459929 B
m = 0.2119034982 R + 0.6806995451 G + 0.1073969566 B
s = 0.0883024619 R + 0.2817188376 G + 0.6299787005 B
L = 0.2104542553 cbrt(l) + 0.7936177850 cbrt(m) - 0.0040720468 cbrt(s)
a = 1.9779984951 cbrt(l) - 2.4285922050 cbrt(m) + 0.4505937099 cbrt(s)
b = 0.0259040371 cbrt(l) + 0.7827717662 cbrt(m) - 0.8086757660 cbrt(s)
```

**Tables (generated once, emitted as constants; ADR-0361).**

- `LIN16[c8]` for `c8` in `0..=255`: `round_half_even(65536 * lin(c8 / 255))`. Values in `0..=65536`.
- `CBRT15[v]` for `v` in `0..=65536`: `round_half_even(32768 * cbrt(v / 65536))`. Values in `0..=32768`. The table
  holds 65 537 `u16` entries (131 074 bytes).

**Integer coefficients.** Q14 for the LMS matrix, Q12 for the OKLab matrix. Each LMS row sums to exactly 16 384, and
the OKLab rows sum to `(4096, 0, 0)`, so a grey stays exactly achromatic:

```
LMS (Q14), applied to (R, G, B) of Q16:   l: [6754, 8787, 843]   m: [3472, 11152, 1760]   s: [1447, 4616, 10321]
OKLab (Q12), applied to (l', m', s') of Q15:
    L: [862, 3251, -17]     a: [8102, -9948, 1846]     b: [106, 3206, -3312]
```

**Procedure.** Input `p = (r, g, b)`, 8-bit sRGB:

1. `R = LIN16[r]`, `G = LIN16[g]`, `B = LIN16[b]`.
2. For each LMS row, `S = row . (R, G, B)` (an `i32`, at most `2^30`). `l16 = (S + 2^13) >> 14`, and likewise `m16`, `s16`.
   Each lies in `0..=65536`.
3. `l' = CBRT15[l16]`, `m' = CBRT15[m16]`, `s' = CBRT15[s16]` (Q15).
4. For each OKLab row, `S = row . (l', m', s')` (an `i32`, `|S| <= 32768 * 19896 < 2^30`). The coordinate is
   `(S + 2^14) >> 15` (Q12, arithmetic shift, so it is floor division).
5. `oklab(p) = [L, a, b]` in Q12, so one unit is 1/4096.

The coordinates of an sRGB colour lie in `0..=4096` for L and within `+-2048` for a and b, so every difference of
two coordinates is below `2^13` in magnitude, and a squared distance is below `3 * 2^24` (no overflow in `i32`).

For grey `(v, v, v)`, every LMS row gives exactly `LIN16[v]` (the rows sum to 16 384), `l' = m' = s'`, and so `a = 0`
and `b = 0` exactly, because the a and b rows sum to zero. The Q12 coordinates approximate the f64 reference to within
a few units; AC-RAS-013.1 states the exact check.

The squared distance used for selection is, in `i32`:

```
d2(P, Q) = (P.L - Q.L) * (P.L - Q.L) + (P.a - Q.a) * (P.a - Q.a) + (P.b - Q.b) * (P.b - Q.b)
```

### 8.4a Integer hue key (the one definition of hue order)

Every ordering by hue, the palette sort of `palette.md` section 8.5 included, uses this key and never an `atan2`, a table of angles or any other run-time transcendental. With `(L, a, b)` the Q12 coordinates of section 8.4, `a` and `b` as `i64`, and `s = |a| + |b|`:

```
hue_key(a, b) = 0                                   if s == 0
              = floor(65536 * b / s)                if a >= 0 and b >= 0
              = 131072 - floor(65536 * b / s)       if a <  0 and b >= 0
              = 131072 + floor(65536 * (-b) / s)    if a <  0 and b <  0
              = 262144 - floor(65536 * (-b) / s)    if a >= 0 and b <  0
```

The key lies in `0..262144` and is non-decreasing in the angle `atan2(b, a)` taken in `[0, 2*pi)` from the positive `a` axis, so the order of colours of different angle is the order of that angle; colours whose keys are equal keep their original order. The division is integer floor division of non-negative values. The key is defined only on the integer coordinates, so it is identical on every platform and on the GPU (ADR-0016).

### 8.5 Nearest colour selection

Input: `p: Rgba8`, `lut: PaletteLut`, `t: PaletteIndex`.

1. If `p.a < 128`, return `t`. This alpha threshold is ADR-0353.
2. Compute `q = oklab(p)`, ignoring `p.a`.
3. Scan `i = 0 .. lut.lab.len()` in ascending order, skipping `i == t`. Keep `best` and `best_d`. Replace
   them only when `d2(q, lab[i]) < best_d` (strict). The first minimum wins every tie, which is the lowest
   index (contracts.md §10 rule 7).
4. If no index was scanned (the palette has no index other than `t`), return `raster.no_opaque_entry`.

An entry whose RGB equals `p` has distance zero. The search compares RGB only, so changing only an
entry's alpha never changes the result.

Complexity: O(P) per pixel with P at most 256. A pure cache keyed by `Rgba8` (an ordered map) may skip
repeated colours. A cache must not change any result.

### 8.6 Whole-buffer conversion

`convert_buffer(buf, target, palette, opts)` converts each stored tile and produces a buffer in `target`.
Mode pairs:

| Source | Target | Rule |
|---|---|---|
| same mode and same transparent index (Indexed) | same | returns `buf` unchanged |
| Rgba | Grayscale | `rgba_to_gray` per pixel |
| Grayscale | Rgba | `gray_to_rgba` per pixel |
| Rgba | Indexed | per pixel the §8.7 steps 3 and 4 rule (alpha below 128 gives `Indexed(t)`; else an exact RGBA match, lowest index; else §8.5), with the palette LUT, or dithered (`dithering.md`) when `opts.dither != None` |
| Grayscale | Indexed | per pixel the §8.7 step 5 rule, that is the Rgba to Indexed rule of the previous row applied to `gray_to_rgba(g)` |
| Indexed | Rgba | `indexed_to_rgba` per pixel (palette required) |
| Indexed | Grayscale | `rgba_to_gray(indexed_to_rgba(i))` per pixel (palette required) |
| Indexed | Indexed, any change of palette or transparent index | `raster.use_remap` (the pixels are rewritten with `remap_indices`, `palette.md` §6.4; the palette change is a `cmd:palette.*` command, `palette.md` §6.5) |

Procedure for one stored tile: apply the per-pixel rule to every pixel in row-major order and write the
results into a new tile. A converted tile that is all empty in the target mode is dropped. Absent source
tiles produce absent target tiles, because the table below maps the source empty value to the target empty
value. Dithered conversion (`dithering.md` §8.2 and §8.3) visits only the stored pixels of the buffer bounds, as those sections define, and it never
creates colour for an empty source pixel, because a source pixel with alpha below 128 maps to the
transparent index before any error is diffused.

| Source empty value | Target empty value |
|---|---|
| Rgba `(0, 0, 0, 0)` | Indexed `transparent` (alpha 0 is below 128) |
| Grayscale `(0, 0)` | Indexed `transparent` |
| Indexed `t` | Rgba `(0, 0, 0, 0)` |
| Indexed `t` | Grayscale `(0, 0)` |

Every result of this section is canonical (§8.1).

### 8.7 Session colour conversion

`convert_colour(value, from, to, palette)` converts one pixel value from the mode `from` it is in to the mode `to`.
It is the single function that ASE's colour payloads call (`ColorState` and drawing payloads of `editor/pixel-editor/colour.md` §2 and §5; ASE defers to it). The source mode is
an explicit argument because `PixelValue::Indexed` does not carry its transparent index, so an Indexed to Indexed
change cannot be detected from the value alone.

1. If `from == to`, return `value` unchanged.
2. If `from` and `to` are both Indexed with different transparent indices, return `raster.use_remap`, as
   `convert_buffer` does (§8.6). Indexed to Indexed with the same transparent index is case 1.
3. Transparent cases first, with no palette read (so they never need `palette`):
   - Rgba or Grayscale to Indexed: if `value.a < 128`, return `Indexed(t)` where `t` is the transparent index of `to`.
     For Grayscale the test is on `value.a`; `Gray(0, 0)` is therefore `Indexed(t)` with no palette (INV-RAS-011).
   - Indexed to Rgba or Grayscale: if `value` equals `Indexed(t)` with `t` the transparent index of `from`, return
     the empty value of the target (`TRANSPARENT` or `Gray(0, 0)`).
4. A remaining case that reads or searches the palette requires `palette`; `None` returns `raster.palette_required`.
   Then:
   - Rgba to Indexed, and Grayscale to Indexed with `value` read as `gray_to_rgba(value)`: if some index `i != t` has an
     entry whose full RGBA equals `value` (all four channels), return the lowest such index. Otherwise apply §8.5, which
     returns `raster.no_opaque_entry` when no index other than `t` exists.
   - Indexed to Rgba: §8.3 (`palette.index_out_of_range` for an index beyond the palette).
   - Indexed to Grayscale: `rgba_to_gray(indexed_to_rgba(i))`.
5. Gray to Rgba: `gray_to_rgba`. Rgba to Gray: `rgba_to_gray`. Gray to Indexed: the step 3 rule of Grayscale, then the
   step 4 rule of Rgba to Indexed applied to `gray_to_rgba(g)`, with the same `palette` requirement as step 4.

Step 3 handles the transparent cases before the palette requirement, so `convert_colour(Rgba(0, 0, 0, 0), Rgba,
Indexed { transparent: t }, None)` returns `Indexed(t)`.

Step 4 gives an exact RGBA match priority over the nearest RGB search. An exact match has zero RGB distance,
so §8.5 would pick the same index unless an entry with equal RGB and a different alpha has a lower index; the
exact-match rule is the one that prefers the entry with the same alpha. Both rules keep ties to the lowest index.

### 8.8 Ordering of colour values

Where a result depends on colour order (palette sort keys in `palette.md` §6.5, vote ties in
`scaling-rotation.md` §8.3, magic-wand tie breaks in `fill-and-masks.md`), the order is the derived
lexicographic `Ord` of `Rgba8` or the lowest index. Hash order is never used.

## 12. Invariants

#### INV-RAS-010 — Canonical zero alpha
- **Statement:** For every value returned by a function of RAS, an Rgba value with `a == 0` has `r == g == b == 0`, and a Grayscale value with `a == 0` has `v == 0`.
- **Verification:** property

```formal
statement := all(V, ras.returned_pixel_value,
        holds(colour.canonical_pixel(V) == V)).
evidence := universal.
```

#### INV-RAS-011 — Empty values map to empty values
- **Statement:** `convert_colour(empty(source), target)` equals `empty(target)` for every row of the table in §8.6, and for every `ColorMode` pair that the table covers.
- **Verification:** exhaustive

```formal
statement := all(T, u8,
        holds(colour.convert_colour(color_mode.empty_value(Rgba()), Rgba(), Indexed(PaletteIndex(T)), None())
              == Ok(color_mode.empty_value(Indexed(PaletteIndex(T)))))
        & holds(colour.convert_colour(color_mode.empty_value(Grayscale()), Grayscale(), Indexed(PaletteIndex(T)), None())
              == Ok(color_mode.empty_value(Indexed(PaletteIndex(T)))))
        & holds(colour.convert_colour(color_mode.empty_value(Indexed(PaletteIndex(T))), Indexed(PaletteIndex(T)), Rgba(), None())
              == Ok(color_mode.empty_value(Rgba())))
        & holds(colour.convert_colour(color_mode.empty_value(Indexed(PaletteIndex(T))), Indexed(PaletteIndex(T)), Grayscale(), None())
              == Ok(color_mode.empty_value(Grayscale())))).
evidence := exhaustive.
```

## 13. Error behaviour

Conversions return typed errors from `errors.md`: `raster.palette_required` when an Indexed value or buffer
needs a palette and none is given; `raster.no_opaque_entry` when the palette has no index other than the
transparent index; `palette.index_out_of_range` for an index beyond the palette; `raster.use_remap` for an
Indexed to Indexed change. No conversion silently substitutes a colour.

## 14. Edge cases

- Indexed with transparent index 255 and a three-entry palette: every empty pixel is transparent, and index
  255 is valid as the transparent marker even though the palette has no such entry (§8.3 checks `i == t`
  before the range check).
- Alpha 127 maps to transparent; alpha 128 maps to the nearest opaque colour (the threshold is `< 128`).
- Opaque pure black may map to a palette entry whose colour is also black. The transparent index is excluded
  from the search by index, not by colour.
- Grayscale values with alpha 0 canonicalise to `(0, 0)`.
- A palette of one entry, equal to the transparent index: Rgba to Indexed of any opaque colour returns
  `raster.no_opaque_entry`.

## 15. Resource constraints

The LUT is at most 256 entries of three `i32` values (3 072 bytes). The constant tables of §8.4 are `LIN16` (256
entries) and `CBRT15` (65 537 `u16` entries, 131 074 bytes), emitted once. Rgba to Indexed on a buffer costs
O(256 * stored pixels), bounded by `MAX_TILES_PER_BUFFER` tiles of 4 096 pixels.

## 16. Platform considerations

Every arithmetic step of §8.2, §8.4 and §8.5 is integer, and the tables are constants, so results are bit-identical on
native x86-64, native aarch64 and wasm32 and on the GPU (ADR-0016, ADR-0361). The f64 reference of §8.4 is used only at
table generation. No colour profile is applied; values are
sRGB-encoded numbers. The colour profile of an pixel editor file is not read by RAS.

## 17. Security considerations

Colour values come from commands and files. Every channel is a byte, so no input can exceed 255. Palette
text formats are validated in `palette-formats.md` §17.

## 18. Interaction behaviour

Not applicable: RAS has no user interface. Colour pickers and swatches are ASE and UI concerns, and they
call `convert_colour` through ASE.

## 19. Testing requirements

Tests are listed in `testing.md` (`TEST-RAS-010` to `TEST-RAS-015`).

## 20. Acceptance criteria

### REQ-RAS-010 — Canonical pixel values

- **Statement:** Every value that RAS writes or returns is canonical (§8.1), so visibly identical pixels are equal values.
- **Priority:** must

#### AC-RAS-010.1 — Canonical zero for transparent Rgba and Grayscale

- **Criterion:** For every `(r, g, b)` in `{0..255}^3` with `a = 0`, `canonical(Rgba)` returns `(0, 0, 0, 0)` (16 777 216 cases). For every `v` in `0..=255` with `a = 0`, `canonical(Gray)` returns `(0, 0)`. Values with `a >= 1` are returned unchanged.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(R, u8, all(G, u8, all(B, u8,
            holds(colour.canonical_pixel(Rgba(Rgba8(R, G, B, 0))) == Rgba(Rgba8(0, 0, 0, 0)))))))
    & (all(V, u8, holds(colour.canonical_pixel(Gray(Gray8(V, 0))) == Gray(Gray8(0, 0)))))
    & (all(X, rgba8, holds(a(X) >= 1) => holds(colour.canonical_pixel(Rgba(X)) == Rgba(X))))
    & (all(X, gray8, holds(a(X) >= 1) => holds(colour.canonical_pixel(Gray(X)) == Gray(X)))).
evidence := [exhaustive, exhaustive, exhaustive, exhaustive].
```

#### AC-RAS-010.2 — Writers canonicalise

- **Criterion:** `set` and `from_raw` of a non-canonical transparent pixel (`a = 0`, non-zero colour) store and return the canonical value in 100% of 100 000 random cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.noncanonical_write_case,
        holds(ras.pixel_at(pixel_buffer.set(target_buffer(C), at_x(C), at_y(C), written_value(C)), at_x(C), at_y(C))
              == colour.canonical_pixel(written_value(C)))
        & holds(ras.pixel_at(pixel_buffer.from_raw(raw_mode(C), raw_width(C), raw_height(C), raw_bytes(C)), raw_x(C), raw_y(C))
              == colour.canonical_pixel(pixel_buffer.raw_pixel(raw_mode(C), raw_width(C), raw_bytes(C), raw_x(C), raw_y(C))))).
evidence := sampled(gen.NoncanonicalWriteCase, 100000).
```

### REQ-RAS-011 — Rgba to Grayscale and back

- **Statement:** Rgba to Grayscale uses the integer luminance formula of §8.2, and Grayscale to Rgba replicates the value.
- **Priority:** must

#### AC-RAS-011.1 — Luminance formula is exact

- **Criterion:** For all `(r, g, b)` in `{0..255}^3` (16 777 216 triples), `rgba_to_gray` returns `(54r + 183g + 19b + 128) >> 8`. The values for white, black, pure red, pure green and pure blue are 255, 0, 54, 182 and 19.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(R, u8, all(G, u8, all(B, u8,
            holds(v(colour.rgba_to_gray(Rgba8(R, G, B, 255))) == ras.floor_div(54 * R + 183 * G + 19 * B + 128, 256))))))
    & holds(v(colour.rgba_to_gray(Rgba8(255, 255, 255, 255))) == 255
            and v(colour.rgba_to_gray(Rgba8(0, 0, 0, 255))) == 0
            and v(colour.rgba_to_gray(Rgba8(255, 0, 0, 255))) == 54
            and v(colour.rgba_to_gray(Rgba8(0, 255, 0, 255))) == 182
            and v(colour.rgba_to_gray(Rgba8(0, 0, 255, 255))) == 19).
evidence := [exhaustive, concrete].
```

#### AC-RAS-011.2 — Grey round trip

- **Criterion:** For every `v` in `0..=255` and every `a` in `1..=255`, `rgba_to_gray(gray_to_rgba(Gray8 { v, a })) == Gray8 { v, a }`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u8, all(A, u8,
        holds(A >= 1)
        => holds(colour.rgba_to_gray(colour.gray_to_rgba(Gray8(V, A))) == Gray8(V, A)))).
evidence := exhaustive.
```

### REQ-RAS-012 — Indexed to Rgba

- **Statement:** An Indexed value converts to the transparent colour when its index is the transparent index, to its palette entry's RGBA (canonical) otherwise, and fails when the index is beyond the palette.
- **Priority:** must

#### AC-RAS-012.1 — Transparent index, palette entry and range

- **Criterion:** For 1 000 random palettes of length 1 to 256 and every index `i` in `0..=255`, `indexed_to_rgba(i, P, t)` returns `(0, 0, 0, 0)` when `i == t`, returns `canonical(P.entries[i].rgba)` when `i < P.len()` and `i != t`, and returns `palette.index_out_of_range` otherwise.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, ras.palette_with_transparent,
        all(I, u8,
            (holds(I == transparent(C))
             => holds(colour.indexed_to_rgba(PaletteIndex(I), pal(C), PaletteIndex(transparent(C))) == Ok(Rgba8(0, 0, 0, 0))))
            & (holds(I < array.len(entries(pal(C))) and I \== transparent(C))
               => holds(colour.indexed_to_rgba(PaletteIndex(I), pal(C), PaletteIndex(transparent(C)))
                        == Ok(colour.canonicalise(rgba(array.at(entries(pal(C)), I))))))
            & (holds(I >= array.len(entries(pal(C))) and I \== transparent(C))
               => holds(colour.indexed_to_rgba(PaletteIndex(I), pal(C), PaletteIndex(transparent(C)))
                        == Err("palette.index_out_of_range"))))).
evidence := sampled(gen.PaletteWithTransparent, 1000).
```

### REQ-RAS-013 — Nearest colour selection in OKLab

- **Statement:** Rgba to Indexed selects the non-transparent palette entry with minimum squared fixed-point OKLab distance (§8.4), ties to the lowest index, and maps alpha below 128 to the transparent index.
- **Priority:** must

#### AC-RAS-013.1 — Fixed-point OKLab tables and coordinates are exact

- **Criterion:** (a) `LIN16` and `CBRT15` equal their generation rules evaluated in arbitrary precision (50 significant digits), for all 256 and all 65 537 entries respectively, by integer comparison. (b) The LMS rows sum to 16 384 and the OKLab rows sum to 4 096, 0 and 0. (c) For all 16 777 216 colours, `oklab` equals the integer procedure of §8.4 evaluated in exact integer arithmetic by the reference machine, every coordinate lies in the ranges of §8.4, and for every grey `(v, v, v)` the `a` and `b` coordinates are 0.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(E, u8, holds(colour.lin16(E) == colour.lin16_rule(E))))
    & (all(E, colour.cbrt15_index, holds(colour.cbrt15(E) == colour.cbrt15_rule(E))))
    & (all(K, colour.matrix_row,
            holds(array.at(array.at(colour.lms_q14(), K), 0) + array.at(array.at(colour.lms_q14(), K), 1) + array.at(array.at(colour.lms_q14(), K), 2) == 16384)
            & holds(array.at(array.at(colour.oklab_q12(), K), 0) + array.at(array.at(colour.oklab_q12(), K), 1) + array.at(array.at(colour.oklab_q12(), K), 2)
                      == ( K == 0 -> 4096 ; 0 ))))
    & (all(R, u8, all(G, u8, all(B, u8,
            holds(colour.oklab(Rgba8(R, G, B, 255)) == colour.oklab_integer_reference(Rgba8(R, G, B, 255))
                  and 0 =< array.at(colour.oklab(Rgba8(R, G, B, 255)), 0) and array.at(colour.oklab(Rgba8(R, G, B, 255)), 0) =< 4096
                  and -2048 =< array.at(colour.oklab(Rgba8(R, G, B, 255)), 1) and array.at(colour.oklab(Rgba8(R, G, B, 255)), 1) =< 2048
                  and -2048 =< array.at(colour.oklab(Rgba8(R, G, B, 255)), 2) and array.at(colour.oklab(Rgba8(R, G, B, 255)), 2) =< 2048)))))
    & (all(V, u8,
            holds(array.at(colour.oklab(Rgba8(V, V, V, 255)), 1) == 0 and array.at(colour.oklab(Rgba8(V, V, V, 255)), 2) == 0))).
evidence := [exhaustive, exhaustive, exhaustive, exhaustive, exhaustive].
```

#### AC-RAS-013.2 — Selection is exact and tie-stable

- **Criterion:** For 100 000 random opaque colours and random palettes of 1 to 256 entries, `nearest_index` returns the index that a brute-force scan with the §8.5 rule returns, in 100% of cases. For 10 000 cases in which two entries have identical RGB, the lower index is returned.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.nearest_case,
        holds(colour.nearest_index(palette.lut(pal(Q)), colour(Q), PaletteIndex(transparent(Q)))
              == colour.nearest_index_scan(pal(Q), colour(Q), PaletteIndex(transparent(Q)))))
    & all(Q, ras.identical_rgb_case,
        holds(colour.nearest_index(palette.lut(pal(Q)), colour(Q), PaletteIndex(transparent(Q))) \== Ok(PaletteIndex(higher_index(Q))))).
evidence := [sampled(gen.OpaqueNearestCase, 100000), sampled(gen.IdenticalRgbCase, 10000)].
```

#### AC-RAS-013.3 — Alpha threshold

- **Criterion:** For every `a` in `0..=255` and every opaque colour in a set of 1 000 random colours, `nearest_index` returns the transparent index when `a < 128`, and a non-transparent index when `a >= 128` and the palette has another entry.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Q, ras.nearest_case, all(A, u8,
        (holds(A < 128)
         => holds(colour.nearest_index(palette.lut(pal(Q)), Rgba8(r(colour(Q)), g(colour(Q)), b(colour(Q)), A), PaletteIndex(transparent(Q)))
                  == Ok(PaletteIndex(transparent(Q)))))
        & (holds(A >= 128 and (array.len(entries(pal(Q))) >= 2 or (array.len(entries(pal(Q))) == 1 and transparent(Q) \== 0)))
           => holds(colour.nearest_index(palette.lut(pal(Q)), Rgba8(r(colour(Q)), g(colour(Q)), b(colour(Q)), A), PaletteIndex(transparent(Q)))
                    \== Ok(PaletteIndex(transparent(Q))))))).
evidence := sampled(gen.OpaqueNearestCase, 1000).
```

### REQ-RAS-014 — Buffer conversion between modes

- **Statement:** `convert_buffer` converts each pixel by the rules of §8.6, preserves absent tiles, and returns canonical values.
- **Priority:** must

#### AC-RAS-014.1 — Conversion matches the per-pixel rule

- **Criterion:** For 1 000 random buffers of one to four tiles, for each mode pair without dithering, the output equals the per-pixel conversion (§8.6 and the §8.7 steps 3 and 4 rule for Rgba and Grayscale to Indexed) applied to `get` over the buffer bounds, in 100% of cases. Two-entry case: with `P = [0: (10, 10, 10, 128), 1: (10, 10, 10, 255)]`, `t = 5` and the source pixel `(10, 10, 10, 255)`, the output index is `1` (exact match), not `0` (nearest, lowest index).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.convert_buffer_case,
        all(X, int, all(Y, int,
            holds(0 =< X and X < pixel_buffer.width(source_buffer(Q)) and 0 =< Y and Y < pixel_buffer.height(source_buffer(Q)))
            => holds(ras.pixel_at(colour.convert_buffer(source_buffer(Q), target_mode(Q), Some(pal(Q)), convert_options.plain()), X, Y)
                     == colour.convert_colour(ras.pixel_at(source_buffer(Q), X, Y), mode(source_buffer(Q)), target_mode(Q), Some(pal(Q)))))))
    & holds(colour.convert_colour(Rgba(Rgba8(10, 10, 10, 255)), Rgba(), Indexed(PaletteIndex(5)),
                                  Some(palette.of_rgba([Rgba8(10, 10, 10, 128), Rgba8(10, 10, 10, 255)])))
            == Ok(Indexed(PaletteIndex(1)))).
evidence := [sampled(gen.ConvertBufferCase, 1000), concrete].
```

#### AC-RAS-014.2 — Absent tiles stay absent

- **Criterion:** For every conversion without dithering, the number of stored tiles in the output is at most the number of stored tiles in the source, and no output tile exists where the source had none and the source empty value maps to the target empty value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.convert_buffer_case,
        holds(pixel_buffer.stored_tile_count(colour.convert_buffer(source_buffer(Q), target_mode(Q), Some(pal(Q)), convert_options.plain()))
              =< pixel_buffer.stored_tile_count(source_buffer(Q)))
        & all(TC, tile_coord,
            (holds((\+ map.has(tiles(source_buffer(Q)), TC))
                   and colour.convert_colour(color_mode.empty_value(mode(source_buffer(Q))), mode(source_buffer(Q)), target_mode(Q), Some(pal(Q)))
                       == Ok(color_mode.empty_value(target_mode(Q)))))
            => holds(\+ map.has(tiles(colour.convert_buffer(source_buffer(Q), target_mode(Q), Some(pal(Q)), convert_options.plain())), TC)))).
evidence := universal.
```

### REQ-RAS-015 — Session colour conversion

- **Statement:** `convert_colour` converts one pixel value to a target mode by §8.7, and returns the input unchanged when the mode already matches.
- **Priority:** must

#### AC-RAS-015.1 — Exact RGBA match before nearest search

- **Criterion:** For 10 000 random palettes and random colours `c` with alpha in `128..=255` such that some index `i != t` has an entry equal to `c` in all four channels, `convert_colour(Rgba(c), Rgba, Indexed { transparent: t }, P)` returns the lowest such index `i`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.exact_match_case,
        all(I, u8,
            (holds(a(colour(Q)) >= 128 and I \== transparent(Q) and I < array.len(entries(pal(Q))) and rgba(array.at(entries(pal(Q)), I)) == colour(Q))
             & all(J, u8,
                   (holds(J \== transparent(Q) and J < array.len(entries(pal(Q))) and rgba(array.at(entries(pal(Q)), J)) == colour(Q)))
                   => holds(I =< J)))
            => holds(colour.convert_colour(Rgba(colour(Q)), Rgba(), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))
                     == Ok(Indexed(PaletteIndex(I)))))).
evidence := sampled(gen.ExactMatchCase, 10000).
```

#### AC-RAS-015.5 — Transparent alpha wins over an exact match

- **Criterion:** For 10 000 random palettes, random colours `c` with alpha in `0..=127` and `t` in `0..=255`, `convert_colour(Rgba(c), Rgba, Indexed { transparent: t }, P)` returns `Indexed(t)` even when `P` holds an entry equal to `c`, in 100% of cases (§8.7 step 3).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.exact_match_case,
        holds(a(colour(Q)) =< 127)
        => holds(colour.convert_colour(Rgba(colour(Q)), Rgba(), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))
                 == Ok(Indexed(PaletteIndex(transparent(Q)))))).
evidence := sampled(gen.AlphaTransparentCase, 10000).
```

#### AC-RAS-015.6 — The transparent index is never an exact match

- **Criterion:** For 10 000 random palettes in which the only entry equal to a random colour `c` (alpha in `128..=255`) is at index `t`, `convert_colour(Rgba(c), Rgba, Indexed { transparent: t }, P)` returns the index chosen by the nearest search of §8.5 over the other indices, never `t`, in 100% of cases (§8.7 step 4 excludes `t`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.exact_match_case,
        (holds(a(colour(Q)) >= 128 and transparent(Q) < array.len(entries(pal(Q))) and rgba(array.at(entries(pal(Q)), transparent(Q))) == colour(Q))
         & all(I, u8,
               holds(I \== transparent(Q) and I < array.len(entries(pal(Q))))
               => holds(rgba(array.at(entries(pal(Q)), I)) \== colour(Q))))
        => (all(I, u8,
                holds(colour.nearest_index_scan(pal(Q), colour(Q), PaletteIndex(transparent(Q))) == Ok(PaletteIndex(I)))
                => holds(colour.convert_colour(Rgba(colour(Q)), Rgba(), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))
                         == Ok(Indexed(PaletteIndex(I))))))
           & holds(colour.convert_colour(Rgba(colour(Q)), Rgba(), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))
                   \== Ok(Indexed(PaletteIndex(transparent(Q)))))).
evidence := sampled(gen.OnlyEqualEntryAtTransparentCase, 10000).
```

#### AC-RAS-015.3 — Transparent cases need no palette

- **Criterion:** `convert_colour(Rgba(0, 0, 0, 0), Rgba, Indexed { transparent: t }, None)` returns `Indexed(t)` for every `t` in `0..=255`; `convert_colour(Gray(Gray8 { v: 0, a: 0 }), Grayscale, Indexed { transparent: t }, None)` returns `Indexed(t)` for every `t` and every `v` in `0..=255` with `a` in `0..=127`; `convert_colour(Indexed(t), Indexed { transparent: t }, Rgba, None)` returns `Rgba(0, 0, 0, 0)` for every `t`; `convert_colour(Rgba(0, 0, 255, 200), Rgba, Indexed { transparent: t }, None)` and `convert_colour(Gray(Gray8 { v: 9, a: 200 }), Grayscale, Indexed { transparent: t }, None)` return `raster.palette_required`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, u8,
        holds(colour.convert_colour(Rgba(Rgba8(0, 0, 0, 0)), Rgba(), Indexed(PaletteIndex(T)), None()) == Ok(Indexed(PaletteIndex(T)))
              and colour.convert_colour(Indexed(PaletteIndex(T)), Indexed(PaletteIndex(T)), Rgba(), None()) == Ok(Rgba(Rgba8(0, 0, 0, 0)))
              and colour.convert_colour(Rgba(Rgba8(0, 0, 255, 200)), Rgba(), Indexed(PaletteIndex(T)), None()) == Err("raster.palette_required")
              and colour.convert_colour(Gray(Gray8(9, 200)), Grayscale(), Indexed(PaletteIndex(T)), None()) == Err("raster.palette_required"))
        & all(V, u8, all(A, u8,
            holds(A =< 127)
            => holds(colour.convert_colour(Gray(Gray8(V, A)), Grayscale(), Indexed(PaletteIndex(T)), None()) == Ok(Indexed(PaletteIndex(T))))))).
evidence := exhaustive.
```

#### AC-RAS-015.4 — Indexed change of transparent index

- **Criterion:** For 1 000 random pairs `(t, t')` with `t != t'` in `0..=255`, and for every `i` in `0..=255`, `convert_colour(Indexed(i), Indexed { transparent: t }, Indexed { transparent: t' }, P)` returns `raster.use_remap`, and `convert_colour(Indexed(i), Indexed { transparent: t }, Indexed { transparent: t }, P)` returns `Indexed(i)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.transparent_pair_case,
        (holds(transparent(Q) \== transparent_to(Q))
         => all(I, u8,
                holds(colour.convert_colour(Indexed(PaletteIndex(I)), Indexed(PaletteIndex(transparent(Q))), Indexed(PaletteIndex(transparent_to(Q))), Some(pal(Q)))
                      == Err("raster.use_remap"))))
        & all(I, u8,
              holds(colour.convert_colour(Indexed(PaletteIndex(I)), Indexed(PaletteIndex(transparent(Q))), Indexed(PaletteIndex(transparent(Q))), Some(pal(Q)))
                    == Ok(Indexed(PaletteIndex(I)))))).
evidence := sampled(gen.TransparentPairCase, 1000).
```

#### AC-RAS-015.2 — Grey colour is unchanged by Gray to Rgba to Gray

- **Criterion:** For every `v` in `0..=255` and `a` in `1..=255`, `convert_colour(Gray(Gray8 { v, a }), Grayscale, Grayscale, None)` returns the input unchanged, and `convert_colour(convert_colour(Gray(g), Grayscale, Rgba, None), Rgba, Grayscale, None)` equals `Gray(g)`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u8, all(A, u8,
        holds(A >= 1)
        => holds(colour.convert_colour(Gray(Gray8(V, A)), Grayscale(), Grayscale(), None()) == Ok(Gray(Gray8(V, A)))
                 and colour.convert_colour(Gray(Gray8(V, A)), Grayscale(), Rgba(), None()) == Ok(Rgba(colour.gray_to_rgba(Gray8(V, A))))
                 and colour.convert_colour(Rgba(colour.gray_to_rgba(Gray8(V, A))), Rgba(), Grayscale(), None()) == Ok(Gray(Gray8(V, A)))))).
evidence := exhaustive.
```

## Provides / depends

See `_interfaces.md`. Indexed to Indexed conversion requires `remap_indices` (`palette.md` §6.4).

## References

- Björn Ottosson, "A perceptual color space for image processing" (OKLab), https://bottosson.github.io/posts/oklab/. Matrices of §8.4.
- IEC 61966-2-1:1999, sRGB transfer function: threshold 0.04045, exponent 2.4, offset 0.055, divisor 1.055.
- pixel editor documentation, Color mode page, https://www.pixel-editor.org/docs/color-mode/ (read 2026-12-07): mode meanings and transparent index.
- ADR-0008, ADR-0351, ADR-0353 in `spec/decisions/`.
