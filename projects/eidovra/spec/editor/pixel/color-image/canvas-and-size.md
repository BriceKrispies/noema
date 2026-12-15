# Canvas size, sprite size, crop, trim, flatten; cross-cutting image rules

Owner: PXL (Part B). Namespace `image`. These commands change the sprite's canvas, its cel positions or its layer
structure. The sprite, layer, cel and frame types are Part C's (`_interfaces.md`); this file defines the arithmetic and the
rules that Part C's types must obey when these commands run. It also defines the cross-cutting requirements of every
`image.*` command (undo, limits, surfaces, determinism). Requirements REQ-PXL-252 to REQ-PXL-260, tests TEST-PXL-223 to
TEST-PXL-225, and the limits table of §8 are defined here.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-252 | Canvas size |
| Requirement | REQ-PXL-253 | Sprite size: resize with a method |
| Requirement | REQ-PXL-254 | Crop |
| Requirement | REQ-PXL-255 | Trim |
| Requirement | REQ-PXL-256 | Flatten |
| Requirement | REQ-PXL-257 | Undo of every image command is exact and one entry |
| Requirement | REQ-PXL-258 | Resource limits of image commands |
| Requirement | REQ-PXL-259 | Generated surfaces of every Part B command |
| Requirement | REQ-PXL-260 | Determinism of image commands |
| Command | cmd:image.canvas_size | Change the canvas by side offsets, with optional trimming |
| Command | cmd:image.sprite_size | Resize the sprite content |
| Command | cmd:image.crop | Set the canvas to a rectangle |
| Command | cmd:image.trim | Remove transparent borders |
| Command | cmd:image.flatten | Composite all layers into one |
| Type | type:ResizeMethod | Nearest, Bilinear or RotSprite (ADR-1207) |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.image_work_per_cel_max` | `16777216` | pixel reads and writes per cel in scope | `REQ-PXL-258` |
| `limit.rotsprite_resize_src_side_max` | `256` | pixels per source cel side of a RotSprite sprite size (the budget `ROTSPRITE_MAX_SIDE`) | `REQ-PXL-905` |
| `limit.rotsprite_resize_dst_side_max` | `512` | pixels per destination cel side of a RotSprite sprite size | `REQ-PXL-905` |

**Decision predicates of §2 to §6.** The sprite-level commands of this file take the scope `none()`. `image.target_missing(State, Document, Sprite, none())` holds when the document or the sprite named by the payload is not in the document (`err:image.target_not_found`). `image.sprite_has_tileset(State, Document, Sprite)` holds when the sprite has a tileset or a tilemap layer (§3.4). `image.sprite_has_derived(State, Document, Sprite)` holds when the sprite has a derived layer of a bound sprite (`../selection/index.md` §13). `image.sprite_has_reference(State, Document, Sprite)` holds when the sprite has an image layer with the reference flag (§6). `canvas.new_width(State, Document, Sprite, Placement)` and `canvas.new_height(State, Document, Sprite, Placement)` are the width and height of the canvas after an `Anchor` placement is converted to its insets (§2.1: `W + left + right` and `H + top + bottom`). `image.sprite_size_authored(State, Document, Sprite, Width, Height)` is the authored pixel total of the sprite after the size change, computed from the new cel sizes of §3.2 and the tile areas (`structure/sprite.md` REQ-PXL-499). `image.sprite_work(State, Document, Sprite)` is the pixel count of the sprite and `image.sprite_cel_count(State, Document, Sprite)` its number of cels (§8). `image.mask_empty(State, Document, Sprite)` holds when the pixel selection is empty. `image.rect_misses_canvas(State, Document, Sprite, Rect)` holds when `Rect` is `Some(r)` and `r` does not intersect the canvas (§4). `image.no_onscreen_opaque(State, Document, Sprite)` holds when no on-canvas pixel of any cel is non-transparent (§5). The rows follow the `Errors` line of each command.

## 2. Canvas size

### 2.0 Off-canvas cel pixels (ADR-0470)

A cel may hold pixels outside the canvas (after `canvas_size` with `trim_outside = false`). Every image command treats them
as follows, and no other rule applies:

| Command | Treatment of pixels outside the canvas |
|---|---|
| `canvas_size` | Kept when `trim_outside = false`; deleted when `true` (§2.1) |
| `sprite_size` | Discarded: each cel is clipped to the canvas before its rectangle is mapped (§3.2) |
| `crop` | Deleted, as the crop rule of §4 states |
| `trim` | Not considered: the bounds are taken over on-canvas pixels only (§5) |
| `flatten` | Not composited: the composite covers the canvas only (§6) |

Consequently `trim` and `crop` never enlarge the canvas, and `sprite_size` never reads a pixel outside the canvas.

### 2.1 Rule

Payload: `ImageCanvasSize { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement, trim_outside: bool }`.
`CanvasPlacement` is part C's type (`structure/sprite.md` §3.3) and is not redefined here. The explicit offsets of the pixel editor
API are its `Insets` form, `{ left, top, right, bottom }`. An `Anchor` placement is first converted to the insets it implies
(`structure/sprite.md` AC-PXL-496.4), so both forms reach the same step. With insets the new canvas is
`W' = W + left + right` and `H' = H + top + bottom`. Each must be in `1..=65535` and `W' · H' ≤ 16,777,216`, the area that
`cmd:sprite.resize_canvas` enforces (`structure/errors.md`, `err:sprite.invalid_size`, REQ-PXL-498), else err:image.invalid_size
or err:image.size_limit_exceeded. These checks run before any step below, so nothing changes on refusal, and the delegated
command cannot refuse on size after them. This file defines no canvas-size type: the size and the offset are the owner's
`CanvasPlacement` (`structure/sprite.md` §3.3).

**Step 1: delegated canvas change.** The position and size change is `cmd:sprite.resize_canvas` (`structure/sprite.md`, Part C),
the only command that changes the canvas size of a sprite, called with `CanvasPlacement::Insets { left, top, right, bottom }`.
It moves by the offset `(left, top)`, and nothing else moves: every cel origin, the grid origin, every guide position on its
axis, the bounds origin of every slice key and the pixel selection. Pivots and nine-slice centres are relative to their bounds
origin and do not change. Nothing is clipped and no slice key, guide or selected pixel is removed; slice bounds, guides and
selected pixels outside the new canvas are kept (`structure/sprite.md` cmd:sprite.resize_canvas, `slices.md` §5.1,
`grid-guides.md` §2.1, AC-PXL-496.2 and AC-PXL-496.5). No cel pixel changes in this step.

**Step 2: trimming (only when `trim_outside = true`).** Cel pixels outside the new canvas are deleted, and the pixel selection
is clipped to the new canvas, in the same transition, after step 1. A cel left with no stored pixel is removed by part C's cel
removal rule (`_interfaces.md` §2). With
`trim_outside = false` no pixel is deleted, and the cel pixels outside the new canvas are kept in the cel (they are simply not
visible on the canvas; §2.0). the pixel editor's API describes the same flag ("trimOutside", true deletes the pixel content outside,
pixel-editor.org/api/command/CanvasSize). The default in Eidovra is `false` (ADR-0470).

**Which value removes the selection.** Only `trim_outside = true` removes selected pixels that lie outside the new canvas; with
`false` nothing is removed. The offset step is `structure/sprite.md` §1 (cmd:sprite.resize_canvas, Semantics), which moves the
selection and clips nothing, and `structure/sprite.md` leaves the removal to this file's `trim_outside` step.

**Pixel selection.** The selection moves by the offset of step 1, like every other position. It is clipped to the new canvas
only when `trim_outside = true`, by step 2 in the same transition. With `trim_outside = false` the selection outside the new
canvas is kept, as `structure/sprite.md` AC-PXL-496.5 requires. A later pixel command clips its writes to the selection and to
the canvas (`state.md` §3.3), so the kept part outside the canvas never reaches a pixel. Slice keys and guides are never clipped
by either value (`structure/slices.md` §5.4, `structure/grid-guides.md` §2.1).

The command is refused on a sprite with a tileset or a tilemap layer (`err:image.tileset_present`, §3.4) and on a sprite with
a derived layer of a bound sprite (`err:image.derived_layer`, `selection/index.md` §13, ADR-0486), and changes nothing in either
case.

### 2.2 Command

#### cmd:image.canvas_size — Canvas size

- **Satisfies:** REQ-PXL-252, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-252, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-496
- **Effects:** none
- **Limits:** limit.sprite_dim_max, limit.sprite_area_max
- **Payload:** `ImageCanvasSize { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement, trim_outside: bool }` (above).
- **Result:** `ImageReceipt::Convert` (`ConvertReceipt`, `color-image/convert-replace.md` §5, `CommandReceipt::Image`):
  `cels_converted` (cels whose origin or pixels changed), `changed_pixels` (pixels deleted by `trim_outside`).
- **Errors:** err:image.target_not_found, err:image.invalid_size, err:image.size_limit_exceeded, err:image.tileset_present,
  err:image.derived_layer. The checks of §2.1 run first, so the codes of the delegated command (sprite.invalid_size, sprite.not_found and document.not_found) cannot arise through this command.
- **Undo:** Undo class `Edit`, named `Canvas Size`. One history entry (REQ-PXL-257) covers both steps of §2.1. Its undo
  is the undo of `cmd:sprite.resize_canvas` (`structure/sprite.md`) plus, when `trim_outside = true`, the restoration of the
  cel pixels that step 2 deleted. No other undo state is defined in this file.
- **Surfaces:** Sprite > Canvas Size (the dialog's Width and Height fields, and the anchor grid, which the boundary turns into
  the offsets of §2.1; pixel-editor.org/docs/canvas/); MCP tool `image_canvas_size`; CLI `eidovra image canvas-size`. This is the
  canvas-size command of every user surface. `cmd:sprite.resize_canvas` (MCP `sprite_resize_canvas`) is the step it delegates
  to: it has no trimming step and no menu entry of its own (`structure/sprite.md`, Surfaces).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-PXL-252` |
