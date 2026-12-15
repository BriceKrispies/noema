# Resampling for transforms: Nearest and RotSprite

Owner: PXL (Part B). This file defines how a transform of `transform.md` §4 reads its source pixels. The RotSprite
algorithm itself is owned by RAS (`raster/scaling-rotation.md`, consumed; `_interfaces.md`). Part B decides which
method applies to which operation, the region RotSprite works on, and the limits.

## 1. Nearest

For a destination pixel centre `(X + 0.5, Y + 0.5)` mapped back to `(u, v) = M⁻¹(X + 0.5, Y + 0.5)`, the source pixel is
`(⌊u⌋, ⌊v⌋)` of the pre-transform snapshot of the cel (`transform.md` §4.2), not of the cel after its clearing step. If that pixel is outside the source region `S` the destination is transparent. No pixel values are
blended; the value is copied (exact for every colour mode, and for the one-bit mask).

Ties: a back-mapped coordinate exactly on an integer boundary (`u = k`) belongs to pixel `k` by `⌊·⌋`. This rule is
total and needs no tie-breaking. It is the same rule for content and mask, so the mask and content always agree on which
source pixel fed a destination pixel.

Cost: one matrix inverse per transform and one multiply-add pair per destination pixel.

## 2. Why Nearest is the default

Pixel art transforms with interpolation blur edges and introduce colours that are not in the palette (for Indexed
sprites a blended value would have no index). Nearest keeps every value a value that already exists. This is why
Nearest is the default for every transform (ADR-0469).

## 3. RotSprite

### 3.1 Applicability

`ResampleMethod::RotSprite` is valid for every op list (REQ-PXL-235, ADR-1208). This section defines it for a list of `Rotate` and
`Translate` only, through the RAS call; a list that contains a `Scale` or a `Skew` uses the general form of `classic-gaps/resize-rotate.md`
§3.1. For a list of `Rotate` and `Translate` the rotation angle is the sum of the `Rotate` angles, reduced to `(−π, π]` by eidovra-math.
Translations never change the sampling: the RAS output depends on the rotation angle and the source region only.
Translations move the destination box through the centre `c′ = M(c)` of §3.4, whose origin is a `⌊·⌋` of a real number, so
a fractional translation is rounded toward minus infinity by that floor and needs no refusal (AC-PXL-235.4).

### 3.2 Region and call

RotSprite is applied to the content of each cel in the scope, separately, with the source region `S` of `transform.md` §4.
RAS's RotSprite (`scaling-rotation.md` §8.3: Scale2x applied three times, nearest rotation of the enlarged buffer about
its centre, then a block vote back to the source resolution) is called with:

- the cel region of the cel (`transform.md` §4.1) as a `PixelBuffer` of the cel's mode, with origin `(0, 0)` in the call;
- the rotation angle (radians), the sum of the `Rotate` angles of the payload;
- the output: a buffer in the same mode, of the size and placement of §3.4.

The mask follows the method of the content (ADR-1208): under `RotSprite` it is put through the same pipeline as a buffer of the
values 0 and 1, with ties of the vote going to 0 (`classic-gaps/resize-rotate.md` §3.2); under `Nearest` it is the Nearest image
of §1 and `transform.md` §4.3.

### 3.3 Limits

| Limit | Value | Error |
|---|---|---|
| Source region of one cel for RotSprite, each side | at most 256 pixels: the bound is `eidovra-base::budgets::ROTSPRITE_MAX_SIDE` (`performance/budgets.md` §2, ADR-1086), which RAS `RotSpriteConfig::MAX_SOURCE_SIDE` (`raster/scaling-rotation.md` §15) aliases as `= budgets::ROTSPRITE_MAX_SIDE`, never a literal | err:transform.work_limit_exceeded |
| Source region of one cel for RotSprite, area | at most 65,536 pixels (256 × 256) | err:transform.work_limit_exceeded |
| Cels with stored pixels in one RotSprite command | at most 4 (`ROTSPRITE_MAX_CELS`) | err:transform.work_limit_exceeded |
| Destination box | as `transform.md` §4.4 | err:transform.result_too_large |

