# Eidos catalog: image, texture, material, colour, shape and sampling operations

Owner: SYN. Identifiers REQ-SYN-1410..1419, TEST-SYN-1410. Extends `nodes/*.md`; the conventions of `nodes/catalog-core.md` section 1 apply (signature, default, class, errors, fuel). Model: `model.md`. Pixel rules: all colour arithmetic is on RAS values in the order and with the rounding of `raster/` (RAS colour formulas); this file does not restate a formula that RAS owns.

Notation. `R` is `Raster(Rgba)`, `G` is `Raster(Grayscale)`, `F` is `Field`, `M` is `Material`. Columns: **Par** is `P` (pointwise), `T(h)` (tile-separable with halo `h` pixels) or `W` (whole-image, not tile-separable); **Loop** is `safe` only where time is consumed (`model.md` section 6). Fuel is class `R` of `limits-and-fuel.md` section 3 with the pixel count `n = w * h`: `1 + ceil(n * k / 64)`, `k` as listed.

## 1. Sources

| Op | Signature | Par | k | Semantics |
|---|---|---|---|---|
| `image_new` | `(w: Int, h: Int, colour: Int) -> R` | P | 1 | uniform raster of palette index `colour` of the art direction palette |
| `field_const` | `(w: Int, h: Int, v: Real) -> F` | P | 1 | constant field |
| `field_gradient` | `(w, h, kind: Str, angle: Angle) -> F` | P | 2 | `kind` in `linear`, `radial`, `angular`, `diamond`; values in `[0, 1]`; evaluated at pixel centres |
| `field_noise` | `(w, h, scale: Real, octaves: Int = 1, lacunarity: Real = 2.0, gain: Real = 0.5, stream: Str) -> F` | P | 2 + 24 * octaves | `noise_gradient` at the pixel centre `(x + 0.5, y + 0.5, 0) / scale`, mapped `(n + 1) / 2` to `[0, 1]` (`nodes/noise-pattern-material.md` section 1.4) |
| `field_noise_kind` | `(w, h, kind: Str, cell: Real, stream: Str) -> F` | P | 24 | `kind` in `worley_f1`, `worley_f2`, `value`, `cellular_edge`; cell hash is `noise.hash3`; Worley searches the 3x3 neighbourhood of cells, ties to the lowest cell index |
| `noise_loop` | `(w, h, scale, period_cells: Int, phase: Real, octaves, stream) -> F` | P | 24 * octaves | periodic noise; Loop: safe |
| `shape_field` | `(w, h, shape: Str, params: List<Real>, aa: Bool = false) -> F` | P | 4 | signed-distance coverage of `rect`, `ellipse`, `polygon_n`, `star`, `line`, `capsule`; with `aa = false` the result is 0 or 1 by the centre sample rule of REN rasterisation; `aa = true` is refused in a pixel-art profile (`err:generator.antialias_refused`) unless the output is declared `smooth` |
| `pattern_raster` | `(w, h, pattern: Pattern, material: Str) -> R` | P | 4 | the ART `Pattern` value sampled in raster space (ART `pixel-rules.md`) |

## 2. Mathematical and logical operations

| Op | Signature | Par | k | Semantics |
|---|---|---|---|---|
| `f_add`, `f_sub`, `f_mul`, `f_div`, `f_min`, `f_max`, `f_pow` | `(a: F, b: F) -> F` | P | 1 | IEEE binary64 per pixel; `f_div` by 0 gives 0.0 and sets the node's `div_by_zero` diagnostic; `f_pow` is libm `pow` |
| `f_mix` | `(a: F, b: F, t: F) -> F` | P | 2 | `a + t * (b - a)` in that grouping, no FMA |
| `f_map` | `(a: F, fn: Str) -> F` | P | 2 | `fn` in `abs`, `neg`, `floor`, `ceil`, `fract`, `sqrt`, `sin`, `cos`, `smoothstep01`, `saturate`, `invert` |
| `f_curve` | `(a: F, curve: Curve01) -> F` | P | 3 | piecewise-linear lookup of a stored curve of at most 64 control points |
| `f_threshold` | `(a: F, t: Real) -> F` | P | 1 | `1.0` where `a >= t` else `0.0` |
| `m_and`, `m_or`, `m_xor`, `m_not` | `(a: F, b: F) -> F` | P | 1 | on masks: operands are tested `> 0.5`; result is 0.0 or 1.0 |
| `f_compare` | `(a: F, b: F, op: Str) -> F` | P | 1 | `lt`, `le`, `eq`, `ne`, `ge`, `gt`; `eq` is exact binary64 equality |
| `f_select` | `(mask: F, a: F, b: F) -> F` | P | 1 | `a` where `mask > 0.5`, else `b` |
| `f_blur` | `(a: F, radius: Int, kind: Str = "box") -> F` | T(radius) | 4 + 2 * radius | `box` is the exact running mean with edges clamped; `gaussian` uses the fixed 3-pass box approximation of radius `r` with integer widths from `sqrt((12 * s^2 / 3) + 1)` rounded half to even |
| `f_distance` | `(mask: F, max: Int) -> F` | W | 8 | exact Euclidean distance to the nearest pixel with `mask > 0.5`, clamped at `max`, by the two-pass Felzenszwalb transform in f64 |
| `f_edge` | `(a: F, kind: Str) -> F` | T(1) | 4 | `sobel`, `laplace`, `slope` |
| `f_stats_normalise` | `(a: F) -> F` | W | 2 | maps `[min, max]` to `[0, 1]`; a constant field maps to 0.0 |

