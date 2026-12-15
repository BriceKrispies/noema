# Parity matrix, part B: selection, masks, clipboard, transform, colour and image operations

Owner: PXL (Part B). Baseline: pixel editor v1.3.18 (`../baseline.md`). This matrix follows the format of `part-a.md` §1.
The part B sources are the pixel editor pages and API pages listed in §3 (not in `baseline.md`, which is part A's file);
each is fetched and cited with its date (2026-12-07).

## 1. Format

| Column | Meaning |
|---|---|
| Feature | The pixel editor feature or the task's required feature |
| pixel editor source | A source id of §3 (`W1` to `W16`), or `silent` when the documentation does not describe the behaviour |
| REQ | The Eidovra requirement(s) |
| cmd / qry | The command or query that carries it |
| Status | `specified`, or `deliberate-difference` followed by the ADR that records it, or `not offered` with the reason |

## 2. Matrix

| Feature | pixel editor source | REQ | cmd / qry | Status |
|---|---|---|---|---|
| Sprite selection state, undoable | W1 (Select menu) | REQ-PXL-200 | cmd:mask.select_rect, qry:mask.get | specified (`selection/state.md` §2, ADR-0473) |
| Selection is per sprite, not per layer | silent | REQ-PXL-200 | all `mask.*` | specified (ADR-0473) |
| Rectangular marquee | W1 (Marquee Tool, M) | REQ-PXL-201 | cmd:mask.select_rect | specified (`selection/commands.md` §3) |
| Elliptical marquee | silent on the page; `data/gui.xml` names the tool `elliptical_marquee`, key `Shift+M` | REQ-PXL-202, REQ-PXL-830 | cmd:mask.select_ellipse; `ToolId::EllipticalMarquee` | specified (`selection/shapes-and-wand.md` §2.2; ADR-1181) |
| Rounded rectangular marquee (corner radius, key `C`) | Context Bar page; release 1.3.17-beta1 | REQ-PXL-833 | cmd:mask.select_rounded_rect | specified (`shapes-and-wand.md` §2.4; ADR-1183) |
| Lasso (freehand) | silent (W1: lasso not on the page) | REQ-PXL-203 | cmd:mask.select_lasso | specified (`shapes-and-wand.md` §2.3) |
| Polygonal lasso | silent on the page; `data/gui.xml` names the tool `polygonal_lasso`, key `Shift+Q` | REQ-PXL-203, REQ-PXL-830 | cmd:mask.select_polygon; `ToolId::PolygonalLasso` | specified (`shapes-and-wand.md` §2.3; ADR-1181) |
| Add, subtract, intersect modes | W1 (Replace, Add Shift, Subtract Alt+Shift or right drag, Intersect Ctrl+Shift) | REQ-PXL-204 | all shape and wand commands | specified: Add Shift, Subtract Alt+Shift or secondary drag, Intersect Ctrl+Shift (and, as an Eidovra extra, Shift with the secondary button), `selection/state.md` §3.2 and `selection/drop-and-modifiers.md` §5 (REQ-PXL-860, REQ-PXL-861; ADR-1194, which supersedes ADR-0018 and so restores the modifier sentence of ADR-0473 item 2) |
| Magic wand: tolerance | silent (W1 does not describe the wand) | REQ-PXL-205 | cmd:mask.magic_wand | specified (ADR-0476; metric from RAS `fill-and-masks.md` §8.1) |
| Magic wand: contiguous | silent | REQ-PXL-205 | cmd:mask.magic_wand | specified (`shapes-and-wand.md` §4.2) |
| Magic wand: sample current layer or all layers | silent (W1 names no such option) | REQ-PXL-205 | cmd:mask.magic_wand | specified (`SampleSource` of Part A: Layer or VisibleComposite, `shapes-and-wand.md` §4.1) |
| Select by colour | silent | REQ-PXL-206 | cmd:mask.select_by_color | specified (`shapes-and-wand.md` §5; equal to the wand with contiguity off, §5.2) |
| Select all | W1 (Ctrl+A) | REQ-PXL-207 | cmd:mask.select_all | specified |
| Deselect | W1 (Ctrl+D) | REQ-PXL-207 | cmd:mask.deselect | specified |
| Reselect | W1 (Ctrl+Shift+D) | REQ-PXL-207 | cmd:mask.reselect | specified (`previous` slot, `state.md` §3.1) |
| Invert selection | W1 (Ctrl+Shift+I) | REQ-PXL-207 | cmd:mask.invert | specified (ADR-0473 for the `None` and full-canvas states) |
| Modify selection: border | silent (W1 names no modify dialog) | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475) |
| Modify selection: expand | silent | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475; square radius) |
| Modify selection: contract | silent | REQ-PXL-208 | cmd:mask.modify | specified (ADR-0475; outside canvas not selected) |
| Select the content of a layer (Ctrl+click) | W1 | REQ-PXL-209 | cmd:mask.select_layer_content | specified (`commands.md` §4) |
| Load and save selection as a mask channel | silent (W1 names no saved selection) | REQ-PXL-210 | cmd:mask.save, cmd:mask.load, cmd:mask.delete_saved | deliberate-difference ADR-0474 (16 named slots per sprite) |
| Selection origin moved (edges only) | W11 (`Selection.origin`) | REQ-PXL-211 | cmd:mask.move | specified |
| Selection transform | W2 (selection handles, Ctrl+T) | REQ-PXL-237, REQ-PXL-231 | cmd:transform.apply | specified (`transform/transform.md` §5) |
| Masks: one-bit selection, clipping of every pixel operation | W1, W11 (`contains`) | REQ-PXL-212, REQ-PXL-200 | all writing commands | specified (`state.md` §3.3, INV-PXL-202) |
| Copy | W14 (Edit menu, Ctrl+C) | REQ-PXL-220 | cmd:clipboard.copy | specified (`selection/clipboard.md` §3.1) |
| Cut | W14 (Ctrl+X) | REQ-PXL-220 | cmd:clipboard.cut | specified (§3.2) |
| Copy merged | W14 (Ctrl+Shift+C) | REQ-PXL-221 | cmd:clipboard.copy_merged | specified (§3.3) |
| Paste | W14 (Ctrl+V) | REQ-PXL-222 | cmd:clipboard.paste | specified (§4.1; atomic) |
| Paste as new layer | W14 (Paste Special, Ctrl+Shift+V) | REQ-PXL-223 | cmd:clipboard.paste_as_new_layer | specified (§4.2) |
| Paste as new sprite | W14 (Paste Special) | REQ-PXL-223 | cmd:clipboard.paste_as_new_sprite | specified (§4.3; one transition with Part D's document constructor) |
| New layer from selection (cut or copy) | W10 (Ctrl+J, Ctrl+Shift+J) | REQ-PXL-223 | cmd:clipboard.layer_from_selection | specified (§4.4) |
| Delete: clear the selection content | W14 (Delete, Del) | REQ-PXL-226 | cmd:image.clear | specified (`selection/commands.md` §5a; the Del key binding is in `shortcuts/index.md` §5) |
| Paste as reference layer | W14 (Paste Special > Paste as New Reference Layer) | REQ-PXL-902 | cmd:clipboard.paste_as_reference_layer | specified (`classic-gaps/paste-reference.md` §4; ADR-1206) |
| New reference layer from a file | https://www.pixel-editor.org/docs/reference-layer/ (Layer > New > New Reference Layer from File) | REQ-PXL-903 | cmd:layer.create_reference | specified (`classic-gaps/paste-reference.md` §4.2; ADR-1206) |
| Paste floating (lifted content before commit) | silent | REQ-PXL-900, REQ-PXL-901 | cmd:clipboard.paste_begin, cmd:clipboard.paste_move, cmd:clipboard.paste_commit, cmd:clipboard.paste_cancel | specified (`classic-gaps/paste-reference.md` §2; ADR-1205) |
| System clipboard image | silent | REQ-PXL-224 | cmd:clipboard.import_system, `Effect::Clipboard` | specified (`clipboard.md` §5) |
| Move selection content | W2 (Move, Ctrl/⌘ or V in W13) | REQ-PXL-230 | cmd:transform.move | specified (integer offsets, exact) |
| Free transform: rotate | W2, W3 (handles; rotate about the pivot) | REQ-PXL-231, REQ-PXL-232 | cmd:transform.apply | specified (`transform/transform.md` §3) |
| Free transform: scale | W2 (handles) | REQ-PXL-231 | cmd:transform.apply | specified (`transform.md` §3; Nearest or RotSprite, ADR-1208) |
| Free transform: skew | silent (W2 names no skew) | REQ-PXL-231 | cmd:transform.apply | specified (ADR-0469; tangent limit 16) |
| Pivot: default at centre, movable | W3 (pivot at the centre of the selection; the context bar and mouse change it) | REQ-PXL-232 | cmd:transform.apply | specified (`transform.md` §3; the boundary places the pivot) |
| Rotate 90 and 180 | W3 (Edit > Rotate) | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (`transform.md` §5, exact integer mapping) |
| Rotate 270 | silent | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (ADR-0469) |
| Flip horizontal and vertical, target sprite or mask | W2, W15 (API Flip: `target` "sprite" or "mask"; `orientation`), W17 (pixel-editor.org/docs/flip/: Shift+H and Shift+V) | REQ-PXL-233 | cmd:transform.flip | specified (`transform.md` §5; default keys Shift+H for axis Horizontal and Shift+V for axis Vertical, as `shortcuts/index.md` §5) |
| Canvas rotation (sprite target) | W4 (canvas rotation through the Sprite menu) | REQ-PXL-234 | cmd:transform.rotate_quarter | specified (`transform.md` §5, canvas dimensions swap) |
| Nearest-neighbour sampling | silent (W3 names Fast Rotation) | REQ-PXL-235 | cmd:transform.apply | specified (`transform/resampling.md` §1) |
| RotSprite rotation | W3 | REQ-PXL-235, REQ-PXL-906 | cmd:transform.apply | specified (`transform/resampling.md` §3; every operation list and the mask, `classic-gaps/resize-rotate.md` §3; ADR-1208) |
| Selection rotation algorithm Fast or RotSprite | W3 (context bar) | REQ-PXL-906 | cmd:transform.apply | specified (preference `selection.rotation_algorithm`; ADR-1208) |
| Transform preview | silent | REQ-PXL-236 | qry:transform.preview | specified (INV-PXL-205) |
| Colour replacement with tolerance | W12 (ReplaceColor: from, to, tolerance, channels) | REQ-PXL-240 | cmd:image.replace_color | specified (`color-image/convert-replace.md` §2; ADR-0476) |
| Colour mode conversion: RGB, Grayscale, Indexed | W9 (Color Mode page: three modes) | REQ-PXL-241 | cmd:image.convert_mode | specified (`convert-replace.md` §3; tilesets refused, §3.4) |
| Colour mode conversion: dithering | W12 (ChangePixelFormat: `dithering` ordered, error diffusion) | REQ-PXL-241 | cmd:image.convert_mode | specified (RAS `dithering.md` through `ConvertOptions`; ADR-0478 for the default) |
| Colour quantisation: octree | W12 (ColorQuantization, `algorithm` "octree") | REQ-PXL-242 | cmd:image.quantize | specified (`convert-replace.md` §4.2; Gervautz and Purgathofer) |
| Colour quantisation: rgb5a3 | W12 (`algorithm` "rgb5a3") | REQ-PXL-242 | cmd:image.quantize | specified (`convert-replace.md` §4.3, defined by Eidovra; ADR-0478) |
| Colour quantisation: default | W12 (`algorithm` "default") | REQ-PXL-242 | cmd:image.quantize | deliberate-difference ADR-0478 (default is octree) |
| Colour quantisation: useRange (replace only a range) | W12 (`useRange`) | REQ-PXL-909 | cmd:image.quantize | specified (field `replace`, `classic-gaps/filters-indexed.md` §4; ADR-1210) |
| Palette editing that acts on pixels (remove, move, sort, resize) | W9 (palette in Indexed mode) | REQ-PXL-243 | RAS `palette.*` commands | specified (`convert-replace.md` §6; RAS `palette.md` §8.4) |
| Indexed colour operations: no blended index | W9 (indexed mode rules) | REQ-PXL-244 | all Part B writes | specified (`convert-replace.md` §7, INV-PXL-207) |
| Adjustments on Indexed sprites | silent (W7 lists none; the pixel editor source has an indexed path for every filter) | REQ-PXL-261, REQ-PXL-910, REQ-PXL-911 | cmd:image.brightness_contrast, cmd:image.hue_saturation, cmd:image.color_curve, cmd:image.invert | specified (palette form without a selection, pixel form through the palette colour, index channel; `classic-gaps/filters-indexed.md` §3; ADR-1211) |
| Brightness and contrast | W7, W16 (ranges -100..100, channels) | REQ-PXL-245 | cmd:image.brightness_contrast | specified (`color-image/adjustments.md` §4; formula is Eidovra's) |
| Hue and saturation | W7, W16 (Ctrl+U; ranges) | REQ-PXL-246 | cmd:image.hue_saturation | specified (`adjustments.md` §5; absolute amounts) |
| Color Curve | W7 (Ctrl+M), W16 (curve points as x, y) | REQ-PXL-247 | cmd:image.color_curve | specified (`adjustments.md` §6; monotone cubic) |
| Invert | W7 (Edit > Adjustments; the page does not describe it), W16 | REQ-PXL-248 | cmd:image.invert | specified (`adjustments.md` §7) |
| Outline effect | W8 (Shift+O; outline inside or outside; shape), W12 | REQ-PXL-249 | cmd:image.outline | specified (`filters.md` §2; neighbourhoods Eidovra's) |
| Convolution matrix | W8 (F9), W12 (`fromResource`; customised matrices) | REQ-PXL-250, REQ-PXL-907, REQ-PXL-908 | cmd:image.convolution, cmd:image.convolution_matrix, qry:image.parse_convolution_matrices | specified (five Eidovra presets, ADR-0468; user matrices and the pixel editor's definition text, `classic-gaps/filters-indexed.md` §2, ADR-1209) |
| Despeckle | W8, W12 (`width`, `height` default 3) | REQ-PXL-251 | cmd:image.despeckle | specified (`filters.md` §5; median) |
| Canvas size, anchor by offsets | W4 (Canvas Size: Width, Height; blue rules), W12 (`left`, `top`, `right`, `bottom`, `trimOutside`) | REQ-PXL-252 | cmd:image.canvas_size (applies cmd:sprite.resize_canvas, REQ-PXL-496, with the insets of its offset) | specified (`canvas-and-size.md` §2; default `trim_outside = false`, ADR-0470; undo class Edit, "Canvas Size") |
| Sprite size: nearest | W5, W12 (SpriteSize `method` "nearest") | REQ-PXL-253 | cmd:image.sprite_size | specified (`canvas-and-size.md` §3.2) |
| Sprite size: bilinear | W12 (`method` "bilinear") | REQ-PXL-904 | cmd:image.sprite_size | specified (`classic-gaps/resize-rotate.md` §2.1; ADR-1207) |
| Sprite size: RotSprite | W12 (`method` "rotSprite") | REQ-PXL-905 | cmd:image.sprite_size | specified (`classic-gaps/resize-rotate.md` §2.2; ADR-1207) |
| Sprite size lock ratio | W12 (`lockRatio`) | REQ-PXL-253 | cmd:image.sprite_size | specified (boundary rule, §3.1) |
| Crop to selection | W4 (Crop changes the canvas to the selection bounds), W12 (CropSprite) | REQ-PXL-254 | cmd:image.crop | specified (`canvas-and-size.md` §4) |
| Trim transparent borders | W4 (Sprite > Trim) | REQ-PXL-255 | cmd:image.trim | specified (`canvas-and-size.md` §5; off-canvas pixels not considered, §2.0) |
| Flatten layers | W10, W15 (FlattenLayers `visibleOnly`, default false) | REQ-PXL-256 | cmd:image.flatten | specified (`canvas-and-size.md` §6; a reference layer is refused, ADR-0461) |
| Undo of every image command | silent | REQ-PXL-257 | all `image.*` | specified |
| Resource limits | silent | REQ-PXL-258 | all Part B | specified (`canvas-and-size.md` §8) |
| Generated MCP tool and CLI form per command | silent (Eidovra's ADR-0010) | REQ-PXL-259 | all Part B | specified |
| Determinism across platforms | silent | REQ-PXL-260 | all Part B | specified (ADR-0008) |

## 3. Sources

| Id | Source | URL | Fetched |
|---|---|---|---|
| W1 | pixel editor docs: Selecting | https://www.pixel-editor.org/docs/selecting/ | 2026-12-07 (Marquee, modes, Select menu) |
| W2 | pixel editor docs: Transformations | https://www.pixel-editor.org/docs/transformations/ | 2026-12-07 (Edit menu, handles, Move; no free-transform or RotSprite text) |
| W3 | pixel editor docs: Rotate | https://www.pixel-editor.org/docs/rotate/ | 2026-12-07 (selection rotation, pivot, Edit > Rotate 90 and 180, Fast Rotation and RotSprite) |
| W4 | pixel editor docs: Canvas | https://www.pixel-editor.org/docs/canvas/ | 2026-12-07 (Canvas Size, Crop, Trim) |
| W5 | pixel editor docs: Sprite Size | https://www.pixel-editor.org/docs/sprite-size/ | 2026-12-07 (overview only: the page links Canvas size and Resize sprite content) |
| W7 | pixel editor docs: Adjustments | https://pixel-editor.org/docs/adjustments/ | 2026-12-07 (Brightness/Contrast, Hue/Saturation Ctrl+U, Color Curve Ctrl+M) |
| W8 | pixel editor docs: FX | https://pixel-editor.org/docs/fx/ | 2026-12-07 (Outline Shift+O, Convolution Matrix F9, Despeckle) |
| W9 | pixel editor docs: Color Mode | https://www.pixel-editor.org/docs/color-mode/ | 2026-12-07 (RGB, Indexed up to 256 colours, Grayscale; no conversion text) |
| W10 | pixel editor docs: Layers | https://pixel-editor.org/docs/layers/ | Search result text, 2026-12-07 (New Layer from Selection Ctrl+J and Ctrl+Shift+J) |
| W11 | pixel editor API: Selection | https://www.pixel-editor.org/api/selection | 2026-12-07 (origin, select, add, subtract, intersect, contains; no saved selections) |
| W12 | pixel editor API: commands | https://www.pixel-editor.org/api/command/ReplaceColor, /ChangePixelFormat, /ColorQuantization, /ConvolutionMatrix, /Despeckle, /Outline, /SpriteSize, /CanvasSize, /Rotate, /BrightnessContrast, /HueSaturation, /ColorCurve, /InvertColor | 2026-12-07 (parameters and defaults) |
| W13 | pixel editor docs: Drawing | https://www.pixel-editor.org/docs/drawing/ | Part A source S2, re-read for the Move tool, 2026-12-07 |
| W14 | pixel editor docs: Edit menu | https://pixel-editor.org/docs/edit-menu/ | Search result text, 2026-12-07 (Copy, Copy Merged, Paste, Paste Special, Delete) |
| W15 | pixel editor API: Flip, FlattenLayers, Crop | https://www.pixel-editor.org/api/command/Flip, /FlattenLayers, /CropSprite | 2026-12-07 |
| W16 | pixel editor API: ColorCurve, InvertColor | https://www.pixel-editor.org/api/command/ColorCurve, /InvertColor | 2026-12-07 (InvertColor parameters only) |
| W17 | pixel editor docs: Flip | https://www.pixel-editor.org/docs/flip/ | 2026-12-07 (Edit > Flip Horizontal Shift+H, Flip Vertical Shift+V) |

Pages that returned 404 on 2026-12-07 and are not cited: the selection-page variants, the clipboard API command pages
(`Copy`, `CopyMerged`, `PasteSpecial`) and the scripting command pages for the same names. The Copy and Paste behaviour is
taken from W14 and W10 search-result text and is marked accordingly.

## 4. Re-audit

A new pixel editor minor version starts a new audit section, as `../baseline.md` §5 requires. Changed rows are marked `revised`
or `superseded by ADR-NNNN`.
