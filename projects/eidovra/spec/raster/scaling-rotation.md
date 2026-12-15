# Scaling and rotation: nearest scaling, Scale2x, RotSprite

Owner: RAS. The pixel transforms that tools and transform commands call: nearest-neighbour resampling to an arbitrary
size, the Scale2x pixel-art upscaler, and RotSprite-style rotation. Each transform is a pure function from a buffer and
parameters to a buffer. Bilinear and other smooth filters are not provided: pixel art is resampled only by the methods here.

## 6. Data structures

### type:ScaleTarget

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ScaleTarget {
    pub width: u32,    // 1..=65 535
    pub height: u32,   // 1..=65 535
}
```

### type:RotateSpec

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RotateSpec {
    pub degrees: f64,     // any value; a non-finite value returns raster.invalid_angle (§8.3 step 1)
    pub similarity: u8,   // vote similarity threshold T, 0..=255; default 0 = exact equality (§8.3 step 5)
}

impl RotateSpec {
    pub const SIMILARITY_DEFAULT: u8 = 0;
}
```

The positive direction is clockwise on screen (§8.3 step 4). `similarity` is the setting that the brief's
colour-similarity requirement names (`ADR-0359`); the default keeps the exact-equality vote.

### type:RotSpriteConfig

- **Owner:** RAS

```rust
pub struct RotSpriteConfig;
impl RotSpriteConfig {
    pub const SCALE2X_PASSES: u32 = 3;          // 8x upscale before rotation (§8.3)
    pub const MAX_SOURCE_SIDE: u32 = budgets::ROTSPRITE_MAX_SIDE; // alias, never a literal (ADR-1086); 256 px
    pub const UPSCALE_FACTOR: u32 = 8;          // 2^SCALE2X_PASSES
    pub const VOTE_BLOCK: u32 = 8;              // downscale block side, equal to UPSCALE_FACTOR
}
```

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `scale_nearest(buf, rect, target)` | `&PixelBuffer`, `RasterRect`, `ScaleTarget` | `PixelBuffer` with origin `(0, 0)` (§8.1) | `raster.invalid_rect`, `raster.dimension_limit`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |
| `scale2x(buf, rect)` | `&PixelBuffer`, `RasterRect` | `PixelBuffer` of size `2w x 2h`, origin `(0, 0)` (§8.2) | `raster.invalid_rect`, `raster.dimension_limit`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |
| `rotate_rotsprite(buf, rect, spec)` | `&PixelBuffer`, `RasterRect`, `RotateSpec` | `PixelBuffer` with origin `(0, 0)` (§8.3) | `raster.invalid_rect`, `raster.invalid_angle`, `raster.dimension_limit`, `raster.area_limit_exceeded`, `raster.tile_limit_exceeded` |

`rect` selects the source pixels; pixels outside `rect` are not read. The result is canonical.

Source and output checks are made before any tile is built, in this order: `rect` validity; source side against
`MAX_SOURCE_SIDE` (RotSprite only); destination axes against `1..=65 535`; destination area `W * H` against
`MAX_RASTER_AREA`. Only then is any tile or sample built.

## 8. Functional transformations and algorithms

### 8.1 Nearest scaling

Source size `(w, h)` = `(rect.w, rect.h)`, target `(W, H)`. For destination `(X, Y)` with `0 <= X < W`, `0 <= Y < H`:

```
sx = ((2X + 1) * w) div (2W)        // floor; 0 <= sx < w
sy = ((2Y + 1) * h) div (2H)
dst(X, Y) = canonical(src(rect.x + sx, rect.y + sy))
```

This samples the source at the centre of each destination pixel mapped back into the source (pixel-centre convention of
`spec/architecture/contracts.md` §7.2). The product `(2X + 1) * w` is computed in `u64`: `2X + 1 <= 131 069` and
`w <= 2^31` (the widest rectangle that `pixel-buffer.md` §6 admits, since `x + w - 1` must stay inside the coordinate range), so the product is below `2^49` and fits `u64` for every permitted source (AC-RAS-060.3). Integer division,
exact. Upscaling and downscaling use the same formula. Cost O(W * H). Checks: `w, h >= 1` (`raster.invalid_rect` otherwise),
`W, H` in `1..=65 535` (`raster.dimension_limit`), `W * H <= MAX_RASTER_AREA` (`raster.area_limit_exceeded`).

### 8.2 Scale2x

