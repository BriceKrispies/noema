# Classic-editing matrix, part B: selection, masks, clipboard, transform, colour and image operations

Owner: PXL (Part B). Baseline: `../baseline.md`. This matrix follows the format of `part-a.md` §1.

## 1. Format

| Column | Meaning |
|---|---|
| Feature | The feature the task requires |
| REQ | The Eidovra requirement(s) |
| cmd / qry | The command or query that carries it |
| Status | `specified`, or `deliberate-difference` followed by the ADR that records it, or `not offered` with the reason |

## 2. Matrix

| Feature | REQ | cmd / qry | Status |
|---|---|---|---|
| Sprite selection state, undoable | REQ-PXL-200 | cmd:mask.select_rect, qry:mask.get | specified (`selection/state.md` §2, ADR-0473) |
| Selection is per sprite, not per layer | REQ-PXL-200 | all `mask.*` | specified (ADR-0473) |
| Rectangular marquee | REQ-PXL-201 | cmd:mask.select_rect | specified (`selection/commands.md` §3) |
| Elliptical marquee | REQ-PXL-202, REQ-PXL-830 | cmd:mask.select_ellipse; `ToolId::EllipticalMarquee` | specified (`selection/shapes-and-wand.md` §2.2; ADR-1181) |
| Rounded rectangular marquee (corner radius, key `C`) | REQ-PXL-833 | cmd:mask.select_rounded_rect | specified (`shapes-and-wand.md` §2.4; ADR-1183) |
| Lasso (freehand) | REQ-PXL-203 | cmd:mask.select_lasso | specified (`shapes-and-wand.md` §2.3) |
| Polygonal lasso | REQ-PXL-203, REQ-PXL-830 | cmd:mask.select_polygon; `ToolId::PolygonalLasso` | specified (`shapes-and-wand.md` §2.3; ADR-1181) |
| Add, subtract, intersect modes | REQ-PXL-204 | all shape and wand commands | specified: Add Shift, Subtract Alt+Shift or secondary drag, Intersect Ctrl+Shift (and, as an Eidovra extra, Shift with the secondary button), `selection/state.md` §3.2 and `selection/drop-and-modifiers.md` §5 (REQ-PXL-860, REQ-PXL-861; ADR-1194, which supersedes ADR-0018 and so restores the modifier sentence of ADR-0473 item 2) |
| Magic wand: tolerance | REQ-PXL-205 | cmd:mask.magic_wand | specified (ADR-0476; metric from RAS `fill-and-masks.md` §8.1) |
| Magic wand: contiguous | REQ-PXL-205 | cmd:mask.magic_wand | specified (`shapes-and-wand.md` §4.2) |
| Magic wand: sample current layer or all layers | REQ-PXL-205 | cmd:mask.magic_wand | specified (`SampleSource` of Part A: Layer or VisibleComposite, `shapes-and-wand.md` §4.1) |
| Select by colour | REQ-PXL-206 | cmd:mask.select_by_color | specified (`shapes-and-wand.md` §5; equal to the wand with contiguity off, §5.2) |
| Select all | REQ-PXL-207 | cmd:mask.select_all | specified |
| Deselect | REQ-PXL-207 | cmd:mask.deselect | specified |
| Reselect | REQ-PXL-207 | cmd:mask.reselect | specified (`previous` slot, `state.md` §3.1) |
| Invert selection | REQ-PXL-207 | cmd:mask.invert | specified (ADR-0473 for the `None` and full-canvas states) |
| Modify selection: border | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475) |
| Modify selection: expand | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475; square radius) |
| Modify selection: contract | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475; outside canvas not selected) |
| Select the content of a layer (Ctrl+click) | REQ-PXL-209 | cmd:mask.select_layer_content | specified (`commands.md` §4) |
| Load and save selection as a mask channel | REQ-PXL-210 | cmd:mask.save, cmd:mask.load, cmd:mask.delete_saved | deliberate-difference ADR-0474 (16 named slots per sprite) |
| Selection origin moved (edges only) | REQ-PXL-211 | cmd:mask.move | specified |
| Selection transform | REQ-PXL-237, REQ-PXL-231 | cmd:transform.apply | specified (`transform/transform.md` §5) |
| Masks: one-bit selection, clipping of every pixel operation | REQ-PXL-212, REQ-PXL-200 | all writing commands | specified (`state.md` §3.3, INV-PXL-202) |
| Copy | REQ-PXL-220 | cmd:clipboard.copy | specified (`selection/clipboard.md` §3.1) |
| Cut | REQ-PXL-220 | cmd:clipboard.cut | specified (§3.2) |
| Copy merged | REQ-PXL-221 | cmd:clipboard.copy_merged | specified (§3.3) |
| Paste | REQ-PXL-222 | cmd:clipboard.paste | specified (§4.1; atomic) |
| Paste as new layer | REQ-PXL-223 | cmd:clipboard.paste_as_new_layer | specified (§4.2) |
| Paste as new sprite | REQ-PXL-223 | cmd:clipboard.paste_as_new_sprite | specified (§4.3; one transition with Part D's document constructor) |
| New layer from selection (cut or copy) | REQ-PXL-223 | cmd:clipboard.layer_from_selection | specified (§4.4) |
| Delete: clear the selection content | REQ-PXL-226 | cmd:image.clear | specified (`selection/commands.md` §5a; the Del key binding is in `shortcuts/index.md` §5) |
| Paste as reference layer | REQ-PXL-902 | cmd:clipboard.paste_as_reference_layer | specified (`classic-gaps/paste-reference.md` §4; ADR-1206) |
| New reference layer from a file | REQ-PXL-903 | cmd:layer.create_reference | specified (`classic-gaps/paste-reference.md` §4.2; ADR-1206) |
| Paste floating (lifted content before commit) | REQ-PXL-900, REQ-PXL-901 | cmd:clipboard.paste_begin, cmd:clipboard.paste_move, cmd:clipboard.paste_commit, cmd:clipboard.paste_cancel | specified (`classic-gaps/paste-reference.md` §2; ADR-1205) |
| System clipboard image | REQ-PXL-224 | cmd:clipboard.import_system, `Effect::Clipboard` | specified (`clipboard.md` §5) |
| Move selection content | REQ-PXL-230 | cmd:transform.move | specified (integer offsets, exact) |
| Free transform: rotate | REQ-PXL-231, REQ-PXL-232 | cmd:transform.apply | specified (`transform/transform.md` §3) |
| Free transform: scale | REQ-PXL-231 | cmd:transform.apply | specified (`transform.md` §3; Nearest or RotSprite, ADR-1208) |
| Free transform: skew | REQ-PXL-231 | cmd:transform.apply | specified (ADR-0469; tangent limit 16) |
| Pivot: default at centre, movable | REQ-PXL-232 | cmd:transform.apply | specified (`transform.md` §3; the boundary places the pivot) |
| Rotate 90 and 180 | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (`transform.md` §5, exact integer mapping) |
| Rotate 270 | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (ADR-0469) |
| Flip horizontal and vertical, target sprite or mask | REQ-PXL-233 | cmd:transform.flip | specified (`transform.md` §5; default keys Shift+H for axis Horizontal and Shift+V for axis Vertical, as `shortcuts/index.md` §5) |
| Canvas rotation (sprite target) | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (`transform.md` §5, canvas dimensions swap) |
| Nearest-neighbour sampling | REQ-PXL-235 | cmd:transform.apply | specified (`transform/resampling.md` §1) |
| RotSprite rotation | REQ-PXL-235, REQ-PXL-906 | cmd:transform.apply | specified (`transform/resampling.md` §3; every operation list and the mask, `classic-gaps/resize-rotate.md` §3; ADR-1208) |
| Selection rotation algorithm Fast or RotSprite | REQ-PXL-906 | cmd:transform.apply | specified (preference `selection.rotation_algorithm`; ADR-1208) |
| Transform preview | REQ-PXL-236 | qry:transform.preview | specified (INV-PXL-205) |
| Colour replacement with tolerance | REQ-PXL-240 | cmd:image.replace_color | specified (`color-image/convert-replace.md` §2; ADR-0476) |
| Colour mode conversion: RGB, Grayscale, Indexed | REQ-PXL-241 | cmd:image.convert_mode | specified (`convert-replace.md` §3; tilesets refused, §3.4) |
| Colour mode conversion: dithering | REQ-PXL-241 | cmd:image.convert_mode | specified (RAS `dithering.md` through `ConvertOptions`; ADR-0478 for the default) |
| Colour quantisation: octree | REQ-PXL-242 | cmd:image.quantize | specified (`convert-replace.md` §4.2; Gervautz and Purgathofer) |
| Colour quantisation: rgb5a3 | REQ-PXL-242 | cmd:image.quantize | specified (`convert-replace.md` §4.3, defined by Eidovra; ADR-0478) |
| Colour quantisation: default | REQ-PXL-242 | cmd:image.quantize | deliberate-difference ADR-0478 (default is octree) |
| Colour quantisation: useRange (replace only a range) | REQ-PXL-909 | cmd:image.quantize | specified (field `replace`, `classic-gaps/filters-indexed.md` §4; ADR-1210) |
| Palette editing that acts on pixels (remove, move, sort, resize) | REQ-PXL-243 | RAS `palette.*` commands | specified (`convert-replace.md` §6; RAS `palette.md` §8.4) |
| Indexed colour operations: no blended index | REQ-PXL-244 | all Part B writes | specified (`convert-replace.md` §7, INV-PXL-207) |
| Adjustments on Indexed sprites | REQ-PXL-261, REQ-PXL-910, REQ-PXL-911 | cmd:image.brightness_contrast, cmd:image.hue_saturation, cmd:image.color_curve, cmd:image.invert | specified (palette form without a selection, pixel form through the palette colour, index channel; `classic-gaps/filters-indexed.md` §3; ADR-1211) |
| Brightness and contrast | REQ-PXL-245 | cmd:image.brightness_contrast | specified (`color-image/adjustments.md` §4; formula is Eidovra's) |
| Hue and saturation | REQ-PXL-246 | cmd:image.hue_saturation | specified (`adjustments.md` §5; absolute amounts) |
| Color Curve | REQ-PXL-247 | cmd:image.color_curve | specified (`adjustments.md` §6; monotone cubic) |
| Invert | REQ-PXL-248 | cmd:image.invert | specified (`adjustments.md` §7) |
| Outline effect | REQ-PXL-249 | cmd:image.outline | specified (`filters.md` §2; neighbourhoods Eidovra's) |
| Convolution matrix | REQ-PXL-250, REQ-PXL-907, REQ-PXL-908 | cmd:image.convolution, cmd:image.convolution_matrix, qry:image.parse_convolution_matrices | specified (five Eidovra presets, ADR-0468; user matrices, `classic-gaps/filters-indexed.md` §2, ADR-1209) |
| Despeckle | REQ-PXL-251 | cmd:image.despeckle | specified (`filters.md` §5; median) |
| Canvas size, anchor by offsets | REQ-PXL-252 | cmd:image.canvas_size (applies cmd:sprite.resize_canvas, REQ-PXL-496, with the insets of its offset) | specified (`canvas-and-size.md` §2; default `trim_outside = false`, ADR-0470; undo class Edit, "Canvas Size") |
| Sprite size: nearest | REQ-PXL-253 | cmd:image.sprite_size | specified (`canvas-and-size.md` §3.2) |
| Sprite size: bilinear | REQ-PXL-904 | cmd:image.sprite_size | specified (`classic-gaps/resize-rotate.md` §2.1; ADR-1207) |
| Sprite size: RotSprite | REQ-PXL-905 | cmd:image.sprite_size | specified (`classic-gaps/resize-rotate.md` §2.2; ADR-1207) |
| Sprite size lock ratio | REQ-PXL-253 | cmd:image.sprite_size | specified (boundary rule, §3.1) |
| Crop to selection | REQ-PXL-254 | cmd:image.crop | specified (`canvas-and-size.md` §4) |
| Trim transparent borders | REQ-PXL-255 | cmd:image.trim | specified (`canvas-and-size.md` §5; off-canvas pixels not considered, §2.0) |
| Flatten layers | REQ-PXL-256 | cmd:image.flatten | specified (`canvas-and-size.md` §6; a reference layer is refused, ADR-0461) |
| Undo of every image command | REQ-PXL-257 | all `image.*` | specified |
| Resource limits | REQ-PXL-258 | all Part B | specified (`canvas-and-size.md` §8) |
| Generated MCP tool and CLI form per command | REQ-PXL-259 | all Part B | specified |
| Determinism across platforms | REQ-PXL-260 | all Part B | specified (ADR-0008) |
