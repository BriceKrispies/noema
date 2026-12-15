# Parity gaps: Sprite Size with Bilinear and RotSprite, selection rotation with Fast or RotSprite

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-904 to REQ-PXL-906 and TEST-PXL-903 to TEST-PXL-905. Decisions: ADR-1207 (supersedes ADR-0479), ADR-1208 (supersedes ADR-0469).
The commands are `cmd:image.sprite_size` (`color-image/canvas-and-size.md` §3) and `cmd:transform.apply` (`transform/transform.md` §5); this file adds methods to them and does not restate them.

Sources, fetched 2026-12-12. https://www.pixel-editor.org/api/command/SpriteSize lists the parameter `method` with the values `nearest` (default), `bilinear` and `rotSprite`, and the parameters `width`, `height`, `scale`, `scaleX`, `scaleY` and `lockRatio`.
https://www.pixel-editor.org/docs/rotate/ names two rotation algorithms for a selection, Fast Rotation and RotSprite, says that the pivot is hidden at the centre of the selection until a rotation starts, and does not describe either
algorithm. https://www.pixel-editor.org/docs/sprite-size/ and https://www.pixel-editor.org/docs/resize/ describe neither method. The pixel editor source (`src/doc/algorithm/rotsprite.cpp`, read 2026-12-12) enlarges the source by 8 with three Scale2x passes,
maps the four corners of the whole transformation (a parallelogram, so a scale and a skew are included) through the enlarged image, and brings the result back to the destination; so RotSprite in pixel editor is not limited to a pure rotation.
Neither algorithm is defined by the pages: the definitions below are Eidovra's, in the integer pipeline of ADR-0016, and are the specification.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-904 | Sprite Size with the Bilinear method |
| Requirement | REQ-PXL-905 | Sprite Size with the RotSprite method |
| Requirement | REQ-PXL-906 | Selection rotation algorithm Fast or RotSprite, for the content and the mask, with any operation list |

The limits `limit.rotsprite_resize_src_side_max` (256, the budget `ROTSPRITE_MAX_SIDE`) and `limit.rotsprite_resize_dst_side_max` (512) are in the limits table of `color-image/canvas-and-size.md` §1, and `limit.rotsprite_dest_side_max` (512) is in the table of `transform/transform.md` §5.

## 2. Sprite Size with Bilinear (supersedes the Nearest-only rule of ADR-0479)

`type:ResizeMethod` (`canvas-and-size.md` §3.1) becomes `Nearest`, `Bilinear`, `RotSprite`; the default of the dialog and of the payload remains `Nearest`. The mapped rectangle of each cel, the clip to the canvas (§2.0 there), the deletion of a cel whose mapped
rectangle is empty and the authored-pixel budget are those of `canvas-and-size.md` §3.2 for every method; only the destination pixel values differ. In the following, a cel has a source image of size `w × h`
(the clipped cel of §3.2) and a destination size `w' × h'`.

### 2.1 Bilinear, exact in integers

For destination column `X'` (`0 ≤ X' < w'`), the source position in source-pixel units is `u = ((2X' + 1) · w) / (2w') − 1/2`, written as the exact fraction `Nx / Dx` with

```
Dx = 2 · w'
Nx = (2X' + 1) · w − w'                       (may be negative)
Ncx = clamp(Nx, 0, (w − 1) · Dx)
x0 = floor(Ncx / Dx)   fx = Ncx − x0 · Dx      (0 ≤ fx < Dx)
x1 = min(x0 + 1, w − 1)
```

and the same for rows with `h`, `h'`, `Dy = 2 · h'`, giving `y0`, `y1`, `fy`. The four source pixels are `p00 = (x0, y0)`, `p10 = (x1, y0)`, `p01 = (x0, y1)`, `p11 = (x1, y1)`. Their integer weights are

```
W00 = (Dx − fx) · (Dy − fy)    W10 = fx · (Dy − fy)    W01 = (Dx − fx) · fy    W11 = fx · fy      (sum = Dx · Dy = Den)
```

All arithmetic is on non-negative integers in `u64`; every product is below `2^53` (the largest is `255 · 255 · Den` with `Den ≤ 4 · 65535²`), and `/` is truncating division. Division with rounding is `rdiv(n, d) = (2n + d) / (2d)` (round half up).

