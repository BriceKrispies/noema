# FX: editable vector, shape and text layers

Owner: EDIT. Identifiers: REQ-EDIT-150 to REQ-EDIT-153, TEST-EDIT-150 to TEST-EDIT-153, INV-EDIT-150 to INV-EDIT-151. Decision: ADR-1357. Command namespace `vector` (request to ARCH for `contracts.md` §9.1). Stack, mask, transform and bake behaviour of these layers is that of `fx-model.md`, `fx-masks.md`, `fx-transform.md` and `fx-bake.md`; this file defines only their content and its rasterisation.

Reference behaviour (own terms): Figma and Inkscape-style anchors, handles and parametric shapes; Photoshop shape and type layers; the result is always pixels on the sprite's grid.

Parity note: `editor/pixel-editor/tools/text-tool.md` §4B (the Text tool keeps no text, writes pixels) is unchanged. A text layer is a different, additional layer kind that keeps its text and renders with the same engine; the Text tool never creates one unless the user chooses `cmd:vector.text_create` (the tool's "Text layer" option is request row 4 to ASE and is off by default).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.vector_shapes_per_layer_max` | `4096` | shapes | `REQ-EDIT-150` |
| `limit.vector_anchors_per_shape_max` | `4096` | anchors of one path | `REQ-EDIT-151` |
| `limit.vector_anchors_per_layer_max` | `65536` | anchors | `REQ-EDIT-151` |
| `limit.vector_stroke_width_max` | `64` | pixels | `REQ-EDIT-150` |
| `limit.vector_polygon_sides_max` | `64` | sides or star points | `REQ-EDIT-151` |
| `limit.vector_coord_max` | `8388607` | Q8 units per axis (32,767 pixels), signed | `REQ-EDIT-150` |
| `limit.vector_gradient_stops_max` | `32` | stops of a gradient fill | `REQ-EDIT-150` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-150 | Vector layer content and its pixel-aware rasterisation |
| Requirement | REQ-EDIT-151 | Editable geometric shapes and paths |
| Requirement | REQ-EDIT-152 | Editable text layers |
| Requirement | REQ-EDIT-153 | Shape and text parameters are addressable and keyframeable |
| Invariant | INV-EDIT-150 | Rasterisation is a pure integer function of the document |
| Invariant | INV-EDIT-151 | An indexed vector layer produces only palette indices |
| Command | `cmd:vector.layer_create`, `cmd:vector.shape_add`, `cmd:vector.shape_set`, `cmd:vector.shape_remove`, `cmd:vector.shape_reorder`, `cmd:vector.path_edit`, `cmd:vector.shape_to_path`, `cmd:vector.text_create`, `cmd:vector.text_set` | §4 |
| Query | `qry:vector.get`, `qry:vector.hit_test` | §5 |

## 2. Data structures

### type:VectorDoc

- **Owner:** EDIT

```rust
pub struct VectorDoc {
    pub shapes: Vec<VShape>,        // bottom first; at most limit.vector_shapes_per_layer_max
    pub next_shape: u32,            // next ShapeId; never reused
}
pub struct ShapeId(pub u32);
pub struct Fix8(pub i32);           // a coordinate or length in 1/256 pixel; |v| <= limit.vector_coord_max; pixel (x, y) has its centre at (256x + 128, 256y + 128)
pub struct Pt { pub x: Fix8, pub y: Fix8 }
```

### type:ShapeName

- **Owner:** EDIT

```rust
pub struct ShapeName(pub SmolStr);   // 1..=64 Unicode scalar values, no control characters
```

### type:VShape

- **Owner:** EDIT

```rust
pub struct VShape {
    pub id: ShapeId,
    pub name: Option<ShapeName>,        // 1..=64 scalar values
    pub visible: bool,                  // default true
    pub locked: bool,                   // default false; a locked shape refuses edits of its geometry and style
    pub geom: ShapeGeom,
    pub fill: Option<VFill>,
    pub stroke: Option<VStroke>,
    pub fill_rule: FillRule,            // NonZero (default) | EvenOdd
    pub edge: EdgeMode,                 // how pixels at the edge are decided
}
pub enum ShapeGeom {
    Rect { min: Pt, max: Pt, radius: Fix8 },                   // radius 0 = square corners; at most half the shorter side
    Ellipse { centre: Pt, rx: Fix8, ry: Fix8 },
    Polygon { centre: Pt, radius: Fix8, sides: u8, angle: f64 },  // radians, canonical per fx-transform.md section 3 rule 2; sides 3..=limit.vector_polygon_sides_max
    Star { centre: Pt, outer: Fix8, inner: Fix8, points: u8, angle: f64 },   // radians, canonical per fx-transform.md section 3 rule 2
    Line { a: Pt, b: Pt },
    Path(VPath),
}
pub struct VPath { pub subpaths: Vec<Subpath> }
pub struct Subpath { pub anchors: Vec<Anchor>, pub closed: bool }
pub struct Anchor {
    pub pos: Pt,
    pub handle_in: Option<Pt>,          // relative to pos
    pub handle_out: Option<Pt>,         // relative to pos
    pub kind: AnchorKind,               // Corner | Smooth (handles collinear) | Symmetric (collinear, equal length); a constraint kept by the editing commands
}
pub enum EdgeMode {
    Aliased,                            // default: a pixel is on when its centre is inside
    Dithered { tile: DitherTileRef },   // 16 sample points per pixel give a coverage 0..=16, then the ordered rank of the tile decides on or off
    Coverage,                           // Rgba and Grayscale only: alpha = round_half_even(255 * coverage / 16)
}
```

### type:StrokeAlign

- **Owner:** EDIT

```rust
pub enum StrokeAlign { Centre, Inside, Outside }
```

### type:StrokeCap

- **Owner:** EDIT

```rust
pub enum StrokeCap { Butt, Round, Square }
```

### type:StrokeJoin

- **Owner:** EDIT

```rust
pub enum StrokeJoin { Miter { limit_q8: u16 }, Round, Bevel }
```

### type:FillRule

- **Owner:** EDIT

```rust
pub enum FillRule { NonZero, EvenOdd }   // NonZero is the default
```

### type:VFill

- **Owner:** EDIT

```rust
pub enum VFill {
    Solid(ColourRef),
    Linear { stops: Vec<GradientStop>, from: Pt, to: Pt, dither: Option<DitherTileRef> },
    Radial { stops: Vec<GradientStop>, centre: Pt, radius: Fix8, dither: Option<DitherTileRef> },
}
```

`GradientStop` is `fx-model.md` `GradientStop` with `at` read as 0..=255 along the gradient. An indexed layer's gradient needs `dither` or steps at the interval midpoints, as for the gradient map (`fx-model.md` §4.3 rule 3).

### type:VStroke

- **Owner:** EDIT

```rust
pub struct VStroke {
    pub colour: ColourRef,
    pub width: u8,                      // 1..=limit.vector_stroke_width_max, whole pixels
    pub join: StrokeJoin,               // Miter { limit_q8: u16 } | Round | Bevel
    pub cap: StrokeCap,                 // Butt | Round | Square
    pub align: StrokeAlign,             // Centre | Inside | Outside
    pub pixel_perfect: bool,            // width 1 only: the line algorithm and the pixel-perfect filter of raster/raster-algorithms.md
}
```

### type:TextDoc

- **Owner:** EDIT

```rust
pub struct TextDoc {
    pub text: String,                   // limit.text_chars_min to limit.text_chars_max (ASE) scalar values; U+000A separates lines
    pub settings: TextSettings,         // ASE type, as in the Text tool
    pub fill_colour: ColourRef,         // the form of the sprite's colour mode
    pub stroke_colour: ColourRef,
    pub origin: (i32, i32),
    pub anchor: TextAnchor,             // ASE type
    pub box_width: Option<u32>,
}
```

## 3. Rules

1. **Pure integer rasterisation (INV-EDIT-150).** Rendering a `VectorDoc` is `raster(doc, size, mode, palette, overrides)`, a pure function that uses only integer arithmetic (the Q8 coordinates, `i64` intermediates, `isqrt` as in `editor/pixel-editor/tools/text-tool.md` §4A) and the rules below; it produces the same pixels on every platform.
2. **Flattening.** Every curve is flattened to a polyline in Q8: a cubic segment `(p0, c1, c2, p3)` is split by midpoint (de Casteljau, each coordinate `div_floor(a + b + 1, 2)` of the sum) until `max(|cross(c1 - p0, p3 - p0)|, |cross(c2 - p0, p3 - p0)|) <= 16 * length(p3 - p0)` in `i64` with the length replaced by `isqrt` of the squared length (flatness 1/16 pixel), or the depth reaches 10. An `Ellipse` is the 4-segment cubic approximation with the constant 36195/65536 (kappa); a `Rect` with radius is 4 lines and 4 such quarter arcs; a `Polygon` and a `Star` are closed polylines whose vertices are `centre + radius * (cos, sin)(angle)` from `libm::cos` and `libm::sin` (`contracts.md` §10 rule 3) of the angle (step `368640 / sides` in 1/1024 degree), the product rounded half even to Q8.
3. **Fill.** `Aliased`: pixel `(x, y)` is on when the point `(256x + 128, 256y + 128)` is inside the flattened outline under `fill_rule`, with edges owning their top and left boundary (a crossing exactly at the pixel centre counts for the pixel to the right and below). `Dithered` and `Coverage` take 16 sample points at `(256x + 32 + 64i, 256y + 32 + 64j)` for `i, j` in 0..4; `cover = count` in 0..=16; `Dithered` sets the pixel on when the 4 by 4 Bayer rank of the tile at the pixel is below `cover * 16` (`raster/dither-brush.md` §3); `Coverage` is rejected for an indexed sprite (`err:vector.edge_needs_rgba`).
4. **Stroke.** For `width = 1` and `pixel_perfect`: the flattened polyline is drawn with the line algorithm and the pixel-perfect filter of `raster/raster-algorithms.md`, vertices rounded to the pixel containing them (`floor(v / 256)`). Otherwise the stroke polygon is built from convex pieces, each with positive orientation, and filled with `NonZero` so that their union is the stroke: for each flattened segment the rectangle of half-width `w/2` about it (normal `n = (-dy, dx) * (w * 128) / isqrt(dx*dx + dy*dy)` rounded half even per axis, in Q8), for each interior vertex the join piece (Bevel: the triangle of the two outer corners and the vertex; Miter: the bevel triangle extended to the miter point when `miter_length / (w/2) <= limit_q8 / 256`, otherwise a bevel; Round: a fan of `max(4, min(32, w))` triangles on the circle of radius `w/2`), at each open end the cap piece (Square: the rectangle extended by `w/2`; Round: the half fan; Butt: none). `align = Inside` keeps only the stroke pixels that the shape's fill covers, `Outside` only those it does not cover; `Centre` keeps all.
5. **Painting order and colour.** Shapes render in list order, bottom first; for each shape the fill, then the stroke over it. Each `on` pixel takes the colour (Rgba: with the colour's alpha, source-over by `raster/compositing.md` §8.3; Indexed: the index, the indexed rules of `raster/compositing.md` §8.6 do not apply inside a layer: the later write wins). A gradient fill resolves its colour per pixel by `t = clamp(round_half_even(dot / len2 * 255), 0, 255)` for `Linear` and `t = clamp(round_half_even(255 * dist / radius), 0, 255)` for `Radial`, then the stops as the gradient map (`fx-model.md` §4.3).
6. **Text.** A `TextDoc` renders as `cmd:draw.text` would with the same payload fields into an empty buffer (the rendering rule and engine of `editor/pixel-editor/tools/text-tool.md` §4 and §4A), colours converted from `ColourRef`; the font reference must resolve (`err:vector.font_unresolved` is reported by `qry:vector.get`, and the layer then renders nothing).
7. **Bounds.** The rendered buffer covers the union of the shapes' pixel bounds (stroke included) clipped to `limit.fx_eval_area_max` (`fx-model.md`); content outside the canvas is retained and cropped only by the canvas.
8. **Editing keeps the document.** Every vector command works on the `VectorDoc` value; nothing is rasterised into cels except by `cmd:fx.bake`.

## 4. Commands

Every command carries `document: Id<Document>` and `sprite: Id<Sprite>`; a missing layer is `err:layer.not_found`, a layer of another kind is `err:vector.wrong_kind`, a locked shape is `err:vector.shape_locked`.

### cmd:vector.layer_create — Create a vector layer

- **Satisfies:** REQ-EDIT-150
- **Payload:** `VectorLayerCreate { document: Id<Document>, sprite: Id<Sprite>, placement: LayerPlacement, name: LayerName }`
- **Result:** `LayerReceipt` of a layer of kind `Vector` with an empty document.
- **Errors:** err:sprite.not_found, err:layer.invalid_placement, err:layer.limit_exceeded, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:menu.layer.new_vector` and `ui:panel.vector_inspector` "New vector layer"; MCP `vector_layer_create`; CLI `eidovra vector layer`.

### cmd:vector.shape_add — Add a shape

- **Satisfies:** REQ-EDIT-150, REQ-EDIT-151
- **Payload:** `VectorShapeAdd { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, index: Option<u32>, geom: ShapeGeom, fill: Option<VFill>, stroke: Option<VStroke>, fill_rule: FillRule, edge: EdgeMode }`
- **Result:** `ShapeReceipt { layer: Id<Layer>, shape: ShapeId, index: u32 }`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_limit, err:vector.anchor_limit, err:vector.invalid_geometry, err:vector.invalid_style, err:fx.colour_mode_mismatch, err:fx.index_out_of_range, err:vector.edge_needs_rgba
- **Undo:** One entry.
- **Surfaces:** `ui:tool.vector_rect`, `ui:tool.vector_ellipse`, `ui:tool.vector_polygon`, `ui:tool.vector_pen`, `ui:tool.vector_line` of `ui:panel.vector_inspector`; MCP `vector_shape_add`; CLI `eidovra vector add`.

### cmd:vector.shape_set — Change a shape

- **Satisfies:** REQ-EDIT-150, REQ-EDIT-151, REQ-EDIT-153
- **Payload:** `VectorShapeSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, shape: ShapeId, name: Option<Option<ShapeName>>, visible: Option<bool>, locked: Option<bool>, geom: Option<ShapeGeom>, fill: Option<Option<VFill>>, stroke: Option<Option<VStroke>>, fill_rule: Option<FillRule>, edge: Option<EdgeMode> }`
- **Result:** `ShapeReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_not_found, err:vector.shape_locked, err:vector.invalid_geometry, err:vector.invalid_style, err:vector.anchor_limit, err:fx.colour_mode_mismatch, err:fx.index_out_of_range, err:vector.edge_needs_rgba
- **Undo:** One entry (drags coalesce).
- **Surfaces:** `ui:panel.vector_inspector` fields and the shape handles of the viewport; MCP `vector_shape_set`; CLI `eidovra vector set`.

### cmd:vector.shape_remove — Remove a shape

- **Satisfies:** REQ-EDIT-150
- **Payload:** `VectorShapeRemove { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, shape: ShapeId }`
- **Result:** `ShapeReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_not_found, err:vector.shape_locked
- **Undo:** One entry; the shape returns at its index with its id.
- **Surfaces:** `ui:panel.vector_inspector` Delete; MCP `vector_shape_remove`; CLI `eidovra vector remove`.

### cmd:vector.shape_reorder — Change the stacking order of a shape

- **Satisfies:** REQ-EDIT-150
- **Payload:** `VectorShapeReorder { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, shape: ShapeId, to_index: u32 }`
- **Result:** `ShapeReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_not_found, err:vector.invalid_index
- **Undo:** One entry.
- **Surfaces:** `ui:panel.vector_inspector` drag handle, Alt+Up and Alt+Down; MCP `vector_shape_reorder`; CLI `eidovra vector reorder`.

### cmd:vector.path_edit — Edit the anchors of a path

- **Satisfies:** REQ-EDIT-151
- **Payload:** `VectorPathEdit { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, shape: ShapeId, op: PathOp }`; `PathOp` is `InsertAnchor { subpath, after_anchor, t_q16 }` (splits the segment at parameter `t` by de Casteljau, keeping the curve), `DeleteAnchor { subpath, anchor }`, `MoveAnchor { subpath, anchor, to }`, `MoveHandle { subpath, anchor, which: HandleSide, to }` (a `Smooth` or `Symmetric` anchor updates the opposite handle to stay collinear, with equal length for `Symmetric`), `SetKind { subpath, anchor, kind }`, `SetClosed { subpath, closed }`, `AddSubpath { anchors }`, `RemoveSubpath { subpath }`, `Reverse { subpath }`.
- **Result:** `ShapeReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_not_found, err:vector.shape_locked, err:vector.not_a_path, err:vector.invalid_geometry, err:vector.anchor_limit
- **Undo:** One entry.
- **Surfaces:** the Pen and Direct-select tools of `ui:panel.vector_inspector`; MCP `vector_path_edit`; CLI `eidovra vector path`.

### cmd:vector.shape_to_path — Convert a parametric shape to a path

- **Satisfies:** REQ-EDIT-151
- **Payload:** `VectorShapeToPath { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, shape: ShapeId }`
- **Result:** `ShapeReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.shape_not_found, err:vector.shape_locked, err:vector.anchor_limit
- **Undo:** One entry. The path's flattening equals the shape's (AC-EDIT-151.2).
- **Surfaces:** `ui:panel.vector_inspector` "Convert to path"; MCP `vector_shape_to_path`; CLI `eidovra vector to-path`.

### cmd:vector.text_create — Create a text layer

- **Satisfies:** REQ-EDIT-152
- **Payload:** `VectorTextCreate { document: Id<Document>, sprite: Id<Sprite>, placement: LayerPlacement, name: LayerName, text: TextDoc }`
- **Result:** `LayerReceipt` of a layer of kind `Text`.
- **Errors:** err:sprite.not_found, err:layer.invalid_placement, err:layer.limit_exceeded, err:vector.invalid_text, err:vector.font_unresolved, err:fx.colour_mode_mismatch, err:fx.index_out_of_range, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:menu.layer.new_text`, the Text tool's "Text layer" option; MCP `vector_text_create`; CLI `eidovra vector text`.

### cmd:vector.text_set — Edit a text layer

- **Satisfies:** REQ-EDIT-152, REQ-EDIT-153
- **Payload:** `VectorTextSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, text: Option<String>, settings: Option<TextSettings>, fill_colour: Option<ColourRef>, stroke_colour: Option<ColourRef>, origin: Option<(i32, i32)>, anchor: Option<TextAnchor>, box_width: Option<Option<u32>> }`
- **Result:** `LayerReceipt`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind, err:vector.invalid_text, err:vector.font_unresolved, err:fx.colour_mode_mismatch, err:fx.index_out_of_range
- **Undo:** One entry per commit (typing coalesces per edit session of the viewport).
- **Surfaces:** `ui:panel.vector_inspector` text fields and the in-canvas text editor; MCP `vector_text_set`; CLI `eidovra vector text-set`.

## 5. Queries

### qry:vector.get — Read a vector or text document

- **Satisfies:** REQ-EDIT-150, REQ-EDIT-152
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`
- **Result:** `VectorInfo { content: FxContent, bounds: RasterRect, issues: Vec<VectorIssue> }`; `VectorIssue` is `FontUnresolved` or `ClippedToEvalArea`.
- **Errors:** err:layer.not_found, err:vector.wrong_kind