| 2 | `canvas.new_width(State, Document, Sprite, Placement) < 1 or canvas.new_width(State, Document, Sprite, Placement) > limit.sprite_dim_max or canvas.new_height(State, Document, Sprite, Placement) < 1 or canvas.new_height(State, Document, Sprite, Placement) > limit.sprite_dim_max` | `err:image.invalid_size` | `REQ-PXL-252` |
| 3 | `canvas.new_width(State, Document, Sprite, Placement) * canvas.new_height(State, Document, Sprite, Placement) > limit.sprite_area_max` | `err:image.size_limit_exceeded` | `REQ-PXL-258` |
| 4 | `image.sprite_has_tileset(State, Document, Sprite)` | `err:image.tileset_present` | `REQ-PXL-252` |
| 5 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-252` |
| 6 | `true` | `ok(image.canvas_size_state(State, Document, Sprite, Placement, TrimOutside), image.convert_receipt(State, Document, Sprite, Placement, TrimOutside), [])` | `REQ-PXL-252`, `REQ-PXL-257` |

## 3. Sprite size (resize)

### 3.1 Method

### type:ResizeMethod

- **Owner:** PXL

```rust
pub enum ResizeMethod { Nearest, Bilinear, RotSprite }   // Nearest is the default; Bilinear and RotSprite are defined in
                                    // classic-gaps/resize-rotate.md §2 (ADR-1207)
