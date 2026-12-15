# Selection commands: `mask.*` and `qry:mask.get`

Owner: PXL (Part B). Every `mask.*` command here changes only `MaskState` (`state.md` §2) and is undoable as one history entry
(REQ-PXL-200), except `qry:mask.get`, which is a query. The one command of this file that writes pixels is `cmd:image.clear`
(§5a); it is the Delete key's command and is defined here because the selection owns the masked content it clears. Every payload names its document and its sprite
(`document: Id<Document>`, `sprite: Id<Sprite>`; `architecture/rulings-r1.md` R3.6); the sprite-level `MaskState` is the
only target. Shapes, wand algorithms and modification algorithms are in `shapes-and-wand.md` and `modify-and-slots.md`.
Error codes are in `errors.md`.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-201 | Rectangular marquee |
| Requirement | REQ-PXL-202 | Elliptical marquee |
| Requirement | REQ-PXL-203 | Lasso and polygonal lasso |
| Requirement | REQ-PXL-830 | The marquee and lasso tools drive the select commands (ADR-1181) |
| Requirement | REQ-PXL-833 | Rounded rectangular marquee |
| Requirement | REQ-PXL-205 | Magic wand |
| Requirement | REQ-PXL-206 | Select by colour |
| Requirement | REQ-PXL-207 | Select all, deselect, reselect, invert |
| Requirement | REQ-PXL-208 | Modify selection: border, expand, contract |
| Requirement | REQ-PXL-209 | Select the content of a layer |
| Requirement | REQ-PXL-210 | Saved selections (load and save) |
| Requirement | REQ-PXL-211 | Move selection edges |
| Requirement | REQ-PXL-226 | Clear removes the masked pixels of the scope |
| Command | cmd:image.clear | Clear the masked pixels of the scope to transparent |
| Command | cmd:mask.select_rect | Rectangular marquee |
| Command | cmd:mask.select_rounded_rect | Rectangular marquee with a corner radius |
| Command | cmd:mask.select_ellipse | Elliptical marquee |
| Command | cmd:mask.select_lasso | Freehand lasso |
| Command | cmd:mask.select_polygon | Polygonal lasso |
| Command | cmd:mask.magic_wand | Magic wand |
| Command | cmd:mask.select_by_color | Select by colour |
| Command | cmd:mask.select_all | Select all |
| Command | cmd:mask.deselect | Deselect |
| Command | cmd:mask.reselect | Reselect |
| Command | cmd:mask.invert | Invert |
| Command | cmd:mask.modify | Modify selection |
| Command | cmd:mask.select_layer_content | Select the non-transparent content of a cel |
| Command | cmd:mask.move | Move selection edges |
| Command | cmd:mask.save | Save selection to a slot |
| Command | cmd:mask.load | Load selection from a slot |
| Command | cmd:mask.delete_saved | Delete a saved selection |
| Query | qry:mask.get | Read the selection and saved-slot summary |
| Type | type:MaskInfo | Result of `qry:mask.get` and of every `mask.*` command |
| Type | type:PxlRectCase | A state, a sprite of it and a rectangle (select rectangle, select ellipse, select layer content). |
| Type | type:PxlPolygonCase | A state, a sprite and the vertices of a polygon or lasso. |
| Type | type:PxlCollinearCase | The integer path q of a collinear lasso and the sub-resolution offsets added to it. |
| Type | type:PxlWandCase | A state, a sprite, a cel target and the options of the wand (or the colour of select by colour). |
| Type | type:PxlMaskStateCase | A state and a sprite whose mask state the criterion reads. |
| Type | type:PxlModifyCase | A state, a sprite and the amount in pixels of a mask modification. |
| Type | type:PxlContentCase | A state, a sprite and the cel whose content is selected. |
| Type | type:PxlSlotCase | A state, a sprite and a saved mask slot. |
| Type | type:PxlShiftCase | A state, a sprite and a mask move offset in pixels. |
| Type | type:PxlClearCase | A state, a sprite and the cel that a masked clear writes. |
| Type | type:PxlRefusalCase | A base case and one layer of each class that a pixel operation refuses. |

## 2. Common rules

1. Each command validates its whole payload before reading the state (order: document, sprite, then target, then geometry,
   then limits). The first failing check returns its code and nothing changes. A sprite that is not in `document` is
   `err:mask.target_not_found`.
2. Each command that changes `current` applies §3.1 of `state.md` (`previous` update).
3. A command whose result equals the previous `MaskState` still creates a history entry, so that the user sees one
   entry per command; the entry is a no-op on undo and redo.
4. `combine` is the `MaskCombine` of `state.md` §2 (the rule of `state.md` §3.2). A shape command with `Replace`
   resets `previous` as §3.1 states.
5. The Result of every `mask.*` command is `MaskInfo`, a receipt of `CommandReceipt::Mask` (ARCH, R2.12).
6. `qry:mask.get` is a query: it is authorized as data by its `QueryEnvelope` (actor and request, `rulings-r1` R2.2 and
   R2.3) and needs only the read permission of SEC.

## 3. Shape commands

### type:MaskCommand — Payload enum of the `mask` namespace

- **Owner:** PXL

One variant per `cmd:mask.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum MaskCommand {
    SelectRect { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, combine: MaskCombine },
    SelectRoundedRect { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, corner_radius: u16, combine: MaskCombine },
    SelectEllipse { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, combine: MaskCombine },
    SelectLasso { document: Id<Document>, sprite: Id<Sprite>, points: Vec<Vec2>, combine: MaskCombine },
    SelectPolygon { document: Id<Document>, sprite: Id<Sprite>, vertices: Vec<Vec2>, combine: MaskCombine },
    MagicWand { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, options: WandOptions, combine: MaskCombine },
    SelectByColor { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, colour: PixelValue, tolerance: u8, sample: SampleSource, combine: MaskCombine },
    SelectLayerContent { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, combine: MaskCombine },
    SelectAll { document: Id<Document>, sprite: Id<Sprite> },
    Deselect { document: Id<Document>, sprite: Id<Sprite> },
    Reselect { document: Id<Document>, sprite: Id<Sprite> },
    Invert { document: Id<Document>, sprite: Id<Sprite> },
    Modify { document: Id<Document>, sprite: Id<Sprite>, kind: ModifyKind, amount: u8 },
    Move { document: Id<Document>, sprite: Id<Sprite>, dx: i32, dy: i32 },
    Save { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot },
    Load { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot, combine: MaskCombine },
    DeleteSaved { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot },
}
```

### cmd:mask.select_rect — Select a rectangle

- **Satisfies:** REQ-PXL-201, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-201, REQ-PXL-204
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `RectSelect { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, combine: MaskCombine }`. The
  rectangle may extend outside the canvas; the result is clipped to the canvas bounds (`Sprite` canvas size, part C). A
  rectangle entirely outside the canvas clips to the empty mask and is combined by the table of `state.md` §3.2: `Replace`
  gives `None`; `Add` and `Subtract` leave the mask unchanged (`old ∪ ∅ = old`, `old − ∅ = old`); `Intersect` gives `None`
  (`old ∩ ∅ = ∅`, and an empty result becomes `None`).
- **Result:** `MaskInfo` (type:MaskInfo, §6).
- **Errors:** err:mask.target_not_found, err:mask.invalid_rect, err:mask.work_limit_exceeded
- **Undo:** Undoable. One history entry; undo restores the previous `MaskState`.
- **Surfaces:** Rectangular Marquee tool (`ToolId::RectangularMarquee`, keyboard M, pixel-editor.org/docs/selecting/) when its `corner_radius` is 0; MCP tool `mask_select_rect`;
  CLI `eidovra mask select-rect --input <file.json>`. UI: the Marquee tool's drag gesture. No menu item.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the rectangle is rasterised on the unbounded plane and its cells are folded into the canvas instead of being clipped (§2 and §4.4 of that file, REQ-PXL-875, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `w(Rect) == 0 or h(Rect) == 0 or rect.ends_out_of_range(Rect)` | `err:mask.invalid_rect` | `REQ-PXL-201` |