### qry:vector.hit_test — Find the shape, anchor or handle at a point

- **Satisfies:** REQ-EDIT-151
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, at: Pt, tolerance: Fix8 }`
- **Result:** `Option<VectorHit>` where `VectorHit` is `Handle { shape, subpath, anchor, which }`, `Anchor { shape, subpath, anchor }`, `Segment { shape, subpath, anchor, t_q16 }`, `Body { shape }`, tested in this order, topmost shape first; ties by the lowest id.
- **Errors:** err:layer.not_found, err:vector.wrong_kind

## 6. Requirements

### REQ-EDIT-150 — Vector layers rasterised to the pixel grid
- **Statement:** A vector layer keeps its `VectorDoc`; rendering follows §3 (integer arithmetic, centre sampling, no blur), shapes paint in list order with fill under stroke, an indexed layer produces only palette indices, and the layer takes a stack, mask, transform and clip like any layer.
- **Priority:** must

#### AC-EDIT-150.1 — Reference rasterisation
- **Criterion:** For 500 random documents of every `ShapeGeom` variant with fill and stroke in Rgba and indexed modes, the rendered buffer equals an independent integer reference of §3 rules 2 to 5; the same document on the native and the wasm32 build gives equal hashes (the reference run twice with permuted evaluation order is equal). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.vector_doc_case,
        holds(vector.render_hash(D) == vector.reference_render_hash(D))).
evidence := sampled(gen.VectorDocCase, 500).
```