```

Payload: `SpriteSize { document, sprite, width: u32, height: u32, method: ResizeMethod }`. `width` and `height` are `1..=65535`,
and `width · height ≤ 16,777,216`, the canvas area limit of `cmd:sprite.resize_canvas` and of one image cel (`structure/sprite.md` REQ-PXL-498, `structure/cels.md` §11), else err:image.size_limit_exceeded (side outside `1..=65535` is err:image.invalid_size). The sprite's total authored pixels of the result must also stay at or below 67,108,864 (`structure/sprite.md` REQ-PXL-499, ADR-1055), else err:sprite.pixel_budget_exceeded; the sum is computed from the new cel sizes of §3.2 before any pixel is read, so a refusal leaves the state unchanged. An 8192 × 8192 request is therefore refused with err:image.size_limit_exceeded. The aspect-ratio lock of the dialog (the pixel editor's `lockRatio`) is a boundary rule:
the boundary computes the other dimension before sending the command.

Scale factors: `sx = width / W`, `sy = height / H` (exact rational, not rounded).

### 3.2 Nearest, per cel

For each cel, let its image rectangle in the old canvas be `[x0, x1) × [y0, y1)` after clipping to the canvas (§2.0),
with stored size `w = x1 − x0` and `h = y1 − y0`. Its mapped rectangle on the new canvas is
`[X0, X1) × [Y0, Y1)` with `X0 = ⌊x0 · width / W⌋`, `X1 = ⌊x1 · width / W⌋` (exact integer arithmetic; `x1` exclusive), and
likewise for `Y`. The new cel has origin `(X0, Y0)` and stored size `w' = X1 − X0` by `h' = Y1 − Y0`. A cel whose mapped
rectangle is empty is deleted.

For each destination column `X'` in `0..w'`, the source column in the cel image is
`u = ⌊((2X' + 1) · w) / (2 · w')⌋` (integer division of non-negative integers); rows likewise with `h` and `h'`. The
destination pixel is the source pixel `(u, v)` of the cel image. This is the sample at the destination pixel centre,
computed exactly, in cel units; the canvas size enters only through the mapped rectangle. A cel that starts away from the
canvas origin is mapped the same way (AC-PXL-253.3).

### 3.3 Bilinear and RotSprite

the pixel editor's `bilinear` and `rotSprite` sprite-size methods (pixel-editor.org/api/command/SpriteSize) are specified in
`classic-gaps/resize-rotate.md` §2 (ADR-1207), which supersedes ADR-0479. They use the cel mapping of §3.2 (the mapped rectangle, the
clip to the canvas and the deletion of an empty cel) and differ from Nearest only in the value of each destination pixel. Bilinear is
an exact integer rule (§2.1 there); RotSprite is RAS `scale2x` three times, nearest scaling to eight times the destination size and the
RAS block vote (§2.2 there), with its own limits. The method is chosen by the payload field `method`; its default is `Nearest`.

### 3.4 Constraints

- The mask is resized with the Nearest rule over the whole canvas, one bit per pixel: a destination pixel of the new mask is
  set iff the source pixel of §3.2's rule is set in the old mask (ADR-0470).
- Sprites that contain tilesets or tilemap layers are refused with err:image.tileset_present (ADR-0470). Tileset resizing
  is not specified in this part and is recorded in `selection/_interfaces.md` §5.
- A sprite with a derived layer of a bound sprite is refused with err:image.derived_layer (`selection/index.md` §13).
- Indexed sprites: Nearest and RotSprite keep indices (REQ-PXL-244), so every cel resized by them holds only indices of its source; Bilinear maps its interpolated colour to a palette index (`classic-gaps/resize-rotate.md` §2.1) and holds only indices of the palette.

### 3.5 Command

`cmd:image.sprite_size` is the owner of the resampling size change. It does not call `cmd:sprite.resize_canvas`, because that
command moves content by an offset and never resamples (`structure/sprite.md` §1); the size change here maps each cel by
§3.2 and keeps the grid origin and guides scaled by the same exact rational. Its undo restores the whole sprite (cels, mask,
canvas size, grid, guides, slices), as one history entry; it does not reuse the undo of `cmd:sprite.resize_canvas`.

#### cmd:image.sprite_size — Sprite size

- **Satisfies:** REQ-PXL-253, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-253, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-499
- **Effects:** none
- **Limits:** limit.sprite_dim_max, limit.sprite_area_max, limit.authored_pixels_max, limit.image_work_per_cel_max, limit.rotsprite_resize_src_side_max, limit.rotsprite_resize_dst_side_max
- **Payload:** `SpriteSize { document: Id<Document>, sprite: Id<Sprite>, width: u32, height: u32, method: ResizeMethod }` (above).
- **Result:** `ConvertReceipt`-shaped summary.
- **Errors:** err:image.target_not_found, err:image.invalid_size, err:image.size_limit_exceeded,
  err:sprite.pixel_budget_exceeded, err:image.tileset_present, err:image.derived_layer, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry; undo restores the whole sprite value (§3.5).
- **Surfaces:** Sprite > Sprite Size (pixel-editor.org/docs/sprite-size/ names the menu; the dialog's fields come from
  pixel-editor.org/api/command/SpriteSize: width, height, lockRatio; its method list `nearest`, `bilinear`, `rotSprite` is
  the `ResizeMethod` of §3.1, ADR-1207); MCP tool `image_sprite_size`; CLI `eidovra image resize`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-PXL-253` |
| 2 | `Width < 1 or Width > limit.sprite_dim_max or Height < 1 or Height > limit.sprite_dim_max` | `err:image.invalid_size` | `REQ-PXL-253` |
| 3 | `Width * Height > limit.sprite_area_max` | `err:image.size_limit_exceeded` | `REQ-PXL-253`, `REQ-PXL-258` |
| 4 | `image.sprite_size_authored(State, Document, Sprite, Width, Height) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499`, `REQ-PXL-258` |
| 5 | `image.sprite_has_tileset(State, Document, Sprite)` | `err:image.tileset_present` | `REQ-PXL-253` |
| 6 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-253` |
| 7 | `image.sprite_work(State, Document, Sprite) > limit.image_work_per_cel_max * image.sprite_cel_count(State, Document, Sprite) or image.rotsprite_src_side(State, Document, Sprite, Method) > limit.rotsprite_resize_src_side_max or image.rotsprite_dst_side(State, Document, Sprite, Width, Height, Method) > limit.rotsprite_resize_dst_side_max or image.rotsprite_dst_area(State, Document, Sprite, Width, Height, Method) > limit.image_work_per_cel_max` | `err:image.work_limit_exceeded` | `REQ-PXL-258`, `REQ-PXL-905` |
| 8 | `true` | `ok(image.sprite_size_state(State, Document, Sprite, Width, Height, Method), image.convert_receipt(State, Document, Sprite, Width, Height, Method), [])` | `REQ-PXL-253`, `REQ-PXL-257` |

`image.rotsprite_src_side` is the largest source cel side after the clip of §2.0, `image.rotsprite_dst_side` the largest destination cel side of §3.2, and `image.rotsprite_dst_area` the sum of the destination cel areas; each is 0 for a method other than RotSprite (`classic-gaps/resize-rotate.md` §2.2).

The nearest mapping of §3.2 is the following block; `/` is truncating division on non-negative operands (every operand is a non-negative integer, and `width`, `W`, `w'` and `h'` are at least 1).

```noema image.resize_map
def image.resize_edge :: u64 -> u64 -> u64 -> u64.
image.resize_edge(E, Old, New) := (E * New) / Old.

def image.sample_index :: u64 -> u64 -> u64 -> u64.
image.sample_index(Dst, Src, DstLen) := ((2 * Dst + 1) * Src) / (2 * DstLen).
```

`image.resize_edge(E, Old, New)` is `X0` for `E = x0` and `X1` for `E = x1` (the floor of `x · width / W`), and `image.sample_index(Dst, Src, DstLen)` is the source column `u` of destination column `Dst` (the floor of `((2 X' + 1) · w) / (2 · w')`, §3.2).

## 4. Crop

Payload: `Crop { document, sprite, rect: Option<RasterRect> }`. With `None` the rectangle is the bounds of the mask (the pixel editor's
documented behaviour: the sprite is cropped to the selection bounds, pixel-editor.org/docs/canvas/ and the API
`app.command.CropSprite` with no parameters, which uses the mask bounds). With `Some(r)` the rectangle is `r`.

- `r` must intersect the canvas (`err:image.invalid_size` otherwise). The new canvas is `R = r ∩ canvas`, and `R`'s origin
  `(R.x, R.y)` is non-negative because it lies in the canvas. Every cel origin moves by `−(R.x, R.y)`. This is the shift
  whether `r` starts before the canvas origin or not: when `r.x < 0` the shift in x is `0`, not `−r.x`, because `R.x = max(r.x, 0)`.
  The canvas change is delegated to `cmd:sprite.resize_canvas` with `CanvasPlacement::Insets { left: −R.x, top: −R.y,
  right: R.w − W + R.x, bottom: R.h − H + R.y }` (`structure/sprite.md`, the only owner of a canvas offset change). Cel pixels
  outside the new canvas are then deleted (the `trim_outside = true` rule of §2.1, step 2). Cels that become empty are deleted.
- With `None` and no mask: err:image.nothing_to_crop.
- Grid, guides, slices and the selection move with the offset `−(R.x, R.y)` as §2.1 step 1 states. Crop's own rule then clips
  the selection to `R`; that clip is part of crop, not of `cmd:sprite.resize_canvas`.
- A sprite with a derived layer of a bound sprite is refused with err:image.derived_layer.

### cmd:image.crop — Crop

- **Satisfies:** REQ-PXL-254, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-254, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260
- **Effects:** none
- **Limits:** none
- **Payload:** `Crop { document: Id<Document>, sprite: Id<Sprite>, rect: Option<RasterRect> }` (§4 rule).
- **Result:** `ConvertReceipt`-shaped summary.
- **Errors:** err:image.target_not_found, err:image.invalid_size, err:image.nothing_to_crop,
  err:image.derived_layer
- **Undo:** Undoable, one entry.
- **Surfaces:** Sprite > Crop (pixel-editor.org/docs/canvas/ describes crop as changing the canvas to the selection bounds); MCP
  tool `image_crop`; CLI `eidovra image crop`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-PXL-254` |
| 2 | `image.rect_misses_canvas(State, Document, Sprite, Rect)` | `err:image.invalid_size` | `REQ-PXL-254` |
| 3 | `Rect == None() and image.mask_empty(State, Document, Sprite)` | `err:image.nothing_to_crop` | `REQ-PXL-254` |
| 4 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-254` |
| 5 | `true` | `ok(image.crop_state(State, Document, Sprite, Rect), image.convert_receipt(State, Document, Sprite, Rect), [])` | `REQ-PXL-254`, `REQ-PXL-257` |

## 5. Trim

Payload: `Trim { document, sprite }`. The new canvas is the bounding rectangle `T` of every non-transparent pixel of every cel of
every layer that lies on the canvas (transparent is alpha 0 for RGBA and Grayscale, the transparent index for Indexed; pixels
outside the canvas are not considered, §2.0). `T` is inside the old canvas, so the canvas never grows. Cel origins move by
`−(T.x, T.y)`. Cels outside `T` are impossible by construction, because their on-canvas non-transparent pixels are inside
it; an off-canvas pixel of a cel is outside `T` and is kept in the cel, as §2.0 states. The canvas change is delegated to `cmd:sprite.resize_canvas` with
`CanvasPlacement::Insets { left: −T.x, top: −T.y, right: T.w − W + T.x, bottom: T.h − H + T.y }`; no pixel is deleted by it, because
every pixel outside `T` is an off-canvas pixel kept by §2.0. The selection moves with the origin and is then clipped to `T`
(trim's own rule). If no on-canvas pixel is non-transparent the command is `err:image.nothing_to_trim`. A sprite with a derived layer
of a bound sprite is refused with err:image.derived_layer.

### cmd:image.trim — Trim

- **Satisfies:** REQ-PXL-255, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-255, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260
- **Effects:** none
- **Limits:** none
- **Payload:** `Trim { document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `ConvertReceipt`-shaped summary.
- **Errors:** err:image.target_not_found, err:image.nothing_to_trim, err:image.derived_layer
- **Undo:** Undoable, one entry.
- **Surfaces:** Sprite > Trim (pixel-editor.org/docs/canvas/: "automatically removes transparent borders from the canvas"); MCP tool
  `image_trim`; CLI `eidovra image trim`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-PXL-255` |
| 2 | `image.no_onscreen_opaque(State, Document, Sprite)` | `err:image.nothing_to_trim` | `REQ-PXL-255` |
| 3 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-255` |
| 4 | `true` | `ok(image.trim_state(State, Document, Sprite), image.convert_receipt(State, Document, Sprite), [])` | `REQ-PXL-255`, `REQ-PXL-257` |

## 6. Flatten

Payload: `Flatten { document, sprite, visible_only: bool }`. Default `visible_only = false` (the pixel editor API default,
pixel-editor.org/api/command/FlattenLayers).

A sprite that contains a reference layer (an image layer with the reference flag, ADR-0461) is refused with
`err:image.layer_not_paintable`: a reference is not image content, and flattening would either bake it into the pixels or
delete it. The user removes or hides the reference first; the editor does not delete it silently. A sprite with a derived layer
of a bound sprite is refused with `err:image.derived_layer`, because the flattened layer would replace read-only content
(`selection/index.md` §13).

Rule, for each frame `f`:

1. The set of layers is every image layer and every group, recursively, in stacking order. With `visible_only = true`,
   hidden layers and hidden groups do not contribute to the composite; with `false` all are included regardless of
   visibility. Locked layers are always included. Hidden content that does not contribute is removed with the other layers
   (the Result counts it, below).
2. The composite is RAS `flatten` (`compositing.md` §8.5, with §8.7 for groups and §8.6 for Indexed) over the canvas.
3. Each layer's own opacity and blend mode apply (RAS); group opacity and blend apply by RAS §8.7.

Result: all layers and groups are removed and replaced by one Image layer named `Flattened`, Normal blend, opacity 255,
visible, locked = false. With `visible_only = true` the hidden layers and groups are removed with no contribution to the
composite; the receipt's `changed_pixels` counts their non-transparent on-canvas pixels, so the deletion is visible to the
caller (AC-PXL-256.2). Each frame has one cel with the composite of that frame, when the composite has a non-transparent
pixel; otherwise the frame has no cel. Tags, slices and frames are unchanged (Part C); tilemap layers are refused as for
Sprite size (`err:image.tileset_present`).

### cmd:image.flatten — Flatten

- **Satisfies:** REQ-PXL-256, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-256, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `Flatten { document: Id<Document>, sprite: Id<Sprite>, visible_only: bool }`.
- **Result:** `ConvertReceipt`-shaped summary (`cels_converted` counts the frames that received a cel; `changed_pixels` counts
  the hidden content removed by `visible_only = true`, §6).
- **Errors:** err:image.target_not_found, err:image.tileset_present, err:image.layer_not_paintable,
  err:image.derived_layer, err:image.work_limit_exceeded. The layer_not_paintable row is a reference layer that is present.
- **Undo:** Undoable, one entry; undo restores every layer, group and cel exactly.
- **Surfaces:** Layer > Flatten (the pixel editor Layers page, pixel-editor.org/docs/layers/, documents the operation); MCP tool
  `image_flatten`; CLI `eidovra image flatten`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-PXL-256` |
| 2 | `image.sprite_has_tileset(State, Document, Sprite)` | `err:image.tileset_present` | `REQ-PXL-256` |
| 3 | `image.sprite_has_reference(State, Document, Sprite)` | `err:image.layer_not_paintable` | `REQ-PXL-256` |
| 4 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-256` |
| 5 | `image.sprite_work(State, Document, Sprite) > limit.image_work_per_cel_max * image.sprite_cel_count(State, Document, Sprite)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 6 | `true` | `ok(image.flatten_state(State, Document, Sprite, VisibleOnly), image.convert_receipt(State, Document, Sprite, VisibleOnly), [])` | `REQ-PXL-256`, `REQ-PXL-257` |

## 7. Cross-cutting requirements

### REQ-PXL-252 — Canvas size

- **Statement:** Canvas size changes the canvas and moves content by `(left, top)` exactly as §2.1 states, and moves the grid,
  guides, slices and selection with it.
- **Priority:** must

#### AC-PXL-252.1 — Offsets move content exactly

- **Criterion:** For 1,000 random sprites and offsets, every pixel of every cel that stays inside the new canvas is at
  `(x + left, y + top)`, and the new canvas size equals `(W + left + right, H + top + bottom)`; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(size(pxl.after(K))
              == SpriteSize(width(size(pxl.before(K))) + left(placement(command(K))) + right(placement(command(K))),
                            height(size(pxl.before(K))) + top(placement(command(K))) + bottom(placement(command(K)))))
        & holds(array.all(image.cel_pixels_inside(pxl.before(K), left(placement(command(K))), top(placement(command(K))), size(pxl.after(K))),
                          P => array.any(image.cel_pixels_inside(pxl.after(K), 0, 0, size(pxl.after(K))), Q => Q == P)))).
evidence := sampled(gen.CanvasOffsetSprite, 1000).
```

#### AC-PXL-252.2 — Grid, guides, slices and selection move with the canvas

- **Criterion:** For 500 random sprites with a grid, guides, slices and a non-empty mask, and random offsets, the new grid origin,
  each guide position on its axis and each slice key's bounds origin equal the old value plus `(left, top)`, with no slice key or
  guide removed and none clipped; pivots and nine-slice centres are unchanged; with `trim_outside = false` the new mask equals
  the old mask shifted by `(left, top)` and is not clipped; with `trim_outside = true` the new mask equals that shifted mask
  intersected with the new canvas; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(origin(grid(pxl.after(K)))
              == Position(x(origin(grid(pxl.before(K)))) + left(placement(command(K))), y(origin(grid(pxl.before(K)))) + top(placement(command(K)))))
        & holds(array.all(map.keys(guides(pxl.before(K))),
                G => map.has(guides(pxl.after(K)), G)
                     and position(map.get(guides(pxl.after(K)), G))
                         == position(map.get(guides(pxl.before(K)), G))
                            + ( orientation(map.get(guides(pxl.before(K)), G)) == Horizontal() -> top(placement(command(K))) ; left(placement(command(K))) )))
        & holds(array.all(map.keys(slices(pxl.before(K))),
                Sl => map.has(slices(pxl.after(K)), Sl)
                      and array.all(map.keys(keys(map.get(slices(pxl.before(K)), Sl))),
                          F => map.has(keys(map.get(slices(pxl.after(K)), Sl)), F)
                               and map.get(keys(map.get(slices(pxl.after(K)), Sl)), F)
                                   == image.shift_slice_key(map.get(keys(map.get(slices(pxl.before(K)), Sl)), F), left(placement(command(K))), top(placement(command(K)))))))
        & (holds(trim_outside(command(K)) == false)
           => holds(mask(pxl.after(K)) == image.shift_mask(mask(pxl.before(K)), left(placement(command(K))), top(placement(command(K))))))
        & (holds(trim_outside(command(K)) == true)
           => holds(mask(pxl.after(K)) == image.clip_mask(image.shift_mask(mask(pxl.before(K)), left(placement(command(K))), top(placement(command(K)))), size(pxl.after(K)))))).
evidence := sampled(gen.CanvasGridGuideSliceSprite, 500).
```

### REQ-PXL-253 — Sprite size

- **Statement:** Sprite size resizes every cel by the method of §3, with the cel region mapping of §3.2.
- **Priority:** must

#### AC-PXL-253.1 — Nearest resize equals the formula

- **Criterion:** For 500 random cels and destination sizes, drawn from a fixed seed recorded in the test, the Nearest result equals
  the §3.2 formula per pixel, with the cel clipped to the canvas first; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(array.all(map.values(cels(pxl.before(K))),
                C => ( option.is_some(image.nearest_cel(pxl.before(K), C, width(command(K)), height(command(K))))
                       -> map.get(cels(pxl.after(K)), id(C)) == option.value(image.nearest_cel(pxl.before(K), C, width(command(K)), height(command(K))))
                       ; (\+ map.has(cels(pxl.after(K)), id(C))) )))).