| 3 | `w(Rect) * h(Rect) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 4 | `true` | `ok(mask.after_rect(State, Document, Sprite, Rect, Combine), mask.info_of(mask.after_rect(State, Document, Sprite, Rect, Combine)), [])` | `REQ-PXL-201`, `REQ-PXL-204`, `AC-PXL-201.1` |

The rows follow `Errors` and the order of §2 rule 1 (document and sprite, then geometry, then limits). The work of §4 of `state.md` is the bounding box of the rectangle, computed from `RasterRect` arithmetic before any pixel is evaluated. Clipping to the canvas and the combine table of `state.md` §3.2 are in `mask.after_rect`.

### cmd:mask.select_rounded_rect — Select a rounded rectangle

- **Satisfies:** REQ-PXL-833, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-833, REQ-PXL-204
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `RoundedRectSelect { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, corner_radius: u16, combine: MaskCombine }`. The set is the rounded rectangle of `shapes-and-wand.md` §2.4 inscribed in `rect`, clipped to the canvas as `cmd:mask.select_rect` clips. `corner_radius` is in pixels; every `u16` is valid (the effective radius is clamped to half the shorter side), so a radius of 0 selects exactly what `cmd:mask.select_rect` selects. The command exists beside `cmd:mask.select_rect` so that the payload of that command, which stored histories and tools already use, does not change (ADR-1183).
- **Result:** `MaskInfo` (type:MaskInfo, §6).
- **Errors:** err:mask.target_not_found, err:mask.invalid_rect, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry, as cmd:mask.select_rect.
- **Surfaces:** Rectangular Marquee tool with `settings.corner_radius` above 0 (and the `C` key of `navigation-picking.md` §5.3); MCP tool `mask_select_rounded_rect`; CLI `eidovra mask select-rounded-rect --input <file.json>`. No menu item.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `w(Rect) == 0 or h(Rect) == 0 or rect.ends_out_of_range(Rect)` | `err:mask.invalid_rect` | `REQ-PXL-833` |
| 3 | `w(Rect) * h(Rect) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 4 | `true` | `ok(mask.after_rounded_rect(State, Document, Sprite, Rect, CornerRadius, Combine), mask.info_of(mask.after_rounded_rect(State, Document, Sprite, Rect, CornerRadius, Combine)), [])` | `REQ-PXL-833`, `REQ-PXL-204`, `AC-PXL-833.1` |

As `cmd:mask.select_rect`: the rows follow `Errors` and §2 rule 1; the set is the integer test of `shapes-and-wand.md` §2.4 inside `mask.after_rounded_rect`.

### cmd:mask.select_ellipse — Select an ellipse

- **Satisfies:** REQ-PXL-202, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-202, REQ-PXL-204
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `EllipseSelect { document: Id<Document>, sprite: Id<Sprite>, rect: RasterRect, combine: MaskCombine }`. The
  ellipse is inscribed in `rect` (algorithm `shapes-and-wand.md` §2.2).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.invalid_rect, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry, as cmd:mask.select_rect.