#### AC-EDIT-150.2 — Indexed output and edge modes
- **Criterion:** For 300 random indexed documents every output index is a colour index of the document's shapes or the transparent index; `Dithered` edge coverage 0 gives no pixel and coverage 16 gives all of them; `Coverage` on an indexed sprite is `err:vector.edge_needs_rgba` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.vector_doc_case,
        holds(vector.indexed_output_subset(D)) & holds(vector.dither_edges_hold(D)) & holds(vector.coverage_indexed_code(D) == Err("vector.edge_needs_rgba"))).
evidence := sampled(gen.VectorDocCase, 300).
```

#### AC-EDIT-150.3 — Concrete shapes
- **Criterion:** An aliased `Rect` from (2, 2) to (6, 5) in pixel units fills exactly the 4 by 3 block of pixels (2..6, 2..5); an `Ellipse` of rx = ry = 2 pixels centred on a pixel corner fills 12 pixels; a 1-pixel pixel-perfect `Line` from (0, 0) to (4, 2) draws the pixels of the line algorithm with the pixel-perfect filter.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(vector.rect_pixels(fx.pt_px(2, 2), fx.pt_px(6, 5)) == vector.block(2, 6, 2, 5))
        & holds(vector.pixel_count(vector.ellipse_at_corner(2, 2)) == 12) & holds(vector.line_pixels(fx.pt_px(0, 0), fx.pt_px(4, 2)) == vector.reference_line(0, 0, 4, 2)).
evidence := [concrete, concrete, concrete].
```