Scale2x (Andrea Mazzoleni, https://www.scale2x.it/algorithm) replaces each source pixel `E` by a 2 by 2 block `E0 E1 / E2 E3`.
The 3 by 3 neighbourhood is labelled

```
A B C
D E F
G H I
```

with `B` above, `D` left, `F` right and `H` below `E`. The rules, with `==` and `!=` on canonical values:

```
E0 = (D == B && B != F && D != H) ? D : E
E1 = (B == F && B != D && F != H) ? F : E
E2 = (D == H && D != B && H != F) ? D : E
E3 = (H == F && D != H && B != F) ? F : E
```

Neighbours outside `rect` take the value of the nearest pixel of `rect` (clamped coordinates), as the Scale2x page specifies
for borders. The result is `2w` by `2h`. The rules are applied to the source, not to the partly written result, so the
output does not depend on the order of evaluation. Scale2x is defined for Rgba, Grayscale and Indexed values; equality is
equality of the stored value (for Indexed, equality of indices).

`scale2x` is applied `SCALE2X_PASSES` times in RotSprite (§8.3). Each pass takes the output of the previous pass as its source.

### 8.3 RotSprite rotation

Input: buffer `buf`, `rect` with `w, h <= MAX_SOURCE_SIDE`, `spec`.

RotSprite is a floating-point computation of RAS in addition to the palette sort (`index.md` §16; ADR-0362 records this
for ADR-0361). It uses `f64` for the angle, `cos`, `sin`, the output size and the source point of step 4. It runs only as
the inline transition of the ASE transform command (`_interfaces.md`, Consumes), so it is outside the canonical render path of ADR-0016, and its
output is sprite pixel data, not a rendered frame.

1. **Angle.** If `spec.degrees` is not finite (NaN, `+inf`, `-inf`), return `raster.invalid_angle`. Otherwise reduce exactly:
   - `theta = fmod(spec.degrees, 360.0)`, the IEEE 754 remainder with the sign of the dividend. The remainder of a
     floating-point division is exactly representable (IEEE 754 §5.1), so `theta` is exact for every finite input,
     including `1e300`, `-1e300` and `360 * 2^40 + 90`. The value comes from `libm::fmod` through `eidovra-math`
     (`contracts.md` §10 rule 3).
   - If `theta < 0`, `theta = theta + 360.0` (one IEEE addition, correctly rounded).
   - If `theta >= 360.0` (possible only by that rounding), `theta = 0.0`.
   The result is in `[0, 360)`.
   - Exact multiples: if `fmod(theta, 90.0) == 0.0` exactly, the rotation is exact. Each pixel moves by the explicit map
     of the table below, with no resampling and no upscale. The output size is `(w, h)` for 0 and 180 degrees and `(h, w)`
     for 90 and 270 degrees.

   | `theta` | Source `(x, y)` in `w x h` moves to | Output size |
   |---|---|---|
   | 0 | `(x, y)` | `w x h` |
   | 90 | `(h - 1 - y, x)` | `h x w` |
   | 180 | `(w - 1 - x, h - 1 - y)` | `w x h` |
   | 270 | `(y, w - 1 - x)` | `h x w` |

   These maps are normative for the exact case. Check: the top-left pixel `(0, 0)` moves to `(h - 1, 0)` at 90 degrees,
   the top-right corner of the output, which is a clockwise quarter turn.
2. **Output size** for other angles: `W' = ceil(w * |cos theta| + h * |sin theta|)` and `H' = ceil(w * |sin theta| + h * |cos theta|)`,
   with `cos` and `sin` from `libm` (`contracts.md` §10 rule 3) and `ceil` of an f64 value. `W', H' >= 1`; a result above the
   dimension limit returns `raster.dimension_limit`.
3. **Upscale.** `U = scale2x` applied `SCALE2X_PASSES` times to `rect`. `U` has size `(8w, 8h)`.
4. **Rotate at the upscaled resolution.** The canvas `C` has size `(8W', 8H')`. Let `(cu, cv) = (4w, 4h)` be the centre of `U` and
   `(cx, cy) = (4W', 4H')` the centre of `C`. The rotation is clockwise on screen for positive `theta`, because the raster has
   +y down (`contracts.md` §7.2): the forward map `R(theta)` with `R(t) = [[cos t, -sin t], [sin t, cos t]]` turns a
   point at the top-right towards the bottom-right. For each `(X, Y)` in `C`, with `p = (X + 0.5 - cx, Y + 0.5 - cy)`, the
   source point is `q = R(-theta) p + (cu, cv)`, where `R(-theta) = [[cos theta, sin theta], [-sin theta, cos theta]]`, so
   `q_x = cos(theta) * p_x + sin(theta) * p_y + cu` and `q_y = -sin(theta) * p_x + cos(theta) * p_y + cv`, evaluated in IEEE
   f64 in the order written (each product, then the left-to-right sum, then the offset; no fused multiply-add). `C(X, Y) = U(floor(q_x), floor(q_y))` when `0 <= floor(q_x) < 8w` and `0 <= floor(q_y) < 8h`, otherwise the
   empty value. The rotation is nearest-neighbour.
5. **Downscale by vote.** `result(x, y)` for `0 <= x < W'`, `0 <= y < H'` is the vote over the 8 by 8 block of `C` at
   `(8x .. 8x + 7, 8y .. 8y + 7)`. Let `T = spec.similarity`, and let `d` be the metric of `fill-and-masks.md` §8.1 for the
   buffer's mode (`d_rgba`, `d_gray`, or `d_idx`). The candidates are the distinct values `v` occurring in the block (the empty
   value counts as a value). For each candidate `v`, its score is the number of block pixels `u` (with multiplicity) such that
   `d(u, v) <= T`. The winner is the candidate with the highest score; ties go to the lowest value in the derived `Ord` of
   `Rgba8` (or `Gray8`, or the lowest index for Indexed), which is the rule of `colour-modes.md` §8.8.
   With `T = 0` (the default), `d(u, v) <= 0` is equality, so the score of `v` is its occurrence count and the vote is the
   exact-equality vote.