## 3. Colour and palette operations

| Op | Signature | Par | k | Semantics |
|---|---|---|---|---|
| `field_to_gray` | `(a: F) -> G` | P | 1 | `round_half_even(clamp(a, 0, 1) * 255)` |
| `gray_to_field` | `(g: G) -> F` | P | 1 | `v / 255` |
| `field_to_ramp` | `(a: F, ramp: Str, bands: Int = 0, dither: Str = "none") -> R` | P | 3 | looks up the art direction ramp named `ramp`; `bands = 0` uses every ramp step, otherwise `bands` equal steps; `dither` in `none`, `bayer2`, `bayer4`, `bayer8` (ART ordered patterns, anchored to raster pixel coordinates) |
| `colour_map` | `(r: R, from: List<Int>, to: List<Int>) -> R` | P | 2 | palette-index remap of exact matches; equal-length lists, at most 256 pairs |
| `palette_quantise` | `(r: R, palette: Str, metric: Str = "oklab", dither: Str = "none") -> R` | P | 4 | nearest palette entry by squared Euclidean distance over the integer Q12 OKLab tables of `raster/colour-modes.md` section 8.4 (no f64 at run time), ties to the lowest index (ART `pixel-rules.md`); `bayer*` and `floyd_steinberg` dithers (the latter is `W`, scanning row-major left to right, no serpentine) |
| `adjust_hsv` | `(r: R, dh: Angle, ds: Real, dv: Real) -> R` | P | 3 | RAS HSV formulas, then rounded to 8 bits |
| `gradient_map` | `(g: G, ramp: Str) -> R` | P | 2 | grey value `v` selects ramp step `floor(v * n / 256)` |
| `blend` | `(top: R, bottom: R, mode: Str, opacity: Real = 1.0) -> R` | P | 3 | RAS blend modes (`raster/blend-modes.md`) with the opacity rule of RAS |
| `mask_apply` | `(r: R, mask: F) -> R` | P | 1 | alpha multiplied by `mask` and rounded half to even |
| `channel_split`, `channel_merge` | `(r: R) -> (G, G, G, G)` and back | P | 1 | red, green, blue, alpha |

## 4. Sampling and transformation

| Op | Signature | Par | k | Semantics |
|---|---|---|---|---|
| `translate` | `(r: R, dx: Int, dy: Int, wrap: Bool) -> R` | P | 1 | integer shift; `wrap` is modulo, otherwise transparent fill |
| `scroll` | `(r: R, dx_loop: Int, dy_loop: Int, phase: Real) -> R` | P | 1 | shift of `floor(dx_loop * phase)`; Loop: safe |
| `flip_rotate` | `(r: R, op: Str) -> R` | P | 1 | `flip_x`, `flip_y`, `rot90`, `rot180`, `rot270` |
| `scale_nearest` | `(r: R, fx: Int, fy: Int) -> R` | P | 1 | integer replication (the only scale in `R` with no new colours) |
| `rotate_pixel` | `(r: R, angle: Angle, method: Str = "rotsprite") -> R` | W | 16 | RotSprite (`editor/pixel-editor` transform rule) or `nearest`; no interpolation colours |
| `displace_raster` | `(r: R, map_x: F, map_y: F, amount: Real) -> R` | P | 2 | nearest-pixel fetch at `x + round_half_even(amount * map_x)`; edges clamp |
| `warp_noise` | `(r: R, scale: Real, amount: Real, stream: Str) -> R` | P | 26 | `displace_raster` with two `field_noise` maps drawn from the stream |
| `tile_seamless` | `(r: R, mode: Str) -> R` | W | 8 | `mirror`, `offset_blend` (blend of the half-offset copy by a distance mask) to make a raster tile without a seam on both axes |
| `sample_uv` | `(src: R, u: F, v: F) -> R` | P | 2 | nearest-pixel fetch at `(floor(u * w), floor(v * h))`, wrapping |
| `crop`, `pad`, `resize_canvas` | `(r, ...) -> R` | P | 1 | integer rectangles |
| `outline_raster` | `(r: R, colour: Int, mode: Str, thickness: Int = 1) -> R` | T(thickness) | 4 | `outer`, `inner`, `centre`, 4- or 8-connected; the same rule as the non-destructive live outline (EDIT) so a baked outline equals a live one |