### REQ-EDIT-151 — Editable geometric shapes and paths
- **Statement:** Rectangles, ellipses, polygons, stars and lines stay parametric until converted; a path is edited by anchors and handles with the constraints of its anchor kinds; every edit is one command; limits are enforced; hit testing follows §5.
- **Priority:** must

#### AC-EDIT-151.1 — Path edits keep their invariants
- **Criterion:** For 500 random paths and random `PathOp` sequences of 1 to 20 operations, after each operation `Smooth` anchors have collinear handles, `Symmetric` anchors have collinear equal-length handles, `InsertAnchor` leaves the flattened curve unchanged (equal polyline), the anchor counts respect the limits, and a refused operation changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.vector_path_ops_case,
        holds(vector.anchor_constraints_hold(S)) & holds(vector.insert_keeps_curve(S)) & holds(vector.limits_hold(S)) & holds(vector.refusal_changes_nothing(S))).
evidence := sampled(gen.VectorPathOpsCase, 500).
```

#### AC-EDIT-151.2 — Conversion to a path keeps the pixels
- **Criterion:** For 300 random parametric shapes `cmd:vector.shape_to_path` gives a layer whose rendered buffer equals the one before. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.vector_doc_case,
        holds(vector.render_hash_after_to_path(D) == vector.render_hash(D))).
evidence := sampled(gen.VectorDocCase, 300).
```

