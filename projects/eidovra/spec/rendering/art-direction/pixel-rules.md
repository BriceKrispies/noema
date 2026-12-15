# Per-pixel art rules: integer shading, dithering, outlines, atmosphere

This file is the exact per-pixel behaviour of the art direction: how a shaded surface sample becomes
one palette index, where dithering is allowed and how it is anchored, how temporal band memory
stabilises bands, how outlines are placed, how atmospheric perspective shifts a ramp, and what the
pixel is when it is not covered. The canonical renderer (REN) supplies the inputs described in
`ShadeInput`; ART defines the output `ArtPixel`. Every rule here is pure and is integer arithmetic
after the quantization boundary (ADR-0016, ADR-0426): the same inputs give the same output on the CPU,
in emitted WGSL and in Noema's reference machine (ADR-0015). Requirements are in `requirements-pixels.md`
(REQ-ART-009 to REQ-ART-014, REQ-ART-019 and REQ-ART-033).

## Boundary values

The conversions below run before `shade_pixel`, in the boundary code that REN calls. They are pure
functions of their arguments and are the only place where `f64` meets the per-pixel rules.

```text
metric_fixed(m: [f64; 2], ppm: f64) -> Result<[i32; 2], ArtDirError>
  for c in m (s, then t):
      v = floor(256 * c * ppm)              // 256 * c is exact; the product with ppm is correctly rounded
      if v is not finite or |v| >= 2^30:  return Err(PatternDomain)     // path metric
  return [v_s, v_t]
```

```noema pixel.metric_fixed
def pixel.metric_domain_error :: f64 -> bool.
def pixel.metric_component :: f64 -> f64 -> option(i32).
pixel.metric_domain_error(V) := (\+ float.finite(V)) or float.abs(V) >= 1073741824.0.
pixel.metric_component(C, Ppm) := (pixel.metric_domain_error(float.floor((256.0 * C) * Ppm)) -> None() ; Some(float.to_i32(float.floor((256.0 * C) * Ppm)))).
```

The block is the `f64` stage: `256.0 * C` is exact, the product with `Ppm` is one correctly rounded IEEE-754 binary64 multiplication to nearest, ties to even, and `floor` is exact (`contracts.md` section 10: no fused multiply-add). A result that is not finite or has an absolute value of at least `2^30 = 1073741824` is `err:material.pattern_domain` through `PatternDomain`; otherwise the value is an `i32`. `metric_fixed` returns the pair of the two components only when both are `Some`.

`metric_fixed` is the surface lattice in units of 1/256 of an output pixel at the art direction's
density. The dither anchor of a sample is `q >> 8` (arithmetic shift, which is floor division by 256),
so the anchor equals `floor(surface_metric * pixels_per_metre)` of ADR-0423. Only the value `q` crosses
into the per-pixel rules.

`ShadeInput::normal` is the world unit normal, quantized by REN to Q14 with round half to even per
component. `to_light` is quantized the same way by `shading_constants` (`model.md`), which the render request calls
before the boundary: `LIGHT_Q14 = round_half_even(to_light * 16384)` per component. Validation changes no stored value.

## Inputs and outputs

### type:ShadeInput

- **Owner:** ART

```rust
pub struct ShadeInput {
    pub covered: bool,                     // the pixel centre is covered by an opaque surface of the scene
    pub material: Option<Id<Material>>,    // material of the nearest covering surface; None = no art rule applies
    pub asset: Option<Id<Asset>>,          // asset the surface belongs to (DATA); None counts as one asset
    pub normal: [i32; 3],                  // world unit normal in Q14: components round_half_even(n * 2^14); see NORMAL_TOL_Q28
    pub in_shadow: bool,                   // true when the key light is occluded at the sample (REN shadow pass)
    pub surface_metric_q: [i32; 2],        // metric_fixed of qry:geometry.surface_metric (GEO), see Boundary values
    pub view_distance_q: u32,              // view distance in 1/256 metre from the view target plane; saturated at 2^24 - 1 (REN)
    pub depth: u32,                        // REN depth in 1/256 metre, saturated to [0, 2^30); larger = nearer the viewer
    pub temporal_band: Option<u8>,         // band stored for this pixel's SurfaceAnchor in the previous frame; None = no memory (ADR-0417)
}
```

`ShadeInput` holds only integers and identifiers, and occupies at most 128 bytes (AC-ART-027.3).
`surface_metric_q` is the only anchor of dither and pattern sampling (REQ-ART-019, ADR-0422 decision 4,
ADR-0426). `view_distance_q` and `depth` are the view distance and depth values REN computes for the
sample. For the reference views of `reference-scenes.md` the view direction is world `-Z`, so the view
distance is `(target.z - p.z)` in 1/256 metre. A `temporal_band` of `Some(p)` with `p >= band count` is
treated as `None`.

The REN depth quantum is part of this contract: REN saturates depth to `[0, 2^30)` so that every depth
difference of two samples fits in 31 bits.