Similarity: with `T = 0` the vote groups exactly equal values (ADR-0359). A nonzero `T` counts every block pixel within
the metric distance `T` of each candidate, which is the colour-similarity vote named in the brief. The score uses the
candidate as the centre, not a chain of neighbours, so the result does not depend on the order of the block pixels.

### 8.4 Complexity

Scale2x: O(4 * w * h) per pass. RotSprite: O(64 * w * h) for the upscale of `SCALE2X_PASSES = 3`, O(64 W' H') for the rotation
(one sample per canvas pixel), and O(64 W' H' * D) for the vote, where `D` is the number of distinct values in a block (at most 64).
With `T = 0` the vote is O(64 W' H').

## 9. Algorithms

- The rotation and vote are data-parallel over output pixels; results do not depend on evaluation order (the vote is per block).
- Scale2x and rotation use only the values of §8.2 and §8.3 step 4; there are no shared accumulators.
- Cost bounds (contracts.md §14): `rotate_rotsprite` at its limits samples at most `(8 * 363)^2` canvas pixels (`W' <= 363`
  for a 256-pixel side, since `256 * (|cos| + |sin|) <= 256 * sqrt(2) < 363`), which is a bounded synchronous call of a few
  million samples. The transform command (ASE) runs it inline in the transition of `cmd:transform.apply`, bounded by
  `ROTSPRITE_MAX_SIDE` (256), `ROTSPRITE_MAX_CELS` (4) and this sample bound; there is no job step, no cancellation
  between its steps, and no `JobKind` for it (RAS defines none; ASE decided this in DEF-ASE-R7-274).

## 10. State transitions

All functions are pure and return new buffers. Transform commands (ASE) apply the result to a cel as one undoable change.

## 11. Mathematical semantics

- Nearest scaling samples the source at the centre of each destination pixel, mapped by the ratio `w / W`.
- Rotation maps the centre of each canvas pixel by the inverse rotation to the source, then samples the source pixel containing it.
- The RotSprite result is the vote over blocks of an upscaled, rotated image; it is the image of the source under the rotation
  up to the rounding of the sampling grid.

## 12. Invariants

#### INV-RAS-070 — Output is canonical and in size
- **Statement:** Every result of this file is canonical (`colour-modes.md` §8.1) and has the size stated in §7 (for RotSprite, `W' x H'` or the exact size of §8.3 step 1).
- **Verification:** property