evidence := sampled(gen.CelResizeCase, 500).
```

#### AC-PXL-253.2 — Identity size

- **Criterion:** Resizing to the current size with Nearest returns the input bit-identically for 500 random sprites, including
  sprites with off-canvas cel pixels, which are discarded by §2.0 in both; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(width(command(K)) == width(size(pxl.before(K))) and height(command(K)) == height(size(pxl.before(K))))
        => holds(image.discard_off_canvas(pxl.after(K)) == image.discard_off_canvas(pxl.before(K)))).
evidence := sampled(gen.SpriteWithOffCanvasPixels, 500).
```

#### AC-PXL-253.3 — Cel away from the origin

- **Criterion:** For 500 random sprites with cels whose origin is away from `(0, 0)`, the new origin of each cel is
  `(⌊x0 · width / W⌋, ⌊y0 · height / H⌋)` and its stored size is the difference of the mapped bounds; zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(array.all(array.map(map.values(cels(pxl.before(K))), C => (C, image.cel_canvas_rect(pxl.before(K), C))),
                P => ( map.has(cels(pxl.after(K)), id(fst(P)))
                       -> (position(map.get(cels(pxl.after(K)), id(fst(P))))
                           == Position(image.resize_edge(x(snd(P)), width(size(pxl.before(K))), width(command(K))),
                                       image.resize_edge(y(snd(P)), height(size(pxl.before(K))), height(command(K))))
                           and width(image.cel_image(map.get(cels(pxl.after(K)), id(fst(P)))))
                               == image.resize_edge(x(snd(P)) + w(snd(P)), width(size(pxl.before(K))), width(command(K)))
                                  - image.resize_edge(x(snd(P)), width(size(pxl.before(K))), width(command(K)))
                           and height(image.cel_image(map.get(cels(pxl.after(K)), id(fst(P)))))
                               == image.resize_edge(y(snd(P)) + h(snd(P)), height(size(pxl.before(K))), height(command(K)))
                                  - image.resize_edge(y(snd(P)), height(size(pxl.before(K))), height(command(K))))
                       ; true )))).