The producer of these fields is REN, and the mapping is `rendering/lighting-shadows.md` section 3.2. ART confirms
the types, units and bounds of that mapping (DEF-ART-R2-310, ADR-0428): `surface_metric_q` is the `metric_fixed`
value of `rendering/rasterization.md` section 4.4, each component in `(-2^30, 2^30)`; `normal` is the Q14 unit normal
of section 3.2 (the components of `n * 2^14`, so the squared length is `2^28` within `NORMAL_TOL_Q28`); `view_distance_q`
and `depth` are in 1/256 metre, saturated to `[0, 2^24 - 1]` and `[0, 2^30)`; `temporal_band` is the band stored for the
same `SurfaceAnchor` in the previous frame. REN supplies no `f64` value for any field.

### type:ArtPixel

- **Owner:** ART

```rust
pub struct ArtPixel {
    pub index: Option<PaletteIndex>,   // None = transparent (uncovered or no material)
    pub band: u8,                      // shading band after the hysteresis rule; 0 when not applicable; the memory for the next frame
    pub dithered: bool,                // true when the pixel lies in a dither transition window (computed before the outline pass)
    pub outlined: bool,                // true when the outline pass replaced this pixel's index
}
```

`ArtPixel` is the per-pixel output. REN stores it in an auxiliary buffer (`_interfaces.md`, Provides)
so that the metrics of `constraints-metrics.md` read band, dither and outline status without
re-deriving them. The stored `band` is the next frame's `temporal_band` for the same anchor.

## Dither and outline policy types

### type:DitherPattern

- **Owner:** ART

```rust
pub struct DitherPattern {
    pub kind: DitherKind,
    pub transition_width: u16,                  // width in Q16 units of e, in [0, 13107] (0.2 in Q16); 0 disables transitions
    pub allowed_families: Vec<MaterialFamily>,  // in declaration order of MaterialFamily; no duplicates
    pub max_window_density: f64,                // [0.0, 0.5]; per 8 by 8 window (constraints-metrics.md)
    pub anchor: DitherAnchor,
}
```

### type:DitherKind

- **Owner:** ART

```rust
pub enum DitherKind {
    None,
    Bayer2,
    Bayer4,
    Bayer8,
    /// Procedural band dither: RAS `dither_select` with `BandDither::Hash { seed }` (AC-ART-009.6).
    Hash { seed: u32 },
}
```

`Bayer2`, `Bayer4` and `Bayer8` are ordered Bayer matrices, evaluated by the window rule of `quantize` below with the
tables of this file. `Hash { seed }` is the procedural kind: the band of a dithered pixel is decided by
`dither_select(BandDither::Hash { seed }, xa, ya, level)` of `raster/dithering.md` section 8.6, the RAS integer primitive
of ADR-0363 (REQ-RAS-043). ART owns the blend windows, the level mapping and the choice of kind per policy; RAS owns the
threshold. Every seed is valid. The Bayer kinds are not routed through `dither_select`: their window comparison is the exact
integer form of the rule above, and TEST-ART-010 and TEST-ART-044 pin it. `index.md` section 2 records the scope.

### type:DitherAnchor

- **Owner:** ART

```rust
pub enum DitherAnchor {
    /// Threshold lookup uses surface_metric_q >> 8 of the surface.
    SurfaceMetric,
}
```

`SurfaceMetric` is the only anchor in version 1 (ADR-0403, ADR-0422 decision 4). A screen-space anchor
is not a variant and cannot be configured. The rest-pose texel anchor of `rendering/rasterization.md`
section 4.4 is the key of REN's band memory and is not a dither anchor.

### type:OutlinePolicy

- **Owner:** ART

```rust
pub struct OutlinePolicy {
    pub mode: OutlineMode,
    pub interior: bool,                          // draw edges between surfaces of one asset
    pub interior_depth_threshold_m: f64,         // > 0.0 and <= 2.0; preset 0.25; the depth test uses round_half_even(value * 256)
    pub colour: OutlineColour,
    pub excluded_families: Vec<MaterialFamily>,  // preset [Glow]
}
```

### type:OutlineMode

- **Owner:** ART

```rust
pub enum OutlineMode { Off, Selective, Full }
```

### type:OutlineColour

- **Owner:** ART

```rust
pub enum OutlineColour {
    /// Palette index of the outlined material's ramp at step min(offset, ramp.len() - 1).
    RampStep { offset: u8 },
    /// A fixed palette entry, used when every outline must share one colour. Its index must be
    /// less than the palette length (INV-ART-011); set_palette refuses a palette that would not hold it.
    Fixed(PaletteIndex),
}
```

The outline width is one pixel in version 1 (ADR-0402). There is no width field.

## Shading value

Constants of the rules (all integers):

| Name | Value | Definition |
|---|---|---|
| `LIN_ONE` | 32768 | 1.0 in linear Q15 |
| `AMBIENT_Q15` | `round_half_even(ambient * 32768)` | ambient of `ShadingBands::ambient`, computed by `shading_constants` (`model.md`) into `ShadingConstants::ambient_q15` |
| `LIGHT_Q14` | `round_half_even(to_light * 16384)` per component | `LightConvention::to_light`, computed by `shading_constants` into `ShadingConstants::light_q14` |
| `NORMAL_TOL_Q28` | 65536 | tolerance of the squared normal length, in units of 2^-28 |
| `HYSTERESIS_Q16` | 1311 | `round_half_even(0.02 * 65536)`, HYSTERESIS_HALF_WIDTH of ADR-0417 |
| `SRGB_ENCODE_Q16[i]`, i in 0 ..= 4096 | `min(65535, round_half_even(65536 * srgb_encode(i / 4096)))` | generated once from the `f64` transfer of `model.md`; a constant table of the emitted code |