- **Rgba.** With `A = Σ W · alpha` and `C_c = Σ W · alpha · c` over the four pixels, for each colour channel `c`: `out_alpha = rdiv(A, Den)`, and `out_c = rdiv(C_c, A)` when `A > 0`, else `0`. Colour is weighted by alpha so that a transparent pixel
  adds no colour (no dark fringe). `out_alpha = 0` gives colour `(0, 0, 0)`, the canonical transparent value (`colour-modes.md` §8.1).
- **Grayscale.** The same rule with the one value channel.
- **Indexed.** Each source index is read as its palette colour (the transparent index as alpha 0), the Rgba rule gives a colour and an alpha, and the result is the index of RAS's nearest-colour rule (`raster/colour-modes.md` §8.5: alpha below 128 maps to the transparent index, otherwise the nearest
  palette entry by the integer Q12 OKLab distance, ties to the lowest index). So an Indexed result holds only indices of the sprite's palette (INV-PXL-207 holds), and a result of Bilinear on Indexed content may contain an index that the source did not use.

When `w' = w` and `h' = h` every `fx` and `fy` is 0 and the result is the source, for every mode (AC-PXL-904.2). The mask is resized by Nearest for every method (ADR-1207 item 4): it holds one bit, and the pixel editor pages do not say otherwise.

```noema image.bilinear_axis
def image.bilinear_num :: i64 -> i64 -> i64 -> i64.
image.bilinear_num(Dst, Src, DstLen) := (2 * Dst + 1) * Src - DstLen.

def image.bilinear_frac :: u64 -> u64 -> u64 -> u64.
image.bilinear_frac(Ncx, Dx, X0) := Ncx - X0 * Dx.

def image.rdiv :: u64 -> u64 -> u64.
image.rdiv(N, D) := (2 * N + D) / (2 * D).
```

`image.bilinear_num` is `Nx` before the clamp (it is negative for the first destination pixels of an enlargement, and the clamp then gives `Ncx = 0`); `image.bilinear_frac` is `fx` and `image.rdiv` the rounding division.

### 2.2 RotSprite for scaling

For each cel, in this order, with the RAS functions of `raster/scaling-rotation.md`:

1. `U = scale2x` applied `SCALE2X_PASSES` (3) times to the source image (RAS §8.2); `U` has size `8w × 8h`.
2. `C` is `scale_nearest(U, (8w', 8h'))` (RAS §8.1): `C(X, Y) = U(⌊((2X + 1) · w) / (2w')⌋, ⌊((2Y + 1) · h) / (2h')⌋)`.
3. The result pixel `(x, y)` is the vote over the 8 by 8 block of `C` at `(8x .. 8x + 7, 8y .. 8y + 7)` by the rule of RAS §8.3 step 5 with `similarity` 0: the candidates are the distinct values of the block (the transparent value counts as a value), the score of a candidate is its
   number of occurrences, ties go to the lowest value in the order of `colour-modes.md` §8.8 (the lowest index for Indexed).

Indexed content stays indices: Scale2x and the vote only copy values of the source, so a result holds only indices of the source (REQ-PXL-244 as for Nearest). RAS exports `scale2x` and `scale_nearest` but the vote only inside `rotate_rotsprite`; Part B states the vote by reference to RAS §8.3 step 5 and
requests that RAS export it as `vote_blocks(buf, block = 8, similarity)`; until it does the reference implementation of AC-PXL-905.1 is the three steps above.

Limits (checked before any pixel is read, error `err:image.work_limit_exceeded` and no change): every cel's source side is at most `limit.rotsprite_resize_src_side_max`; every cel's destination side is at most `limit.rotsprite_resize_dst_side_max`; and the sum of `w' · h'` over the cels of the
command is at most `limit.image_work_per_cel_max`. The command runs inline in the transition, as every command of Part B (ADR-1063); the work is at most `64 · limit.image_work_per_cel_max` block samples.

## 3. Selection rotation algorithm: Fast or RotSprite (supersedes items 3 and 4 of ADR-0469 for the method, and the mask rule of item 3)