- **Surfaces:** Elliptical Marquee tool (`ToolId::EllipticalMarquee`, keyboard Shift+M, ADR-1181); MCP tool `mask_select_ellipse`; CLI `eidovra mask select-ellipse`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the ellipse is rasterised on the unbounded plane and its cells are folded into the canvas instead of being clipped (§2 and §4.4 of that file, REQ-PXL-875, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `w(Rect) == 0 or h(Rect) == 0 or rect.ends_out_of_range(Rect)` | `err:mask.invalid_rect` | `REQ-PXL-202` |
| 3 | `w(Rect) * h(Rect) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 4 | `true` | `ok(mask.after_ellipse(State, Document, Sprite, Rect, Combine), mask.info_of(mask.after_ellipse(State, Document, Sprite, Rect, Combine)), [])` | `REQ-PXL-202`, `REQ-PXL-204`, `AC-PXL-202.1` |

As `cmd:mask.select_rect`: the rows follow `Errors` and §2 rule 1; the ellipse is the centre test of `shapes-and-wand.md` §2.2 inside `mask.after_ellipse`.

### cmd:mask.select_lasso — Select a freehand lasso

- **Satisfies:** REQ-PXL-203, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-203, REQ-PXL-204
- **Effects:** none
- **Limits:** limit.mask_points_max, limit.mask_coord_max, limit.mask_work_max
- **Payload:** `LassoSelect { document: Id<Document>, sprite: Id<Sprite>, points: Vec<Vec2>, combine: MaskCombine }`. Points
  are in raster coordinates. The path is closed by a segment from the last point to the first. Limits: 200,000 points
  (`state.md` §4).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.too_many_points, err:mask.invalid_point, err:mask.degenerate_shape, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Lasso tool (`ToolId::Lasso`, keyboard Q, freehand); MCP tool `mask_select_lasso`; CLI `eidovra mask select-lasso`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the lasso region is rasterised on the unbounded plane and its cells are folded into the canvas instead of being clipped (§2 and §4.4 of that file, REQ-PXL-875, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `mask.point_count(Points) > limit.mask_points_max` | `err:mask.too_many_points` | `REQ-PXL-203` |
| 3 | `mask.point_invalid(Points, limit.mask_coord_max)` | `err:mask.invalid_point` | `REQ-PXL-203` |
| 4 | `mask.path_degenerate(Points)` | `err:mask.degenerate_shape` | `REQ-PXL-203`, `AC-PXL-203.2` |
| 5 | `mask.bounds_area(Points) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 6 | `true` | `ok(mask.after_lasso(State, Document, Sprite, Points, Combine), mask.info_of(mask.after_lasso(State, Document, Sprite, Points, Combine)), [])` | `REQ-PXL-203`, `REQ-PXL-204`, `AC-PXL-203.1` |

The rows follow `Errors`. `mask.point_invalid` is "not finite, or outside the coordinate range of `limit.mask_coord_max`" (`errors.md` §1); `mask.path_degenerate` is the snap-and-collinearity test of `shapes-and-wand.md` §2.3. The path is closed by the implicit segment (§3).

### cmd:mask.select_polygon — Select a polygonal lasso

- **Satisfies:** REQ-PXL-203, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-203, REQ-PXL-204
- **Effects:** none
- **Limits:** limit.mask_vertices_min, limit.mask_vertices_max, limit.mask_coord_max, limit.mask_work_max
- **Payload:** `PolygonSelect { document: Id<Document>, sprite: Id<Sprite>, vertices: Vec<Vec2>, combine: MaskCombine }`.
  Closed polygon. Limits: 3 to 10,000 vertices.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.too_many_vertices, err:mask.invalid_point, err:mask.degenerate_shape, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Polygonal Lasso tool (`ToolId::PolygonalLasso`, keyboard Shift+Q; click vertices, double-click or click the first vertex to close); MCP tool
  `mask_select_polygon`; CLI `eidovra mask select-polygon`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the polygon region is rasterised on the unbounded plane and its cells are folded into the canvas instead of being clipped (§2 and §4.4 of that file, REQ-PXL-875, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `mask.vertex_count(Vertices) > limit.mask_vertices_max` | `err:mask.too_many_vertices` | `REQ-PXL-203` |
| 3 | `mask.point_invalid(Vertices, limit.mask_coord_max)` | `err:mask.invalid_point` | `REQ-PXL-203` |
| 4 | `mask.vertex_count(Vertices) < limit.mask_vertices_min or mask.path_degenerate(Vertices)` | `err:mask.degenerate_shape` | `REQ-PXL-203`, `AC-PXL-203.2` |
| 5 | `mask.bounds_area(Vertices) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 6 | `true` | `ok(mask.after_polygon(State, Document, Sprite, Vertices, Combine), mask.info_of(mask.after_polygon(State, Document, Sprite, Vertices, Combine)), [])` | `REQ-PXL-203`, `REQ-PXL-204` |

The rows follow `Errors`. A polygon of fewer than `limit.mask_vertices_min` vertices has fewer than three distinct snapped points, so it is degenerate (`errors.md` §1). The polygon is closed (`commands.md` §3).

## 4. Colour and wand commands

### cmd:mask.magic_wand — Magic wand

- **Satisfies:** REQ-PXL-205, REQ-PXL-204
- **Gating:** REQ-PXL-014, REQ-PXL-200, REQ-PXL-204, REQ-PXL-205
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `WandSelect { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, options: WandOptions, combine:
  MaskCombine }`. `options` is type:WandOptions (`state.md` §2). `target.layer` and `target.frame` define the cel for
  `SampleSource::Layer`; for `VisibleComposite` the layer of `target` is ignored and the frame is used.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.seed_out_of_canvas, err:mask.invalid_tolerance (only from the decoder), err:mask.work_limit_exceeded. A seed on a transparent or empty pixel is not an error: the selection is the connected transparent region under the wand's tolerance rule (`shapes-and-wand.md` §4.2).
- **Undo:** Undoable, one entry.
- **Surfaces:** Magic Wand tool (click; the combine modifiers of `state.md` §3.2 and the key meanings of
  `tools/navigation-picking.md` §5); MCP tool `mask_magic_wand`; CLI `eidovra mask magic-wand`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the contiguous region is searched on the torus of the wrapped axes (a cell at a wrapped edge neighbours the cell of the opposite edge), and a seed outside the canvas on a wrapped axis is folded, so err:mask.seed_out_of_canvas applies only to an axis that is not wrapped (§2 and §4.4 of that file, REQ-PXL-875, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `wand.target_missing(State, Document, Sprite, Target, sample(Options))` | `err:mask.target_not_found` | `REQ-PXL-205` |
| 2 | `mask.seed_outside_canvas(State, Document, Sprite, Options)` | `err:mask.seed_out_of_canvas` | `REQ-PXL-205` |
| 3 | `false` | `err:mask.invalid_tolerance` | `REQ-PXL-205` |
| 4 | `mask.canvas_area(State, Document, Sprite) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 5 | `true` | `ok(mask.after_wand(State, Document, Sprite, Target, Options, Combine), mask.info_of(mask.after_wand(State, Document, Sprite, Target, Options, Combine)), [])` | `REQ-PXL-205`, `REQ-PXL-204`, `AC-PXL-205.1` |

The rows follow `Errors`. A seed on a transparent pixel is not an error (§4). `err:mask.invalid_tolerance` is raised by the decoder before the core runs (`state.md` §2, `errors.md` §1), so the core row is `false`: the table stays total without changing the payload type. The visible-composite sample ignores the layer of `Target` (§4).

### cmd:mask.select_by_color — Select by colour

- **Satisfies:** REQ-PXL-206, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-204, REQ-PXL-206
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `ColourSelect { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, colour: PixelValue, tolerance:
  u8, sample: SampleSource, combine: MaskCombine }`. `colour` must be of the sprite's mode; otherwise
  `err:mask.color_mode_mismatch`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.color_mode_mismatch, err:mask.palette_index_out_of_range, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > By Colour (the command as written in the Part B parity row); MCP tool `mask_select_by_color`;
  CLI `eidovra mask select-by-color`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `wand.target_missing(State, Document, Sprite, Target, Sample)` | `err:mask.target_not_found` | `REQ-PXL-206` |
| 2 | `mask.colour_mode_mismatch(State, Document, Sprite, Colour)` | `err:mask.color_mode_mismatch` | `REQ-PXL-206` |
| 3 | `mask.colour_index_out_of_range(State, Document, Sprite, Colour)` | `err:mask.palette_index_out_of_range` | `REQ-PXL-206` |
| 4 | `mask.canvas_area(State, Document, Sprite) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 5 | `true` | `ok(mask.after_colour(State, Document, Sprite, Target, Colour, Tolerance, Sample, Combine), mask.info_of(mask.after_colour(State, Document, Sprite, Target, Colour, Tolerance, Sample, Combine)), [])` | `REQ-PXL-206`, `REQ-PXL-204`, `AC-PXL-206.1` |

The rows follow `Errors`. `tolerance` is `u8` and its range is checked by the decoder (`err:mask.invalid_tolerance` is not in this command's `Errors`). The mask is the wand result with contiguity off over the same sample (§5.2 of `shapes-and-wand.md`).

### cmd:mask.select_layer_content — Select the content of a cel

- **Satisfies:** REQ-PXL-209, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-204, REQ-PXL-209
- **Effects:** none
- **Limits:** limit.mask_work_max
- **Payload:** `ContentSelect { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, combine: MaskCombine }`. The
  selection is every pixel of the cel at `target.frame` that is not transparent (RGBA alpha > 0; Grayscale alpha > 0;
  Indexed index not equal to the transparent index). An absent cel selects nothing: `Replace` gives `None`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Ctrl+click on a layer in the timeline (pixel editor documented gesture; the boundary maps it to this command);
  MCP tool `mask_select_layer_content`; CLI `eidovra mask select-content`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `wand.target_missing(State, Document, Sprite, Target, sample_layer)` | `err:mask.target_not_found` | `REQ-PXL-209` |
| 2 | `mask.canvas_area(State, Document, Sprite) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200` |
| 3 | `true` | `ok(mask.after_content(State, Document, Sprite, Target, Combine), mask.info_of(mask.after_content(State, Document, Sprite, Target, Combine)), [])` | `REQ-PXL-209`, `REQ-PXL-204`, `AC-PXL-209.1` |

An absent cel selects nothing, so the content selection is empty and `Replace` gives `None` (§4); `mask.after_content` holds that rule.

## 5. Whole-sprite and modification commands

### cmd:mask.select_all — Select all

- **Satisfies:** REQ-PXL-207
- **Gating:** REQ-PXL-200, REQ-PXL-207
- **Effects:** none
- **Limits:** none
- **Payload:** `SpriteOnly { document: Id<Document>, sprite: Id<Sprite> }`. Result: the mask is the full canvas `RasterRect` (x
  0, y 0, the canvas size). A zero-sized canvas is impossible (part C), so the result is always non-empty.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > All (Ctrl+A in the pixel editor documentation, pixel-editor.org/docs/selecting/); MCP tool
  `mask_select_all`; CLI `eidovra mask all`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `true` | `ok(mask.after_all(State, Document, Sprite), mask.info_of(mask.after_all(State, Document, Sprite)), [])` | `REQ-PXL-207` |

The result is the full canvas rectangle, which is non-empty (§5).

### cmd:mask.deselect — Deselect

- **Satisfies:** REQ-PXL-207
- **Gating:** REQ-PXL-200, REQ-PXL-207
- **Effects:** none
- **Limits:** none
- **Payload:** `SpriteOnly { document: Id<Document>, sprite: Id<Sprite> }`. If `current` is `None`, the state is unchanged apart
  from the history entry. Otherwise `previous := current` and `current := None` (`state.md` §3.1, rule 1).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Deselect (Ctrl+D); MCP tool `mask_deselect`; CLI `eidovra mask deselect`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `true` | `ok(mask.after_deselect(State, Document, Sprite), mask.info_of(mask.after_deselect(State, Document, Sprite)), [])` | `REQ-PXL-207` |

With `current` already `None` the state is unchanged apart from the history entry (§5); `mask.after_deselect` holds that rule.

### cmd:mask.reselect — Reselect

- **Satisfies:** REQ-PXL-207
- **Gating:** REQ-PXL-200, REQ-PXL-207
- **Effects:** none
- **Limits:** none
- **Payload:** `SpriteOnly { document: Id<Document>, sprite: Id<Sprite> }`. Requires `previous` to be `Some`; otherwise
  `err:mask.no_previous`. Sets `current := previous`, then applies `state.md` §3.1 to the value it replaces: when the old
  `current` is `Some(a)` and differs from the restored value, `previous := Some(a)`; when the old `current` is `None`,
  `previous` is unchanged. Two reselects in a row therefore return to the same selection (AC-PXL-207.2).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.no_previous
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Reselect (Ctrl+Shift+D); MCP tool `mask_reselect`; CLI `eidovra mask reselect`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `mask.previous_absent(State, Document, Sprite)` | `err:mask.no_previous` | `REQ-PXL-207` |
| 3 | `true` | `ok(mask.after_reselect(State, Document, Sprite), mask.info_of(mask.after_reselect(State, Document, Sprite)), [])` | `REQ-PXL-207`, `AC-PXL-207.2` |

`mask.after_reselect` applies the update rule of `state.md` §3.1 to the value it replaces (§5).

### cmd:mask.invert — Invert

- **Satisfies:** REQ-PXL-207
- **Gating:** REQ-PXL-200, REQ-PXL-207
- **Effects:** none
- **Limits:** none
- **Payload:** `SpriteOnly { document: Id<Document>, sprite: Id<Sprite> }`. Rule (ADR-0473): when `current` is `None`, the
  result is the full canvas rectangle (stored as `Some`, since it is non-empty). When `current` is `Some(m)`, the result is
  the canvas rectangle minus `m`, stored as `None` if that difference is empty. Invert is an involution on the stored states:
  `None` (nothing selected) becomes the full canvas, and the full canvas becomes `None`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Invert (Ctrl+Shift+I); MCP tool `mask_invert`; CLI `eidovra mask invert`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `true` | `ok(mask.after_invert(State, Document, Sprite), mask.info_of(mask.after_invert(State, Document, Sprite)), [])` | `REQ-PXL-207`, `AC-PXL-207.1` |

The rule of ADR-0473 (an absent selection becomes the full canvas, and the full canvas becomes `None`) is in `mask.after_invert`.

### cmd:mask.modify — Modify selection

- **Satisfies:** REQ-PXL-208
- **Gating:** REQ-PXL-200, REQ-PXL-208
- **Effects:** none
- **Limits:** limit.mask_modify_min, limit.mask_modify_max, limit.mask_work_max
- **Generator:** gen.ModifySelection
- **Payload:** `ModifySelection { document: Id<Document>, sprite: Id<Sprite>, kind: ModifyKind, amount: u8 }` with `ModifyKind`
  of `modify-and-slots.md` §2. `amount` is 1 to 64.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.empty_selection, err:mask.invalid_modify_amount, err:mask.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Modify (Border, Expand, Contract); MCP tool `mask_modify`; CLI `eidovra mask modify`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `Amount < limit.mask_modify_min or Amount > limit.mask_modify_max` | `err:mask.invalid_modify_amount` | `REQ-PXL-208` |
| 3 | `mask.current_absent(State, Document, Sprite)` | `err:mask.empty_selection` | `REQ-PXL-208` |
| 4 | `mask.modify_bounds_area(State, Document, Sprite, Kind, Amount) > limit.mask_work_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-200`, `REQ-PXL-208` |
| 5 | `true` | `ok(mask.after_modify(State, Document, Sprite, Kind, Amount), mask.info_of(mask.after_modify(State, Document, Sprite, Kind, Amount)), [])` | `REQ-PXL-208`, `AC-PXL-208.1` |

The amount is a payload check, so it precedes the state check: `modify-and-slots.md` §2.1 states the amount rule first, and §2 rule 1 validates the payload before reading the state. The generator draws only the kind and the amount, which are the payload; the mask is state.

```noema gen.ModifySelection
def gen.ModifySelection :: u64 -> u64 -> id(document) -> id(sprite) -> modify_selection.
gen.ModifySelection(Seed, Case, Document, Sprite) :=
    ModifySelection(Document, Sprite,
        rand.pick(seed.derive(Seed, "kind"), Case, [Border(), Expand(), Contract()]),
        rand.range(seed.derive(Seed, "amount"), Case, 1, 64)).
```

### cmd:mask.move — Move selection edges

- **Satisfies:** REQ-PXL-211
- **Gating:** REQ-PXL-200, REQ-PXL-211
- **Effects:** none
- **Limits:** none
- **Payload:** `MoveSelection { document: Id<Document>, sprite: Id<Sprite>, dx: i32, dy: i32 }`. Moves the selection edges only;
  no pixel content moves (content moves with `transform.move`, defined in `transform/transform.md`). The move is rejected
  with `err:mask.result_out_of_range` if any shifted coordinate leaves the coordinate range. The shifted mask is then clipped
  to the canvas (`shapes-and-wand.md` §1, `state.md` §3.3): pixels that leave the canvas are dropped, and a mask that becomes
  empty is stored as `None` (INV-PXL-200), which is a successful result. A move that removes the whole selection therefore
  clears it, and `previous` follows `state.md` §3.1.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.empty_selection, err:mask.result_out_of_range
- **Undo:** Undoable, one entry.
- **Surfaces:** Selection handles and the context-bar origin fields of the Marquee tool; MCP tool `mask_move`; CLI
  `eidovra mask move`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the shifted mask is folded on the wrapped axes instead of being dropped at the edge, so no cell is lost on those axes (§2 and §4.4 of that file, REQ-PXL-876, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `mask.current_absent(State, Document, Sprite)` | `err:mask.empty_selection` | `REQ-PXL-211` |
| 3 | `mask.shift_out_of_range(State, Document, Sprite, Dx, Dy)` | `err:mask.result_out_of_range` | `REQ-PXL-211` |
| 4 | `true` | `ok(mask.after_move(State, Document, Sprite, Dx, Dy), mask.info_of(mask.after_move(State, Document, Sprite, Dx, Dy)), [])` | `REQ-PXL-211`, `AC-PXL-211.1` |

The rows follow `Errors`. A shift that clips the whole selection is a success that stores `None` (§5, INV-PXL-200); `mask.after_move` clips it. The range of `err:mask.result_out_of_range` is the `i32` range of the coordinates: `mask.shift_out_of_range` holds when a shifted coordinate of the selection, the `x` or `y` of a `RasterRect` or its far end `x + w` or `y + h`, would leave the `i32` range, which is the type of the coordinates and of `dx` and `dy`.

## 5a. Clear the masked content

### cmd:image.clear — Clear the masked pixels

- **Satisfies:** REQ-PXL-226, REQ-PXL-212, REQ-PXL-257
- **Gating:** REQ-PXL-212, REQ-PXL-226, REQ-PXL-257
- **Effects:** none
- **Limits:** limit.mask_cels_max
- **Payload:** `ClearMasked { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope }`. The Delete key sends
  `OpScope::Cels` with the active cel; a timeline selection sends its explicit list (ADR-0473).
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`state.md` §2): `draw.changed_pixels`, `draw.bounds`, `skipped_cels`,
  `skipped_layers`.
- **Errors:** err:mask.target_not_found, err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer, err:mask.work_limit_exceeded, err:image.work_limit_exceeded. A `Cels` entry whose sprite differs from the payload sprite is err:mask.target_not_found (`state.md` §2).
- **Undo:** Undoable, one entry; undo restores every changed cel exactly (pixels and origin).
- **Surfaces:** Edit > Delete (Del) (pixel-editor.org/docs/edit-menu/ names the command Delete and says it deletes the selected
  content; the key binding is `shortcuts/index.md` §5); MCP tool `image_clear`; CLI `eidovra image clear`.

Semantics. For each cel of the scope, every pixel inside `current` becomes the transparent value of the mode (the value of
`clipboard.md` §3.1), and when `current` is `None` every stored pixel of the cel does. Pixels outside the mask, and pixels
outside the cel's stored bounds, are unchanged (INV-PXL-202). The cel is kept with its origin and stored bounds, even when every
pixel becomes transparent. This differs from `cmd:clipboard.cut`, which removes an emptied cel (`clipboard.md` §3.2): clear
does not copy anything and a transparent cel is a valid cel of part C. The scope rules of `state.md` §2 and the derived-layer
rule of `selection/index.md` §13 apply unchanged: a `Cels` entry on a locked, non-paintable or derived layer is refused, and an
`OpScope::Sprite` skips those layers and counts them.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `scope.target_missing(State, Document, Sprite, Scope)` | `err:mask.target_not_found` | `REQ-PXL-212` |
| 2 | `false` | `err:image.target_not_found` | `REQ-PXL-212` |
| 3 | `scope.any_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `AC-PXL-226.2` |
| 4 | `scope.any_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `AC-PXL-226.2` |
| 5 | `scope.any_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `AC-PXL-226.2`, `REQ-PXL-213` |
| 6 | `scope.entry_count(Scope) > limit.mask_cels_max` | `err:mask.work_limit_exceeded` | `REQ-PXL-212` |
| 7 | `false` | `err:image.work_limit_exceeded` | `REQ-PXL-212` |
| 8 | `true` | `ok(scope.cleared_state(State, Document, Sprite, Scope), Scope(scope.clear_receipt(State, Document, Sprite, Scope)), [])` | `REQ-PXL-226`, `AC-PXL-226.1` |

Rows 3 to 5 test the `Cels` entries only; for `OpScope::Sprite` they are false and the scope skips such layers and counts them (`state.md` §2). Every target error of a `Cels` scope is the mask code (`state.md` §2): a missing layer, a missing cel or a `Cels` entry of another sprite gives `err:mask.target_not_found`, as the state rule of every pixel operation says. Rows 2 and 7 are `false`: the image codes are listed by `errors.md` §4, but no guard in the text produces them. The receipt is `ImageReceipt::Scope` (`state.md` §2). Undo restores every changed cel, pixels and origin.

## 6. Saved selections

### cmd:mask.save — Save the selection to a slot

- **Satisfies:** REQ-PXL-210
- **Gating:** REQ-PXL-200, REQ-PXL-210
- **Effects:** none
- **Limits:** limit.mask_slot_max
- **Generator:** gen.SaveMask
- **Payload:** `SaveMask { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot }`. Copies `current` into
  `saved[slot]`, replacing any previous content of that slot. If `current` is `None` the slot is removed (saving nothing
  deletes the slot, ADR-0474).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.slot_out_of_range
- **Undo:** Undoable, one entry (the whole `MaskState` before the command is restored by undo).
- **Surfaces:** Menu Select > Save Selection to slot (slot picker 0 to 15); MCP tool `mask_save`; CLI `eidovra mask save`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `slot_index(Slot) > limit.mask_slot_max` | `err:mask.slot_out_of_range` | `REQ-PXL-210` |
| 3 | `true` | `ok(mask.after_save(State, Document, Sprite, Slot), mask.info_of(mask.after_save(State, Document, Sprite, Slot)), [])` | `REQ-PXL-210`, `AC-PXL-210.1` |

Saving an absent selection removes the slot (ADR-0474); `mask.after_save` holds that rule.

```noema gen.SaveMask
def gen.SaveMask :: u64 -> u64 -> id(document) -> id(sprite) -> save_mask.
gen.SaveMask(Seed, Case, Document, Sprite) :=
    SaveMask(Document, Sprite, SavedMaskSlot(rand.range(seed.derive(Seed, "slot"), Case, 0, 15))).
```

### cmd:mask.load — Load the selection from a slot

- **Satisfies:** REQ-PXL-210, REQ-PXL-204
- **Gating:** REQ-PXL-200, REQ-PXL-204, REQ-PXL-210
- **Effects:** none
- **Limits:** limit.mask_slot_max
- **Generator:** gen.LoadMask
- **Payload:** `LoadMask { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot, combine: MaskCombine }`. The saved
  mask is combined into `current` with the rule of `state.md` §3.2 (for `Replace`, `previous` is updated per §3.1).
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.slot_out_of_range, err:mask.slot_empty
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Load Selection from slot; MCP tool `mask_load`; CLI `eidovra mask load`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `slot_index(Slot) > limit.mask_slot_max` | `err:mask.slot_out_of_range` | `REQ-PXL-210` |
| 3 | `mask.slot_absent(State, Document, Sprite, Slot)` | `err:mask.slot_empty` | `REQ-PXL-210` |
| 4 | `true` | `ok(mask.after_load(State, Document, Sprite, Slot, Combine), mask.info_of(mask.after_load(State, Document, Sprite, Slot, Combine)), [])` | `REQ-PXL-210`, `REQ-PXL-204`, `AC-PXL-210.1` |

The saved mask is combined with `current` by §3.2 of `state.md`; `mask.after_load` holds that rule.

```noema gen.LoadMask
def gen.LoadMask :: u64 -> u64 -> id(document) -> id(sprite) -> load_mask.
gen.LoadMask(Seed, Case, Document, Sprite) :=
    LoadMask(Document, Sprite, SavedMaskSlot(rand.range(seed.derive(Seed, "slot"), Case, 0, 15)), Replace()).
```

### cmd:mask.delete_saved — Delete a saved selection

- **Satisfies:** REQ-PXL-210
- **Gating:** REQ-PXL-200, REQ-PXL-210
- **Effects:** none
- **Limits:** limit.mask_slot_max
- **Payload:** `DeleteSavedMask { document: Id<Document>, sprite: Id<Sprite>, slot: SavedMaskSlot }`. Removes the entry; deleting
  an empty slot is `err:mask.slot_empty`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.slot_out_of_range, err:mask.slot_empty
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Delete Saved Selection; MCP tool `mask_delete_saved`; CLI `eidovra mask delete-saved`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `slot_index(Slot) > limit.mask_slot_max` | `err:mask.slot_out_of_range` | `REQ-PXL-210` |
| 3 | `mask.slot_absent(State, Document, Sprite, Slot)` | `err:mask.slot_empty` | `REQ-PXL-210` |
| 4 | `true` | `ok(mask.after_delete_saved(State, Document, Sprite, Slot), mask.info_of(mask.after_delete_saved(State, Document, Sprite, Slot)), [])` | `REQ-PXL-210` |

Deleting an empty slot is `err:mask.slot_empty` (§6).

## 7. Query

### type:MaskQuery — Payload enum of the `mask` namespace

- **Owner:** PXL

One variant per `qry:mask.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum MaskQuery {
    Get { document: Id<Document>, sprite: Id<Sprite> },
}
```

### qry:mask.get — Read the selection summary

- **Satisfies:** REQ-PXL-200, REQ-PXL-210
- **Gating:** REQ-PXL-200, REQ-PXL-210
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found
- **Surfaces:** MCP resource and tool `mask_get`; CLI `eidovra mask info`; the status bar selection size.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `true` | `ok(mask.info_of(mask.sprite_mask(State, Document, Sprite)))` | `REQ-PXL-200`, `REQ-PXL-210` |

### type:MaskInfo

- **Owner:** PXL

```rust
pub struct MaskInfo {
    pub bounds: Option<RasterRect>,       // bounds of `current`; None when no selection
    pub pixel_count: u64,                 // set pixels of `current`; 0 when None
    pub previous_available: bool,         // previous.is_some()
    pub saved_slots: Vec<SavedMaskSlot>,  // ascending
}
```

## 8. Requirements

### REQ-PXL-201 — Rectangular marquee

- **Statement:** The rectangular marquee selects exactly the pixel-aligned rectangle given, clipped to the canvas, and combines
  with `current` by the mode of the payload.
- **Priority:** must

#### AC-PXL-201.1 — Exact rectangle

- **Criterion:** For 10,000 random rectangles (including ones partly or wholly outside the canvas) on random canvases,
  `pixel_count` equals the area of the intersection of the rectangle with the canvas, and `bounds` equals that intersection;
  zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_rect_case,
        holds(mask.pixel_count_of(cmd.after(state(K), SelectRect(document(K), sprite(K), rect(K), Replace())), document(K), sprite(K))
              == raster.area(raster.clip_to(raster.from_rect(rect(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))
        & holds(bounds(mask.info_of(mask(sprite_of(cmd.after(state(K), SelectRect(document(K), sprite(K), rect(K), Replace())), document(K), sprite(K)))))
                == raster.bounds(raster.clip_to(raster.from_rect(rect(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))).
evidence := sampled(gen.RectOnCanvas, 10000).
```

#### AC-PXL-201.2 — Rectangle outside the canvas

- **Criterion:** On a 16 × 16 canvas whose current mask is the rectangle of origin `(2, 2)` and size `4 × 4`, a `cmd:mask.select_rect` of origin `(100, 100)` and size `5 × 5` gives: `Replace` the state `None`; `Add` the unchanged mask (`pixel_count` 16); `Subtract` the unchanged mask (`pixel_count` 16); `Intersect` the state `None`. With current `None`, all four give `None`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(pxl.fixture_mask_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Replace()) == None()
              and pxl.fixture_mask_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Add()) == Some(raster.from_rect(RasterRect(2, 2, 4, 4))) and pxl.fixture_count_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Add()) == 16
              and pxl.fixture_mask_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Subtract()) == Some(raster.from_rect(RasterRect(2, 2, 4, 4))) and pxl.fixture_count_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Subtract()) == 16
              and pxl.fixture_mask_after(16, 16, Some(RasterRect(2, 2, 4, 4)), RasterRect(100, 100, 5, 5), Intersect()) == None())
    & all(X, mask_combine, holds(pxl.fixture_mask_after(16, 16, None(), RasterRect(100, 100, 5, 5), X) == None())).
evidence := [concrete, exhaustive].
```

### REQ-PXL-202 — Elliptical marquee

- **Statement:** The elliptical marquee selects the pixels whose centres lie inside the ellipse inscribed in the given
  rectangle (`shapes-and-wand.md` §2.2).
- **Priority:** must

#### AC-PXL-202.1 — Ellipse pixel set

- **Criterion:** For 1,000 random rectangles of width and height 1 to 300 drawn from a fixed seed recorded in the test, the
  selected pixel set equals the set computed by the centre test of `shapes-and-wand.md` §2.2, exactly; zero differing
  pixels. The degenerate rectangles with width or height 1 are part of the draw, and for them the set is the whole column
  or the whole row (§2.2).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_rect_case,
        holds(1 =< width(rect(K)) and width(rect(K)) =< 300 and 1 =< height(rect(K)) and height(rect(K)) =< 300)
        => (holds(mask.current_of(cmd.after(state(K), SelectEllipse(document(K), sprite(K), rect(K), Replace())), document(K), sprite(K))
                  == mask.stored(raster.clip_to(shape.ellipse_set(rect(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))
            & (holds(width(rect(K)) == 1 or height(rect(K)) == 1) => holds(shape.ellipse_set(rect(K)) == raster.from_rect(rect(K)))))).
evidence := sampled(gen.EllipseRect, 1000, "seed").
```

### REQ-PXL-203 — Lasso and polygonal lasso

- **Statement:** A lasso or polygon selects the pixels whose centres lie inside the closed path, using the even-odd rule of
  `shapes-and-wand.md` §2.3, and a degenerate path is refused.
- **Priority:** must

#### AC-PXL-203.1 — Polygon pixel set

- **Criterion:** For 1,000 random simple polygons on a 256 × 256 canvas drawn from a fixed seed recorded in the test, the
  selected pixel set equals the set computed by the centre test of §2.3, exactly; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_polygon_case,
        holds(mask.current_of(cmd.after(state(K), SelectPolygon(document(K), sprite(K), vertices(K), Replace())), document(K), sprite(K))
              == mask.stored(raster.clip_to(shape.polygon_set(vertices(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))).
evidence := sampled(gen.SimplePolygon, 1000, "seed").
```

#### AC-PXL-203.2 — Collinear paths of non-dyadic coordinates are degenerate

- **Criterion:** For 1,000 random sets of integers `Q_k = (qx_k, qy_k)` with `|q| < 2^24` that are collinear (every
  `Q_k − Q_0` is a multiple of one fixed integer vector), the inputs `c_k = Q_k / 65536 + δ_k` with each `δ_k` a non-dyadic
  `f64` of magnitude below `2^-18`, given as a polygon of at least three vertices and as a lasso of at least three points,
  each return `err:mask.degenerate_shape`; the snapping of §2.3 step 3 returns each `Q_k` exactly. Zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_collinear_case,
        holds(pxl.collinear(q(K)) and array.all(q(K), P => abs(fst(P)) < 16777216 and abs(snd(P)) < 16777216)
              and array.all(delta(K), D => f64.abs(D) < 3.814697265625e-6 and (\+ pxl.is_dyadic(D))))
        => (holds(cmd:mask.select_polygon(document(K), sprite(K), pxl.collinear_inputs(K), Replace(), state(K)) == Err("mask.degenerate_shape"))
            & holds(cmd:mask.select_lasso(document(K), sprite(K), pxl.collinear_inputs(K), Replace(), state(K)) == Err("mask.degenerate_shape"))
            & holds(shape.snap_vertices(pxl.collinear_inputs(K)) == q(K)))).
evidence := sampled(gen.CollinearIntegerPath, 1000).
```

### REQ-PXL-830 — The marquee and lasso tools drive the select commands

- **Statement:** `ToolId::RectangularMarquee` sends `cmd:mask.select_rect` (or `cmd:mask.select_rounded_rect` when `settings.corner_radius` is above 0), `ToolId::EllipticalMarquee` sends `cmd:mask.select_ellipse`, `ToolId::Lasso` sends `cmd:mask.select_lasso` and `ToolId::PolygonalLasso` sends `cmd:mask.select_polygon`, each once at the end of its gesture and never when the gesture is cancelled; the commands are not modes of one tool.
- **Priority:** must

#### AC-PXL-830.1 — Tool to command

- **Criterion:** For each of the four selection tools and each of the radii 0 and 5, the command that the tool sends at the end of its gesture is the one of the statement, with the floor-rounded rectangle for the two marquees; the other two selection tools of the registry (MagicWand, and Slice) send none of the four. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sel.tool_command(RectangularMarquee(), 0) == "cmd:mask.select_rect"
                   and sel.tool_command(RectangularMarquee(), 5) == "cmd:mask.select_rounded_rect"
                   and sel.tool_command(EllipticalMarquee(), 0) == "cmd:mask.select_ellipse"
                   and sel.tool_command(EllipticalMarquee(), 5) == "cmd:mask.select_ellipse"
                   and sel.tool_command(Lasso(), 0) == "cmd:mask.select_lasso"
                   and sel.tool_command(PolygonalLasso(), 0) == "cmd:mask.select_polygon")
    & all(T, tool_id,
        holds(T \== RectangularMarquee() and T \== EllipticalMarquee() and T \== Lasso() and T \== PolygonalLasso())
        => holds(sel.tool_command(T, 0) \== "cmd:mask.select_rect" and sel.tool_command(T, 0) \== "cmd:mask.select_rounded_rect"
                 and sel.tool_command(T, 0) \== "cmd:mask.select_ellipse" and sel.tool_command(T, 0) \== "cmd:mask.select_lasso"
                 and sel.tool_command(T, 0) \== "cmd:mask.select_polygon")).
evidence := [concrete, exhaustive].
```

#### AC-PXL-830.2 — Gestures

- **Criterion:** On a 64 × 32 sprite: a drag of the Elliptical Marquee from `(2.7, 3.2)` to `(20.1, 11.9)` sends exactly one `cmd:mask.select_ellipse` with the rectangle `x 2, y 3, w 18, h 8` (the floor of each coordinate, `shapes-and-wand.md` §6 rule 1) and Escape during the drag sends none; four clicks at `(4,4) (30,4) (30,20) (4,20)` of the Polygonal Lasso followed by a double click at `(4,20)` send exactly one `cmd:mask.select_polygon` with those four vertices, and one undo restores the previous selection; a click within 4 screen pixels of the first vertex closes the polygon; Escape before closing sends none; three clicks and Enter is not a closing event. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, no selection"), fixture("Elliptical Marquee selected, then Polygonal Lasso selected")].
do := [drag(cell_at(2.7, 3.2), cell_at(20.1, 11.9)), click(cell(4, 4)), click(cell(30, 4)), click(cell(30, 20)), click(cell(4, 20)), double_click(cell(4, 20))].
expect := [commands_sent == ["cmd:mask.select_ellipse", "cmd:mask.select_polygon"], ellipse_rect == (2, 3, 18, 8), polygon_vertices == [(4, 4), (30, 4), (30, 20), (4, 20)], history_entries_added == 2].
```

### REQ-PXL-833 — Rounded rectangular marquee

- **Statement:** `cmd:mask.select_rounded_rect` selects the pixels whose centres lie inside the rounded rectangle of `shapes-and-wand.md` §2.4, by exact integer arithmetic; a radius of 0 is the rectangle; a radius of at least half the shorter side of a square is the ellipse of the same rectangle.
- **Priority:** must

#### AC-PXL-833.1 — Rounded rectangle pixel set

- **Criterion:** For 1,000 random rectangles of width and height 1 to 300 and radii `0..=400` drawn from a fixed seed recorded in the test, the selected pixel set equals the set of the integer test of §2.4 exactly; with radius 0 it equals the set of `cmd:mask.select_rect` of the same rectangle; for square rectangles with the radius at least half the side it equals the set of `cmd:mask.select_ellipse` of the same rectangle. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_rounded_rect_case,
        holds(1 =< width(rect(K)) and width(rect(K)) =< 300 and 1 =< height(rect(K)) and height(rect(K)) =< 300)
        => (holds(mask.current_of(cmd.after(state(K), SelectRoundedRect(document(K), sprite(K), rect(K), corner_radius(K), Replace())), document(K), sprite(K))
                  == mask.stored(raster.clip_to(shape.rounded_rect_set(rect(K), corner_radius(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))
            & (holds(corner_radius(K) == 0)
               => holds(shape.rounded_rect_set(rect(K), 0) == raster.from_rect(rect(K))))
            & (holds(width(rect(K)) == height(rect(K)) and 2 * corner_radius(K) >= width(rect(K)))
               => holds(shape.rounded_rect_set(rect(K), corner_radius(K)) == shape.ellipse_set(rect(K)))))).
evidence := sampled(gen.RoundedRect, 1000, "seed").
```

#### AC-PXL-833.2 — Refusals

- **Criterion:** A rectangle of width 0, a rectangle whose end is out of range and a rectangle of more than `limit.mask_work_max` pixels return err:mask.invalid_rect, err:mask.invalid_rect and err:mask.work_limit_exceeded; a missing sprite returns err:mask.target_not_found; every radius from 0 to 65,535 is accepted. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_rounded_rect_case,
        holds(width(rect(K)) == 0 or height(rect(K)) == 0)
        => holds(cmd:mask.select_rounded_rect(state(K), document(K), sprite(K), rect(K), corner_radius(K), Replace()) == Err("mask.invalid_rect")))
    & all(R, u16,
        holds(cmd:mask.select_rounded_rect(sel.fixture_state(), sel.fixture_document(), sel.fixture_sprite(), RasterRect(0, 0, 8, 8), R, Replace()) \== Err("mask.invalid_rect"))).
evidence := [sampled(gen.RoundedRect, 100, "seed"), exhaustive].
```

### REQ-PXL-205 — Magic wand

- **Statement:** `cmd:mask.magic_wand` selects the region of §4 of `shapes-and-wand.md`, with the tolerance metric of ADR-0476.
- **Priority:** must

#### AC-PXL-205.1 — Wand equals the reference region

- **Criterion:** For 1,000 random images, tolerances and seed points drawn from a fixed seed recorded in the test, the selected
  mask equals the reference flood region of `shapes-and-wand.md` §4 under the ADR-0476 distance, contiguous and non-contiguous;
  zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_wand_case, all(Co, bool,
        holds(mask.current_of(cmd.next(cmd:mask.magic_wand(document(K), sprite(K), target(K),
                                  WandOptions(seed_x(options(K)), seed_y(options(K)), tolerance(options(K)), Co, sample(options(K))), Replace(), state(K))),
                              document(K), sprite(K))
              == mask.stored(wand.reference_region(wand.sample(state(K), document(K), sprite(K), target(K), sample(options(K))),
                                                   seed_x(options(K)), seed_y(options(K)), tolerance(options(K)), Co))))).
evidence := sampled(gen.WandCase, 1000, "seed").
```

### REQ-PXL-206 — Select by colour

- **Statement:** `cmd:mask.select_by_color` selects every pixel of the sampled source whose colour is within the tolerance,
  without contiguity, as `shapes-and-wand.md` §5 defines.
- **Priority:** must

#### AC-PXL-206.1 — Select by colour equals the wand with contiguity off

- **Criterion:** For 1,000 random images and colours drawn from a fixed seed recorded in the test, the mask equals the wand
  result with contiguity off (`shapes-and-wand.md` §5.2) over the same source; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_wand_case,
        holds(wand.sample_at(wand.sample(state(K), document(K), sprite(K), target(K), sample(options(K))), seed_x(options(K)), seed_y(options(K))) == colour(K))
        => holds(mask.current_of(cmd.next(cmd:mask.select_by_color(document(K), sprite(K), target(K), colour(K), tolerance(options(K)), sample(options(K)), Replace(), state(K))),
                                 document(K), sprite(K))
                 == mask.current_of(cmd.next(cmd:mask.magic_wand(document(K), sprite(K), target(K),
                                       WandOptions(seed_x(options(K)), seed_y(options(K)), tolerance(options(K)), false, sample(options(K))), Replace(), state(K))),
                                    document(K), sprite(K)))).
evidence := sampled(gen.SelectByColourCase, 1000, "seed").
```

#### AC-PXL-206.2 — The Select by colour tool sends select_by_color, the wand tool sends the wand (ADR-1552)

- **Criterion:** The command that `ToolId::SelectByColor` sends at the end of its press is `cmd:mask.select_by_color` and that of `ToolId::MagicWand` is `cmd:mask.magic_wand`; no other tool of the registry sends either. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sel.tool_command(SelectByColor(), 0) == "cmd:mask.select_by_color"
                   and sel.tool_command(MagicWand(), 0) == "cmd:mask.magic_wand")
    & all(T, tool_id,
        holds(T \== SelectByColor() and T \== MagicWand())
        => holds(sel.tool_command(T, 0) \== "cmd:mask.select_by_color" and sel.tool_command(T, 0) \== "cmd:mask.magic_wand")).
evidence := [concrete, exhaustive].
```

### REQ-PXL-207 — Select all, deselect, reselect, invert

- **Statement:** Select all, deselect, reselect and invert change `current` and `previous` as stated in their command
  definitions.
- **Priority:** must

#### AC-PXL-207.1 — Invert twice is identity

- **Criterion:** For 10,000 random masks on random canvases, `invert(invert(m))` equals `m` exactly (`MaskState` equality);
  zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_mask_state_case,
        holds(mask.current_of(mask.after_invert(mask.after_invert(state(K), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K))
              == mask.current_of(state(K), document(K), sprite(K)))).
evidence := sampled(gen.MaskStateCase, 10000).
```


#### AC-PXL-207.2 — Reselect toggles back

- **Criterion:** For 1,000 random masks on random canvases, the sequence deselect, reselect, reselect returns `current` equal
  to the original selection, and `previous` after the final reselect equals the `previous` of the first reselect step; zero
  mismatches. A selection that is `None` at the start is also covered and gives `None`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_mask_state_case,
        (holds(mask.current_of(state(K), document(K), sprite(K)) \== None())
         => (holds(mask.current_of(mask.after_reselect(mask.after_reselect(mask.after_deselect(state(K), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K))
                    == mask.current_of(state(K), document(K), sprite(K)))
             & holds(mask.previous_of(mask.after_reselect(mask.after_reselect(mask.after_deselect(state(K), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K))
                     == mask.previous_of(mask.after_reselect(mask.after_deselect(state(K), document(K), sprite(K)), document(K), sprite(K)), document(K), sprite(K)))))
        & (holds(mask.current_of(state(K), document(K), sprite(K)) == None() and mask.previous_of(state(K), document(K), sprite(K)) == None())
           => (holds(cmd:mask.reselect(document(K), sprite(K), mask.after_deselect(state(K), document(K), sprite(K))) == Err("mask.no_previous"))
               & holds(mask.current_of(mask.after_deselect(state(K), document(K), sprite(K)), document(K), sprite(K)) == None())))).
evidence := sampled(gen.MaskStateCase, 1000).
```


### REQ-PXL-208 — Modify selection

- **Statement:** Border, expand and contract change the selection by the morphology of `modify-and-slots.md` §2.
- **Priority:** must

#### AC-PXL-208.1 — Morphology matches the reference

- **Criterion:** For 1,000 random masks and amounts 1 to 64, drawn from a fixed seed recorded in the test, the result equals
  the reference morphology of `modify-and-slots.md` §2.2 exactly; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_modify_case, all(Ki, modify_kind,
        holds(1 =< amount(K) and amount(K) =< 64)
        => holds(mask.current_of(cmd.after(state(K), ModifySelection(document(K), sprite(K), Ki, amount(K))), document(K), sprite(K))
                 == mask.stored(mask.morphology(pxl.canvas(sprite_of(state(K), document(K), sprite(K))),
                                                option.value(mask.current_of(state(K), document(K), sprite(K))), Ki, amount(K)))))).
evidence := sampled(gen.ModifySelection, 1000, "seed").
```

### REQ-PXL-209 — Select the content of a layer

- **Statement:** Select the content selects every non-transparent pixel of a cel (§4).
- **Priority:** must

#### AC-PXL-209.1 — Content set

- **Criterion:** For 1,000 random cels in each colour mode, drawn from a fixed seed recorded in the test, the selection equals
  the set of pixels whose alpha is non-zero (RGBA, Grayscale) or whose index is not the transparent index (Indexed); zero
  differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Mo, color_mode, all(K, pxl_content_case,
        holds(colour_mode(sprite_of(state(K), document(K), sprite(K))) == Mo)
        => holds(mask.current_of(cmd.next(cmd:mask.select_layer_content(document(K), sprite(K), target(K), Replace(), state(K))), document(K), sprite(K))
                 == mask.stored(raster.clip_to(mask.content_set(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), Mo),
                                               pxl.canvas(sprite_of(state(K), document(K), sprite(K)))))))).
evidence := sampled_each(gen.ContentCaseOfMode, 1000, "seed").
```

### REQ-PXL-210 — Saved selections

- **Statement:** A sprite holds up to 16 saved selections in slots 0 to 15; save, load and delete operate on them as §6
  states.
- **Priority:** must

#### AC-PXL-210.1 — Save and load round trip

- **Criterion:** For 1,000 random masks and slots, save then load into an empty selection yields the saved mask exactly; zero
  mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slot_case, all(X, mask_combine,
        holds(X == Replace() or X == Add())
        => holds(mask.current_of(cmd.after(cmd.after(cmd.after(state(K), Save(document(K), sprite(K), slot(K))), Deselect(document(K), sprite(K))),
                                          Load(document(K), sprite(K), slot(K), X)), document(K), sprite(K))
                 == mask.current_of(state(K), document(K), sprite(K))))).
evidence := sampled(gen.SaveLoadCase, 1000).
```

### REQ-PXL-211 — Move selection edges

- **Statement:** Move selection edges shifts `current` by `(dx, dy)` without changing any pixel.
- **Priority:** must

#### AC-PXL-211.1 — Move then move back

- **Criterion:** For 1,000 random masks and offsets for which every pixel of the shifted mask stays inside the canvas, moving
  by `(dx, dy)` then `(-dx, -dy)` gives the original mask exactly; zero mismatches. For 1,000 further random masks and offsets
  that do leave pixels outside the canvas, the first move equals the mask shifted by `(dx, dy)` intersected with the canvas
  (or `None` when that is empty), and the second move gives that intersection shifted back; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_shift_case,
        holds(raster.clip_to(raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))
              == raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)))
        => holds(mask.current_of(cmd.after(cmd.after(state(K), Move(document(K), sprite(K), dx(K), dy(K))), Move(document(K), sprite(K), 0 - dx(K), 0 - dy(K))), document(K), sprite(K))
                 == mask.current_of(state(K), document(K), sprite(K))))
    & all(K, pxl_shift_case,
        holds(raster.clip_to(raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))
              \== raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)))
        => (holds(mask.current_of(cmd.after(state(K), Move(document(K), sprite(K), dx(K), dy(K))), document(K), sprite(K))
                  == mask.stored(raster.clip_to(raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K))))))
            & holds(mask.current_of(cmd.after(cmd.after(state(K), Move(document(K), sprite(K), dx(K), dy(K))), Move(document(K), sprite(K), 0 - dx(K), 0 - dy(K))), document(K), sprite(K))
                    == mask.stored(raster.shift(raster.clip_to(raster.shift(option.value(mask.current_of(state(K), document(K), sprite(K))), dx(K), dy(K)), pxl.canvas(sprite_of(state(K), document(K), sprite(K)))), 0 - dx(K), 0 - dy(K)))))).
evidence := [sampled(gen.MaskShiftInside, 1000), sampled(gen.MaskShiftLeaving, 1000)].
```

### REQ-PXL-226 — Clear removes the masked pixels of the scope

- **Statement:** `cmd:image.clear` sets the masked pixels of each scoped cel to the transparent value and changes no other
  pixel; it is one history entry.
- **Priority:** must

#### AC-PXL-226.1 — Clear sets the masked pixels only

- **Criterion:** For 1,000 random cels in each colour mode, with random masks and with no mask, drawn from a fixed seed recorded
  in the test, after `image.clear` every pixel inside the mask (every stored pixel when there is no mask) equals the transparent
  value of the mode, and every other pixel is bit-identical to the input; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Mo, color_mode, all(K, pxl_clear_case,
        holds(colour_mode(sprite_of(state(K), document(K), sprite(K))) == Mo)
        => holds(array.all(pxl.stored_pixels(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K))),
                  P => ( draw.in_mask(sprite_of(state(K), document(K), sprite(K)), fst(P), snd(P))
                         -> pxl.pixel_at(pxl.cel_of_target(pxl.sprite_cleared(K), target(K)), fst(P), snd(P)) == color_mode.empty_value(Mo)
                       ; pxl.pixel_at(pxl.cel_of_target(pxl.sprite_cleared(K), target(K)), fst(P), snd(P))
                         == pxl.pixel_at(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), fst(P), snd(P)) ))))).