```text
shade_value(N, L, in_shadow, a):           // N = input.normal, L = LIGHT_Q14, a = AMBIENT_Q15
  dot = N.x * L.x + N.y * L.y + N.z * L.z  // each product < 2^29, the sum < 2^31 (exact in 32 bits)
  d   = 0                                  if in_shadow and cast_shadow_zeroes_diffuse
      = clamp(((dot + 4096) >> 13), 0, 32768) otherwise     // Q28 to Q15, round half up
  s   = a + ((((32768 - a) * d) + 16384) >> 15)             // linear light in Q15, in [a, 32768]
  e   = SRGB_ENCODE_Q16[(s + 4) >> 3]                       // encoded band scalar, Q16 in [0, 65535]
```

```noema pixel.shade_value
def pixel.dot :: array(i32) -> array(i32) -> i32.
def pixel.diffuse :: array(i32) -> array(i32) -> bool -> bool -> i32.
def pixel.linear_light :: i32 -> i32 -> i32.
def pixel.shade_value :: array(i32) -> array(i32) -> bool -> bool -> i32 -> u16.
def pixel.srgb_encode_q16 :: u16 -> u16.
pixel.dot(N, L) := array.get(N, 0) * array.get(L, 0) + array.get(N, 1) * array.get(L, 1) + array.get(N, 2) * array.get(L, 2).
pixel.diffuse(N, L, InShadow, Zeroes) := (InShadow and Zeroes -> 0 ; int.clamp((pixel.dot(N, L) + 4096) >> 13, 0, 32768)).
pixel.linear_light(A, D) := A + ((((32768 - A) * D) + 16384) >> 15).
pixel.shade_value(N, L, InShadow, Zeroes, A) := array.get(pixel.srgb_encode_table(), (pixel.linear_light(A, pixel.diffuse(N, L, InShadow, Zeroes)) + 4) >> 3).
pixel.srgb_encode_q16(I) := int.min(65535, float.to_int(float.round_half_even(65536.0 * math.srgb_encode(float.of(I) / 4096.0)))).
```

Every `>>` of this block is an arithmetic shift of an `i32` (floor division by a power of two), so a negative `dot` gives a negative quotient that `clamp` raises to 0. `dot` is exact in 32 bits (each product is below `2^29`, the sum below `2^31`). `pixel.srgb_encode_table()` is the array of `pixel.srgb_encode_q16(I)` for `I` in `0 ..= 4096`, generated once; `math.srgb_encode` is the `f64` transfer of `model.md` (OKLab and sRGB), evaluated by `eidovra-math`. `float.round_half_even` rounds a tie to the even integer.

Operator grouping: in every formula of this file, a `>>` whose left operand is a compound expression has that operand
written in parentheses, so the shift applies to the whole parenthesized operand. The parentheses are part of the
formula: no reader or implementer relies on the default operator order of C, Rust or WGSL, in which `+` binds tighter
than `>>`. For example, `s = a + ((((32768 - a) * d) + 16384) >> 15)` is `a` plus the shifted sum `((32768 - a) * d) + 16384`,
and is never `(a + ((32768 - a) * d) + 16384) >> 15`. A `>>` whose left operand is one name or one indexed value (for
example `q >> 8`) has no grouping choice. Each formula is evaluated exactly as written (DEF-ART-R7-243).

`e` is the band scalar (ADR-0424, ADR-0426). Thresholds, dither windows and hysteresis are in Q16 units
of `e`. `e` never exceeds 65535, and for every `s` in `[a, 32768]` the index `(s + 4) >> 3` is in
`[0, 4096]`. The normal check of the procedure below guarantees that `dot` is within the stated
bound.

## Band quantization

Let `t_0 < t_1 < ... < t_{n-2}` be `ShadingBands::thresholds` in Q16, where `n` is the band count.
Let `w` be `DitherPattern::transition_width` (Q16) and `H = HYSTERESIS_Q16`. Let `prev` be
`ShadeInput::temporal_band` after the range check of the procedure. `dither_on` is true when the four
dither conditions of the dither policy hold, and `kind` is `DitherPattern::kind`. For the Bayer kinds `k` is 2, 4 or 8
for `Bayer2`, `Bayer4`, `Bayer8`.

