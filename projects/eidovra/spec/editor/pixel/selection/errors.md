# Error codes of the selection, clipboard, transform and image commands (part B)

Owner: PXL (Part B). Namespaces `mask`, `clipboard`, `transform`, `image` (contracts §9.1). Each code is defined by a table
row whose first cell is the identifier in backticks (`identifiers.md` §3.2). A command lists the codes it can return in its
`Errors` field. Errors are values: an error leaves the state unchanged (contracts §4, §16). The `details` payload of each
code is the typed variant of the owner's error enum; the code string is the stable identifier.

Codes in the `colour` spelling are not used: the identifiers follow Part A's `color` namespace spelling (`color.*`).

## 1. mask

| Code | Meaning | Returned by |
|---|---|---|
| `err:mask.target_not_found` | The sprite, layer, frame or a cel named in the payload does not exist, or the `sprite` of a `CelTarget` (or of an entry of `OpScope::Cels`) differs from the payload sprite. | every `mask.*` command, `qry:mask.get` |
| `err:mask.invalid_rect` | A rectangle has a zero width or height, or its end coordinates are outside the `i64`-checked coordinate range. | `mask.select_rect`, `mask.select_ellipse` |
| `err:mask.invalid_point` | A point or vertex is not finite, or lies outside `[-65536, 65536]` on an axis. | `mask.select_lasso`, `mask.select_polygon` |
| `err:mask.too_many_points` | A lasso has more than 200,000 points. | `mask.select_lasso` |
| `err:mask.too_many_vertices` | A polygon has more than 10,000 vertices. | `mask.select_polygon` |
| `err:mask.degenerate_shape` | A lasso or polygon, after the snap of `shapes-and-wand.md` §2.3 step 3, has all its points on one line: every pair of edges has zero cross product in exact integer arithmetic (§2.3 step 4). A path with fewer than three distinct snapped points is degenerate. | `mask.select_lasso`, `mask.select_polygon` |
| `err:mask.seed_out_of_canvas` | The wand seed pixel is outside the canvas. | `mask.magic_wand` |
| `err:mask.invalid_tolerance` | A tolerance is outside `0..=255` (raised by the decoder, because the field is `u8`). | `mask.magic_wand`, `mask.select_by_color` |
| `err:mask.color_mode_mismatch` | A colour does not match the sprite's colour mode. | `mask.select_by_color` |
| `err:mask.palette_index_out_of_range` | An Indexed colour is not less than the palette length and is not the transparent index. | `mask.select_by_color` |
| `err:mask.empty_selection` | An operation needs a selection and there is none (modify, move edges). | `mask.modify`, `mask.move` |
| `err:mask.invalid_modify_amount` | The modify amount is outside `1..=64`. | `mask.modify` |
| `err:mask.result_out_of_range` | A move of the selection edges would leave the coordinate range. | `mask.move` |
| `err:mask.slot_out_of_range` | A saved-selection slot is outside `0..=15`. | `mask.save`, `mask.load`, `mask.delete_saved` |
| `err:mask.slot_empty` | A load or delete names an empty slot. | `mask.load`, `mask.delete_saved` |
| `err:mask.no_previous` | Reselect has no previous selection to restore. | `mask.reselect` |
| `err:mask.work_limit_exceeded` | A limit of `state.md` §4 or of `modify-and-slots.md` §2.3 would be exceeded; nothing is computed or written. | every `mask.*` command that reads pixels or builds a mask |

## 2. clipboard