```formal
statement := all(C, ras.scale_rotate_call,
        holds(result.is_ok(raster.scale_rotate_emitted(C)))
        => (all(X, int, all(Y, int,
              holds(0 =< X and X < pixel_buffer.width(result.ok(raster.scale_rotate_emitted(C))) and 0 =< Y and Y < pixel_buffer.height(result.ok(raster.scale_rotate_emitted(C))))
              => holds(ras.pixel_at(result.ok(raster.scale_rotate_emitted(C)), X, Y) == colour.canonical_pixel(ras.pixel_at(result.ok(raster.scale_rotate_emitted(C)), X, Y)))))
            & holds((pixel_buffer.width(result.ok(raster.scale_rotate_emitted(C))), pixel_buffer.height(result.ok(raster.scale_rotate_emitted(C)))) == ras.stated_output_size(C)))).
evidence := universal.
```

## 13. Error behaviour

Codes as in §7. Non-finite angles return `raster.invalid_angle`. Source sides above `MAX_SOURCE_SIDE` return
`raster.dimension_limit`. A result above `MAX_RASTER_AREA` returns `raster.area_limit_exceeded`. No partial buffer is returned.

## 14. Edge cases

- `scale_nearest` to the same size returns the source pixels unchanged (sx = X, sy = Y).
- `scale_nearest` to 1 by 1 returns the pixel at the centre `(w/2, h/2)` rounded down.
- `scale2x` of a 1 by 1 rect: all neighbours equal the centre, so the 2 by 2 block is the centre value.
- `rotate_rotsprite` of 0 degrees: exact, equal to the source.
- `rotate_rotsprite` of `-90` degrees: `fmod(-90, 360) = -90`, plus 360 gives `270`, exact.
- `rotate_rotsprite` of `1e300` degrees: `fmod` is exact, so `theta` is the exact remainder in `[0, 360)`; the exact
  90-degree test then sees the true remainder (AC-RAS-062.4).
- A negative remainder whose addition of 360 rounds to exactly 360.0 is reduced to 0.0 by the rule `theta >= 360 -> 0.0`
  of §8.3 step 1.

## 15. Resource constraints

| Resource | Limit | Enforced by |
|---|---|---|
| Source side for RotSprite | 256 pixels; the one definition is `eidovra-base::budgets::ROTSPRITE_MAX_SIDE` (`performance/budgets.md` §2, REQ-PERF-027, ADR-1086), and `RotSpriteConfig::MAX_SOURCE_SIDE` is an alias declared as `= budgets::ROTSPRITE_MAX_SIDE` | `RotSpriteConfig::MAX_SOURCE_SIDE` |
| Upscale | 8x per axis | `SCALE2X_PASSES = 3` |
| Output area | `MAX_RASTER_AREA` = 2^28 | §7 |
| Destination size | 1 to 65 535 per axis | §8.1 |
| Samples of a RotSprite canvas | at most `(8 * 363)^2` | §9 |

## 16. Platform considerations

Scale2x and nearest scaling are integer. RotSprite uses `libm::cos`, `libm::sin` and `libm::fmod` and IEEE f64 multiply, add
and floor, so the sampling positions are bit-identical on every platform (contracts.md §10, ADR-0008).

## 17. Security considerations

Source and destination sizes are checked before any allocation; the RotSprite upscale is bounded by `MAX_SOURCE_SIDE`.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. The transform handles, the angle field and the scaling dialogue are ASE and UI.

## 19. Testing requirements

`TEST-RAS-060` to `TEST-RAS-062` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-060 — Nearest scaling

- **Statement:** `scale_nearest` samples the source at the centre of each destination pixel by the formula of §8.1.
- **Priority:** must

#### AC-RAS-060.1 — Formula equality

- **Criterion:** For 1 000 random source sizes in `1..=64` and target sizes in `1..=64`, every destination pixel equals the §8.1 sample, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.scale_case,
        holds(1 =< rect_w(Q) and rect_w(Q) =< 64 and 1 =< rect_h(Q) and rect_h(Q) =< 64 and 1 =< target_w(Q) and target_w(Q) =< 64 and 1 =< target_h(Q) and target_h(Q) =< 64)
        => all(X, int, all(Y, int,
              holds(0 =< X and X < target_w(Q) and 0 =< Y and Y < target_h(Q))
              => holds(ras.pixel_at(result.ok(raster.scale_nearest(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), ScaleTarget(target_w(Q), target_h(Q)))), X, Y)
                       == colour.canonical_pixel(ras.pixel_at(source(Q), rect_x(Q) + ((2 * X + 1) * rect_w(Q)) / (2 * target_w(Q)), rect_y(Q) + ((2 * Y + 1) * rect_h(Q)) / (2 * target_h(Q)))))))).