evidence := sampled(gen.SpriteCelAwayFromOrigin, 500).
```

### REQ-PXL-254 — Crop

- **Statement:** Crop sets the canvas to the rectangle and deletes content outside it.
- **Priority:** must

#### AC-PXL-254.1 — Crop keeps the rectangle

- **Criterion:** For 1,000 random sprites and rectangles intersecting the canvas, including rectangles that start at negative
  coordinates, the new canvas size equals `R = r ∩ canvas`, and every remaining pixel equals its source pixel at its position
  minus `(R.x, R.y)`; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(size(pxl.after(K))
              == SpriteSize(w(image.crop_rect(option.value(rect(command(K))), size(pxl.before(K)))),
                            h(image.crop_rect(option.value(rect(command(K))), size(pxl.before(K))))))
        & holds(array.all(image.cel_pixels_inside(pxl.before(K),
                                                  0 - x(image.crop_rect(option.value(rect(command(K))), size(pxl.before(K)))),
                                                  0 - y(image.crop_rect(option.value(rect(command(K))), size(pxl.before(K)))),
                                                  size(pxl.after(K))),
                          P => array.any(image.cel_pixels_inside(pxl.after(K), 0, 0, size(pxl.after(K))), Q => Q == P)))).
evidence := sampled(gen.CropCase, 1000).
```

