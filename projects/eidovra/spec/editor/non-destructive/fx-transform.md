# FX: non-destructive transforms and cropping

Owner: EDIT. Identifiers: REQ-EDIT-130 and REQ-EDIT-131, TEST-EDIT-130 and TEST-EDIT-131, INV-EDIT-130. Decision: ADR-1354. Namespace `fx`. Placement in the evaluation order: `fx-model.md` §3 steps 2 and 3. The resampling functions are RAS's (`raster/scaling-rotation.md`: `scale_nearest`, `scale2x`, `rotate_rotsprite`); this file defines only the stored transform, its composition and its commit.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.fx_transform_translate_max` | `1048576` | pixels per axis, signed | `REQ-EDIT-130` |
| `limit.fx_transform_ratio_max` | `4096` | numerator or denominator of a scale ratio | `REQ-EDIT-130` |
| `limit.fx_transform_area_max` | `16777216` | pixels of the transformed source (4096 by 4096) | `REQ-EDIT-130` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-130 | A stored transform that is always resampled from the source and never degrades |
| Requirement | REQ-EDIT-131 | Non-destructive cropping of a layer |
| Invariant | INV-EDIT-130 | The result of a transform depends on the source and the stored parameters only |
| Command | `cmd:fx.transform_set`, `cmd:fx.transform_compose`, `cmd:fx.transform_commit`, `cmd:fx.crop_set`, `cmd:fx.crop_commit` | §4 |
| Query | `qry:fx.transform_preview`, `qry:fx.crop_outside` | §5 |

## 2. Data structures

### type:SourceTransform

- **Owner:** EDIT

The whole transform of a layer. It is a value of exact numbers; no float is accumulated across edits.

```rust
pub struct SourceTransform {
    pub translate: (i32, i32),        // whole pixels; |v| <= limit.fx_transform_translate_max
    pub scale: ((u32, u32), (u32, u32)), // ((num_x, den_x), (num_y, den_y)); each in 1..=limit.fx_transform_ratio_max, stored reduced by gcd
    pub flip_x: bool,
    pub flip_y: bool,
    pub angle: f64,                   // radians, clockwise on screen, in [0, 2*pi), quantised to ANGLE_STEP (section 3 rule 2)
    pub pivot: Pivot,                 // Centre of the source bounds, or Point(x, y) in source pixel coordinates
    pub method: ResampleMethod,
}
pub enum Pivot { Centre, Point(i32, i32) }
pub enum ResampleMethod {
    Nearest,                          // scale_nearest for scale, nearest-neighbour inverse mapping for rotation
    Scale2xThenNearest,               // scale2x steps while the scale is >= 2 on both axes, then nearest for the remainder
    RotSprite { similarity: u8 },     // rotate_rotsprite; sources with a side over 256 pixels fall back to Nearest and `qry:fx.grid_report` says so
}
```

The identity transform is `translate (0,0)`, `scale ((1,1),(1,1))`, no flips, `angle 0.0`. A layer with the identity transform stores `transform: None`; `cmd:fx.transform_set` with the identity removes the field.

## 3. Rules