**Setting.** The rotation algorithm is the user choice "Fast Rotation or RotSprite" of the pixel editor's context bar for the selection tools. In Eidovra it is the preference `selection.rotation_algorithm` (enum `fast`, `rotsprite`, default `fast`; `classic/part-d-preferences.md` §1.7), stored by the UI like the other
`selection.*` keys. The boundary maps `fast` to `ResampleMethod::Nearest` and `rotsprite` to `ResampleMethod::RotSprite` in the `method` field of `cmd:transform.apply` and `qry:transform.preview`; the core has no state for the setting. The preference `selection.rotsprite_right_angles` (RotSprite also for multiples of 90 degrees) is read by the
boundary the same way: when it is off and the total rotation is a multiple of 90 degrees, the boundary sends `Nearest`.

**What changes in the core.** (1) `RotSprite` is valid for every operation list (`Rotate`, `Translate`, `Scale`, `Skew`), as the pixel editor's RotSprite handles the whole parallelogram; the error code `transform.not_pure_rotation` is retired. (2) The mask is transformed by the same method as the content, not always by Nearest. (3) RotSprite
has a general-matrix form (§3.1) for lists that contain a `Scale` or a `Skew`. A list of `Rotate` and `Translate` only keeps the RAS call and the placement of `transform/resampling.md` §3.2 to §3.4.

### 3.1 RotSprite of a general matrix

For the cel region of a cel (or, for the mask, the bounds of the mask) of size `w × h` at canvas position `(x0, y0)`, the matrix `M` of `transform.md` §3 and the destination box `[X0, X1) × [Y0, Y1)` of `transform.md` §4.2 step 2 (size `W' × H'`):

1. `U = scale2x` applied three times to the source (RAS §8.2), size `8w × 8h`.
2. The canvas `C` has size `8W' × 8H'`. For `(X, Y)` in `C`, the canvas point is `p = (X0 + (X + 0.5) / 8, Y0 + (Y + 0.5) / 8)` (exact in `f64`: the division is by a power of two), the source point is `q = M⁻¹(p) − (x0, y0)`, in `f64` in the order of `transform.md` §3, and
   `C(X, Y) = U(⌊8 · q_x⌋, ⌊8 · q_y⌋)` when `0 ≤ ⌊8 · q_x⌋ < 8w` and `0 ≤ ⌊8 · q_y⌋ < 8h`, otherwise the transparent value (the value 0 for the mask).
3. The destination pixel `(x, y)` of the box is the vote over the 8 by 8 block of `C` as in §2.2 step 3.

Pixels of the box outside the canvas are dropped, and the cel update of `transform.md` §4.2 step 5 follows. For a list with no `Scale` or `Skew` the result of §3.1 is not used (the RAS call is), so both forms never apply to one list.

### 3.2 The mask under RotSprite

The mask is a `RasterMask` of one bit per pixel. Under `RotSprite` it is treated as a buffer of values 0 and 1 (the transparent value is 0) and put through the pipeline of the content: for a list of `Rotate` and `Translate` only, `rotate_rotsprite` of RAS about the centre of the mask bounds with the placement of `resampling.md` §3.4
(`c` the centre of the mask bounds); otherwise §3.1 over the mask bounds. The new mask is the set of destination pixels, inside the canvas, whose voted value is 1. Ties of the vote go to the lowest value, 0. The content and the mask then use the same boxes when they have the same region, which removes the
one-pixel difference at the edge that ADR-0469 allowed. An empty result is stored as `None` (`transform.md` §4.3). The mask bounds obey the same limits as a cel (§3.3).

### 3.3 Limits

A RotSprite transform is refused with `err:transform.work_limit_exceeded` and no change when a cel region or the mask bounds exceed `limit.rotsprite_side_max` (256) on a side, when more than `limit.rotsprite_cels_max` (4) cels have stored pixels, or, for the general form, when a destination box exceeds
`limit.rotsprite_dest_side_max` (512) on a side (the canvas `C` is then at most 4096 by 4096). The other limits of `transform.md` §4.4 apply first.

## 4. Requirements

### REQ-PXL-904 — Sprite Size with the Bilinear method

- **Statement:** `cmd:image.sprite_size` with `method` Bilinear gives each destination pixel the value of §2.1, in integer arithmetic, with the cel mapping of `canvas-and-size.md` §3.2; the same size returns the source; an Indexed result holds only palette indices.
- **Priority:** must