### REQ-PXL-255 — Trim

- **Statement:** Trim sets the canvas to the bounds of the non-transparent content.
- **Priority:** must

#### AC-PXL-255.1 — Trim is tight

- **Criterion:** For 1,000 random sprites, the new canvas is the smallest rectangle containing every non-transparent on-canvas
  pixel, and trimming again changes nothing; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(option.is_some(image.content_bounds(pxl.before(K))))
        => (holds(size(pxl.after(K))
                  == SpriteSize(w(option.value(image.content_bounds(pxl.before(K)))), h(option.value(image.content_bounds(pxl.before(K))))))
            & holds(cmd.after(cmd.after(state(K), command(K)), command(K)) == cmd.after(state(K), command(K))))).
evidence := sampled(gen.TrimSprite, 1000).
```

#### AC-PXL-255.2 — Trim with off-canvas pixels

- **Criterion:** For 500 random sprites where a cel has non-transparent pixels outside the canvas (after `canvas_size` with
  `trim_outside = false`), the new canvas is inside the old canvas, its size is no larger than the old size in either dimension,
  and the off-canvas pixels are still present in the cel after trim; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(option.is_some(image.content_bounds(pxl.before(K))))
        => holds(0 =< x(option.value(image.content_bounds(pxl.before(K)))) and 0 =< y(option.value(image.content_bounds(pxl.before(K))))
                 and x(option.value(image.content_bounds(pxl.before(K)))) + w(option.value(image.content_bounds(pxl.before(K)))) =< width(size(pxl.before(K)))
                 and y(option.value(image.content_bounds(pxl.before(K)))) + h(option.value(image.content_bounds(pxl.before(K)))) =< height(size(pxl.before(K)))
                 and width(size(pxl.after(K))) =< width(size(pxl.before(K)))
                 and height(size(pxl.after(K))) =< height(size(pxl.before(K)))
                 and array.all(image.off_canvas_pixels(pxl.before(K)), P => array.any(image.off_canvas_pixels(pxl.after(K)), Q => Q == P)))).
evidence := sampled(gen.TrimOffCanvasSprite, 500).
```