evidence := sampled(gen.ScaleCase, 1000).
```

#### AC-RAS-060.2 — Identity and integer factors

- **Criterion:** Scaling to the same size returns the source unchanged. Scaling by an integer factor `k` in `{2, 3, 4}` returns each source pixel repeated in a `k` by `k` block, for 1 000 random sources.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.scale_case,
        (holds(raster.scale_nearest(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), ScaleTarget(rect_w(Q), rect_h(Q))) == Ok(raster.crop_to_origin(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q))))))
        & all(K, int,
            holds(2 =< K and K =< 4)
            => all(X, int, all(Y, int,
                  holds(0 =< X and X < K * rect_w(Q) and 0 =< Y and Y < K * rect_h(Q))
                  => holds(pixel_buffer.width(result.ok(raster.scale_nearest(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), ScaleTarget(K * rect_w(Q), K * rect_h(Q))))) == K * rect_w(Q)
                           and pixel_buffer.height(result.ok(raster.scale_nearest(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), ScaleTarget(K * rect_w(Q), K * rect_h(Q))))) == K * rect_h(Q)
                           and ras.pixel_at(result.ok(raster.scale_nearest(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), ScaleTarget(K * rect_w(Q), K * rect_h(Q)))), X, Y)
                               == ras.pixel_at(source(Q), rect_x(Q) + X / K, rect_y(Q) + Y / K)))))).
evidence := sampled(gen.ScaleCase, 1000).
```

#### AC-RAS-060.3 — Product width

- **Criterion:** For `rect.w = 2^31` (the maximum admitted by `pixel-buffer.md` §6, with `rect.x = -2^30`), `target.width = 65 535` and every `X` in `{0, 1, 32 767, 65 534}`, the value `((2X + 1) * w) div (2W)` computed in `u64` equals the same value computed in arbitrary precision, and `sx < w`. The sample is taken without any overflow.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(X, int,
        holds(X == 0 or X == 1 or X == 32767 or X == 65534)
        => holds((2 * X + 1) * 2147483648 < 18446744073709551616
                 and raster.scale_sample_index_u64(X, 2147483648, 65535) == ((2 * X + 1) * 2147483648) / (2 * 65535)
                 and raster.scale_sample_index_u64(X, 2147483648, 65535) < 2147483648)).
evidence := exhaustive.
```

### REQ-RAS-061 — Scale2x

- **Statement:** `scale2x` produces the `2w` by `2h` output of §8.2 with the border rule and the four rules of the algorithm.
- **Priority:** must

#### AC-RAS-061.1 — Rules equal the definition

- **Criterion:** For 1 000 random Rgba buffers of 1 to 32 pixels per side, each output block equals the four rules of §8.2 applied to the clamped neighbourhood, in 100% of blocks.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.scale2x_case,
        holds(1 =< rect_w(Q) and rect_w(Q) =< 32 and 1 =< rect_h(Q) and rect_h(Q) =< 32)
        => all(X, int, all(Y, int,
              holds(0 =< X and X < 2 * rect_w(Q) and 0 =< Y and Y < 2 * rect_h(Q))
              => holds(ras.pixel_at(result.ok(raster.scale2x(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)))), X, Y)
                       == ras.scale2x_rule((X - 2 * (X / 2)) + 2 * (Y - 2 * (Y / 2)),
                                           ras.clamped_src(source(Q), rect(Q), X / 2, Y / 2 - 1),
                                           ras.clamped_src(source(Q), rect(Q), X / 2 - 1, Y / 2),
                                           ras.clamped_src(source(Q), rect(Q), X / 2, Y / 2),
                                           ras.clamped_src(source(Q), rect(Q), X / 2 + 1, Y / 2),
                                           ras.clamped_src(source(Q), rect(Q), X / 2, Y / 2 + 1)))))).
evidence := sampled(gen.Scale2xCase, 1000).
```

#### AC-RAS-061.2 — Uniform input is unchanged in value

- **Criterion:** For a source with a single value everywhere, `scale2x` returns that value in every pixel of the `2w` by `2h` output.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.uniform_source_case,
        holds(pixel_buffer.width(result.ok(raster.scale2x(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q))))) == 2 * rect_w(Q)
              and pixel_buffer.height(result.ok(raster.scale2x(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q))))) == 2 * rect_h(Q))
        & all(X, int, all(Y, int,
              holds(0 =< X and X < 2 * rect_w(Q) and 0 =< Y and Y < 2 * rect_h(Q))
              => holds(ras.pixel_at(result.ok(raster.scale2x(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)))), X, Y) == value(Q))))).