The limit is the budgets constant `eidovra-base::budgets::ROTSPRITE_MAX_SIDE` that RAS aliases for its rotation. RAS enlarges the source by 8 per axis before rotating (three Scale2x
passes, `scaling-rotation.md` §8.3), so the internal buffer is at most 2048 pixels per side. The earlier figure of 1024 × 1024
is withdrawn, because it was 16 times the RAS area limit. A cel larger than the limit is refused and is not tiled. **Execution.** `rotate_rotsprite` runs inline in the transition of
the command, called once per cel and bounded by the three named constants of this table (`ROTSPRITE_MAX_SIDE`, the area of
256 × 256 and `ROTSPRITE_MAX_CELS`). At the limits it samples at most `(8 · 363)²` canvas pixels per cel (RAS
`scaling-rotation.md` §9), so a command samples at most four times that. No job step, `JobKind` or cancellation point is
used (`transform.md` §5; ADR-1063).

### 3.4 Placement

RAS rotates a region about its own centre and returns a buffer of size `W′ × H′`, with
`W′ = ⌈w·|cos θ| + h·|sin θ|⌉` and `H′ = ⌈w·|sin θ| + h·|cos θ|⌉` (`scaling-rotation.md` §8.3 step 2), where `w × h` is the cel
region and `θ` the total rotation. Part B places that buffer so that its centre is the image of the cel region's centre:

1. `c′ = M(c)`, where `c = (x0 + w/2, y0 + h/2)` is the centre of the cel region and `M` is the full matrix of the payload
   (translations included), computed in `f64` in the order of `transform.md` §3.
2. The destination box is `W′ × H′` with origin `(⌊c′x − W′/2⌋, ⌊c′y − H′/2⌋)`, all `f64` operations with `⌊·⌋` (round toward
   minus infinity, contracts §10).
3. Destination pixels inside the canvas take the RAS output pixel at the same offset from the box origin; the rest is dropped.

This is the RotSprite destination box of `transform.md` §4.2 step 2; it replaces the corner box for RotSprite. The mask under
RotSprite is placed the same way about the centre of the mask bounds (§3.2), so content and mask of one region share a box
(ADR-1208). AC-PXL-231.3 compares a 45-degree result with this placement.

### 3.5 Determinism

RotSprite is deterministic: integer operations only, with the angle the only floating-point input, which is converted to
the rotation by the same `eidovra-math` sine and cosine on every platform (contracts §10.3, ADR-0008).

## 4. Choice table

| Operations in the payload | `method` | Content sampling | Mask sampling |
|---|---|---|---|
| Any, including scale and skew | `Nearest` | Nearest | Nearest |
| Rotate and Translate only | `RotSprite` | RotSprite (RAS call, §3.2 to §3.4) | RotSprite (the same call on the mask as a 0 and 1 buffer) |
| Any containing Scale or Skew | `RotSprite` | general form (`classic-gaps/resize-rotate.md` §3.1) | general form on the mask |

## 5. Invariants

- Nearest output values are a subset of the input values of the same mode (no new colour, no new index).
- For `Rotate{0}` with `RotSprite`, the output equals the Nearest output with `Rotate{0}` (AC in `transform.md`
  edge-case table).

## 6. Testing

Golden images of Nearest are part of TEST-PXL-215 (`transform.md` §8). RotSprite is tested against RAS's own RotSprite
golden suite for the same source and angle; Part B adds only the region, placement and mask rules of §3.2 to §3.4 and the general form of `classic-gaps/resize-rotate.md` §3.

## 7. References

- RotSprite as defined by RAS (`raster/scaling-rotation.md`, section 8.3): the algorithm family is the one pixel editor
  documents as RotSprite on pixel-editor.org/docs/rotate/ ("widely accepted" per that page; the algorithm is not described
  there, so the RAS definition is the specification).
- pixel editor documentation for transform options: https://www.pixel-editor.org/docs/rotate/ (Fast Rotation and RotSprite are
  named; no parameters are given).