### REQ-PXL-256 — Flatten

- **Statement:** Flatten composites each frame by §6 into one layer.
- **Priority:** must

#### AC-PXL-256.1 — Flatten equals RAS flatten

- **Criterion:** For 500 random layer stacks with groups, drawn from a fixed seed recorded in the test, the flattened cel of each
  frame equals RAS `flatten` of the same layers under the rule of §6, zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(array.all(frame_order(pxl.before(K)),
                F => image.flattened_cel_image(pxl.after(K), F)
                     == image.ras_flatten_frame(pxl.before(K), F, visible_only(command(K)))))).
evidence := sampled(gen.LayerStackWithGroups, 500).
```

#### AC-PXL-256.2 — Hidden content and reference layers

- **Criterion:** For 200 random stacks with one hidden layer: `visible_only = true` gives a composite without the hidden layer and
  a receipt whose `changed_pixels` equals its non-transparent on-canvas pixel count; `visible_only = false` includes it, with
  `changed_pixels = 0`. For 200 random stacks with a reference layer, flatten returns `err:image.layer_not_paintable` and changes
  nothing. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_layers_case,
        holds(array.all(frame_order(pxl.before(base(K))),
                F => image.flattened_cel_image(pxl.after(base(K)), F) == image.ras_flatten_frame(pxl.before(base(K)), F, true)))
        & holds(changed_pixels(image.convert_receipt(state(base(K)), document(command(base(K))), sprite(command(base(K))), true))
                == image.layer_visible_pixel_count(pxl.before(base(K)), hidden(K)))
        & holds(array.all(frame_order(pxl.before(base(K))),
                F => image.flattened_cel_image(pxl.sprite_in(cmd.after(state(base(K)), Flatten(document(command(base(K))), sprite(command(base(K))), false)), document(command(base(K))), sprite(command(base(K)))), F)
                     == image.ras_flatten_frame(pxl.before(base(K)), F, false)))
        & holds(changed_pixels(image.convert_receipt(state(base(K)), document(command(base(K))), sprite(command(base(K))), false)) == 0))
    & all(K, pxl_layers_case,
        holds(cmd.apply(state(base(K)), command(base(K))) == Err("image.layer_not_paintable")
              and cmd.after(state(base(K)), command(base(K))) == state(base(K)))).
evidence := [sampled(gen.HiddenLayerStack, 200), sampled(gen.ReferenceLayerStack, 200)].
```

### REQ-PXL-257 — Undo of image commands

- **Statement:** Every `image.*` command that changes the document is one history entry, and undo restores the sprite exactly
  (cels, mask, canvas, palette, mode, layers and groups).
- **Priority:** must

#### AC-PXL-257.1 — Undo restores the sprite

- **Criterion:** For 1,000 random image commands on random sprites, applying the command and then undoing it restores the sprite
  value (equality of the document values for the sprite) exactly; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_undo_case,
        holds(pxl.sprite_in(history.undone_state(cmd.after(state(base(K)), command(base(K))), actor(K), document(command(base(K)))), document(command(base(K))), sprite(command(base(K))))
              == pxl.before(base(K)))).