evidence := universal.
```

### REQ-RAS-062 — RotSprite rotation

- **Statement:** `rotate_rotsprite` returns the exact rotation for multiples of 90 degrees, given by the explicit map of §8.3 step 1, and otherwise the upscale, nearest rotation and block vote of §8.3, with the output size of §8.3.
- **Priority:** must

#### AC-RAS-062.1 — Exact rotations

- **Criterion:** For 1 000 random sources and each of `0, 90, 180, 270` degrees and their normalised forms `-270, -180, -90, 450, 540, 630` (checked exhaustively per source), the result equals the explicit map of §8.3 step 1 pixel by pixel and has the size stated there. Concretely, a 2 x 1 source `[A, B]` rotated by 90 degrees gives a 1 x 2 result with `A` at `(0, 0)` and `B` at `(0, 1)`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(Q, ras.rotate_case,
        all(A, f64,
            holds(A == 0.0 or A == 90.0 or A == 180.0 or A == 270.0 or A == -270.0 or A == -180.0 or A == -90.0 or A == 450.0 or A == 540.0 or A == 630.0)
            => all(X, int, all(Y, int,
                  holds(0 =< X and X < rect_w(Q) and 0 =< Y and Y < rect_h(Q))
                  => holds(ras.pixel_at(result.ok(raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(A, 0))),
                                            fst(raster.rotate_exact_dest(raster.reduce_angle(A), X, Y, rect_w(Q), rect_h(Q))), snd(raster.rotate_exact_dest(raster.reduce_angle(A), X, Y, rect_w(Q), rect_h(Q))))
                              == colour.canonical_pixel(ras.pixel_at(source(Q), rect_x(Q) + X, rect_y(Q) + Y))
                           and (pixel_buffer.width(result.ok(raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(A, 0)))),
                                pixel_buffer.height(result.ok(raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(A, 0)))))
                              == raster.rotate_exact_size(raster.reduce_angle(A), rect_w(Q), rect_h(Q))))))))
    & (all(P0, pixel_value, all(P1, pixel_value,
        holds(ras.pixel_at(result.ok(raster.rotate_rotsprite(ras.row_buffer([P0, P1]), RasterRect(0, 0, 2, 1), RotateSpec(90.0, 0))), 0, 0) == colour.canonical_pixel(P0)
              and ras.pixel_at(result.ok(raster.rotate_rotsprite(ras.row_buffer([P0, P1]), RasterRect(0, 0, 2, 1), RotateSpec(90.0, 0))), 0, 1) == colour.canonical_pixel(P1)
              and pixel_buffer.width(result.ok(raster.rotate_rotsprite(ras.row_buffer([P0, P1]), RasterRect(0, 0, 2, 1), RotateSpec(90.0, 0)))) == 1
              and pixel_buffer.height(result.ok(raster.rotate_rotsprite(ras.row_buffer([P0, P1]), RasterRect(0, 0, 2, 1), RotateSpec(90.0, 0)))) == 2)))).
evidence := [sampled(gen.RotateCase, 1000), universal].
```

#### AC-RAS-062.2 — Vote and sampling equal the definition

- **Criterion:** For 500 random sources of 1 to 64 pixels per side and angles drawn from `[0, 360)` with 0.5 degree resolution, with similarity 0 and excluding the angles that are multiples of 90 degrees (at those angles §8.3 step 1 gives the explicit pixel map, which AC-RAS-062.1 covers), the output equals the §8.3 steps 3 to 5 evaluated by a direct implementation in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.rotate_case,
        holds(1 =< rect_w(Q) and rect_w(Q) =< 64 and 1 =< rect_h(Q) and rect_h(Q) =< 64)
        => all(K, int,
              holds(0 =< K and K < 720 and K - 180 * (K / 180) \== 0)
              => holds(raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(f64.of_int(K) * 0.5, 0))
                       == Ok(raster.rotsprite_reference(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), f64.of_int(K) * 0.5, 0))))).
evidence := sampled(gen.SourceAndAngle, 500).
```

#### AC-RAS-062.3 — Non-finite angles rejected

- **Criterion:** `NaN`, `+inf` and `-inf` return `raster.invalid_angle`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.rotate_case,
        holds(raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(f64.nan(), 0)) == Err("raster.invalid_angle")
              and raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(f64.infinity(), 0)) == Err("raster.invalid_angle")
              and raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(f64.neg(f64.infinity()), 0)) == Err("raster.invalid_angle"))).
evidence := universal.
```