## 5. Procedural materials

A material graph produces a `Material` (`rendering/material-lighting.md` section 2). Operations build, convert and combine channels; nothing here defines lighting.

| Op | Signature | Par | k | Semantics |
|---|---|---|---|---|
| `material_new` | `(colour: R) -> M` | P | 1 | a material with only the colour channel |
| `material_set` | `(m: M, channel: Str, f: F) -> M` | P | 1 | sets `height`, `emission`, `roughness`, `metallic`, `occlusion` or a custom channel by name from a field in `[0, 1]` |
| `normal_from_height` | `(h: F, strength: Real, space: Str = "sprite") -> R` | T(1) | 12 | tangent-free sprite-space normal (`rendering/material-lighting.md` section 2.2) from the central-difference gradient with edges clamped, normalised with one `sqrt`, encoded RGB by the channel rule |
| `height_from_normal` | `(n: R, iterations: Int = 32) -> F` | W | 24 | Poisson integration by fixed-count Jacobi iterations; reported as approximate |
| `occlusion_from_height` | `(h: F, radius: Int, strength: Real) -> F` | T(radius) | 8 + radius | horizon-free ambient estimate: mean of `max(0, h_neighbour - h) * strength` clamped |
| `curvature_from_height` | `(h: F) -> F` | T(1) | 4 | Laplacian mapped to `[0, 1]` around 0.5 |
| `material_combine` | `(a: M, b: M, mask: F) -> M` | P | 2 | per-channel `f_mix` by mask (colour by RAS blend normal) |
| `material_layered` | `(base: M, layers: List<M>, masks: List<F>) -> M` | P | 2 * count | ordered, bottom to top |

### REQ-SYN-1410 — Catalogue operations are exact and total

- **Statement:** Every operation above is a pure total function of its arguments, produces a result of the declared size and type, and is bit-identical across tile sizes for `P` and `T(h)` operations; `f_div` by 0 never fails the run.
- **Priority:** must

#### AC-SYN-1410.1 — Tile equivalence of the catalogue

- **Criterion:** For each of the `P` and `T(h)` operations and 100 generated inputs each, the output with tile sizes 16, 64 and 256 equals the whole-image output.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Op, syn.tiled_op,
        all(Case, syn.image_op_case,
            holds(syn.eval_tiled_op(Op, Case, 16) == syn.eval_whole_op(Op, Case))
            & holds(syn.eval_tiled_op(Op, Case, 64) == syn.eval_whole_op(Op, Case))
            & holds(syn.eval_tiled_op(Op, Case, 256) == syn.eval_whole_op(Op, Case)))).
evidence := sampled(gen.ImageOpCase, 100).
```

### REQ-SYN-1411 — Pixel-art outputs introduce no colours outside the palette

- **Statement:** An output declared `palette_locked` contains only indices of the art direction palette. `rotate_pixel`, `scale_nearest`, `tile_seamless`, `displace_raster` and every operation of section 3 other than `adjust_hsv` and `blend` preserve a palette-locked input's colour set; the checker refuses a path from a palette-locked declaration that passes `adjust_hsv` or `blend` without a following `palette_quantise` with `err:generator.palette_escape`.
- **Priority:** must

#### AC-SYN-1411.1 — Palette lock

- **Criterion:** For 500 generated graphs ending in a palette-locked output, either the check refuses with `err:generator.palette_escape` or every pixel of the evaluated output is a palette colour in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.palette_locked_case,
        holds(syn.check_error(Case) == Err("generator.palette_escape")
              or syn.all_pixels_in_palette(syn.run(Case, 1)))).
evidence := sampled(gen.PaletteLockedCase, 500).
```

### REQ-SYN-1412 — Anti-aliasing is refused in pixel-art outputs

- **Statement:** `shape_field` with `aa = true` in a graph whose output is not declared `smooth` is refused by `check` with `err:generator.antialias_refused`.
- **Priority:** must

#### AC-SYN-1412.1 — Refusal

- **Criterion:** The fixture graph with `shape_field(aa: true)` and a non-smooth output fails `check` with `err:generator.antialias_refused`, and the same graph with the output declared `smooth` passes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.check_error(syn.fixture_aa_pixel_output()) == Err("generator.antialias_refused"))
        & holds(syn.check_error(syn.fixture_aa_smooth_output()) == None()).
evidence := [concrete, concrete].
```

### TEST-SYN-1410 — Image catalogue
- **Verifies:** AC-SYN-1410.1, AC-SYN-1411.1, AC-SYN-1412.1
- **Method:** property

## 6. Errors added

| Code | When | Details |
|---|---|---|
| `err:generator.palette_escape` | a palette-locked output is reachable through `adjust_hsv` or `blend` without `palette_quantise` | `node` |
| `err:generator.antialias_refused` | `aa = true` on a non-smooth output | `node` |