```text
quantize(e: u16, metric_q: [i32; 2], dither_on: bool, w: u16, kind: DitherKind, prev: Option<u8>) -> (u8, bool):
  // 1. dither branch: the window of each threshold, in increasing order of threshold
  for i in 0 .. n-1:
      x2 = 2 * (e - t_i) + w                              // i32; the window is 0 <= x2 <= 2w
      if dither_on and w > 0 and 0 <= x2 <= 2 * w:
          xa = metric_q[0] >> 8;   ya = metric_q[1] >> 8  // floor(surface_metric * pixels_per_metre)
          match kind:
            Bayer(k):                                     // k = 2, 4 or 8
                d = D[ya & (k - 1)][xa & (k - 1)]         // Bayer index, 0 .. k*k - 1
                band = if x2 * k * k > (2 * d + 1) * w then i + 1 else i
            Hash { seed }:
                level = (255 * x2 + w) div (2 * w)        // blend level, 0 ..= 255 (AC-ART-009.6)
                band = if dither_select(BandDither::Hash { seed }, xa, ya, level) then i + 1 else i
          return (band, true)
  // 2. no window applies: base band, then the hysteresis rule
  b0 = number of i with t_i <= e                          // bands 0 ..= n-1
  if prev is None:                  return (b0, false)
  p = prev
  if b0 == p + 1:                   // rising: take the change only when e reaches t_p plus H
      band = if e >= t_p + H then b0 else p
  else if b0 + 1 == p:              // falling: take the change only when e is below t_{p-1} minus H
      band = if e < t_{p-1} - H then b0 else p
  else:
      band = b0                     // no change, or a jump over two bands (taken at once)
  return (band, false)
```

```noema pixel.quantize
def pixel.hysteresis_q16 :: i32.
def pixel.window_index :: i32 -> array(i32) -> bool -> i32 -> option(u8).
def pixel.base_band :: i32 -> array(i32) -> u8.
def pixel.hysteresis :: i32 -> array(i32) -> option(u8) -> u8.
def pixel.bayer_band :: u8 -> i32 -> i32 -> i32 -> i32 -> u8.
def pixel.quantize :: i32 -> array(i32) -> i32 -> i32 -> bool -> i32 -> dither_kind -> option(u8) -> pair(u8, bool).
pixel.hysteresis_q16() := 1311.
pixel.window_index(E, T, DitherOn, W) := array.find_index(pixel.in_window(E, DitherOn, W), T).
pixel.in_window(E, DitherOn, W, Ti) := DitherOn and W > 0 and 0 =< 2 * (E - Ti) + W and 2 * (E - Ti) + W =< 2 * W.
pixel.base_band(E, T) := array.count(pixel.at_most(E), T).
pixel.at_most(E, Ti) := Ti =< E.
pixel.hysteresis(E, T, None()) := pixel.base_band(E, T).
pixel.hysteresis(E, T, Some(P)) := (pixel.base_band(E, T) == P + 1 -> (E >= array.get(T, P) + pixel.hysteresis_q16() -> pixel.base_band(E, T) ; P) ; (pixel.base_band(E, T) + 1 == P -> (E < array.get(T, P - 1) - pixel.hysteresis_q16() -> pixel.base_band(E, T) ; P) ; pixel.base_band(E, T))).
pixel.bayer_band(I, X2, W, K, D) := (X2 * K * K > (2 * D + 1) * W -> I + 1 ; I).
pixel.quantize(E, T, Mx, My, DitherOn, W, Kind, Prev) := pixel.quantize_at(pixel.window_index(E, T, DitherOn, W), E, T, Mx >> 8, My >> 8, W, Kind, Prev).
pixel.quantize_at(Some(I), E, T, Xa, Ya, W, Bayer(K), _) := pair(pixel.bayer_band(I, 2 * (E - array.get(T, I)) + W, W, K, pixel.bayer_d(K, Xa, Ya)), true).
pixel.quantize_at(Some(I), E, T, Xa, Ya, W, Hash(Seed), _) := pair((dither_select(Hash(Seed), Xa, Ya, (255 * (2 * (E - array.get(T, I)) + W) + W) / (2 * W)) -> I + 1 ; I), true).
pixel.quantize_at(None(), E, T, Xa, Ya, W, Kind, Prev) := pair(pixel.hysteresis(E, T, Prev), false).
```

The block is `quantize` of the text above and states the integer widths: every value is an `i32`, `>>` is an arithmetic shift (floor division by 256 for the metric), and `/` is applied only to non-negative operands (`255 * x2 + w` and `2 * w` are positive, because the window holds `0 <= x2` and `w > 0`). `Bayer(K)` stands for the kinds `Bayer2`, `Bayer4` and `Bayer8` with `K` equal to 2, 4 or 8, and the first window found in the increasing order of the thresholds is the only one (INV-ART-004). A `Some(P)` with `P` at least the band count is treated as `None()` before the call (`ShadeInput`, `temporal_band`).

`x2 * k * k` is at most `2 * 13107 * 64`, and `(2 * d + 1) * w` is at most `127 * 13107`; both fit in
31 bits. For `Hash`, `255 * x2` is at most `255 * 2 * 13107`, which fits in 31 bits. `e - t_i` is within `[-65535, 65535]`,
so `x2` fits in 32 bits.

Properties that hold by construction:

- Consecutive thresholds differ by more than `w` (INV-ART-004), so at most one window applies to a given `e`.
- For the Bayer kinds the dither comparison is `f > tau` for `f = x2 / (2w)` and `tau = (2d + 1) / (2 k^2)`, so `f = 0` gives the
  lower band and `f = 1` the upper band, as before, with no division.