evidence := sampled_each(gen.ClearCaseOfMode, 1000, "seed").
```

#### AC-PXL-226.2 — Refusals and skips for clear

- **Criterion:** For 500 random bound sprites with one locked, one reference and one derived image layer: `image.clear` with a
  `Cels` scope naming each of them returns err:image.layer_locked, err:image.layer_not_paintable and err:image.derived_layer
  respectively and changes nothing; with `OpScope::Sprite` the derived cel is bit-identical, its layer is counted in
  `skipped_layers`, and the other layers are cleared as AC-PXL-226.1 requires. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_refusal_case,
        holds(cmd.apply(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), locked(K))]))) == Err("image.layer_locked"))
        & holds(cmd.apply(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), reference(K))]))) == Err("image.layer_not_paintable"))
        & holds(cmd.apply(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), derived(K))]))) == Err("image.derived_layer"))
        & holds(pxl.cel_of_target(sprite_of(cmd.after(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Sprite(sprite(base(K))))), document(base(K)), sprite(base(K))), CelTarget(sprite(base(K)), frame(base(K)), derived(K))) == pxl.cel_of_target(sprite_of(state(base(K)), document(base(K)), sprite(base(K))), CelTarget(sprite(base(K)), frame(base(K)), derived(K))))
        & holds(skipped_layers(pxl.receipt(base(K), Sprite(sprite(base(K))))) == pxl.skippable_layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K)))))
        & holds(array.all(array.filter(map.values(cels(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), Ce => layer(Ce) \== locked(K) and layer(Ce) \== reference(K) and layer(Ce) \== derived(K)), Ce => array.all(pxl.stored_pixels(Ce),
                  P => ( draw.in_mask(sprite_of(state(base(K)), document(base(K)), sprite(base(K))), fst(P), snd(P))
                         -> pxl.pixel_at(pxl.cel_by_id(sprite_of(cmd.after(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Sprite(sprite(base(K))))), document(base(K)), sprite(base(K))), id(Ce)), fst(P), snd(P)) == color_mode.empty_value(colour_mode(sprite_of(state(base(K)), document(base(K)), sprite(base(K)))))
                       ; pxl.pixel_at(pxl.cel_by_id(sprite_of(cmd.after(state(base(K)), ClearMasked(document(base(K)), sprite(base(K)), Sprite(sprite(base(K))))), document(base(K)), sprite(base(K))), id(Ce)), fst(P), snd(P)) == pxl.pixel_at(Ce, fst(P), snd(P)) ))))).
evidence := sampled(gen.BoundSpriteLockedReferenceDerived, 500).
```