1. **Resample from the source.** `transform(source, T)` is a function of the layer's source pixels at the frame and of the 6 stored values of `T` only (INV-EDIT-130). It is evaluated in one pass in this order: flips, scale to `target = (round_half_even(w * num_x / den_x), round_half_even(h * num_y / den_y))` clamped to `1..=65,535` per axis, rotation by `angle` radians about the scaled pivot, then translation. There is never an intermediate result that is stored, so changing `T` twice leaves exactly the result of changing it once to the final value.
2. **Repetition.** `cmd:fx.transform_compose` combines a delta with the stored transform by exact arithmetic on the stored values: translations add; scale ratios multiply as integer pairs, reduced by gcd, and are refused with `err:fx.transform_ratio_overflow` when a term would pass `limit.fx_transform_ratio_max`; the angles add as step counts modulo 368640 and are stored as canonical radians; flips xor. `SourceTransform.angle` is radians, clockwise on screen, and is always the **canonical radian of a whole number of steps**: the step is `ANGLE_STEP = 2*pi / 368640` (the former 1/1024 degree; `f64`, `pi` of `eidovra-math` divided by 184320.0), the step count is `k = round_half_even(angle / ANGLE_STEP)` taken modulo 368640, and the stored value is `k * ANGLE_STEP` (one `f64` multiplication), which is `0.0` exactly when `k = 0`. A value that is not equal to `canonical(round_half_even(value / ANGLE_STEP) mod 368640)` is refused with `err:fx.invalid_param`. Quantising keeps every property that integer arithmetic gave: composition adds the step counts modulo 368640 and re-derives the value, so rotating 15 degrees (`pi/12`) twenty-four times gives `0.0` exactly, and a multiple of 90 degrees is detected as `k mod 92160 == 0`, not by comparing a float. A fixed-point radian unit was rejected because `2*pi` is not a whole number of any binary or decimal radian unit, so the wrap would not be exact. This is the representation of every stored angle that the old text wrote as `angle_1024`. Rotating 15 degrees twenty-four times and rotating 360 degrees once give the same stored value `0.0` and therefore the same pixels as the source (AC-EDIT-130.1).
3. **Pixel grid.** A transform that keeps the result on the source's pixel grid (integer scale, flips, translation, rotation by a multiple of 90 degrees) is exact: the result is a permutation or replication of source pixels. Any other transform is evaluated with the method's pixel-art algorithm and reported by `qry:fx.grid_report` as `FractionalScale` or `OffGridRotation`; the report never blocks the edit.
4. **Indexed and transparency.** All methods only copy source pixels, so an indexed source gives an indexed result of the same palette; pixels with no source are the transparent index (alpha 0 in Rgba).
5. **Tilemap layers.** A transform on a Tilemap layer is refused (`err:fx.transform_unsupported`); a tile grid is not resampled.
6. **Cel positions.** The transform is applied to the cel's pixels at the cel's position; the source bounds used by `Pivot::Centre` are the bounds of the non-empty pixels of that cel (the cel's `RasterRect` after trimming), so a cel with `top-left` position moves by the translation only.
7. **Commit.** `cmd:fx.transform_commit` writes the transformed pixels into new cels at each frame (the cels' positions and sizes follow the result), clears the field, and is the only operation that discards the source; it is guarded by `confirm_lose` (derived-content.md section 6.7). `cmd:fx.bake` (`fx-bake.md`) is the non-destructive alternative that keeps the layer and writes a new one.
8. **Crop.** `CropRect` limits the layer to a rectangle of canvas coordinates after the transform: pixels outside it are hidden (never deleted); the pixels stay in the source and reappear when the crop is cleared or enlarged. `cmd:fx.crop_commit` discards them (guarded by `confirm_lose`, section 6.7). A crop of the whole sprite canvas is `cmd:image.canvas_size` with `trim_outside: false`, which keeps the outside pixels of the cels (PXL), and is not repeated here; `qry:fx.crop_outside` reports for a layer how many pixels the crop currently hides.

### type:CropRect

- **Owner:** EDIT

```rust
pub struct CropRect { pub rect: RasterRect }   // RAS half-open rectangle in canvas coordinates, non-empty, width and height <= 65,535
```

## 4. Commands

### cmd:fx.transform_set — Set the transform of a layer

- **Satisfies:** REQ-EDIT-130
- **Payload:** `FxTransformSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, transform: SourceTransform }`
- **Result:** `TransformReceipt { layer: Id<Layer>, result_bounds: RasterRect }`.
- **Errors:** err:layer.not_found, err:fx.transform_unsupported, err:fx.invalid_param, err:fx.eval_area_exceeded
- **Undo:** One entry (a drag coalesces).
- **Surfaces:** `ui:panel.fx_transform` fields and the transform handles of the viewport; MCP `fx_transform_set`; CLI `eidovra fx transform set`.

Rules: a ratio term at 0 or above the limit, an angle that is not a canonical radian in `[0, 2*pi)`, or a translation above the limit is `err:fx.invalid_param`; a result larger than `limit.fx_transform_area_max` is `err:fx.eval_area_exceeded`; the identity removes the field.

### cmd:fx.transform_compose — Compose a delta with the stored transform

- **Satisfies:** REQ-EDIT-130
- **Payload:** `FxTransformCompose { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, translate: (i32, i32), scale: ((u32, u32), (u32, u32)), flip_x: bool, flip_y: bool, angle: f64 }`
- **Result:** `TransformReceipt`.
- **Errors:** err:layer.not_found, err:fx.transform_unsupported, err:fx.invalid_param, err:fx.transform_ratio_overflow, err:fx.eval_area_exceeded
- **Undo:** One entry.
- **Surfaces:** `ui:menu.edit.transform_layer` (via the form, panel or submenu it opens) (Rotate 90, Flip, Scale 2x), keyboard nudges of the viewport; MCP `fx_transform_compose`; CLI `eidovra fx transform compose`.

### cmd:fx.transform_commit — Make the transform permanent

- **Satisfies:** REQ-EDIT-130
- **Payload:** `FxTransformCommit { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, confirm_lose: u32 }`
- **Result:** `TransformReceipt`.
- **Errors:** err:layer.not_found, err:destructive.confirm_mismatch, err:fx.no_transform
- **Undo:** One entry holding the replaced cel buffers (tiles shared); one undo step restores the removed content: the replaced cel buffers.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the cel buffers replaced by the committed transform; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.fx_transform` "Commit transform" (confirmation); MCP `fx_transform_commit`; CLI `eidovra fx transform commit`.

Rules: `confirm_lose` is the number of cel pixels that the commit replaces, as the dry run reports it.

### cmd:fx.crop_set — Set or clear the crop of a layer

- **Satisfies:** REQ-EDIT-131
- **Payload:** `FxCropSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, rect: Option<RasterRect> }`
- **Result:** `CropReceipt { layer: Id<Layer>, hidden_pixels: u64 }`.
- **Errors:** err:layer.not_found, err:fx.invalid_param
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_transform` crop fields, the crop handles of the viewport; MCP `fx_crop_set`; CLI `eidovra fx crop`.

### cmd:fx.crop_commit — Discard the hidden pixels

- **Satisfies:** REQ-EDIT-131
- **Payload:** `FxCropCommit { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, confirm_lose: u32 }`
- **Result:** `CropReceipt`.
- **Errors:** err:layer.not_found, err:destructive.confirm_mismatch, err:fx.no_crop
- **Undo:** One entry holding the discarded tiles; one undo step restores the removed content: the discarded tiles.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the tiles outside the crop; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.fx_transform` "Commit crop"; MCP `fx_crop_commit`; CLI `eidovra fx crop commit`.

Rules: `confirm_lose` is the hidden-pixel count that `qry:fx.crop_outside` reports for the layer.

## 5. Queries

### qry:fx.transform_preview — The transformed pixels without a command

- **Satisfies:** REQ-EDIT-130
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, transform: SourceTransform }`
- **Result:** `FxEvaluation` of the transform step only (`fx-model.md` §7).
- **Errors:** err:layer.not_found, err:frame.not_found, err:fx.transform_unsupported, err:fx.eval_area_exceeded

### qry:fx.crop_outside — What the crop hides

- **Satisfies:** REQ-EDIT-131
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`
- **Result:** `CropOutside { hidden_pixels: u64, frames_with_hidden: Vec<Id<Frame>> }`.
- **Errors:** err:layer.not_found

## 6. Requirements

### REQ-EDIT-130 — Transforms that never degrade
- **Statement:** A layer's transform is stored as the exact value of §2, evaluated from the source pixels in one pass (§3 rule 1), composed by exact arithmetic (rule 2), and made permanent only by `cmd:fx.transform_commit`; after any sequence of transform edits the source cels are bit-identical to before.
- **Priority:** must

#### AC-EDIT-130.1 — Repetition and return are exact
- **Criterion:** For 500 random Rgba and indexed cels, applying `cmd:fx.transform_compose` with a rotation of 15 degrees 24 times, then the same with scale 2 over 1 and then 1 over 2 repeated 5 times each, leaves a stored transform equal to the identity, `transform` absent, and the evaluated pixels equal the source pixels. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_transform_case,
        holds(fx.stored_after_repetition(C) == fx.identity_transform()) & holds(fx.evaluated_hash_after_repetition(C) == fx.source_hash(C))).
evidence := sampled(gen.FxTransformCase, 500).
```

#### AC-EDIT-130.2 — Last value only
- **Criterion:** For 500 random pairs of transforms (T1, T2), the evaluation after `transform_set(T1)` then `transform_set(T2)` equals the evaluation after `transform_set(T2)` on a fresh copy. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_transform_pair_case,
        holds(fx.evaluated_hash_two_sets(C) == fx.evaluated_hash_last_set(C))).