- For `Hash`, `level` is 0 at `x2 = 0` and 255 at `x2 = 2w` (`255 * 2w + w` divided by `2w` is 255 with remainder `w`), and it is
  non-decreasing in `x2`. `dither_select` selects the upper band for a `level` of 255 at every position and the lower band for a
  `level` of 0 at every position (`dithering.md` section 8.6), so the ends of the window keep their bands.
- `xa & (k - 1)` gives the residue in `[0, k)` for negative values, because `k` is a power of two.
- In the falling case `p >= 1` and `t_{p-1}` exists; in the rising case `p <= n - 2` and `t_p` exists.
- The dither branch does not read `prev`: a dithered pixel's band depends only on `e` and on the surface
  lattice, which are stable under pose and camera motion (ADR-0422 decision 4).
- Hysteresis applies only to the non-dither path. With `w >= 2H` a value inside a dither window is never
  inside the hysteresis margin of a non-dithered value, so the two rules do not overlap. The preset
  satisfies this (`w = 5243`, `2H = 2622`).

### Colour metric

The band quantization above is the only quantization of ART, and it is not a colour quantization. Its input is the
Q16 scalar `e`, its output is a band, and the palette index is then a ramp step. ART therefore has no nearest-colour
search, no colour distance and no colour-space conversion after the boundary (DEF-ART-R2-283, ADR-0428).

- The f64 OKLab distance of an earlier draft is rejected: it would be a second definition of the nearest colour, and it
  would read `f64` after the boundary of ADR-0016.
- The RAS nearest-colour search (`raster/colour-modes.md` section 8.5) is not used: it selects among palette entries by
  colour distance, and ART never needs that, because ramp steps are fixed palette indices.
- The threshold of the dither uses the Bayer matrices `M_2`, `M_4` and `M_8` of `raster/dithering.md` section 8.1. ART
  dithers between bands, not between colours, so the RAS colour-adjusting form of section 8.2 does not apply.
- The f64 OKLab of `model.md` runs only before the boundary: ramp derivation, ramp lightness validation, the gamut
  bisection and the generation of the constant tables. No rule of this file reads an OKLab value.

### Bayer matrices