evidence := sampled(gen.ImageCommandCase, 1000).
```

### REQ-PXL-258 — Resource limits

- **Statement:** Image commands enforce the limits of §8 before computing, and return the codes of `errors.md`.
- **Priority:** must

#### AC-PXL-258.1 — Limits reject before work

- **Criterion:** For 200 random oversized requests (canvas area above 16,777,216 for `canvas_size` or for `sprite_size`; a `sprite_size` whose result has more than 67,108,864 authored pixels in total; work above 16,777,216 × cel count), the command
  returns the limit error (err:image.size_limit_exceeded for the area, err:sprite.pixel_budget_exceeded for the total, err:image.work_limit_exceeded for the work) and the state is unchanged; the check is made before any pixel is read, verified by instrumentation of
  the pixel reader (zero reads).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(image.request_area(state(K), command(K)) > limit.sprite_area_max)
         => holds(cmd.apply(state(K), command(K)) == Err("image.size_limit_exceeded") and image.pixel_reads(state(K), command(K)) == 0))
        & (holds(image.authored_pixels(state(K), command(K)) > limit.authored_pixels_max)
           => holds(cmd.apply(state(K), command(K)) == Err("sprite.pixel_budget_exceeded") and image.pixel_reads(state(K), command(K)) == 0))
        & (holds(image.request_work(state(K), command(K)) > limit.image_work_per_cel_max * image.request_cels(state(K), command(K)))
           => holds(cmd.apply(state(K), command(K)) == Err("image.work_limit_exceeded") and image.pixel_reads(state(K), command(K)) == 0))).
evidence := sampled(gen.OversizedRequest, 200).
```

### REQ-PXL-259 — Generated surfaces

- **Statement:** Every Part B command is exposed through a generated MCP tool and a generated CLI form (ADR-0010), and its
  `Surfaces` field names each.
- **Priority:** must

#### AC-PXL-259.1 — Registry match

- **Criterion:** For every `cmd:` identifier of Part B, the generated MCP tool list and CLI command list contain exactly one entry
  for it; zero missing and zero extra entries.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_registry(part_b)].
do := [list_mcp_tools(), list_cli_commands()].
expect := [mcp_entries_per_command == 1, cli_entries_per_command == 1, missing_entries == 0, extra_entries == 0].
```

### REQ-PXL-260 — Determinism

- **Statement:** Every Part B command produces bit-identical results on every supported platform (ADR-0008).
- **Priority:** must

#### AC-PXL-260.1 — Cross-platform golden

- **Criterion:** The golden suite of 50 random Part B commands per family (selection, transform, colour, image) produces identical
  result hashes on the three platform targets; zero differing hashes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("part_b_random_commands", per_family(50), families([selection, transform, colour, image]))].
do := [run(platform_target(1)), run(platform_target(2)), run(platform_target(3))].
golden := result_hashes(platform_target(1)).
tolerance := exact.
expect := [result_hashes(platform_target(2)) == result_hashes(platform_target(1)), result_hashes(platform_target(3)) == result_hashes(platform_target(1))].
```

## 8. Limits and bounded inline work

Part B's commands run inside `transition` as pure work whose bound is a named constant (contracts §14; ADR-1063 and ADR-0471,
`rulings-r1` R2.8). Each bound below is checked from the payload and the cel dimensions before any pixel is read or written.

| Limit | Named constant | Value | Error |
|---|---|---|---|
| Canvas side | `MAX_CANVAS_SIDE` | 1 to 65535 | err:image.invalid_size |
| Canvas area, `canvas_size` (§2.1) | `MAX_CANVAS_AREA` | 16,777,216 (the limit of `cmd:sprite.resize_canvas`) | err:image.size_limit_exceeded |
| Canvas area, `sprite_size` (§3.1) | `MAX_CANVAS_AREA` | 16,777,216 (the same limit as `canvas_size`) | err:image.size_limit_exceeded |
| Authored pixels of the sprite after `sprite_size` (§3.1) | `structure/sprite.md` REQ-PXL-499 | 67,108,864 in total | err:sprite.pixel_budget_exceeded |
| Work per command, pixel reads and writes | `MAX_COMMAND_WORK` | 16,777,216 × number of cels in scope | err:image.work_limit_exceeded |
| Transform destination side | `MAX_DEST_SIDE` | 8192 | err:transform.result_too_large (`../transform/transform.md`) |
| Scope cels | `MAX_SCOPE_CELS` | 10,000 | err:mask.work_limit_exceeded (`../selection/state.md` §4) |

## 9. Testing requirements

### TEST-PXL-223 — Verification of AC-PXL-252.1, AC-PXL-252.2, AC-PXL-254.1, AC-PXL-255.1

- **Verifies:** AC-PXL-252.1, AC-PXL-252.2, AC-PXL-254.1, AC-PXL-255.1, AC-PXL-255.2
- **Method:** property tests of canvas offsets (with the grid, guide, slice and selection rules), crop and trim against their
  definitions.

### TEST-PXL-224 — Verification of AC-PXL-253.1, AC-PXL-253.2, AC-PXL-256.1

- **Verifies:** AC-PXL-253.1, AC-PXL-253.2, AC-PXL-253.3, AC-PXL-256.1, AC-PXL-256.2
- **Method:** property Nearest reference comparison (AC-PXL-253.1), identity size property (AC-PXL-253.2), unit test of the
  cel-origin rule (AC-PXL-253.3) and flatten comparison with RAS (AC-PXL-256.1).

### TEST-PXL-225 — Verification of AC-PXL-257.1, AC-PXL-258.1, AC-PXL-259.1, AC-PXL-260.1

- **Verifies:** AC-PXL-257.1, AC-PXL-258.1, AC-PXL-259.1, AC-PXL-260.1
- **Method:** undo property test; instrumented limit test; registry comparison; cross-platform golden suite.

## 10. Errors

Codes are in `../selection/errors.md`.

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlLayersCase

- **Owner:** PXL

```rust
/// A command applied to a sprite that has a hidden layer and a reference layer: the shared case of the layer-scope criteria (AC-PXL-212.1, AC-PXL-212.2, AC-PXL-256.2).
pub struct PxlLayersCase {
    pub base: PxlBaseCase,
    pub hidden: Id<Layer>,
    pub reference: Id<Layer>,
}
```

### type:PxlUndoCase

- **Owner:** PXL

```rust
/// A command applied to a sprite, and the actor that undoes it (AC-PXL-257.1).
pub struct PxlUndoCase {
    pub actor: ActorId,
    pub base: PxlBaseCase,
}
```