## 9. Invariants and tests

- Invariants: INV-PXL-200, INV-PXL-201, INV-PXL-202 (`state.md` §5).
- Test identifiers defined in this file: TEST-PXL-203 to TEST-PXL-207 and TEST-PXL-226. TEST-PXL-200 to TEST-PXL-202 are in
  `state.md` §7; TEST-PXL-208 onward are in `shapes-and-wand.md` and `modify-and-slots.md`.

### TEST-PXL-203 — Verification of AC-PXL-201.1, AC-PXL-201.2, AC-PXL-202.1, AC-PXL-203.1, AC-PXL-203.2

- **Verifies:** AC-PXL-201.1, AC-PXL-201.2, AC-PXL-202.1, AC-PXL-203.1, AC-PXL-203.2
- **Method:** property pixel-set tests of the three shape commands against the centre-test references; the collinear
  degeneracy property of AC-PXL-203.2; the unit cases of `shapes-and-wand.md` §2.2 with their expected sets.

### TEST-PXL-830 — Verification of AC-PXL-830.1, AC-PXL-830.2

- **Verifies:** AC-PXL-830.1, AC-PXL-830.2
- **Method:** unit table of tool to command; UI interaction scripts of the elliptical marquee drag and of the polygonal lasso click sequence, counting the commands sent and the history entries.