Matrices are indexed `D[y][x]`, row `y` first. `D2` is the base case. Larger matrices follow the
standard Bayer recurrence (https://en.wikipedia.org/wiki/Ordered_dithering):

```text
D2 = [[0, 2],
      [3, 1]]
D_{2k}(x, y) = 4 * D_k(x mod k, y mod k) + D2(floor(x / k), floor(y / k))     for k in {2, 4}
```

Explicit values:

```text
D4 = [[ 0,  8,  2, 10],
      [12,  4, 14,  6],
      [ 3, 11,  1,  9],
      [15,  7, 13,  5]]

D8 = [[ 0, 32,  8, 40,  2, 34, 10, 42],
      [48, 16, 56, 24, 50, 18, 58, 26],
      [12, 44,  4, 36, 14, 46,  6, 38],
      [60, 28, 52, 20, 62, 30, 54, 22],
      [ 3, 35, 11, 43,  1, 33,  9, 41],
      [51, 19, 59, 27, 49, 17, 57, 25],
      [15, 47,  7, 39, 13, 45,  5, 37],
      [63, 31, 55, 23, 61, 29, 53, 21]]
```

```noema pixel.bayer
def pixel.bayer_table :: u8 -> array(array(u8)).
def pixel.bayer_d :: u8 -> i32 -> i32 -> u8.
pixel.bayer_table(2) := [[0, 2], [3, 1]].
pixel.bayer_table(4) := [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]].
pixel.bayer_table(8) := [[0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26], [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22], [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25], [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21]].
pixel.bayer_d(K, Xa, Ya) := array.get(array.get(pixel.bayer_table(K), Ya /\ (K - 1)), Xa /\ (K - 1)).
```

The block carries the explicit values of the text above (`D[y][x]`, row `y` first) and the residue by bitwise and, which is the residue in `[0, K)` for a negative coordinate because `K` is a power of two.

`Bayer2` uses `D2`, `Bayer4` uses `D4` and `Bayer8` uses `D8`. The threshold `(D + 0.5) / k^2` of
the rule is never computed; the integer comparison above is its exact form. Test vectors are in
`testing.md` (TEST-ART-010, TEST-ART-040).

## Dither policy

A pixel takes the dither branch of `quantize` only when all of these hold:

1. `DitherPattern::kind != DitherKind::None`.
2. `DitherPattern::transition_width > 0`.
3. The material has `dither_allowed == true` (`materials-patterns.md`).
4. The material family is in `allowed_families`.

Emissive materials never reach quantization (shading procedure below), so they are never dithered.
The outline condition is not part of the dither policy. The dither decision is made before the outline
pass and is recorded in `dithered`; the outline pass then replaces the index of an outlined pixel and
keeps `dithered` as computed (AC-ART-011.2). An outlined pixel therefore has `dithered` equal to the
dither decision and `outlined = true`.

## Shading procedure

```text
shade_pixel(art, constants, input, material, sample) -> Result<ArtPixel, ArtDirError>   // constants: ShadingConstants (model.md)
  if not input.covered or input.material is None:
      return ArtPixel { index: None, band: 0, dithered: false, outlined: false }
  if sum of squares of input.normal differs from 2^28 by more than NORMAL_TOL_Q28:
      return Err(NormalInvalid)                             // AC-ART-009.4
  if input.depth >= 2^30:                                   return Err(FieldOutOfRange { path: depth })
  if material.emissive = Some(rule):
      e_ramp = art.ramps[rule.ramp]                         // Err(RampNotFound) if absent
      idx = e_ramp.steps[min(rule.level, len(e_ramp.steps) - 1)]
      return ArtPixel { index: Some(idx), band: 0, dithered: false, outlined: false }
  ramp = art.ramps[material.ramp]                           // Err(RampNotFound) if absent
  e = shade_value(input.normal, constants.light_q14, input.in_shadow, constants.ambient_q15)
  (band, dithered) = quantize(e, input.surface_metric_q, dither_on, w, kind, input.temporal_band)   // dither_on, w, kind as above
  k_step = art.shading.band_steps[band] as i32              // Err(BandsInvalid) cannot occur after validation
  k_step = k_step + sample.delta                            // delta in {-1, 0, +1}; 0 when the material has no pattern
  k_step = k_step + roughness_bonus(material.roughness, band, n)   // materials-patterns.md
  k_step = clamp(k_step, 0, len(ramp.steps) - 1)
  level = atmosphere_level(input.view_distance_q, art.atmosphere)
  if level > 0 and material.family != Glow:
      haze = art.ramps[art.atmosphere.haze_ramp]           // Err(RampNotFound) if absent
      j = min(k_step + level - 1, len(haze.steps) - 1)
      idx = haze.steps[j]
  else:
      idx = ramp.steps[k_step]
  return ArtPixel { index: Some(idx), band, dithered, outlined: false }
```

Notes:

- `sample.delta` is the only contribution of a pattern to the shading step. A pattern never changes
  the band, so the banding metric of `constraints-metrics.md` measures the shading alone.
- The pattern sample is computed by the caller after the boundary with `sample_pattern(&lat, surface_metric_q)`,
  where `lat = pattern_lattice(pat, pixels_per_metre)` is computed once per pattern and density before the
  boundary. It enters the integer rules as an integer delta (`materials-patterns.md`, ADR-0428).
- The haze index is capped by `min`, and `k_step` is clamped before use, so no index leaves its ramp.
- The shading value `s` lies in `[a, 32768]`, so `e` lies in `[SRGB_ENCODE_Q16[(a + 4) >> 3], 65535]` and the band is always in range (AC-ART-009.3).
- The no-pattern rule: a material with `pattern = None` is shaded with `PatternSample { delta: 0 }`.
  The caller supplies that sample; `shade_pixel` does not look up a pattern.

## Atmospheric perspective

Let `near_q`, `far_q` be `atmosphere.near_m` and `far_m` in 1/256 metre (`round_half_even(value * 256)`),
`levels = atmosphere.levels`, and `d_q` the sample's `view_distance_q`. Validation requires `0 <= near_m, far_m <= 65536`
and `far_q > near_q` (AC-ART-008.1). Hence `near_q` and `far_q` lie in `[0, 2^24]`, `far_q - near_q >= 1` (no zero divisor),
and for `d_q < 2^24` the value `d_q - near_q` lies in `(-2^24, 2^24)`, so `num` is below `5 * 2^24` in absolute value.

```text
atmosphere_level(d_q, cfg):
  if levels == 0 or d_q < near_q:  return 0
  num = (d_q - near_q) * (levels + 1)              // at most (2^24) * 5, fits in 32 bits
  return min(levels, num / (far_q - near_q))        // integer division, floor
```

```noema pixel.atmosphere
def pixel.atmosphere_q :: f64 -> i32.
def pixel.atmosphere_level :: i32 -> i32 -> i32 -> i32 -> i32.
pixel.atmosphere_q(M) := float.to_i32(float.round_half_even(M * 256.0)).
pixel.atmosphere_level(D, NearQ, FarQ, Levels) := (Levels == 0 or D < NearQ -> 0 ; int.min(Levels, ((D - NearQ) * (Levels + 1)) / (FarQ - NearQ))).
```

`pixel.atmosphere_q` is `round_half_even(value * 256)` for `near_m` and `far_m` (one `f64` product, then ties to even). In `atmosphere_level` the dividend is non-negative (`D >= NearQ`) and the divisor is at least 1, so `/` is the floor quotient.

The result equals `min(levels, floor(min(1, (d - near) / (far - near)) * (levels + 1)))` of the metre
values, because the minimum with 1 only matters when `d >= far`, where the quotient already exceeds
`levels`. Level 0 keeps the material's own ramp. Level `L >= 1` moves the pixel to the haze ramp at step
`k + L - 1`, capped at the haze ramp's last step. Distant pixels therefore become lighter and more uniform
as they recede. The `Glow` family is exempt, because emissive surfaces must not fade into haze. The term
atmospheric ramp shift is defined in `model.md`.

## Outline pass

The outline pass runs once over the whole buffer, after every pixel has been shaded. It reads only the
`OutlineSample` of each pixel and the `index` of the pixel itself (AC-ART-012.4), and changes only `index` and
`outlined` of covered pixels. Its neighbourhood is 4-connected. REN calls it once for the view (S8 of
`rendering/output-outlines-transparency.md` section 3); the signature below replaces the `outline_pass(coverage, band)`
named there, because the rule reads asset, family and depth as well (DEF-ART-R2-311). Its signature is the one of
ADR-0428 decision 4 as amended by ADR-0433: `outline_pass(policy, width, height, samples, pixels)`, with no
`ArtDirection` argument, because the outline colour of each pixel travels in `OutlineSample::colour`, resolved by
`outline_colour` before the call. This is the only outline signature of ART; REN calls exactly this one.

```rust
pub struct OutlineSample {
    pub covered: bool,
    pub family: Option<MaterialFamily>,    // family of the material; None when the pixel has no material
    pub asset: Option<Id<Asset>>,          // asset of the surface (DATA); None counts as one asset
    pub depth: u32,                        // REN depth, as ShadeInput::depth
    pub colour: Option<PaletteIndex>,      // outline_colour of the material; None when the pixel has no material
}
```

```text
outline_colour(policy, art, m) -> Result<PaletteIndex, ArtDirError>:
  RampStep { offset }: ramp(m).steps[min(offset, len(ramp(m)) - 1)]   // Err(RampNotFound) if the ramp is missing
  Fixed(i):            i

outline_pass(policy, width, height, samples, pixels) -> Result<Vec<ArtPixel>, ArtDirError>:
  // width and height are each in 1 to 16384, width * height <= 2^22, and samples and pixels are row-major
  // and each of length width * height; otherwise the pass returns Err(BufferMismatch) (err:artdir.buffer_mismatch,
  // path buffer) and returns no pixels. The result has the same length as pixels.
  for each p, in row-major order, the output is pixels[p] with index and outlined changed by outline_pixel(p)
```

For a covered pixel `p` with material `m`, with `thr = round_half_even(interior_depth_threshold_m * 256)` in depth units:

```text
outline_pixel(p):
  if index(p) is None:                             return unchanged  // covered pixel with no material (guard)
  if mode == Off or family(m) in excluded_families:  return unchanged
  colour = samples[p].colour                        // outline_colour of the material, supplied with the samples
  // a covered pixel with index Some and colour None is inconsistent input: Err(BufferMismatch), path buffer
  silhouette = exists q in N4(p) such that q is out of bounds or not covered
  mark = silhouette
  for each covered q in N4(p):
      dd    = depth(p) - depth(q)                    // i32; > 0 when p is nearer the viewer
      same  = asset(p) == asset(q)                   // two None assets count as the same
      if not same:                                   // external edge: always qualifies
          qualifies = true
      else:                                          // interior edge
          qualifies = interior
      if qualifies:
          if mode == Selective and dd > thr:  mark = true
          if mode == Full and |dd| > thr:     mark = true
  if mark:
      index = colour; outlined = true
```

```noema pixel.outline
def pixel.outline_threshold :: f64 -> i32.
def pixel.outline_edge_marks :: outline_mode -> i32 -> bool -> i32 -> bool.
pixel.outline_threshold(M) := float.to_i32(float.round_half_even(M * 256.0)).
pixel.outline_edge_marks(Selective(), Dd, Qualifies, Thr) := Qualifies and Dd > Thr.
pixel.outline_edge_marks(Full(), Dd, Qualifies, Thr) := Qualifies and int.abs(Dd) > Thr.
pixel.outline_edge_marks(Off(), _, _, _) := false.
```

For a neighbour `q`, `Dd = depth(p) - depth(q)` as an `i32` (both depths are below `2^30`, so the difference fits), `Qualifies` is true for an edge between two different assets and equals `interior` for two surfaces of one asset, and `Thr` is `pixel.outline_threshold(interior_depth_threshold_m)`. The pixel is marked when it is a silhouette pixel or when `pixel.outline_edge_marks` holds for some covered neighbour.

`Full` marks both sides of a depth discontinuity; `Selective` marks only the nearer side, so one
contour is drawn at each discontinuity. A silhouette pixel is always marked when the mode is not `Off`.
The outline colour is always a palette entry (ADR-0400), so palette conformance holds (AC-ART-020.1).
A covered pixel whose material is `None` has `index = None` and is left unchanged, even when it is a
silhouette pixel (AC-ART-012.1).

Where a pixel is both dithered and outlined, the outline wins. The `dithered` flag keeps its computed
value so that the density metric still counts the transition (AC-ART-011.2).

## Shadows and occlusion

`in_shadow` comes from the REN shadow pass. Its only effect in the art direction is the diffuse term
of the shading value. Occlusion between surfaces is depth-test behaviour in REN; the art direction
never reads occluded surfaces.

## Temporal pixel stability

- Dither thresholds depend only on `surface_metric_q`, never on screen coordinates or the camera
  (AC-ART-019.1, AC-ART-019.2). A surface point keeps its dither phase when the camera moves.
- Band hysteresis depends on `temporal_band`, which REN supplies per rest-pose anchor (ADR-0417).
  Given the same `temporal_band`, the band is the same for every camera (AC-ART-019.3).
- Pattern samples depend only on the surface metric (`materials-patterns.md`).
- REN snaps the camera so that output pixels map to whole output pixels at the chosen zoom. The
  snapping does not change `surface_metric_q`, because the metric is a property of the surface.

## Error behaviour

| Condition | Result |
|---|---|
| The squared normal length differs from 2^28 by more than NORMAL_TOL_Q28 | `ArtDirError::NormalInvalid` |
| `depth` is 2^30 or more (REN must saturate; reached only by a REN defect) | `ArtDirError::FieldOutOfRange` with path `depth` |
| A material names a missing ramp | `ArtDirError::RampNotFound` |
| The haze ramp is missing | `ArtDirError::RampNotFound` |
| A ramp has no more than `max(band_steps)` steps | `ArtDirError::BandRampTooShort` |
| A metric component is not finite or is at least 2^30 after scaling (`metric_fixed`) | `ArtDirError::PatternDomain` |

These errors are reachable only through data that validation should have refused, or through
normals and depths that REN must not produce. The function returns them rather than panicking
(contracts section 16). `shade_pixel` has no `f64` input, so it cannot return `NonFiniteInput`.

## Edge cases

- A covered pixel whose `view_distance_q` equals `near_q` has level 0.
- `levels = 4` and `d_q >= far_q`: the quotient is at least 5, the level is `min(4, 5) = 4`, the haze index is `k + 3`, capped.
- A transition width of 13107 with thresholds 13108 apart is valid; the spacing must be strictly greater than the width (INV-ART-004).
- A dithered pixel on the outer boundary of a silhouette may be outlined; `dithered` stays true.
- Two adjacent surfaces of different assets at equal depth produce no outline, because `|dd| = 0` is not greater than the threshold.
- A value `e` exactly `H` above a threshold with `temporal_band = p` takes the change (`>=` in the rising case); exactly `H` below the threshold in the falling case keeps `p` (`<` is strict).

## Resource constraints

Shading is O(1) per pixel. The outline pass reads the four neighbours of each pixel once. Memory is
one `ShadeInput` and one `ArtPixel` per output pixel (sizes in `requirements-model.md`, AC-ART-027.3).
The buffer bounds are REQ-ART-027.

## Platform considerations

Every operation after the boundary is a 32-bit integer operation with stated widths, and the table
`SRGB_ENCODE_Q16` is a constant of the emitted code (ADR-0016, ADR-0426). Results are bit-identical on
native, on wasm32 and in WGSL, because WGSL integer arithmetic is exact with defined wrapping. No rule here
relies on wrapping, except the `u32` multiplications and xor-shifts of the `Hash` pattern of `dither_select`
(`raster/dithering.md` section 8.6), which are defined with wrapping semantics and are the same on every platform. Only `metric_fixed`, `pattern_lattice`, `shading_constants`, `validate_art_direction` and the table generation use `f64`,
and all of them run before the boundary or at validation (ADR-0428).

## Security considerations

The rules process only integers and palette indices. No input from outside the core reaches a path or
a shader.

## Interaction behaviour

Pixel inspection in the UI shows the `ArtPixel` fields of the inspected pixel: band, dithered flag,
outlined flag and palette index. These values come from the canonical renderer, never from the GPU
preview (contracts section 13).

## Testing requirements

TEST-ART-010 (Bayer tables), TEST-ART-011 (shading and band fixtures), TEST-ART-012 (outline
placement), TEST-ART-013 (atmosphere levels), TEST-ART-029 (surface anchoring), TEST-ART-032 (dither
eligibility), TEST-ART-036 (hysteresis), TEST-ART-040 (encoding table and integer widths), TEST-ART-044
(surface lattice), TEST-ART-047 (procedural band dither). The full list is in `testing.md`.

## Acceptance criteria

`requirements-pixels.md`: REQ-ART-009 to REQ-ART-014, REQ-ART-019 and REQ-ART-033.

## References

- Bayer ordered dithering: https://en.wikipedia.org/wiki/Ordered_dithering
- OKLab (palette rules): https://bottosson.github.io/posts/oklab/
- Contracts section 7.3 (depth direction), section 10 (numerics), section 11 (colour, sRGB encoding), section 13 (rendering authority): `spec/architecture/contracts.md`
- ADR-0363 (procedural band dither is a RAS function, `raster/dithering.md` section 8.6), `spec/decisions/`
- ADR-0003 (pure core), ADR-0400 (palette indices), ADR-0402 (one-pixel outline), ADR-0403 (surface anchoring), ADR-0415 (temporal stability), ADR-0417 (ART owns the rules, REN supplies temporal band), ADR-0422 (amendments: surface_metric keys dither), ADR-0423 (density range), ADR-0424 (encoded band scalar), ADR-0425 (32-bit word widths), ADR-0426 (integer shading arithmetic), ADR-0428 (integer pattern sampling, outline pass, no colour metric): `spec/decisions/`
- GEO metric: `spec/geometry/queries.md` (`qry:geometry.surface_metric`)
- ADR-0016 (canonical pixel pipeline is integer): `spec/decisions/ADR-0016.md`