#### AC-PXL-904.1 — Bilinear equals the formula

- **Criterion:** For 500 generated cels in the three colour modes and destination sizes (1 to 600 per side), the Bilinear result equals the reference of §2.1 (the clamped position, the four integer weights, the alpha-weighted sum and the rounding division) on every pixel. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(array.all(map.values(cels(pxl.before(K))),
                C => ( option.is_some(image.bilinear_cel(pxl.before(K), C, width(command(K)), height(command(K))))
                       -> map.get(cels(pxl.after(K)), id(C)) == option.value(image.bilinear_cel(pxl.before(K), C, width(command(K)), height(command(K))))
                       ; (\+ map.has(cels(pxl.after(K)), id(C))) )))).
evidence := sampled(gen.CelBilinearCase, 500).
```

#### AC-PXL-904.2 — The same size is the identity

- **Criterion:** For 500 generated sprites in the three colour modes, `method` Bilinear with the current size returns every cel equal to its clipped source (off-canvas pixels discarded as in AC-PXL-253.2). Zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(width(command(K)) == width(size(pxl.before(K))) and height(command(K)) == height(size(pxl.before(K))) and method(command(K)) == Bilinear())
        => holds(image.discard_off_canvas(pxl.after(K)) == image.discard_off_canvas(pxl.before(K)))).
evidence := sampled(gen.SpriteWithOffCanvasPixels, 500).
```

#### AC-PXL-904.3 — No colour from transparent pixels; Indexed palette indices

- **Criterion:** For 300 generated RGBA cels that mix opaque pixels of one colour with fully transparent pixels, every output pixel with alpha above 0 has exactly that colour in each channel; for 300 generated Indexed cels, every output index is a valid index of the palette and equals the RAS nearest-colour index of the Bilinear colour of §2.1. Zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(array.all(image.output_pixels(pxl.after(K)), P => alpha(P) == 0 or colour.rgb(P) == image.single_opaque_colour(pxl.before(K)))))
    & all(K, pxl_command_case,
        holds(array.all(image.output_indices(pxl.after(K)), I => colour.index_in(pxl.after(K), I)))).
evidence := [sampled(gen.CelOneColourWithHoles, 300), sampled(gen.IndexedCelBilinear, 300)].
```

### REQ-PXL-905 — Sprite Size with the RotSprite method

- **Statement:** `cmd:image.sprite_size` with `method` RotSprite gives each destination pixel the vote of §2.2 over the nearest-scaled threefold Scale2x of the source, keeps Indexed content as source indices, and refuses what exceeds the limits of §2.2 before any change.
- **Priority:** must

#### AC-PXL-905.1 — RotSprite equals the reference pipeline

- **Criterion:** For 200 generated cels with sides 1 to 256 in the three colour modes and destination sides 1 to 512, the RotSprite result equals the reference of §2.2 (three Scale2x passes, nearest scaling to `(8w', 8h')`, the 8 by 8 block vote with ties to the lowest value) on every pixel. Zero differing pixels.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(200, "cels_side_1_to_256_destination_side_1_to_512_three_modes")].
reference := ras_composition("scale2x x3, scale_nearest to 8w' by 8h', vote_blocks(8, similarity 0)", "classic-gaps/resize-rotate.md section 2.2").
tolerance := exact.
expect := [differing_pixels == 0].
```

#### AC-PXL-905.2 — Indexed keeps source indices

- **Criterion:** For 300 generated Indexed cels, every output index of the RotSprite method is an index that occurs in the source cel (or the transparent index when the source has transparent pixels); zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(method(command(K)) == RotSprite())
        => holds(array.all(image.output_indices(pxl.after(K)),
                  I => array.any(image.scope_values(pxl.before(K), command(K)), U => U == I) or I == colour.transparent_index(pxl.before(K))))).
evidence := sampled(gen.IndexedCelRotSpriteResize, 300).
```

#### AC-PXL-905.3 — Limits

- **Criterion:** A RotSprite sprite size is refused with `err:image.work_limit_exceeded` and the state unchanged when a source cel side is 257, when a destination cel side is 513, or when the sum of destination cel areas is above 16,777,216; at 256, 512 and 16,777,216 it is accepted. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl.rotsprite_resize_limit_row,
        holds(cmd.apply(state(R), command(R)) == expected(R)
              and pxl.after(R) == pxl.expected_state(R))).
evidence := exhaustive.
```