### TEST-PXL-833 — Verification of AC-PXL-833.1, AC-PXL-833.2

- **Verifies:** AC-PXL-833.1, AC-PXL-833.2
- **Method:** property test against the integer test of `shapes-and-wand.md` §2.4 written in the test (not computed with the implementation), with the unit cases of §2.4; unit table of the refusals.

### TEST-PXL-204 — Verification of AC-PXL-204.1, AC-PXL-204.2
- **Verifies:** AC-PXL-204.1, AC-PXL-204.2
- **Method:** exhaustive combine table of AC-PXL-204.1 on a 2 × 2 canvas and property tests over every selection command (AC-PXL-204.2).

### TEST-PXL-205 — Verification of AC-PXL-205.1, AC-PXL-206.1, AC-PXL-209.1
- **Verifies:** AC-PXL-205.1, AC-PXL-206.1, AC-PXL-206.2, AC-PXL-209.1
- **Method:** property comparison of the wand, colour and content selections against their reference definitions over the seeded samples of AC-PXL-205.1, AC-PXL-206.1 and AC-PXL-209.1.

### TEST-PXL-206 — Verification of AC-PXL-207.1, AC-PXL-207.2, AC-PXL-208.1, AC-PXL-211.1
- **Verifies:** AC-PXL-207.1, AC-PXL-207.2, AC-PXL-208.1, AC-PXL-211.1
- **Method:** property tests of invert involution, reselect toggling, reference morphology, and move round trip.