| Code | Meaning | Returned by |
|---|---|---|
| `err:clipboard.empty` | Paste was requested and the clipboard holds no content. | `clipboard.paste`, `clipboard.paste_as_new_layer`, `clipboard.paste_as_new_sprite` |
| `err:clipboard.target_not_found` | The sprite, layer, frame or cel named in the payload does not exist. | `clipboard.copy`, `clipboard.cut`, `clipboard.copy_merged`, `clipboard.paste`, `clipboard.paste_as_new_layer`, `clipboard.layer_from_selection` |
| `err:clipboard.layer_locked` | The target layer is locked. | `clipboard.cut`, `clipboard.paste`, `clipboard.layer_from_selection` (when cutting) |
| `err:clipboard.layer_not_paintable` | The target layer is not an image layer, or it is an image layer with the reference flag. | `clipboard.cut`, `clipboard.paste`, `clipboard.layer_from_selection` (when cutting) |
| `err:clipboard.derived_layer` | The target layer is a derived layer of a bound sprite, which is read-only (`selection/index.md` §13, ADR-0486). Reading commands never return it. | `clipboard.cut`, `clipboard.paste`, `clipboard.layer_from_selection` (when cutting) |
| `err:clipboard.nothing_to_copy` | The copied rectangle is empty: no cel, or no pixel inside the rectangle (`clipboard.md` §3.1). | `clipboard.copy`, `clipboard.cut`, `clipboard.copy_merged`, `clipboard.layer_from_selection` |
| `err:clipboard.too_large` | The copied rectangle exceeds 8192 on a side or 16,777,216 pixels, or an imported image has `4 · width · height` above 3,145,728 bytes (`clipboard.md` §5.2, ADR-0487). A copy between 4097 and 8192 on a side is not refused: the core keeps it and does not write it to the system clipboard (`clipboard.md` §5.1, ADR-0487; the platform's `err:platform.clipboard_image_too_large` is the reason, not a command error, and no `clipboard.*` command returns it). | `clipboard.copy`, `clipboard.cut`, `clipboard.copy_merged`, `clipboard.layer_from_selection`, `clipboard.import_system` |
| `err:clipboard.offset_out_of_range` | The paste rectangle has no pixel inside the canvas. | `clipboard.paste`, `clipboard.paste_as_new_layer` |
| `err:clipboard.conversion_failed` | The clipboard could not be converted to the target mode (RAS `convert_buffer` error). | `clipboard.paste`, `clipboard.paste_as_new_layer` |
| `err:clipboard.invalid_rgba` | The byte count of an imported system image is not `4 · width · height`. | `clipboard.import_system` |

## 3. transform

| Code | Meaning | Returned by |
|---|---|---|
| `err:transform.target_not_found` | The sprite, layer, frame or cel named in the scope does not exist, or a scope entry names another sprite. | `transform.apply`, `transform.move`, `transform.flip`, `transform.rotate_quarter`, `qry:transform.preview` |
| `err:transform.layer_locked` | A layer of the scope is locked. | `transform.apply`, `transform.move`, `transform.flip`, `transform.rotate_quarter` |
| `err:transform.layer_not_paintable` | A layer of the scope is not an image layer, or is an image layer with the reference flag; for `target = Sprite` also a tilemap layer. | `transform.apply`, `transform.move`, `transform.flip`, `transform.rotate_quarter` |
| `err:transform.derived_layer` | A `Cels` scope names a derived layer of a bound sprite, or a `target = Sprite` operation runs on a sprite that has a derived layer (`selection/index.md` §13, ADR-0486). | `transform.apply`, `transform.move`, `transform.flip`, `transform.rotate_quarter` |
| `err:transform.invalid_pivot` | The pivot is not finite or is outside `[-65536, 65536]`. | `transform.apply` |
| `err:transform.invalid_matrix` | An operation parameter is not finite or is out of its range (`transform.md` §3). | `transform.apply` |
| `err:transform.scale_out_of_range` | A scale factor has absolute value outside `[1/256, 256]`. | `transform.apply` |
| `err:transform.skew_out_of_range` | A skew tangent has absolute value above 16. | `transform.apply` |
| `err:transform.translate_out_of_range` | A `Translate` operation has a finite `dx` or `dy` with absolute value above 65536, or `transform.move` has an offset above that bound (`transform/transform.md` §3). | `transform.apply`, `transform.move`, `qry:transform.preview` |
| `err:transform.too_many_ops` | More than 64 operations. | `transform.apply` |
| `err:transform.singular` | The total matrix has `|det| < 1e-12`. | `transform.apply`, `qry:transform.preview` |
| `err:transform.result_too_large` | The destination box exceeds 8192 on a side or 16,777,216 pixels, or a quarter turn would exceed that bound. | `transform.apply`, `transform.move`, `transform.rotate_quarter`, `qry:transform.preview` |
| `err:transform.work_limit_exceeded` | A limit of `resampling.md` §3.3 or `classic-gaps/resize-rotate.md` §3.3 (a RotSprite source or mask side above 256, a general-form destination box side above 512, or more than `ROTSPRITE_MAX_CELS` cels) or `selection/state.md` §4 is exceeded before any pixel is written. | `transform.apply`, `transform.move`, `transform.flip`, `transform.rotate_quarter`, `qry:transform.preview` |

## 4. image

| Code | Meaning | Returned by |
|---|---|---|
| `err:image.target_not_found` | The sprite, layer, frame or cel named in the scope or payload does not exist. | every `image.*` command |
| `err:image.layer_locked` | A layer of the scope is locked. | `image.brightness_contrast`, `image.hue_saturation`, `image.color_curve`, `image.invert`, `image.outline`, `image.convolution`, `image.despeckle`, `image.replace_color`, `image.clear` |
| `err:image.derived_layer` | A `Cels` scope names a derived layer of a bound sprite (`state.md` REQ-PXL-213; `contracts.md` §3.1), or a whole-sprite command runs on a sprite that has a derived layer. The `Sprite` scope skips such layers and counts them instead. | the writing `image.*` commands with an explicit `Cels` scope, including `image.clear`, and the whole-sprite commands `image.canvas_size`, `image.sprite_size`, `image.crop`, `image.trim`, `image.flatten`, `image.convert_mode`, `image.quantize` (`selection/index.md` §13, ADR-0486) |
| `err:image.layer_not_paintable` | A layer of the scope is a group or tilemap layer, or an image layer with the reference flag (`state.md` §2). | the same commands as `layer_locked` |
| `err:image.invalid_parameter` | A parameter is out of range: brightness or contrast outside `-100..=100`, hue outside `-180..=180`, saturation, lightness or alpha outside `-100..=100`, an empty channel set, despeckle size not odd in `3..=9`, quantisation colour count outside `1..=256`. | the adjustment, filter, replace and quantise commands |
| `err:image.invalid_curve` | A curve has fewer than 2 or more than 16 points, or its `x` values are not strictly increasing. | `image.color_curve` |
| `err:image.color_mode_mismatch` | An outline or replacement colour is not of the sprite's colour mode. | `image.outline`, `image.replace_color` |
| `err:image.index_out_of_range` | An Indexed colour or index is not less than the palette length and is not the transparent index. | `image.outline`, `image.replace_color`, `image.convert_mode` |
| `err:image.invalid_size` | A canvas or resize dimension is outside `1..=65535`, or a crop rectangle does not intersect the canvas. | `image.canvas_size`, `image.sprite_size`, `image.crop` |
| `err:image.size_limit_exceeded` | The canvas area per frame would exceed the limit of the command: 16,777,216 pixels for `image.canvas_size` and for `image.sprite_size` (the limit of `cmd:sprite.resize_canvas` and of one image cel; `color-image/canvas-and-size.md` §2.1, §3.1, §8). The total of 67,108,864 authored pixels is err:sprite.pixel_budget_exceeded (`structure/sprite.md` REQ-PXL-499). | `image.canvas_size`, `image.sprite_size`, `image.crop`, `image.trim`, `image.convert_mode` |
| `err:image.nothing_to_crop` | Crop without a rectangle and without a mask. | `image.crop` |
| `err:image.nothing_to_trim` | No pixel of any cel is non-transparent. | `image.trim` |
| `err:image.tileset_present` | The sprite has a tileset or tilemap layer, which the resize, flatten and mode-conversion rules do not cover (ADR-0470; `color-image/convert-replace.md` §3.4). | `image.sprite_size`, `image.flatten`, `image.convert_mode` |
| `err:image.work_limit_exceeded` | The work limit of `canvas-and-size.md` §8 is exceeded before any pixel is written. | every `image.*` command that reads pixels |