evidence := sampled(gen.FxTransformPairCase, 500).
```

#### AC-EDIT-130.3 — Grid-exact transforms permute source pixels; indexed stays indexed
- **Criterion:** For 300 random cels, a flip, a rotation by 90, 180 or 270 degrees and an integer scale of 1 to 8 produce a buffer whose multiset of pixel values equals the source's (scale: each value count multiplied by the number of replicated pixels), and an indexed cel's result contains only indices of the source.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_transform_case,
        holds(fx.grid_exact_value_multiset(C)) & holds(fx.indexed_values_subset(C))).
evidence := sampled(gen.FxTransformCase, 300).
```

#### AC-EDIT-130.4 — Commit and refusals
- **Criterion:** `cmd:fx.transform_commit` with a `confirm_lose` that differs from the dry-run count is `err:destructive.confirm_mismatch`; with the dry-run count the cels hold the evaluated pixels of the stored transform and the field is cleared; a ratio product over `limit.fx_transform_ratio_max` is `err:fx.transform_ratio_overflow` and changes nothing; a Tilemap layer is `err:fx.transform_unsupported`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.commit_without_flag_code() == Err("destructive.confirm_mismatch")) & holds(fx.commit_equals_evaluated())
        & holds(fx.ratio_overflow_code() == Err("fx.transform_ratio_overflow")) & holds(fx.tilemap_transform_code() == Err("fx.transform_unsupported")).