#### AC-EDIT-151.3 — Hit test order
- **Criterion:** For 300 random documents and points, `qry:vector.hit_test` returns a handle before an anchor before a segment before a body, the topmost shape first, the lowest id on equal depth, and `None` outside every tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, edit.vector_hit_case,
        holds(vector.hit(H) == vector.reference_hit(H))).
evidence := sampled(gen.VectorHitCase, 300).
```

### REQ-EDIT-152 — Editable text layers
- **Statement:** A text layer keeps its `TextDoc` and renders with the Text tool's engine and rule; editing any field re-renders from the document; a missing font renders nothing and is reported; converting to pixels is `cmd:fx.bake`.
- **Priority:** must

#### AC-EDIT-152.1 — Equals the Text tool
- **Criterion:** For 300 random `TextDoc` values (bundled fonts, sizes 1 to 64, fill and stroke on or off, boxes, both anchors) in Rgba and indexed sprites, the text layer's evaluated pixels equal the pixels written by `cmd:draw.text` with the same fields into an empty cel at the same sprite. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, edit.vector_text_case,
        holds(vector.text_layer_hash(T) == vector.draw_text_hash(T))).
evidence := sampled(gen.VectorTextCase, 300).
```

#### AC-EDIT-152.2 — Edit, round trip and refusal
- **Criterion:** `cmd:vector.text_set` followed by its undo restores the layer's document and render hash exactly; a text over `limit.text_chars_max` scalar values or empty is `err:vector.invalid_text`; an unresolved embedded font leaves the layer rendering nothing and `qry:vector.get` lists `FontUnresolved`, with no data lost.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(vector.text_set_undo_restores()) & holds(vector.text_too_long_code() == Err("vector.invalid_text")) & holds(vector.unresolved_font_reported()).
evidence := [concrete, concrete, concrete].
```

### REQ-EDIT-153 — Addressable shape and text parameters
- **Statement:** Shape geometry numbers, fill and stroke colours, widths, and the text origin and colours have `FxParamPath` addresses (`FxParamTarget::Shape` and `FxParamTarget::Text`, request row 5) listed by `qry:fx.params`; `qry:fx.evaluate` with overrides renders the vector document with those values.
- **Priority:** must

#### AC-EDIT-153.1 — Override equals edit
- **Criterion:** For 300 random vector documents and in-range parameter values, rendering with an override equals rendering after `cmd:vector.shape_set` or `cmd:vector.text_set` of the same value; every parameter listed for a shape is addressable.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.vector_param_case,
        holds(vector.render_hash_override(C) == vector.render_hash_after_set(C)) & holds(vector.all_params_listed(C))).
evidence := sampled(gen.VectorParamCase, 300).
```