#### AC-RAS-062.4 — Large angles reduce exactly

- **Criterion:** The reduction of §8.3 step 1 returns, for `1e300`, `-1e300`, `360 * 2^40 + 90` and `-(360 * 2^40 + 90)`, the exact remainder (`fmod` checked against an arbitrary-precision remainder) in `[0, 360)`. The input `360 * 2^40 + 90` is an integer below `2^53`, so it is exact in f64 (`360 * 2^40 = 395 824 185 999 360` is a multiple of 360, so the remainder is 90). For `360 * 2^40 + 90` `theta` is 90, the 90-degree exact path is taken, and the result equals the 90-degree map of §8.3 with output size `h x w`. For `-(360 * 2^40 + 90)` `theta` is 270, and the result equals the 270-degree map with output size `h x w`. For `-1e300` the result is in `[0, 360)` and equals the exact remainder plus 360 when negative, rounded once.
- **Verification:** unit
- **Class:** exact

```formal
statement := (holds(raster.reduce_angle(1.0e300) == ras.exact_remainder_in_0_360(1.0e300) and 0.0 =< raster.reduce_angle(1.0e300) and raster.reduce_angle(1.0e300) < 360.0))
    & (holds(raster.reduce_angle(-1.0e300) == ras.exact_remainder_in_0_360(-1.0e300) and 0.0 =< raster.reduce_angle(-1.0e300) and raster.reduce_angle(-1.0e300) < 360.0))
    & (all(Q, ras.rotate_case,
        holds(raster.reduce_angle(395824185999450.0) == ras.exact_remainder_in_0_360(395824185999450.0) and raster.reduce_angle(395824185999450.0) == 90.0
              and raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(395824185999450.0, 0)) == Ok(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 90.0))
              and pixel_buffer.width(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 90.0)) == rect_h(Q) and pixel_buffer.height(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 90.0)) == rect_w(Q))))
    & (all(Q, ras.rotate_case,
        holds(raster.reduce_angle(-395824185999450.0) == ras.exact_remainder_in_0_360(-395824185999450.0) and raster.reduce_angle(-395824185999450.0) == 270.0
              and raster.rotate_rotsprite(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), RotateSpec(-395824185999450.0, 0)) == Ok(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 270.0))
              and pixel_buffer.width(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 270.0)) == rect_h(Q) and pixel_buffer.height(raster.rotate_exact_map(source(Q), RasterRect(rect_x(Q), rect_y(Q), rect_w(Q), rect_h(Q)), 270.0)) == rect_w(Q)))).
evidence := [concrete, concrete, universal, universal].
```

#### AC-RAS-062.5 — Similarity setting

- **Criterion:** For 500 random blocks and `RotateSpec::SIMILARITY_DEFAULT`, the vote equals the exact-equality vote. For each `T` in `{1, 8, 32}` the vote equals the score rule of §8.3 step 5 evaluated directly (candidate score is the count of block pixels within `d <= T`), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, ras.vote_block,
        holds(raster.vote_winner(B, limit.rotate_similarity_default) == raster.vote_exact_equality(B))
        & all(T, int,
            holds(T == 1 or T == 8 or T == 32)
            => holds(raster.vote_winner(B, T) == raster.vote_winner_reference(B, T)))).
evidence := sampled(gen.VoteBlock, 500).
```

## Provides / depends

See `_interfaces.md`. The transforms are called by ASE's transform commands and by EXP for sprite-sheet scaling.

## References

- Andrea Mazzoleni, Scale2x and Scale3x algorithm, https://www.scale2x.it/algorithm (rules quoted in §8.2, read 2026-12-07).
- RotSprite, Xenowhirl's method, as described in the Sonic Retro wiki https://info.sonicretro.org/RotSprite and the community write-up
  https://community.pixel-editor.org/t/improvements-to-rotsprite/3613/4 (background; the parameters of §8.3 are Eidovra's decisions in ADR-0359).
- pixel editor documentation, https://www.pixel-editor.org/docs/ (no RotSprite parameters are stated in the pages reached in this pass).
- IEEE 754-2019, §5.1 (remainder operations are exact), for `fmod` in §8.3 step 1.
- ADR-0008, ADR-0359 in `spec/decisions/`.