evidence := [concrete, concrete, concrete, concrete].
```

### REQ-EDIT-131 — Non-destructive cropping
- **Statement:** `CropRect` hides the pixels of a layer outside the rectangle without deleting them; clearing or enlarging the crop restores them; `qry:fx.crop_outside` reports the hidden count; only `cmd:fx.crop_commit` deletes.
- **Priority:** must

#### AC-EDIT-131.1 — Crop, restore, commit
- **Criterion:** For 300 random cels and rectangles, evaluating with a crop equals the source intersected with the rectangle; clearing the crop restores the source bit for bit; `hidden_pixels` equals the number of non-transparent source pixels outside the rectangle; commit makes the cel equal the cropped evaluation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_crop_case,
        holds(fx.cropped_hash(C) == fx.reference_cropped_hash(C)) & holds(fx.cleared_crop_hash(C) == fx.source_hash(C))
        & holds(fx.hidden_pixels(C) == fx.reference_hidden_pixels(C)) & holds(fx.committed_hash(C) == fx.cropped_hash(C))).
evidence := sampled(gen.FxCropCase, 300).
```

### INV-EDIT-130 — A transform depends on the source and its parameters only
- **Statement:** `transform(source, T)` is a function of the source pixels and `T`; no state of an earlier transform enters it.
- **Verification:** property

## Tests

### TEST-EDIT-130 — Transforms
- **Verifies:** AC-EDIT-130.1, AC-EDIT-130.2, AC-EDIT-130.3, AC-EDIT-130.4, INV-EDIT-130
- **Method:** property and unit tests.

### TEST-EDIT-131 — Crop
- **Verifies:** AC-EDIT-131.1
- **Method:** property test.

## Terms

- **Source transform** (`term:source-transform`): The stored exact parameters of a layer's non-destructive transform, always resampled from the source.

## Generated cases of the criteria

### type:EditFxTransformCase

- **Owner:** EDIT

```rust
pub struct EditFxTransformCase { pub source: PixelBuffer, pub palette: Option<Palette>, pub deltas: Vec<SourceTransform> }
```

### type:EditFxTransformPairCase

- **Owner:** EDIT

```rust
pub struct EditFxTransformPairCase { pub source: PixelBuffer, pub first: SourceTransform, pub second: SourceTransform }
```

### type:EditFxCropCase

- **Owner:** EDIT

```rust
pub struct EditFxCropCase { pub source: PixelBuffer, pub rect: RasterRect }
```