### REQ-PXL-906 — Selection rotation algorithm Fast or RotSprite

- **Statement:** `ResampleMethod::RotSprite` is valid for every operation list; under it the content and the mask are resampled by the RotSprite rules of §3 (the RAS call for a list of rotations and translations, the general form of §3.1 otherwise); `Nearest` is the Fast Rotation; the mask uses the method of the content.
- **Priority:** must

#### AC-PXL-906.1 — General RotSprite equals the reference

- **Criterion:** For 200 generated cels with sides 1 to 256 and operation lists that contain a `Scale` or a `Skew` (scale 1/2 to 4, skew tangent up to 1, rotation any angle), the RotSprite result equals the reference of §3.1 on every pixel inside the canvas, and no list is refused with a `not_pure_rotation` code. Zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, "cels_side_1_to_256_with_scale_or_skew_ops"), method(RotSprite())].
golden := reference_implementation("classic-gaps/resize-rotate.md section 3.1", f64_same_order, eidovra_math_cos_sin).
tolerance := exact.
expect := [differing_pixels == 0, refused_lists == 0].
```

#### AC-PXL-906.2 — The mask follows the method of the content

- **Criterion:** For 200 generated masks with bounds sides 1 to 256 and a 45-degree rotation, the new mask under `RotSprite` equals the set of voted ones of §3.2, with ties to 0; under `Nearest` it equals the Nearest mask of `transform.md` §4.3. Zero differing mask pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, "masks_side_1_to_256"), ops([Rotate(math.pi / 4.0)]), method(RotSprite())].
golden := reference_implementation("classic-gaps/resize-rotate.md section 3.2", f64_same_order, eidovra_math_cos_sin).
tolerance := exact.
expect := [differing_mask_pixels == 0, nearest_mask_equals_transform_md_section_4_3 == true].
```

#### AC-PXL-906.3 — Fast is Nearest, and the limits

- **Criterion:** For 500 generated operation lists the `Nearest` result of this specification is unchanged from `transform.md` §4.2; a RotSprite transform with a mask bound side of 257, a general-form destination box side of 513, or 5 cels with stored pixels is refused with `err:transform.work_limit_exceeded` and no change; at 256, 512 and 4 it is accepted. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl.rotsprite_transform_limit_row,
        holds(cmd.apply(state(R), command(R)) == expected(R)
              and pxl.after(R) == pxl.expected_state(R))).
evidence := exhaustive.
```

## 5. Tests

### TEST-PXL-903 — Verification of Bilinear

- **Verifies:** AC-PXL-904.1, AC-PXL-904.2, AC-PXL-904.3
- **Method:** property tests against a reference implementation of §2.1 in exact integer arithmetic over generated cels in the three colour modes.

### TEST-PXL-904 — Verification of RotSprite scaling

- **Verifies:** AC-PXL-905.1, AC-PXL-905.2, AC-PXL-905.3
- **Method:** conformance with the composition of RAS `scale2x` and `scale_nearest` and the block vote; property test of the Indexed rule; table test of the limits.

### TEST-PXL-905 — Verification of selection rotation

- **Verifies:** AC-PXL-906.1, AC-PXL-906.2, AC-PXL-906.3
- **Method:** golden-image tests against reference implementations of §3.1 and §3.2 with `eidovra-math` sine and cosine; table test of the limits.

## 6. Changes to other tables, and errors

`cmd:transform.apply` and `qry:transform.preview` lose the row of the code `transform.not_pure_rotation` (`transform.md` §5; the code is removed from `selection/errors.md` §3), and their `work_limit_exceeded` row gains the mask bounds and the destination box of §3.3.
`cmd:image.sprite_size` gains no payload field: the `ResizeMethod` variants are the change. The preference row `selection.rotation_algorithm` is added to `classic/part-d-preferences.md` §1.7 (a UI-stored key). The menu row of Sprite Size gains the method choice (the row is requested from the UI owner), and the context bar of the selection tools gains the
Rotation Algorithm choice. No new error code is defined: the codes of §2.2 and §3.3 exist.