### TEST-PXL-207 — Verification of AC-PXL-210.1, AC-PXL-200.1
- **Verifies:** AC-PXL-210.1, AC-PXL-200.1
- **Method:** property tests of save and load round trip and of undo over random command sequences.

### TEST-PXL-226 — Verification of AC-PXL-226.1, AC-PXL-226.2

- **Verifies:** AC-PXL-226.1, AC-PXL-226.2
- **Method:** property test of clear against its definition over seeded cels and masks in all three colour modes (AC-PXL-226.1);
  unit test of the refusals and the skipped counts on bound and unbound sprites (AC-PXL-226.2).

## 10. Surfaces and MCP

Every command above is generated into MCP tools and CLI forms from the command registry (ADR-0010). The MCP tool name is the
command identifier with `.` replaced by `_` (for example `mask_select_rect`, `rulings-r1` R7.1 and ADR-0800); the CLI form is
the namespace followed by the verb with `_` written as `-`. Reading `qry:mask.get` is authorized as data by its query
envelope (ARCH R2.2) and needs the read permission of SEC.

## Generated cases of the criteria

The `formal` blocks of the criteria of this file quantify over generated cases. Each case below is the record that its generator produces; its fields are read by the accessors of the blocks (`state(K)`, `document(K)`, `sprite(K)`).