### INV-EDIT-150 — Rasterisation is a pure integer function
- **Statement:** `raster(doc, size, mode, palette, overrides)` uses no floating-point operation, clock or random source, and equal inputs give equal outputs on every platform.
- **Verification:** static-analysis

### INV-EDIT-151 — An indexed vector layer produces only palette indices
- **Statement:** Every output index of a vector or text layer in an indexed sprite is the index of a colour parameter of its document or the transparent index.
- **Verification:** property

## Tests

### TEST-EDIT-150 — Vector rasterisation
- **Verifies:** AC-EDIT-150.1, AC-EDIT-150.2, AC-EDIT-150.3, INV-EDIT-150, INV-EDIT-151
- **Method:** property tests against an independent integer reference; a static search for floating-point use in the rasteriser.

### TEST-EDIT-151 — Shapes and paths
- **Verifies:** AC-EDIT-151.1, AC-EDIT-151.2, AC-EDIT-151.3
- **Method:** property tests.

### TEST-EDIT-152 — Text layers
- **Verifies:** AC-EDIT-152.1, AC-EDIT-152.2
- **Method:** property and unit tests.

### TEST-EDIT-153 — Parameters
- **Verifies:** AC-EDIT-153.1
- **Method:** property test.

## Terms

- **Vector layer** (`term:vector-layer`): A layer that keeps shapes and paths as data and renders them to pixels on the sprite's grid.
- **Text layer** (`term:text-layer`): A layer that keeps its text and style as data and renders them with the Text tool's engine.

## Generated cases of the criteria

### type:EditVectorDocCase

- **Owner:** EDIT

```rust
pub struct EditVectorDocCase { pub doc: VectorDoc, pub size: SpriteSize, pub mode: ColorMode, pub palette: Option<Palette> }
```

### type:EditVectorPathOpsCase

- **Owner:** EDIT

```rust
pub struct EditVectorPathOpsCase { pub path: VPath, pub ops: Vec<PathOp> }
```

### type:EditVectorHitCase

- **Owner:** EDIT

```rust
pub struct EditVectorHitCase { pub doc: VectorDoc, pub at: Pt, pub tolerance: Fix8 }
```

### type:EditVectorTextCase

- **Owner:** EDIT

```rust
pub struct EditVectorTextCase { pub text: TextDoc, pub mode: ColorMode, pub palette: Option<Palette> }
```

### type:EditVectorParamCase

- **Owner:** EDIT

```rust
pub struct EditVectorParamCase { pub doc: VectorDoc, pub path: FxParamPath, pub value: FxParamValue }
```