### type:PxlRectCase

- **Owner:** PXL

```rust
/// A state, a sprite of it and a rectangle (select rectangle, select ellipse, select layer content).
pub struct PxlRectCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub rect: RasterRect,
}
```

### type:PxlPolygonCase

- **Owner:** PXL

```rust
/// A state, a sprite and the vertices of a polygon or lasso.
pub struct PxlPolygonCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub vertices: Vec<Vec2>,
}
```

### type:PxlCollinearCase

- **Owner:** PXL

```rust
/// The integer path q of a collinear lasso and the sub-resolution offsets added to it.
pub struct PxlCollinearCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub q: Vec<(f64, f64)>,   // the integer-valued path
    pub delta: Vec<f64>,   // one offset per vertex, below the snap resolution
}
```

### type:PxlWandCase

- **Owner:** PXL

```rust
/// A state, a sprite, a cel target and the options of the wand (or the colour of select by colour).
pub struct PxlWandCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
    pub options: WandOptions,
    pub colour: PixelValue,
}
```

### type:PxlMaskStateCase

- **Owner:** PXL

```rust
/// A state and a sprite whose mask state the criterion reads.
pub struct PxlMaskStateCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
}
```

### type:PxlModifyCase

- **Owner:** PXL

```rust
/// A state, a sprite and the amount in pixels of a mask modification.
pub struct PxlModifyCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub amount: i32,
}
```

### type:PxlContentCase

- **Owner:** PXL

```rust
/// A state, a sprite and the cel whose content is selected.
pub struct PxlContentCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
}
```

### type:PxlSlotCase

- **Owner:** PXL

```rust
/// A state, a sprite and a saved mask slot.
pub struct PxlSlotCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub slot: SavedMaskSlot,
}
```

### type:PxlShiftCase

- **Owner:** PXL

```rust
/// A state, a sprite and a mask move offset in pixels.
pub struct PxlShiftCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub dx: i32,
    pub dy: i32,
}
```

### type:PxlClearCase

- **Owner:** PXL

```rust
/// A state, a sprite and the cel that a masked clear writes.
pub struct PxlClearCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
}
```

### type:PxlRefusalCase

- **Owner:** PXL

```rust
/// A base case and one layer of each class that a pixel operation refuses.
pub struct PxlRefusalCase {
    pub base: PxlBaseCase,   // the state, sprite and frame of the case
    pub locked: Id<Layer>,
    pub reference: Id<Layer>,
    pub derived: Id<Layer>,
}
```
