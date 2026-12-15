# Stroke model: the data every drawing tool sends

Owner: PXL (Part A). Every pixel-changing drawing tool except the paint bucket and the gradient
produces its change through one command, `cmd:draw.stroke`. A stroke is one command with its
full point list. The payload is self-contained: the core never reads session tool settings or the
session colour state while applying it. That is what makes a stroke replayable (ADR-0450). [checks: PC-C2-47, PC-C2-48]

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.command_body_max` | `4194304` | bytes | `REQ-PXL-043` |
| `limit.stroke_points_max` | `65536` | points | `REQ-PXL-003` |
| `limit.polygon_points_max` | `10000` | vertices | `REQ-PXL-003` |
| `limit.stroke_curve_points_max` | `4` | points | `REQ-PXL-003` |
| `limit.preview_points_max` | `1000` | points | `REQ-PXL-042` |
| `limit.stroke_sample_bound_max` | `20000000` | samples | `REQ-PXL-043` |
| `limit.stamp_cells_max` | `50000000` | cells | `REQ-PXL-043` |
| `limit.centre_path_max` | `1048576` | entries | `REQ-PXL-043` |
| `limit.preview_changes_max` | `1000000` | pixels | `REQ-PXL-043` |
[checks: AC-PXL-1460.1, AC-PXL-1460.2, AC-PXL-1460.3, AC-PXL-1460.4, AC-PXL-1460.5, AC-PXL-1460.6, AC-PXL-1460.7, AC-PXL-1460.8]

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-002 | Stroke payload is complete and self-contained |
| Requirement | REQ-PXL-003 | Point and timing validation, sampling |
| Requirement | REQ-PXL-004 | One stroke is one undo step |
| Requirement | REQ-PXL-042 | Dry run and preview are exact |
| Requirement | REQ-PXL-043 | Resource limits |
| Requirement | REQ-PXL-044 | Command exposure through generated MCP tools |
| Requirement | REQ-PXL-039 | Drawing performance budget (ADR-0471) |
| Requirement | REQ-PXL-040 | Target resolution: hidden layers, linked cels, absent cels |
| Requirement | REQ-PXL-047 | Determinism across platforms |
| Requirement | REQ-PXL-050 | Payload validation of tool, rotation, closed and symmetry; seed origin |
| Requirement | REQ-PXL-831 | Contour and Polygon fill their interior (defined in `shapes.md`) |
| Requirement | REQ-PXL-832 | Corner radius of Rectangle and FilledRectangle (defined in `shapes.md`) |
| Command | cmd:draw.stroke | Apply one stroke |
| Query | qry:draw.preview | Compute the pixel changes of a stroke without changing state |
| Types | type:ToolId, type:DrawTarget, type:CelTarget, type:StrokeSample, type:PointerButton, type:StrokeInput, type:DrawReceipt, type:PixelChange, type:DrawPreview | Defined in §2 |

Settings types (`type:ToolSettings`) are defined in `colour.md` §3. Brush types are in
`brushes.md`. Ink types are in `ink-modes.md`. Input samples are PLAT's `PointerSample` and `PointerKind`
(`platforms/types.md` §5; rulings-r1 R5.5); PXL defines no input type of its own.

## 2. Data structures

### type:ToolId

- **Owner:** PXL

The complete tool registry of parts A to D. Every tool that the session can select is a variant; there is no
other tool identity. Part A defines the variants and their settings. The behaviour of the selection and slice
variants belongs to parts B and C, which consume this enum.

```rust
pub enum ToolId {
    Pencil,
    Eraser,
    Spray,
    Line,
    Curve,
    Rectangle,
    FilledRectangle,
    Ellipse,
    FilledEllipse,
    Contour,
    Polygon,
    PaintBucket,
    Gradient,
    Blur,
    Jumble,
    Eyedropper,
    Hand,
    Zoom,
    Move,
    RectangularMarquee, // part B: selection
    Lasso,              // part B: selection
    MagicWand,          // part B: selection
    Slice,              // part C: slices
    TileDraw,           // part C: tilemap editing
    EllipticalMarquee,  // part B: selection (ADR-1181); drives cmd:mask.select_ellipse
    PolygonalLasso,     // part B: selection (ADR-1181); drives cmd:mask.select_polygon
    Text,               // text-tool.md (ADR-1181, ADR-1184); drives cmd:draw.text
    Brush,              // pencil-eraser-spray.md section 4A (ADR-1552): a freehand stroke that stamps a custom library brush
    SelectByColor,      // part B: selection (ADR-1552); drives cmd:mask.select_by_color
}
```

Serialised form: the variant name in `snake_case` (ADR-0202), for example `paint_bucket`, `filled_ellipse`,
`rectangular_marquee`, `tile_draw`, `elliptical_marquee`, `polygonal_lasso`, `text`, `brush`, `select_by_color`. This is the only serial form; `ui:` names and icon names map to it, never the
reverse. The command `cmd:tool.select` takes this enum (§2 of `colour.md`).

The registry has 29 variants. Three were appended by ADR-1181 (indices 24 to 26) and two by ADR-1552 (`Brush` 27, `SelectByColor` 28) so that no earlier declaration index changes. Contour and Polygon are single
tools that fill their interior by default (`ToolSettings.shape_filled`, ADR-1182); there is no filled Contour or filled Polygon variant, and the rounded
rectangle is the `corner_radius` setting of Rectangle, FilledRectangle and RectangularMarquee (ADR-1183), not a variant. [checks: AC-PXL-1461.1, AC-PXL-1461.2]

Stroke tools are the variants of §3.1. Bucket and gradient are `cmd:draw.*` commands with their own payloads. Text is `cmd:draw.text` (`text-tool.md`).
The selection variants drive the `cmd:mask.*` commands of `selection/commands.md`: RectangularMarquee `select_rect` or `select_rounded_rect`, EllipticalMarquee `select_ellipse`,
Lasso `select_lasso`, PolygonalLasso `select_polygon`, SelectByColor `select_by_color` (the wand with contiguity off, `selection/shapes-and-wand.md` section 5.2).
Every variant has a toolbar surface and either a default key or the explicit default `none` (`navigation-picking.md` §6). [checks: PC-C2-49]

### type:DrawTarget

- **Owner:** PXL

The target of a drawing command. It is either a cel of a sprite or the pixel entry of an override layer of the
non-destructive model (EDIT; cross-area need PXL-2 of `editor/non-destructive/_interfaces.md`). The enum is closed.

```rust
pub enum DrawTarget {
    Cel(CelTarget),
    Override { layer: Id<OverrideLayer>, binding: Id<RenderBinding>, frame: u32 },
}
```

- `Cel` writes the cel at the intersection of one layer and one frame of a sprite (part C owns `Sprite`, `Frame`,
  `Layer`). The layer must be a paintable image layer (`errors.md`).
- `Override` writes the pixel entry of `(layer, binding, frame)`: `OverrideLayer` and its entries are EDIT's,
  `RenderBinding` is REN's (`rendering/camera.md`), and `frame` is a frame index of the binding's sprite. Its
  translation into `override.pixel_paint` is §4.2.
[checks: PC-C2-50]

### type:CelTarget

- **Owner:** PXL

The cel form of `DrawTarget`.

```rust
pub struct CelTarget {
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
}
```

### type:StrokeSample

- **Owner:** PXL

One stroke sample in raster coordinates (contracts.md §7.2): continuous, origin at the canvas top-left, +x right,
+y down. It is the stroke point of earlier drafts, renamed by rulings-r1 R5.5. It carries every field of PLAT's
`PointerSample` that a stroke records (rulings-r1 R5.4 and R5.5): the phase, the tilt pair and the eraser flag.
The boundary builds it from a PLAT `PointerSample` (`navigation-picking.md` §4). The phase and eraser rules are
§2 rules 7 to 9.

```rust
pub struct StrokeSample {
    pub x: f64,                  // finite, in [-65536.0, 65536.0]
    pub y: f64,                  // finite, in [-65536.0, 65536.0]
    pub pressure: f64,           // finite, in [0.0, 1.0]; mouse input is always 1.0
    pub phase: PointerPhase,     // PLAT's type (platforms/types.md §5): Down, Move, Up or Cancel
    pub tilt: (f64, f64),        // degrees (x, y), each finite in [-90.0, 90.0]; (0.0, 0.0) when no tilt is reported
    pub eraser: bool,            // true while the eraser end of a pen is in contact; false for every other device
    pub t_us: u64,               // microseconds since the stroke started; non-decreasing along points
}
```

### type:StrokeInput

- **Owner:** PXL

The drawing command payload for `cmd:draw.stroke` and `qry:draw.preview`. The boundary builds it
from the pointer stream and the session settings at the moment the stroke began. The core treats
every field as data. [checks: PC-C2-51, AC-PXL-1467.8]

```rust
pub struct StrokeInput {
    pub target: DrawTarget,
    pub tool: ToolId,                 // a stroke tool of §3.1
    pub settings: ToolSettings,       // snapshot of the session tool settings (colour.md §3)
    pub symmetry: SymmetrySettings,   // snapshot of ToolState.symmetry (ADR-0472); axes resolved, never None
    pub colour: PixelValue,           // the colour the boundary chose, already in the sprite's mode (colour.md section 5)
    pub button: PointerButton,        // primary or secondary: foreground or background, and the Shading direction
    pub brush_body: Option<BrushBody>,// resolved body when settings.brush.source is Library; None for BuiltIn (brushes.md section 5)
    pub points: Vec<StrokeSample>,    // meaning per tool: §3.2
    pub closed: bool,                 // polygon only: close the last segment to the first point
    pub rotation: f64,                // radians in [-π, π]; copied from settings.shape_rotation (colour.md §3); rectangle and ellipse tools only
    pub seed: Seed,                   // spray and jumble only; ignored by other tools; see rule 4 below
    pub colour_end: PixelValue,       // the other colour of the foreground and background pair, in the sprite's mode; read only by a gradient dynamic (symmetry-dynamics.md §3.7, ADR-1198)
    pub tiled: TiledMode,             // snapshot of the sprite's Tiled Mode, Off for a caller that omits it (classic-gaps/tiled-drawing.md, ADR-1201)
}
```

The boundary fills `symmetry` from `ToolState` and `rotation` from `settings.shape_rotation`, so the payload
is complete. `symmetry` carries `Some` axes in every enabled direction (`symmetry-dynamics.md` §2.1). [checks: AC-PXL-1467.9, AC-PXL-010.3]

### type:PointerButton

- **Owner:** PXL

The pointer button that began the stroke, as the boundary reports it. A stylus tip is `Primary`
and a stylus barrel button or a right mouse button is `Secondary` (`navigation-picking.md` §3).

```rust
pub enum PointerButton { Primary, Secondary }
```

Rules (`StrokeInput` validation, err:draw.invalid_settings):

1. `brush_body` is `Some` if and only if `settings.brush.source` is `BrushSource::Library`, and its
   `BrushBody` must pass INV-PXL-007. A Library source with `None`, or a BuiltIn source with `Some`,
   is rejected.
2. The core never looks up the brush library. A stroke is replayable from its payload alone, and
   deleting a library brush does not change any stored stroke (ADR-0452).
3. `tool` must equal `settings.tool`. A mismatch returns err:draw.invalid_settings.
4. `rotation` must be finite and in `[−π, π]` (the range of `shape_rotation`, colour.md §3), and is accepted only for Rectangle, FilledRectangle, Ellipse
   and FilledEllipse. A non-zero `rotation` on another tool returns err:draw.invalid_settings; a zero value is
   accepted for every tool. `closed = true` is accepted only for Polygon; on any other tool it returns
   err:draw.invalid_settings. `seed` is ignored by tools other than Spray and Jumble and is stored as given.
5. `seed` is drawn by the boundary, never by the core: the UI draws a fresh seed from OS entropy when the press
   begins a Spray or Jumble stroke; an MCP or CLI caller supplies it, and when it omits the field the boundary
   draws a fresh one. The value is then part of the payload, so an identical gesture with the same payload gives
   the same dots (`navigation-picking.md` §4 rule 8).
6. `symmetry` axes must be `Some` in every enabled direction, and both must be `Some` when a diagonal toggle is on (`symmetry-dynamics.md` §2.2.1), else err:draw.invalid_settings. `colour_end` has the variant of the sprite's colour mode, as `colour` does (a mismatch returns err:draw.color_mode_mismatch, an `Indexed` value outside the palette err:draw.palette_index_out_of_range). `tiled` is any of the four `TiledMode` values and cannot be invalid.
7. **Phases.** No sample has phase `Cancel`; a cancelled gesture sends no command (`navigation-picking.md` §4A), so
   such a payload returns err:draw.invalid_point. `Down` may appear only on the first sample and `Up` only on the
   last sample, else err:draw.invalid_point. `cmd:draw.stroke` requires the last sample to have phase `Up` (a
   one-sample payload is then an `Up` sample), else err:draw.invalid_point. `qry:draw.preview` has no requirement on
   the last phase, so that a stroke still in progress can be previewed.
8. **Eraser end.** All samples of one payload have the same `eraser` value, else err:draw.invalid_point. When it is
   `true` the payload is an erase stroke: `tool` and `settings.tool` must both be `ToolId::Eraser`, else
   err:draw.invalid_settings, and the stroke is computed by the Eraser rules of `pencil-eraser-spray.md` §3. The
   boundary builds such a payload from the pen's eraser end whatever tool is selected, with the Eraser's own
   settings, and does not change the selected tool. A payload with `eraser = false` may use any stroke tool.
9. **Tilt.** Each component of `tilt` is finite and in `[−90.0, 90.0]`, else err:draw.invalid_point. Tilt is stored
   in the payload for replay. No step of §4 reads it, so no pixel depends on tilt in this version. The sample path of
   §4 step 3 interpolates pressure and time only.
[checks: PC-C2-52, PC-C2-53, AC-PXL-1466.1, AC-PXL-1466.2, AC-PXL-1466.3, AC-PXL-1466.4, AC-PXL-1467.10, AC-PXL-1467.11, AC-PXL-1466.5, AC-PXL-1466.6, AC-PXL-1467.12, AC-PXL-1466.7]

### type:DrawReceipt

- **Owner:** PXL

The result of one applied stroke.

```rust
pub struct DrawReceipt {
    pub changed_pixels: u64,          // number of pixels whose value changed
    pub tiles_touched: u32,           // number of tiles copied for the write
    pub bounds: Option<RasterRect>,       // bounding box of changed pixels; None if none changed
}
```

### type:PixelChange

- **Owner:** PXL

One pixel change, as reported by `qry:draw.preview`.

```rust
pub struct PixelChange {
    pub x: i32,
    pub y: i32,
    pub before: PixelValue,
    pub after: PixelValue,
}
```

### type:DrawPreview

- **Owner:** PXL

The result of `qry:draw.preview`.

```rust
pub struct DrawPreview {
    pub changes: Vec<PixelChange>,    // one entry per changed pixel only; at most 1,000,000 entries (§6)
    pub bounds: Option<RasterRect>,
}
```

`Seed` is ARCH's (contracts.md §12). `RasterRect` is a raster rectangle `{x: i32, y: i32, w: u32,
h: u32}` owned by RAS (`_interfaces.md`). `PixelValue` is RAS's (`raster/pixel-buffer.md`; `colour.md` §2 uses it).

## 3. Interpretation of points per tool

### 3.1 Stroke tools

Stroke tools are the tools whose changes are produced by `cmd:draw.stroke`: Pencil, Eraser,
Spray, Brush, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon, Blur,
Jumble. The paint bucket is `cmd:draw.fill` and the gradient is `cmd:draw.gradient`
(`fill-gradient-effects.md`). Blur and Jumble are stroke tools (ADR-0451). Eyedropper, Hand, Zoom and Move never change pixels through
`draw.*` (`navigation-picking.md`). [checks: AC-PXL-1462.1, AC-PXL-1467.1]

### 3.2 Point counts and meaning

| Tool | Points | Meaning | Other fields |
|---|---|---|---|
| Pencil, Eraser, Brush | ≥ 1 | Freehand path samples | Brush: `settings.brush` is a `Library` brush (`pencil-eraser-spray.md` section 4A) |
| Blur, Jumble, Spray | ≥ 1 | Freehand path samples | Spray and Jumble use `seed` |
| Contour | ≥ 1 | Freehand path samples; the path is closed by a segment from the last sample to the first | `settings.shape_filled` (`shapes.md` §4.2) |
| Line | exactly 2 | Start, end | — |
| Curve | 2, 3 or 4 | Start, end, then 0, 1 or 2 control points. 2 points: straight line. 3 points: quadratic Bézier, point 2 is the control point. 4 points: cubic Bézier, points 2 and 3 are the control points | — |
| Rectangle, FilledRectangle, Ellipse, FilledEllipse | exactly 2 | Opposite corners of the bounding box | `rotation`; Rectangle and FilledRectangle also `settings.corner_radius` (`shapes.md` §4.3) |
| Polygon | 2 to 10,000 | Vertices in order | `closed`, `settings.shape_filled` (`shapes.md` §4.2) |
[checks: AC-PXL-1462.2, AC-PXL-1462.3, AC-PXL-1462.4, AC-PXL-1462.5, AC-PXL-1462.6, AC-PXL-1462.7, AC-PXL-1462.8]

Shape constraints (Shift and Ctrl only; the table of `navigation-picking.md` §5.3) are translated into these
fields by the boundary (`shapes.md` §1.2). Alt and Space are tool switches and never reach a payload
(`navigation-picking.md` §5.2). The core never reads modifier keys. [checks: AC-PXL-1467.2, AC-PXL-1467.3]

### 3.3 Stroke gesture states

A stroke tool's payload is sent once, when its gesture commits. Gesture states and their transitions are
in `navigation-picking.md` §4A; the core sees only the committed payload. [checks: AC-PXL-1467.4]

## 4. Pipeline of `draw.stroke`

When the session setting `anim.set_paint_advance` is on, the commands of the advance plan (`cmd:frame.create`, `cmd:cel.link`, `cmd:cel.move` with Copy and `cmd:frame.seek`; `animation/paint-timelapse.md` §2) are sent in the stroke's own envelope, after the stroke command, so that one undo step covers the stroke and its advance (animation request A-3, REQ-ANI-140, applied 2026-12-12). [checks: AC-PXL-1467.5]

The pipeline is the same for execution and for preview. Each step is a pure function of the
previous step's output. The stroke is a synchronous transition bounded by the counts of §6 (ADR-0471; bounded
inline work of ADR-1063, contracts.md §14). [checks: AC-PXL-1463.1, AC-PXL-1463.2, INV-PXL-004]

1. **Validate** the payload against §5 and the limits in §6. Any failure returns the error with no
   state change.
2. **Resolve the target.** For a `Cel` target, find the sprite, frame and layer. The layer must be an image layer and not
   locked; a hidden layer is accepted (REQ-PXL-040). For an `Override` target, resolve the pixel entry as §4.2 states.
   If the cel of `(layer, frame)` is linked
   (`CelContent::Linked(holder)`, ADR-0459), the write goes to the holder's pixels, and every linked cel shows them.
   If no cel exists, the stroke is computed against a transparent image and no cel is created in this step. At commit
   (step 10) a cel is created only when at least one pixel that passed step 9 has a post-stroke value that is not the
   transparent value of the mode; its bounds are the bounding box of those pixels, by the rule of part C
   (`_interfaces.md`). When no such pixel exists (a stroke entirely outside the canvas or the selection, or an erase of
   nothing) no cel is created, as §8 and AC-PXL-040.3 state. The same rule applies to the paint bucket and the gradient
   (`fill-gradient-effects.md` §1.4, §3.4).
3. **Build the sample path** (freehand tools; for shapes, the shape's path in `shapes.md` §3):
   - For each consecutive pair of input points `p`, `q`, let `n = max(1, ceil(2 · |q − p|))`.
     Emit samples `p + (q − p)·k/n` for `k = 1..=n`, after the first point `p0`, which is emitted
     first. This gives at most 0.5 pixel between samples.
   - Interpolate pressure linearly. Interpolate time as integer `t = t_p + floor((t_q − t_p)·k / n)`
     with 128-bit intermediate arithmetic.
4. **Dynamics.** For each sample compute the brush diameter `d` (integer `1..=256`), the brush angle
   (Square and Line) and the ink alpha `a8` (`symmetry-dynamics.md` §3). Velocity is the distance from the previous sample
   divided by the elapsed time in milliseconds. When the elapsed time is 0 the previous velocity is
   reused; the first sample's velocity is 0.
5. **Symmetry.** Each sample produces one copy per enabled mirror (`symmetry-dynamics.md` §2).
   Copies keep the sample's `d`, `a` and time.
6. **Centre pixels and element attributes.** Let the samples of one copy be `s_0 … s_M`, with integer centres
   `c_k = (floor x_k, floor y_k)`. The centre path is built in sample order:
   - `s_0` gives the first element `c_0`, with the attributes `(d, a8, t, pressure)` of `s_0`.
   - For `k = 1..=M`: let `B_k` be the Bresenham cell list from `c_{k−1}` to `c_k` (`ALG-BRESENHAM` below), which
     includes both endpoints. Its first cell `c_{k−1}` is already in the path and is not emitted again. Each
     remaining cell `B_k[j]`, `j = 1..L` with `L = len(B_k) − 1`, is emitted with the attributes of **sample `s_k`**.
   - A sample whose centre equals the previous centre has `L = 0` and emits nothing: its `d`, `a8` and time are not
     used. This is the duplicate-removal rule.
   Every element therefore carries the attributes of the sample that produced it. Bresenham fill-in elements take
   the attributes of the sample at the end of their segment (the one that produced them), so no element is
   attributed to a sample that did not produce it. Symmetry copies run this rule on their own mirrored samples.
[checks: PC-C2-54, AC-PXL-1475.2, AC-PXL-1465.1, AC-PXL-1465.2, AC-PXL-1465.3, AC-PXL-1465.4, AC-PXL-1465.5, AC-PXL-1465.6, AC-PXL-1465.7, AC-PXL-1465.8, AC-PXL-1464.1, AC-PXL-1464.7, AC-PXL-1464.8, AC-PXL-1464.4]

   **ALG-BRESENHAM (the line of this part; owned by RAS).** This part defines no line rasteriser of its own: the cells
   of a line are those of RAS `line_pixels` (`raster/raster-algorithms.md` §8.1, which `raster/_interfaces.md` lists for
   PXL). `bresenham(A, B)`, with `A` and `B` cells, is `line_pixels(A.x, A.y, B.x, B.y)` when `A ≤ B` in lexicographic
   `(x, y)` order, and `reverse(line_pixels(B.x, B.y, A.x, A.y))` otherwise. The only addition of this part is that
   canonical direction, so `bresenham(A, B)` and `bresenham(B, A)` are the same cells in opposite order; both endpoints are
   included. Every consumer of this part (the centre path here, the shapes of `shapes.md` §3 and the Line brush mask of
   `brushes.md` §3.3) calls it. Golden cells (AC-PXL-008.3), which follow from the half-up rounding
   `q(i) = (2·i·m + M) div 2M` of RAS: `bresenham((0,0), (4,2)) = [(0,0),(1,1),(2,1),(3,2),(4,2)]`, and
   `bresenham((4,2), (0,0))` is the same list reversed. The RAS errors cannot occur: a cell coordinate lies in
   `[−65536, 65536]` (§6), so a line has at most 131,073 cells, below `LINE_MAX_PIXELS` (2^20).
7. **Pixel-perfect** (Pencil and Eraser with `pixel_perfect = true` and the conditions of `pencil-eraser-spray.md` §2.2):
   apply RAS `pixel_perfect` (`raster/raster-algorithms.md` §8.2) to the centre path of the non-mirrored copy. Mirrored
   copies are processed by the same function independently. The function only removes elements, so each kept element
   keeps its attributes (`d`, `a8`, time, pressure).
8. **Stamp.** For each centre path element in order, with its diameter `d` and brush shape, apply
   the brush mask of `brushes.md` §3 at the centre. The mask follows the body: a built-in brush uses `d` and its
   shape (§3.1 to §3.3); a Silhouette or Pattern body uses its own cells and ignores `d` (`brushes.md` §3.6). Each
   mask pixel is visited in the mask's fixed row-major order, and the ink of `ink-modes.md` is applied to that pixel
   once per visit with the source value of §4.1. Visits
   are applied sequentially in path order, so a pixel visited twice receives two ink applications.
   The exception is Blur and Jumble (`fill-gradient-effects.md` §4 and §5): they read the
   stroke-start snapshot of the cel and never read pixels written earlier in the same stroke.
9. **Clip.** With `tiled` other than `Off` (`classic-gaps/tiled-drawing.md` §2, ADR-1201) every visited cell is first folded into the canvas on the wrapped axes (and a cell is inside the canvas when its axis wraps), the steps 1 to 8 having run on the unbounded plane; the rest of this step then applies to the folded cell. A visited pixel is written only if it lies inside the sprite canvas and inside the
   active selection mask (owned by part B; if no mask is active every canvas pixel passes). Pixels
   outside the canvas are discarded. The cel image grows, filled with transparent pixels, to
   contain a written pixel that lies inside the canvas but outside the cel bounds. When the growth
   is to the left or above, the cel's stored position moves to the new top-left, so every old pixel
   keeps its canvas position; undo restores the old position and bounds with the old pixels (owner
   decision of 2026-12-12, ADR-1174).
10. **Commit** (execute only). For a `Cel` target, changed tiles are copied on write (ADR-0009). For an `Override`
    target the commit is §4.2 step 4. The write is one history entry (REQ-PXL-004). The receipt is returned. [checks: AC-PXL-1463.3, AC-PXL-008.3]

For `qry:draw.preview` steps 1 to 9 run and the output is `DrawPreview`. For
`ExecutionMode::DryRun` the command runs the same steps and returns the receipt with the state
discarded (contracts.md §4). [checks: AC-PXL-1463.4, INV-PXL-004]

The sample path and the centre path of steps 3 and 6 are restated below for the positions only. Pressure, time and the
attributes `d`, `a8` do not change a pixel for a 1-pixel round brush without dynamics, which is the case the first slice of
`draw.applied_state` covers (ledger WG-6781-C, row 20). `stroke.bresenham` is `ALG-BRESENHAM` of step 6. Each list is
built by one `array.tabulate` or one left fold that appends, so its cost is linear in its length, and the sample path is
computed once per centre path (WG-6867: the earlier forms prepended one element to the rest by recursion, which copies
the rest at every element, and computed the sample path three times).

```noema draw.centre_path
def stroke.seg_steps :: stroke_sample -> stroke_sample -> int.
stroke.seg_steps(P, Q) := max(1, f64.ceil_to_u64(2.0 * stroke.seg_len(P, Q))).

def stroke.lerp_point :: stroke_sample -> stroke_sample -> int -> int -> (f64, f64).
stroke.lerp_point(P, Q, K, N) :=
    Fk is f64.of_int(K), Fn is f64.of_int(N),
    (x(P) + (x(Q) - x(P)) * Fk / Fn, y(P) + (y(Q) - y(P)) * Fk / Fn).

def stroke.segment_samples :: stroke_sample -> stroke_sample -> int -> int -> array((f64, f64)).
stroke.segment_samples(P, Q, N, K) := array.tabulate(max(0, N - K + 1), I, stroke.lerp_point(P, Q, K + I, N)).

def stroke.path_from :: array(stroke_sample) -> int -> array((f64, f64)).
stroke.path_from(Ss, I) :=
    array.fold(stroke.with_segment(Ss), stroke.no_positions, array.tabulate(max(0, array.len(Ss) - 1 - I), J, I + J)).

def stroke.with_segment :: array(stroke_sample) -> array((f64, f64)) -> int -> array((f64, f64)).
stroke.with_segment(Ss, Acc, J) :=
    array.concat(Acc, stroke.segment_samples(array.at(Ss, J), array.at(Ss, J + 1), stroke.seg_steps(array.at(Ss, J), array.at(Ss, J + 1)), 1)).

def stroke.no_positions :: array((f64, f64)).
stroke.no_positions := array.empty().

def stroke.sample_path :: array(stroke_sample) -> array((f64, f64)).
stroke.sample_path(Ss) :=
    ( array.len(Ss) == 0 -> []
    ; array.concat([(x(array.at(Ss, 0)), y(array.at(Ss, 0)))], stroke.path_from(Ss, 0)) ).

def stroke.step_length :: array((f64, f64)) -> int -> f64.
stroke.step_length(Ps, K) :=
    f64.sqrt((fst(array.at(Ps, K)) - fst(array.at(Ps, K - 1))) * (fst(array.at(Ps, K)) - fst(array.at(Ps, K - 1)))
             + (snd(array.at(Ps, K)) - snd(array.at(Ps, K - 1))) * (snd(array.at(Ps, K)) - snd(array.at(Ps, K - 1)))).

def stroke.step_within :: f64 -> array((f64, f64)) -> int -> bool.
stroke.step_within(Bound, Ps, K) := stroke.step_length(Ps, K) =< Bound.

def stroke.floor_at :: array((f64, f64)) -> int -> (int, int).
stroke.floor_at(Ps, I) :=
    case(array.at(Ps, I), [ Mk(X, Y) => (f64.floor_to_i64(X), f64.floor_to_i64(Y)) ]).

def stroke.cells_of :: array((f64, f64)) -> int -> array((int, int)).
stroke.cells_of(Ps, I) := array.tabulate(max(0, array.len(Ps) - I), K, stroke.floor_at(Ps, I + K)).

def stroke.rev_from :: array((int, int)) -> int -> array((int, int)).
stroke.rev_from(A, I) := array.tabulate(max(0, I + 1), K, array.at(A, I - K)).

def stroke.reversed :: array((int, int)) -> array((int, int)).
stroke.reversed(A) := stroke.rev_from(A, array.len(A) - 1).

def stroke.bresenham :: (int, int) -> (int, int) -> array((int, int)).
stroke.bresenham(A, B) :=
    case(A, [ Mk(AX, AY) => case(B, [ Mk(BX, BY) =>
        ( (AX < BX or (AX == BX and AY =< BY))
          -> raster.line_pixels(AX, AY, BX, BY)
          ; stroke.reversed(raster.line_pixels(BX, BY, AX, AY)) ) ]) ]).

def stroke.centre_tail :: array((int, int)) -> int -> array((int, int)).
stroke.centre_tail(B, I) := array.tabulate(max(0, array.len(B) - I), K, array.at(B, I + K)).

def stroke.centre_from :: array((int, int)) -> int -> array((int, int)).
stroke.centre_from(Cs, K) :=
    array.fold(stroke.with_line(Cs), stroke.no_cells, array.tabulate(max(0, array.len(Cs) - K), J, K + J)).

def stroke.with_line :: array((int, int)) -> array((int, int)) -> int -> array((int, int)).
stroke.with_line(Cs, Acc, J) := array.concat(Acc, stroke.centre_tail(stroke.bresenham(array.at(Cs, J - 1), array.at(Cs, J)), 1)).

def stroke.no_cells :: array((int, int)).
stroke.no_cells := array.empty().

def stroke.centre_path :: array(stroke_sample) -> array((int, int)).
stroke.centre_path(Ss) :=
    Cs is stroke.cells_of(stroke.sample_path(Ss), 0),
    ( array.len(Cs) == 0 -> []
    ; array.concat([array.at(Cs, 0)], stroke.centre_from(Cs, 1)) ).
```

### 4.0 First slice of the pipeline as blocks

This block states steps 2, 8, 9 and 10 for the first slice: Pencil, Eraser, Brush, Line, Rectangle, FilledRectangle, Ellipse and
FilledEllipse with the Simple ink in RGBA mode, a 1-pixel round brush, symmetry off, no dynamics, no pixel-perfect, and a target
that is an existing cel or an absent cel. The Eraser is the Simple ink with the transparent colour as its source, or the session background colour on a Background
layer (`draw.ink_template`, `draw.eraser_src`). On a transparent layer, at `a8 = 255`, the mask-colour rule of `ink-modes.md` §2.1
sets the alpha to 0 and canonicalises the colour, which is the Eraser rule of `pencil-eraser-spray.md` §3 at full strength; on
the Background layer the Simple ink paints the background colour (`pencil-eraser-spray.md` §3.1). The Eraser reads neither
`colour` nor `ink`.
An Eraser on a sprite that is not RGBA is refused with `err:draw.not_supported` (`draw.eraser_mode_ok`, row 22 of the decision table): this is the first-slice gate, the same code as every other combination outside the slice, and not a rule of the Eraser, which erases in every colour mode as pixel editor does (`pencil-eraser-spray.md` §3; ADR-1643 item 10). [checks: AC-PXL-006.13, AC-PXL-006.4] Every other tool, ink, brush, option and the
override target is `unreachable("draw.slice.<what>")` (ledger WG-6781-C, "Remaining"). The stamp of a 1-pixel round brush is the centre cell alone (`brushes.md` §3.1 with
`d = 1` gives the mask `{(0, 0)}`), so each centre element of §4 step 6 is one ink application at that cell, in path order
(step 8). Filled shapes are the cells of `shapes.md` §4, one ink application each, and they skip step 8. The outline of an
Ellipse is the cell sequence of `shapes.md` §3.4 and the Ellipse is a stroke of its centre cells, as the Rectangle is. [checks: PC-C2-55, AC-PXL-1468.1, AC-PXL-1468.2, AC-PXL-1468.3, AC-PXL-1468.4]

Step 9 clips each visit to the canvas and to the selection (`draw.in_mask`). Step 10 writes the changed cel. A cel that exists
takes the post-stroke image. Its image grows (step 9) to the smallest rectangle that contains the cel's bounds and every clipped
visit: the frame. The grown image is a new `PixelBuffer` of the frame's size, with the old pixels copied to their place and the
rest transparent, and the cel's position becomes the frame's top-left (`draw.frame_x0`, `draw.frame_y0`). A `PixelBuffer` never
changes its size by a write (ADR-1171, decision D6), so the growth is a new buffer, and the cel bounds are its size (`cels.md`
section 2). When every visit lies inside the cel, the frame is the cel and nothing changes (ledger WG-6781-K2, rows 54 to 56). When the frame is the cel, the stroke paints the cel's own image: `draw.regrow` with no growth and no shift copies every
pixel into a buffer that equals the old one (a `PixelBuffer` keeps only its non-empty tiles, in key order), so the copy is
skipped (WG-6867: it cost one write per pixel of the cel on every stroke).
An absent cel is created only when a written pixel is not the transparent value; its image is the bounding box of those pixels
(step 2) at the top-left of that box, with the id of the replica's allocator (`identity.md` block `alloc`). The work image of an
absent cel is the canvas size, so every clipped visit lies inside it. [checks: PC-C2-56, PC-C2-57, AC-PXL-1464.1, AC-PXL-1464.2, AC-PXL-1464.3]

```noema draw.slice
def draw.first :: stroke_input -> stroke_sample.
draw.first(P) := array.at(points(P), 0).

def draw.second :: stroke_input -> stroke_sample.
draw.second(P) := array.at(points(P), 1).

def draw.on_background :: app_state -> stroke_input -> bool.
draw.on_background(State, P) :=
    case(target(P),
         [ Cel(C) => case(target.holder(State, target(P)),
                          [ None() => false,
                            Some(Dc) => case(target.sprite(State, target(P)),
                                             [ None() => false,
                                               Some(Sp) => flags.background(flags(layer.of(State, id(Dc), id(Sp), layer(C)))) ]) ]),
           Override(_, _, _) => false ]).

def draw.eraser_src :: app_state -> stroke_input -> pixel_value.
draw.eraser_src(State, P) :=
    ( draw.on_background(State, P) -> background(colour.state(State)) ; Rgba(Rgba8(0, 0, 0, 0)) ).

def draw.ink_template :: app_state -> stroke_input -> ink_params.
draw.ink_template(State, P) :=
    case(tool(settings(P)),
         [ Eraser() => InkParams(Simple(), draw.eraser_src(State, P), 255, None(), draw.transparent_index(State, target(P))),
           _ => InkParams(ink(settings(P)), colour(P), 255, None(), draw.transparent_index(State, target(P))) ]).

def draw.transparent_index :: app_state -> draw_target -> palette_index.
draw.transparent_index(State, T) :=
    case(target.sprite(State, T),
         [ None() => PaletteIndex(0),
           Some(Sp) => case(colour_mode(Sp), [ Indexed(T) => T, Rgba() => PaletteIndex(0), Grayscale() => PaletteIndex(0) ]) ]).

def stroke.cells_centre :: array((int, int)) -> array((int, int)).
stroke.cells_centre(Cs) :=
    ( array.len(Cs) == 0 -> []
    ; array.concat([array.at(Cs, 0)], stroke.centre_from(Cs, 1)) ).

def draw.is_round :: built_in_shape -> bool.
draw.is_round(S) := case(S, [ Round() => true, _ => false ]).

def draw.dyn_off :: dynamic -> bool.
draw.dyn_off(D) := case(D, [ Dynamic(S, _, _, _, _) => case(S, [ None() => true, _ => false ]) ]).

def draw.no_dynamics :: dynamics_settings -> bool.
draw.no_dynamics(D) :=
    case(D, [ DynamicsSettings(A, B, C, G) => draw.dyn_off(A) and draw.dyn_off(B) and draw.dyn_off(C) and draw.dyn_off(G) ]).

def draw.static_at :: stroke_input -> int -> bool.
draw.static_at(P, K) :=
    draw.dynamics_d(P, K) == tool.static_diameter(settings(P))
    and draw.dynamics_angle(P, K) == tool.static_angle(settings(P))
    and draw.dynamics_a8(P, K) == 255.

def draw.tool_in_slice :: tool_id -> bool.
draw.tool_in_slice(T) :=
    case(T, [ Pencil() => true, Eraser() => true, Brush() => true, Line() => true, Rectangle() => true,
              FilledRectangle() => true, Ellipse() => true, FilledEllipse() => true, _ => false ]).

def draw.brush_in_slice :: brush_choice -> bool.
draw.brush_in_slice(B) :=
    case(source(B), [ BuiltIn(X) => diameter(X) == 1 and draw.is_round(shape(X)), Library(_) => false ]).

def draw.rect_in_slice :: stroke_input -> bool.
draw.rect_in_slice(P) :=
    case(tool(settings(P)),
         [ Rectangle() => corner_radius(settings(P)) == 0 and rotation(P) == 0.0,
           FilledRectangle() => corner_radius(settings(P)) == 0 and rotation(P) == 0.0,
           _ => true ]).

def draw.cells_supported :: stroke_input -> bool.
draw.cells_supported(P) :=
    draw.tool_in_slice(tool(settings(P))) and stroke.copy_factor(symmetry(P)) == 1.0
    and draw.brush_in_slice(brush(settings(P))) and draw.no_dynamics(dynamics(settings(P)))
    and pixel_perfect(settings(P)) == false and draw.rect_in_slice(P).

def draw.ink_supported :: ink_params -> bool.
draw.ink_supported(Ps) :=
    case(ink(Ps), [ Simple() => case(src(Ps), [ Rgba(_) => a8(Ps) == 255, _ => false ]), _ => false ]).

def draw.sprite_rgba :: app_state -> stroke_input -> bool.
draw.sprite_rgba(State, P) :=
    case(target.sprite(State, target(P)),
         [ None() => false,
           Some(Sp) => case(colour_mode(Sp), [ Rgba() => true, Grayscale() => false, Indexed(_) => false ]) ]).

def draw.eraser_mode_ok :: app_state -> stroke_input -> bool.
draw.eraser_mode_ok(State, P) :=
    case(tool(settings(P)), [ Eraser() => draw.sprite_rgba(State, P), _ => true ]).

def draw.slice_supported :: app_state -> stroke_input -> bool.
draw.slice_supported(State, P) :=
    target.is_cel(target(P)) and draw.cells_supported(P) and draw.ink_supported(draw.ink_template(State, P))
    and ink_opacity(settings(P)) == 255 and draw.eraser_mode_ok(State, P).

def draw.slice_cells :: stroke_input -> array((int, int)).
draw.slice_cells(P) := ( draw.cells_supported(P) -> draw.slice_tool(P) ; [] ).

def draw.slice_tool :: stroke_input -> array((int, int)).
draw.slice_tool(P) :=
    case(tool(settings(P)),
         [ Pencil() => stroke.centre_path(points(P)),
           Eraser() => stroke.centre_path(points(P)),
           Brush() => stroke.centre_path(points(P)),
           Line() => stroke.cells_centre([ shape.point_cell(draw.first(P)), shape.point_cell(draw.second(P)) ]),
           Rectangle() => shape.rect_outline(P),
           FilledRectangle() => shape.frect_cells(P),
           Ellipse() => shape.ellipse_outline(P),
           FilledEllipse() => shape.ellipse_fill_cells(P),
           _ => [] ]).

def draw.stamp_work :: stroke_input -> int.
draw.stamp_work(P) :=
    case(tool(settings(P)), [ FilledRectangle() => 0, FilledEllipse() => 0, _ => array.len(draw.slice_cells(P)) * 1 ]).

def stroke.stamp_work_exceeded :: stroke_input -> int -> int -> bool.
stroke.stamp_work_exceeded(P, StampMax, CentreMax) :=
    draw.stamp_work(P) > StampMax
    or ( pixel_perfect(settings(P)) == true and array.len(draw.slice_cells(P)) > CentreMax ).

def draw.first_cel :: array(cel) -> option(cel).
draw.first_cel(Cs) := ( array.len(Cs) == 0 -> None() ; Some(array.at(Cs, 0)) ).

def draw.holder_cel :: sprite -> cel -> cel.
draw.holder_cel(Sp, C0) :=
    case(content(C0), [ Linked(H) => case(map.find(cels(Sp), H), [ Some(X) => X, None() => C0 ]), _ => C0 ]).

def draw.write_cel :: sprite -> draw_target -> option(cel).
draw.write_cel(Sp, T) :=
    case(T,
         [ Cel(C) => case(draw.first_cel(array.filter(cel.on_crossing(layer(C), frame(C)), map.values(cels(Sp)))),
                          [ None() => None(), Some(C0) => Some(draw.holder_cel(Sp, C0)) ]),
           Override(_, _, _) => None() ]).

def draw.blank_image :: sprite -> pixel_buffer.
draw.blank_image(Sp) := PixelBuffer(colour_mode(Sp), width(size(Sp)), height(size(Sp)), map.empty()).

def draw.image_of :: sprite -> cel -> pixel_buffer.
draw.image_of(Sp, WC) := case(content(WC), [ Image(B) => B, _ => draw.blank_image(Sp) ]).

def draw.base_image :: sprite -> draw_target -> pixel_buffer.
draw.base_image(Sp, T) :=
    case(draw.write_cel(Sp, T),
         [ Some(WC) => draw.image_of(Sp, WC), None() => draw.blank_image(Sp) ]).

def draw.origin_x :: sprite -> draw_target -> int.
draw.origin_x(Sp, T) := case(draw.write_cel(Sp, T), [ Some(WC) => x(position(WC)), None() => 0 ]).

def draw.origin_y :: sprite -> draw_target -> int.
draw.origin_y(Sp, T) := case(draw.write_cel(Sp, T), [ Some(WC) => y(position(WC)), None() => 0 ]).

def draw.in_mask :: sprite -> int -> int -> bool.
draw.in_mask(Sp, X, Y) :=
    case(current(mask(Sp)), [ None() => true, Some(M) => raster.mask_contains(M, X, Y) ]).

def draw.clip_cell :: sprite -> (int, int) -> bool.
draw.clip_cell(Sp, Cell) :=
    case(Cell, [ Mk(X, Y) => X >= 0 and Y >= 0 and X < width(size(Sp)) and Y < height(size(Sp))
                             and draw.in_mask(Sp, X, Y) ]).

def draw.nonempty :: pixel_buffer -> (int, int) -> bool.
draw.nonempty(Buf, Cell) :=
    case(Cell, [ Mk(X, Y) => \+ (ras.pixel_at(Buf, X, Y) == color_mode.empty_value(mode(Buf))) ]).

def draw.paint_one :: pixel_buffer -> int -> int -> ink_params -> (int, int) -> pixel_buffer.
draw.paint_one(B, OX, OY, Ps, Cell) :=
    case(Cell, [ Mk(X, Y) => pixel_buffer.set(B, X - OX, Y - OY,
                                              ink.apply(Ps, ras.pixel_at(B, X - OX, Y - OY))) ]).

def draw.paint_from :: pixel_buffer -> int -> int -> ink_params -> array((int, int)) -> int -> pixel_buffer.
draw.paint_from(B, OX, OY, Ps, Vis, I) :=
    ( I >= array.len(Vis) -> B
    ; draw.paint_from(draw.paint_one(B, OX, OY, Ps, array.at(Vis, I)), OX, OY, Ps, Vis, I + 1) ).

def draw.frame_x0 :: sprite -> draw_target -> array((int, int)) -> int.
draw.frame_x0(Sp, T, Vis) := array.fold(draw.min_x_step, draw.origin_x(Sp, T), Vis).

def draw.frame_y0 :: sprite -> draw_target -> array((int, int)) -> int.
draw.frame_y0(Sp, T, Vis) := array.fold(draw.min_y_step, draw.origin_y(Sp, T), Vis).

def draw.frame_x1 :: sprite -> draw_target -> array((int, int)) -> int.
draw.frame_x1(Sp, T, Vis) :=
    array.fold(draw.max_x_step, draw.origin_x(Sp, T) + width(draw.base_image(Sp, T)) - 1, Vis).

def draw.frame_y1 :: sprite -> draw_target -> array((int, int)) -> int.
draw.frame_y1(Sp, T, Vis) :=
    array.fold(draw.max_y_step, draw.origin_y(Sp, T) + height(draw.base_image(Sp, T)) - 1, Vis).

def draw.regrow_step :: pixel_buffer -> int -> int -> pixel_buffer -> int -> pixel_buffer.
draw.regrow_step(Old, DX, DY, Acc, I) :=
    pixel_buffer.set(Acc, I rem width(Old) + DX, I / width(Old) + DY,
                     ras.pixel_at(Old, I rem width(Old), I / width(Old))).

def draw.regrow :: pixel_buffer -> int -> int -> int -> int -> pixel_buffer.
draw.regrow(Old, NW, NH, DX, DY) :=
    array.fold(draw.regrow_step(Old, DX, DY), PixelBuffer(mode(Old), NW, NH, map.empty()),
               array.range(0, width(Old) * height(Old))).

def draw.grown_base :: sprite -> draw_target -> array((int, int)) -> pixel_buffer.
draw.grown_base(Sp, T, Vis) :=
    draw.regrow(draw.base_image(Sp, T),
                draw.frame_x1(Sp, T, Vis) - draw.frame_x0(Sp, T, Vis) + 1,
                draw.frame_y1(Sp, T, Vis) - draw.frame_y0(Sp, T, Vis) + 1,
                draw.origin_x(Sp, T) - draw.frame_x0(Sp, T, Vis),
                draw.origin_y(Sp, T) - draw.frame_y0(Sp, T, Vis)).

def draw.final_image :: sprite -> draw_target -> ink_params -> array((int, int)) -> pixel_buffer.
draw.final_image(Sp, T, Ps, Vis) :=
    Base is draw.base_image(Sp, T),
    X0 is draw.frame_x0(Sp, T, Vis),
    Y0 is draw.frame_y0(Sp, T, Vis),
    ( X0 == draw.origin_x(Sp, T) and Y0 == draw.origin_y(Sp, T)
      and draw.frame_x1(Sp, T, Vis) == X0 + width(Base) - 1 and draw.frame_y1(Sp, T, Vis) == Y0 + height(Base) - 1
      -> draw.paint_from(Base, X0, Y0, Ps, Vis, 0)
    ; draw.paint_from(draw.grown_base(Sp, T, Vis), X0, Y0, Ps, Vis, 0) ).

def draw.clipped :: sprite -> array((int, int)) -> array((int, int)).
draw.clipped(Sp, Vis) := array.filter(draw.clip_cell(Sp), Vis).

def draw.cell_x :: (int, int) -> int.
draw.cell_x(C) := case(C, [ Mk(X, _) => X ]).

def draw.cell_y :: (int, int) -> int.
draw.cell_y(C) := case(C, [ Mk(_, Y) => Y ]).

def draw.min_x_step :: int -> (int, int) -> int.
draw.min_x_step(A, C) := ( A < draw.cell_x(C) -> A ; draw.cell_x(C) ).

def draw.max_x_step :: int -> (int, int) -> int.
draw.max_x_step(A, C) := ( A > draw.cell_x(C) -> A ; draw.cell_x(C) ).

def draw.min_y_step :: int -> (int, int) -> int.
draw.min_y_step(A, C) := ( A < draw.cell_y(C) -> A ; draw.cell_y(C) ).

def draw.max_y_step :: int -> (int, int) -> int.
draw.max_y_step(A, C) := ( A > draw.cell_y(C) -> A ; draw.cell_y(C) ).

def draw.rebase_one :: pixel_buffer -> pixel_buffer -> (int, int) -> int -> int -> pixel_buffer.
draw.rebase_one(Acc, Src, Cell, PX, PY) :=
    case(Cell, [ Mk(X, Y) => pixel_buffer.set(Acc, X - PX, Y - PY, ras.pixel_at(Src, X, Y)) ]).

def draw.rebase :: pixel_buffer -> pixel_buffer -> array((int, int)) -> int -> int -> int -> pixel_buffer.
draw.rebase(Acc, Src, Vis, PX, PY, I) :=
    ( I >= array.len(Vis) -> Acc
    ; draw.rebase(draw.rebase_one(Acc, Src, array.at(Vis, I), PX, PY), Src, Vis, PX, PY, I + 1) ).

def draw.rect_x :: raster_rect -> int.
draw.rect_x(R) := case(R, [ RasterRect(X, _, _, _) => X ]).

def draw.rect_y :: raster_rect -> int.
draw.rect_y(R) := case(R, [ RasterRect(_, Y, _, _) => Y ]).

def draw.rect_w :: raster_rect -> int.
draw.rect_w(R) := case(R, [ RasterRect(_, _, W, _) => W ]).

def draw.rect_h :: raster_rect -> int.
draw.rect_h(R) := case(R, [ RasterRect(_, _, _, H) => H ]).

def draw.create_cel :: app_state -> replica_id -> id(document) -> sprite -> id(layer) -> id(frame)
                       -> pixel_buffer -> array((int, int)) -> int -> int -> int -> int -> app_state.
draw.create_cel(S, R, D, Sp, L, F, Buf, Nz, PX, PY, W, H) :=
    C is array.at(alloc.sequence(project(S), R, 1), 0),
    NewC is cel.make(C, L, F, draw.rebase(PixelBuffer(mode(Buf), W, H, map.empty()), Buf, Nz, PX, PY, 0), Position(PX, PY)),
    alloc.advance(sprite.with_cel_written(S, D, sprite.with_cels(Sp, map.insert(cels(Sp), C, NewC)), C), R, 1).

def draw.write_absent :: app_state -> replica_id -> id(document) -> sprite -> draw_target -> ink_params -> array((int, int)) -> app_state.
draw.write_absent(S, R, D, Sp, T, Ps, Vis) :=
    Buf is draw.final_image(Sp, T, Ps, Vis),
    Nz is array.filter(draw.nonempty(Buf), Vis),
    case(draw.bounds_of(Nz),
         [ None() => S,
           Some(BB) => case(T, [ Cel(C) => draw.create_cel(S, R, D, Sp, layer(C), frame(C), Buf, Nz,
                                                           draw.rect_x(BB), draw.rect_y(BB), draw.rect_w(BB), draw.rect_h(BB)),
                                 Override(_, _, _) => S ]) ]).

def cel.with_content :: cel -> cel_content -> cel.
cel.with_content(C, K) := Cel(id(C), layer(C), frame(C), K, position(C), opacity(C), z_index(C), user_data(C)).

def cel.with_content_at :: cel -> cel_content -> position -> cel.
cel.with_content_at(C, K, P) := Cel(id(C), layer(C), frame(C), K, P, opacity(C), z_index(C), user_data(C)).

def draw.write_existing :: app_state -> id(document) -> sprite -> cel -> pixel_buffer -> int -> int -> app_state.
draw.write_existing(S, D, Sp, WC, Out, FX, FY) :=
    sprite.with_cel_written(S, D, sprite.with_cels(Sp, map.insert(cels(Sp), id(WC),
                            cel.with_content_at(WC, Image(Out), Position(FX, FY)))), id(WC)).

def draw.commit_in :: app_state -> replica_id -> id(document) -> draw_target -> ink_params -> array((int, int)) -> sprite -> app_state.
draw.commit_in(S, R, D, T, Ps, Vis, Sp) :=
    case(draw.write_cel(Sp, T),
         [ Some(WC) => draw.write_existing(S, D, Sp, WC, draw.final_image(Sp, T, Ps, Vis),
                                           draw.frame_x0(Sp, T, Vis), draw.frame_y0(Sp, T, Vis)),
           None() => draw.write_absent(S, R, D, Sp, T, Ps, Vis) ]).

def draw.commit :: app_state -> replica_id -> draw_target -> ink_params -> array((int, int)) -> app_state.
draw.commit(S, R, T, Ps, Vis) :=
    case(target.holder(S, T),
         [ None() => S,
           Some(Dc) => case(target.sprite(S, T),
                            [ None() => S,
                              Some(Sp) => draw.commit_in(S, R, id(Dc), T, Ps, draw.clipped(Sp, Vis), Sp) ]) ]).

def draw.applied_state :: app_state -> replica_id -> stroke_input -> app_state.
draw.applied_state(S, R, P) :=
    draw.commit(S, R, target(P), draw.ink_template(S, P), draw.slice_cells(P)).

def draw.same_cell :: (int, int) -> (int, int) -> bool.
draw.same_cell(A, B) :=
    case(A, [ Mk(AX, AY) => case(B, [ Mk(BX, BY) => AX == BX and AY == BY ]) ]).

def draw.base_at :: pixel_buffer -> int -> int -> int -> int -> pixel_value.
draw.base_at(Base, BX, BY, X, Y) :=
    ( X - BX >= 0 and Y - BY >= 0 and X - BX < width(Base) and Y - BY < height(Base)
      -> ras.pixel_at(Base, X - BX, Y - BY) ; ras.empty_value(mode(Base)) ).

def draw.view_differs :: pixel_buffer -> int -> int -> pixel_buffer -> int -> int -> (int, int) -> bool.
draw.view_differs(Base, BX, BY, Final, OX, OY, Cell) :=
    case(Cell, [ Mk(X, Y) => \+ (draw.base_at(Base, BX, BY, X, Y) == ras.pixel_at(Final, X - OX, Y - OY)) ]).

def draw.first_step :: array((int, int)) -> map(position, int) -> int -> map(position, int).
draw.first_step(Vis, M, I) :=
    case(array.at(Vis, I), [ Mk(X, Y) => ( map.has(M, Position(X, Y)) -> M ; map.insert(M, Position(X, Y), I) ) ]).

def draw.first_seen :: array((int, int)) -> map(position, int) -> int -> bool.
draw.first_seen(Vis, M, I) := case(array.at(Vis, I), [ Mk(X, Y) => map.get(M, Position(X, Y)) == I ]).

def draw.changed_at :: array((int, int)) -> map(position, int) -> pixel_buffer -> int -> int -> pixel_buffer -> int -> int -> int -> bool.
draw.changed_at(Vis, M, Base, BX, BY, Final, OX, OY, I) :=
    draw.first_seen(Vis, M, I) and draw.view_differs(Base, BX, BY, Final, OX, OY, array.at(Vis, I)).

def draw.changed_from :: array((int, int)) -> pixel_buffer -> int -> int -> pixel_buffer -> int -> int -> array((int, int)).
draw.changed_from(Vis, Base, BX, BY, Final, OX, OY) :=
    M is array.fold(draw.first_step(Vis), map.empty(), array.range(0, array.len(Vis))),
    Is is array.filter(draw.changed_at(Vis, M, Base, BX, BY, Final, OX, OY), array.range(0, array.len(Vis))),
    array.tabulate(array.len(Is), K, array.at(Vis, array.at(Is, K))).

def draw.tile_step :: map(tile_coord, bool) -> (int, int) -> map(tile_coord, bool).
draw.tile_step(M, C) := map.insert(M, TileCoord(ras.tile_x(draw.cell_x(C)), ras.tile_y(draw.cell_y(C))), true).

def draw.tiles_count :: array((int, int)) -> int.
draw.tiles_count(Ch) := map.size(array.fold(draw.tile_step, map.empty(), Ch)).

def draw.bounds_of :: array((int, int)) -> option(raster_rect).
draw.bounds_of(Ch) :=
    ( array.len(Ch) == 0 -> None()
    ; Some(RasterRect(array.fold(draw.min_x_step, draw.cell_x(array.at(Ch, 0)), Ch),
                      array.fold(draw.min_y_step, draw.cell_y(array.at(Ch, 0)), Ch),
                      array.fold(draw.max_x_step, draw.cell_x(array.at(Ch, 0)), Ch)
                        - array.fold(draw.min_x_step, draw.cell_x(array.at(Ch, 0)), Ch) + 1,
                      array.fold(draw.max_y_step, draw.cell_y(array.at(Ch, 0)), Ch)
                        - array.fold(draw.min_y_step, draw.cell_y(array.at(Ch, 0)), Ch) + 1)) ).

def draw.receipt_in :: sprite -> draw_target -> ink_params -> array((int, int)) -> draw_receipt.
draw.receipt_in(Sp, T, Ps, Vis) :=
    OX is draw.frame_x0(Sp, T, Vis),
    OY is draw.frame_y0(Sp, T, Vis),
    Final is draw.final_image(Sp, T, Ps, Vis),
    Ch is draw.changed_from(draw.clipped(Sp, Vis), draw.base_image(Sp, T), draw.origin_x(Sp, T), draw.origin_y(Sp, T), Final, OX, OY),
    DrawReceipt(array.len(Ch), draw.tiles_count(Ch), draw.bounds_of(Ch)).

def draw.receipt_for :: app_state -> draw_target -> ink_params -> array((int, int)) -> draw_receipt.
draw.receipt_for(S, T, Ps, Vis) :=
    case(target.sprite(S, T),
         [ None() => unreachable("draw.target-checked-by-row"),
           Some(Sp) => draw.receipt_in(Sp, T, Ps, Vis) ]).

def draw.receipt :: app_state -> stroke_input -> draw_receipt.
draw.receipt(S, P) := draw.receipt_for(S, target(P), draw.ink_template(S, P), draw.slice_cells(P)).
```

## 4.1 Ink and pointer use

The source value `src` of each stamp visit is fixed by the body, and this is the only rule for it:

| Stamp body | `src` of the ink (`ink-modes.md` §2) | `colour` read |
|---|---|---|
| Built-in brush (Round, Square, Line) | `colour` | yes |
| Silhouette | the body's `tint`, converted to the sprite mode by RAS (`colour.md` §5) | no |
| Pattern | the pattern pixel at the visit (`brushes.md` §3.7), RGBA with its own alpha, converted by RAS | no |
[checks: AC-PXL-1469.1, AC-PXL-1469.2, AC-PXL-1469.3]

Silhouette strokes paint the stored tint, not the foreground colour: the colour of a Silhouette brush is saved with
the brush (`brushes.md` §3.6, S5), and recolouring it is the only way to change it. The `a8` of the ink is the
dynamics alpha scaled by the ink opacity (`ink-modes.md` §2.6) in every case. The Shading ink uses `button` for its direction and never reads any source value
(`ink-modes.md` §4). Eraser reads neither `colour` nor `ink` (`pencil-eraser-spray.md` §3). Spray places single
dots and uses no body (`pencil-eraser-spray.md` §4). [checks: AC-PXL-1469.4, AC-PXL-1469.5, AC-PXL-1469.6, AC-PXL-1469.7]

### 4.2 Override targets (EDIT cross-area need PXL-2)

A drawing command whose `target` is `DrawTarget::Override { layer, binding, frame }` draws into the pixel entry of
that binding frame, and the non-destructive model records the result. The steps of §4 apply with these differences: [unchecked: see docs/prose-pilot-unchecked.md]

1. **Gates.** The gates of `cmd:override.pixel_paint` (`editor/non-destructive/overrides-commands.md`, its
   Algorithm step 1) run in step 2 and return that command's codes. The binding must exist, `frame` must be below
   the sprite's frame count, and the sprite's colour mode must equal the mode of the payload colours.
2. **Canvas.** The raster of the stroke is the view raster of the binding (`view_hash(binding)` of EDIT,
   `editor/non-destructive/model.md` §9.1), not the sprite canvas. Step 9 clips to that view raster.
3. **Source snapshot.** Blur and Jumble read the stroke-start values of the pixel entry, and a cell without
   coverage reads as transparent. The paint bucket samples the same values (`fill-gradient-effects.md` §1.2).
4. **Commit (execute only).** The changed pixels are sent as one `override.pixel_paint` transition of EDIT with
   `PixelPatch { pixels: the post-stroke values of the changed pixels, coverage: the set of changed pixels,
   mode: PixelMode::Replace }`, applied in the same transaction. Its undo is EDIT's entry restore. `DrawReceipt.tiles_touched`
   counts the tiles that the pixel entry write touched.
[checks: AC-PXL-1469.8, AC-PXL-1469.9, AC-PXL-1469.10, AC-PXL-1469.11]

A `Cel` target and an `Override` target with the same pixels produce the same set of changed pixels and values
(AC-PXL-040.4). Preview (`qry:draw.preview`) runs steps 1 to 9 for either target and skips only the commit of step 10. [checks: AC-PXL-040.4]

The target helpers below resolve a `DrawTarget` against the state. A payload names no document, so the holder is the open
document whose sprites (a cel target) or override layers (an override target) contain the id named by the target. Ids are
unique across the state (`identity.md`), so at most one open document holds it (ledger WG-6781-C, row 1).

```noema draw.target
def target.is_cel :: draw_target -> bool.
target.is_cel(T) := case(T, [ Cel(_) => true, Override(_, _, _) => false ]).

def target.is_override :: draw_target -> bool.
target.is_override(T) := case(T, [ Cel(_) => false, Override(_, _, _) => true ]).

def target.all_documents :: app_state -> array(document).
target.all_documents(State) := target.docs_from(map.values(projects(project(State))), 0).

def target.docs_from :: array(project) -> int -> array(document).
target.docs_from(Ps, I) :=
    array.fold(target.docs_step, [], array.tabulate(max(0, array.len(Ps) - I), K, array.at(Ps, I + K))).

def target.docs_step :: array(document) -> project -> array(document).
target.docs_step(Acc, P) := array.concat(Acc, map.values(documents(P))).

def target.is_open_document :: app_state -> document -> bool.
target.is_open_document(State, D) := map.has(documents(session(State)), id(D)).

def target.holds :: draw_target -> document -> bool.
target.holds(T, D) :=
    case(T, [ Cel(C) => map.has(sprites(D), sprite(C)), Override(L, _, _) => map.has(overrides(D), L) ]).

def target.holder_in :: draw_target -> array(document) -> int -> option(document).
target.holder_in(T, Ds, I) :=
    ( I >= array.len(Ds) -> None()
    ; ( target.holds(T, array.at(Ds, I)) -> Some(array.at(Ds, I)) ; target.holder_in(T, Ds, I + 1) ) ).

def target.holder :: app_state -> draw_target -> option(document).
target.holder(State, T) :=
    target.holder_in(T, array.filter(target.is_open_document(State), target.all_documents(State)), 0).

def target.document :: app_state -> draw_target -> id(document).
target.document(State, T) :=
    case(target.holder(State, T),
         [ Some(D) => id(D), None() => unreachable("draw.target-holder-checked-by-row") ]).

def target.find_sprite :: document -> id(sprite) -> option(sprite).
target.find_sprite(D, S) := map.find(sprites(D), S).

def target.find_binding :: document -> id(render_binding) -> option(render_binding).
target.find_binding(D, B) := map.find(render_bindings(D), B).

def target.find_layer :: sprite -> id(layer) -> option(layer).
target.find_layer(Sp, L) := map.find(layers(Sp), L).

def target.sprite :: app_state -> draw_target -> option(sprite).
target.sprite(State, T) :=
    case(target.holder(State, T),
         [ None() => None(),
           Some(D) => case(T,
                           [ Cel(C) => target.find_sprite(D, sprite(C)),
                             Override(_, B, _) => case(target.find_binding(D, B),
                                                       [ None() => None(), Some(R) => target.find_sprite(D, sprite(R)) ]) ]) ]).

def target.cel_target_exists :: app_state -> draw_target -> bool.
target.cel_target_exists(State, T) :=
    case(target.sprite(State, T),
         [ None() => false,
           Some(Sp) => case(T, [ Cel(C) => sprite.has_frame(frame(C), Sp) and sprite.has_layer(layer(C), Sp),
                                 Override(_, _, _) => false ]) ]).

def target.cel_layer :: app_state -> draw_target -> option(layer).
target.cel_layer(State, T) :=
    case(T,
         [ Cel(C) => case(target.sprite(State, T), [ None() => None(), Some(Sp) => target.find_layer(Sp, layer(C)) ]),
           Override(_, _, _) => None() ]).

def target.cel_layer_locked :: app_state -> draw_target -> bool.
target.cel_layer_locked(State, T) :=
    case(target.cel_layer(State, T), [ None() => false, Some(L) => locked(flags(L)) ]).

def target.cel_layer_not_paintable :: app_state -> draw_target -> bool.
target.cel_layer_not_paintable(State, T) :=
    case(target.cel_layer(State, T),
         [ None() => false,
           Some(L) => (\+ layer_kind.is_image(kind(L))) or reference(flags(L)) ]).

def layer_kind.is_image :: layer_kind -> bool.
layer_kind.is_image(K) := case(K, [ Image() => true, _ => false ]).

def override.layer_missing :: app_state -> draw_target -> bool.
override.layer_missing(State, T) :=
    case(T, [ Cel(_) => false, Override(_, _, _) => case(target.holder(State, T), [ None() => true, Some(_) => false ]) ]).

def override.binding_missing :: app_state -> draw_target -> bool.
override.binding_missing(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(_, B, _) => case(target.holder(State, T),
                                     [ None() => false, Some(D) => case(target.find_binding(D, B), [ None() => true, Some(_) => false ]) ]) ]).

def override.host_mismatch :: app_state -> draw_target -> bool.
override.host_mismatch(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(L, B, _) => case(target.holder(State, T),
                                     [ None() => false, Some(D) => case(map.find(overrides(D), L), [ None() => true, Some(Ol) => case(host(Ol), [ Binding(X) => X \== B, _ => true ]) ]) ]) ]).

def override.frame_outside :: app_state -> draw_target -> bool.
override.frame_outside(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(_, _, F) => case(target.sprite(State, T), [ None() => false, Some(Sp) => F >= array.len(frame_order(Sp)) ]) ]).

def draw.payload_bytes :: stroke_input -> int.
draw.payload_bytes(P) := array.len(canon.encode.StrokeInput(P)).

def override.is_pixel_at :: id(render_binding) -> int -> override_entry -> bool.
override.is_pixel_at(B, F, E) :=
    case(anchor(E), [ Pixel(B2, F2) => (B2 == B and F2 == F), _ => false ]).

def override.conflict_of_entry :: id(override_layer) -> override_entry_key -> conflict -> bool.
override.conflict_of_entry(L, K, C) := layer(C) == L and entry(C) == K.

def override.entry_conflict_kind :: document -> id(override_layer) -> override_entry_key -> option(conflict_kind).
override.entry_conflict_kind(D, L, K) :=
    ( array.len(array.filter(override.conflict_of_entry(L, K), map.values(conflicts(D)))) == 0
      -> None()
      ; Some(kind(array.at(array.filter(override.conflict_of_entry(L, K), map.values(conflicts(D))), 0))) ).

def override.parked_pixel_kind :: document -> id(override_layer) -> id(render_binding) -> int -> option(conflict_kind).
override.parked_pixel_kind(D, L, B, F) :=
    case(map.find(overrides(D), L), [ Some(Lay) => override.layer_parked_pixel_kind(D, L, Lay, B, F), None() => None() ]).

def override.layer_parked_pixel_kind :: document -> id(override_layer) -> override_layer -> id(render_binding) -> int -> option(conflict_kind).
override.layer_parked_pixel_kind(D, L, Lay, B, F) :=
    ( array.len(array.filter(override.is_pixel_at(B, F), map.values(entries(Lay)))) == 0
      -> None()
      ; override.entry_parked_kind(D, L, array.at(array.filter(override.is_pixel_at(B, F), map.values(entries(Lay))), 0)) ).

def override.entry_parked_kind :: document -> id(override_layer) -> override_entry -> option(conflict_kind).
override.entry_parked_kind(D, L, E) :=
    case(state(E), [ Active() => None(), Drifted() => None(), Parked() => override.entry_conflict_kind(D, L, key(E)) ]).

def override.entry_parked_view :: app_state -> draw_target -> bool.
override.entry_parked_view(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(L, B, F) => case(target.holder(State, T),
                                     [ None() => false,
                                       Some(D) => case(override.parked_pixel_kind(D, L, B, F),
                                                       [ Some(K) => case(K, [ ViewChanged() => true, _ => false ]), None() => false ]) ]) ]).

def override.entry_parked_other :: app_state -> draw_target -> bool.
override.entry_parked_other(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(L, B, F) => case(target.holder(State, T),
                                     [ None() => false,
                                       Some(D) => case(override.parked_pixel_kind(D, L, B, F),
                                                       [ Some(K) => case(K, [ ViewChanged() => false, _ => true ]), None() => false ]) ]) ]).

def override.is_pixel_entry :: override_entry -> bool.
override.is_pixel_entry(E) := case(anchor(E), [ Pixel(_, _) => true, _ => false ]).

def override.layer_pixel_count :: document -> id(override_layer) -> int.
override.layer_pixel_count(D, L) :=
    case(map.find(overrides(D), L), [ Some(Lay) => array.len(array.filter(override.is_pixel_entry, map.values(entries(Lay)))), None() => 0 ]).

def override.add_layer_entries :: int -> override_layer -> int.
override.add_layer_entries(Acc, Lay) := Acc + map.size(entries(Lay)).

def override.doc_entry_count :: document -> int.
override.doc_entry_count(D) := array.fold(override.add_layer_entries, 0, map.values(overrides(D))).

def override.pixel_entry_absent :: document -> id(override_layer) -> id(render_binding) -> int -> bool.
override.pixel_entry_absent(D, L, B, F) :=
    case(map.find(overrides(D), L),
         [ Some(Lay) => array.len(array.filter(override.is_pixel_at(B, F), map.values(entries(Lay)))) == 0, None() => true ]).

def override.pixel_count_limit_hit :: app_state -> draw_target -> bool.
override.pixel_count_limit_hit(State, T) :=
    case(T,
         [ Cel(_) => false,
           Override(L, B, F) => case(target.holder(State, T),
                                     [ None() => false,
                                       Some(D) => override.pixel_entry_absent(D, L, B, F)
                                                  and ( override.layer_pixel_count(D, L) >= 1024
                                                        or override.doc_entry_count(D) >= 16384 ) ]) ]).

def override.stroke_limit_hit :: app_state -> draw_target -> stroke_input -> bool.
override.stroke_limit_hit(State, T, P) :=
    override.pixel_count_limit_hit(State, T) or override.stroke_tiles_exceed(State, T, P).

def override.fill_limit_hit :: app_state -> draw_target -> fill_input -> bool.
override.fill_limit_hit(State, T, P) :=
    override.pixel_count_limit_hit(State, T) or override.fill_tiles_exceed(State, T, P).

def override.stroke_tiles_exceed :: app_state -> draw_target -> stroke_input -> bool.
override.stroke_tiles_exceed(State, T, P) := false.

def override.fill_tiles_exceed :: app_state -> draw_target -> fill_input -> bool.
override.fill_tiles_exceed(State, T, P) := false.

def draw.colour_mismatch :: app_state -> draw_target -> pixel_value -> bool.
draw.colour_mismatch(State, T, Colour) :=
    case(target.sprite(State, T),
         [ None() => false, Some(Sp) => (\+ pixel_value.in_mode(colour_mode(Sp), Colour)) ]).

def draw.palette_index_bad :: app_state -> draw_target -> pixel_value -> bool.
draw.palette_index_bad(State, T, Colour) :=
    case(Colour, [ Indexed(Ix) => draw.index_out(target.sprite(State, T), Ix), _ => false ]).

def draw.index_out :: option(sprite) -> palette_index -> bool.
draw.index_out(SpOpt, Ix) :=
    case(SpOpt, [ None() => false, Some(Sp) => draw.index_out_mode(colour_mode(Sp), palette(Sp), Ix) ]).

def draw.index_out_mode :: color_mode -> palette -> palette_index -> bool.
draw.index_out_mode(Mode, Pal, Ix) :=
    case(Mode, [ Indexed(Tr) => draw.index_past(Pal, Ix, Tr), _ => false ]).

def draw.index_past :: palette -> palette_index -> palette_index -> bool.
draw.index_past(Pal, Ix, Tr) :=
    case(Ix, [ PaletteIndex(I) => draw.index_past_value(Pal, I, Tr) ]).

def draw.index_past_value :: palette -> u8 -> palette_index -> bool.
draw.index_past_value(Pal, I, Tr) :=
    case(Tr, [ PaletteIndex(T) => I >= array.len(entries(Pal)) and I \== T ]).
```

The tile-count terms `override.stroke_tiles_exceed` and `override.fill_tiles_exceed` (WG-6794): a cel target has no override edit, so its
count is never exceeded. Drawing on an `Override` target is deferred in this slice, as `target.layer` and `target.frame` defer it
(`unreachable("draw.slice.override-target")`); when the override slice is built, each term is the count of pixel tiles the edit
touches against `MAX_PIXEL_TILES_PER_EDIT` of `editor/non-destructive/model.md`. [checks: PC-C2-59]

## 5. Command and query definitions

### cmd:draw.stroke — Apply one drawing stroke

- **Satisfies:** REQ-PXL-002, REQ-PXL-003, REQ-PXL-004, REQ-PXL-005, REQ-PXL-006, REQ-PXL-007, REQ-PXL-008, REQ-PXL-009, REQ-PXL-010, REQ-PXL-011, REQ-PXL-012, REQ-PXL-013, REQ-PXL-016, REQ-PXL-017, REQ-PXL-018, REQ-PXL-019, REQ-PXL-027, REQ-PXL-028, REQ-PXL-029, REQ-PXL-030, REQ-PXL-031, REQ-PXL-039, REQ-PXL-040, REQ-PXL-043, REQ-PXL-044, REQ-PXL-051, REQ-PXL-831, REQ-PXL-832
- **Gating:** REQ-PXL-002, REQ-PXL-003, REQ-PXL-004, REQ-PXL-005, REQ-PXL-006, REQ-PXL-007, REQ-PXL-008, REQ-PXL-009, REQ-PXL-010, REQ-PXL-011, REQ-PXL-012, REQ-PXL-013, REQ-PXL-016, REQ-PXL-017, REQ-PXL-018, REQ-PXL-019, REQ-PXL-027, REQ-PXL-028, REQ-PXL-029, REQ-PXL-030, REQ-PXL-031, REQ-PXL-039, REQ-PXL-040, REQ-PXL-043, REQ-PXL-044, REQ-PXL-049, REQ-PXL-050, REQ-PXL-051, REQ-PXL-831, REQ-PXL-832
- **Effects:** none
- **Limits:** limit.command_body_max, limit.stroke_points_max, limit.polygon_points_max, limit.stroke_curve_points_max, limit.stroke_sample_bound_max, limit.stamp_cells_max, limit.centre_path_max, limit.brush_dim_min, limit.brush_dim_max, limit.spray_density_min, limit.spray_density_max, limit.shade_ramp_min, limit.shade_ramp_max, limit.symmetry_axis_max
- **Generator:** gen.StrokeInput
- **Payload:** `StrokeInput` (type:StrokeInput). The serialised request body is limited to 4 MiB, the size of one command envelope (rulings-r1 R2.11; §6).
- **Result:** `DrawReceipt` (type:DrawReceipt).
- **Errors:** err:draw.payload_too_large, err:draw.stroke_empty, err:draw.too_many_points, err:draw.invalid_point, err:draw.invalid_settings, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.target_not_found, err:draw.layer_locked, err:draw.layer_not_paintable, err:draw.work_limit_exceeded, err:tool.setting_out_of_range, err:tool.invalid_combination, err:override.layer_not_found, err:override.target_not_found, err:override.host_mismatch, err:override.frame_out_of_range, err:override.pixel_mode_mismatch, err:override.pixel_view_mismatch, err:override.pixel_entry_parked, err:override.limit_exceeded. The override codes are EDIT's codes, listed in `errors.md` section 1.5, and are returned for an `Override` target only (section 4.2). `err:override.host_mismatch` is the gate of `cmd:override.pixel_paint` that section 4.2 applies, listed here for that reason. Meanings and the rule of first failing code: `errors.md`, err:draw.not_supported.
- **Undo:** Undoable. One history entry for the whole stroke. Undo restores the pre-stroke tile contents of every touched tile; redo restores the post-stroke contents. A change to the cel's stored bounds and position (step 9 growth, ADR-1174) is part of the same entry: undo restores the old position and bounds, redo the grown ones.
- **Surfaces:** Drawing tools in the toolbar, with pointer input through the boundary (`navigation-picking.md`); MCP tool `draw.stroke` (ADR-0010); CLI `eidovra draw stroke --input <file.json>`. UI: the toolbar tool buttons and the viewport pointer handlers. There is no menu item for a single stroke.
[checks: PC-C2-60, AC-PXL-1464.5, AC-PXL-1464.6, AC-PXL-1467.6]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | REQ-PXL-043 |
| 2 | `array.len(Points) == 0` | `err:draw.stroke_empty` | REQ-PXL-003, `AC-PXL-003.3` |
| 3 | `stroke.too_many_points(Payload, limit.stroke_points_max, limit.polygon_points_max, limit.stroke_curve_points_max)` | `err:draw.too_many_points` | REQ-PXL-003 |
| 4 | `stroke.invalid_point(Payload)` | `err:draw.invalid_point` | REQ-PXL-003, `AC-PXL-003.5` |
| 5 | `stroke.invalid_settings(Payload)` | `err:draw.invalid_settings` | REQ-PXL-050, `REQ-PXL-043` |
| 6 | `target.is_cel(Target) and draw.colour_mismatch(State, Target, colour(Payload))` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 7 | `target.is_cel(Target) and draw.palette_index_bad(State, Target, colour(Payload))` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 8 | `target.is_cel(Target) and \+ target.cel_target_exists(State, Target)` | `err:draw.target_not_found` | REQ-PXL-040, `AC-PXL-004.2` |
| 9 | `target.is_cel(Target) and target.cel_layer_locked(State, Target)` | `err:draw.layer_locked` | REQ-PXL-040, `REQ-PXL-416` |
| 10 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | REQ-PXL-040 |
| 11 | `stroke.work_exceeded(Payload, limit.stroke_sample_bound_max, limit.stamp_cells_max, limit.centre_path_max)` | `err:draw.work_limit_exceeded` | REQ-PXL-043 |
| 12 | `draw.setting_out_of_range(Payload)` | `err:tool.setting_out_of_range` | REQ-PXL-050 |
| 13 | `stroke.setting_combination_invalid(Payload)` | `err:tool.invalid_combination` | REQ-PXL-050 |
| 14 | `target.is_override(Target) and override.layer_missing(State, Target)` | `err:override.layer_not_found` | REQ-EDIT-009 |
| 15 | `target.is_override(Target) and override.binding_missing(State, Target)` | `err:override.target_not_found` | REQ-EDIT-009 |
| 16 | `target.is_override(Target) and override.host_mismatch(State, Target)` | `err:override.host_mismatch` | REQ-EDIT-009 |
| 17 | `target.is_override(Target) and override.frame_outside(State, Target)` | `err:override.frame_out_of_range` | REQ-EDIT-009 |
| 18 | `target.is_override(Target) and draw.colour_mismatch(State, Target, colour(Payload))` | `err:override.pixel_mode_mismatch` | REQ-EDIT-009, `ADR-0453` |
| 19 | `target.is_override(Target) and override.entry_parked_view(State, Target)` | `err:override.pixel_view_mismatch` | REQ-EDIT-009 |
| 20 | `target.is_override(Target) and override.entry_parked_other(State, Target)` | `err:override.pixel_entry_parked` | REQ-EDIT-009 |
| 21 | `target.is_override(Target) and override.stroke_limit_hit(State, Target, Payload)` | `err:override.limit_exceeded` | REQ-EDIT-009 |
| 22 | `\+ draw.slice_supported(State, Payload)` | `err:draw.not_supported` | REQ-PXL-002 |
| 23 | `true` | `ok(draw.applied_state(State, Replica, Payload), draw.receipt(State, Payload), [])` | REQ-PXL-002, `REQ-PXL-004` |
`Target` is the `DrawTarget` of the payload, `Input` the `StrokeInput` and `Points` its `points`. The rows follow the `Errors` line, with the payload decoder first (`errors.md`). The predicates name the rules: `stroke.too_many_points` is the count of section 6 (the polygon and curve bounds apply by `tool`); `stroke.invalid_point` holds when a sample has a non-finite or out-of-range coordinate, pressure, time or tilt, a phase out of place, a last phase other than `Up`, or mixed `eraser` values (section 2 rules 7 to 9, section 6); `stroke.invalid_settings` holds for the payload rules of section 2 rules 1, 3, 4, 6 and 8 and for a brush diameter outside 1..=256, a spray density outside 1..=100, or a shape or polygon vertex count outside its table of section 3.2 (`errors.md`); `stroke.work_exceeded` holds when the sample bound, the stamp-work count or the centre path of section 6 exceeds its limit; `draw.setting_out_of_range` is the range rule of the carried settings (shade ramp, dynamics row, shape rotation, symmetry axis other than `None`). The cel rows apply to a `Cel` target and the override rows to an `Override` target. A stroke that changes no pixel still succeeds (section 8) with the `Store` effect of its history entry.

**Effects of an override target.** For a cel target the effect is the history entry of `eff:Store`. For an `Override` target the write is the `override.pixel_paint` transition of EDIT (section 4.2 step 4), recorded as one history entry of the document; the row's effect list is `[]` for both and the Effects field is `none` (the decision table decides, ADR-1643 item 11): the command's own transition emits no effect, and a write is exactly one history entry of the document. The `Store` that persists the entry is emitted by the transaction layer (`persistence/transactions.md`), not by the draw command. [checks: AC-PXL-1470.1]

```noema gen.StrokeInput
def gen.StrokeInput :: u64 -> u64 -> draw_target -> pixel_value -> u64 -> u64 -> stroke_input.
gen.StrokeInput(Seed, Case, Target, Colour, Width, Height) :=
    StrokeInput(Target, Pencil(), tool.default_settings(Pencil()), symmetry.disabled(), Colour,
        rand.pick(seed.derive(Seed, "button"), Case, [Primary(), Secondary()]), None(),
        [ StrokeSample(rand.range(seed.derive(Seed, "x0"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y0"), Case, 0, Height - 1), 1, Down(), Tilt(0, 0), false, 0),
          StrokeSample(rand.range(seed.derive(Seed, "x1"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y1"), Case, 0, Height - 1), 1, Up(), Tilt(0, 0), false, 1000) ],
        false, 0, seed.derive(Seed, "stroke"), Colour, Off()).
```

The predicates of the decision table of `cmd:draw.stroke` (rows 3 to 13, 23) are the rules of sections 2, 3.2, 4 and 6 stated above.
Each is a pure function of the payload, of the state and of the target. A `false` where a target has no holder is the value
the row needs: the row that tests the holder decides first (row 8 for a cel, row 14 for an override). [checks: PC-C2-61]

```noema draw.stroke.predicates
def stroke.in_closed :: f64 -> f64 -> f64 -> bool.
stroke.in_closed(X, Lo, Hi) := X >= Lo and X =< Hi.

def stroke.tilt_ok :: (f64, f64) -> bool.
stroke.tilt_ok(T) :=
    case(T, [ Mk(TX, TY) => stroke.in_closed(TX, 0.0 - 90.0, 90.0) and stroke.in_closed(TY, 0.0 - 90.0, 90.0) ]).

def stroke.sample_ok :: stroke_sample -> bool.
stroke.sample_ok(S) :=
    stroke.in_closed(x(S), 0.0 - 65536.0, 65536.0) and stroke.in_closed(y(S), 0.0 - 65536.0, 65536.0)
    and stroke.in_closed(pressure(S), 0.0, 1.0) and stroke.tilt_ok(tilt(S)).

def stroke.samples_ok :: array(stroke_sample) -> int -> bool.
stroke.samples_ok(Ss, I) :=
    ( I >= array.len(Ss) -> true
    ; stroke.sample_ok(array.at(Ss, I)) and stroke.samples_ok(Ss, I + 1) ).

def stroke.phase_at_ok :: int -> int -> pointer_phase -> bool.
stroke.phase_at_ok(I, N, Ph) :=
    case(Ph, [ Down() => I == 0, Up() => I == N - 1, Move() => true, Cancel() => false ]).

def stroke.phases_ok :: array(stroke_sample) -> int -> int -> bool.
stroke.phases_ok(Ss, I, N) :=
    ( I >= N -> true
    ; stroke.phase_at_ok(I, N, phase(array.at(Ss, I))) and stroke.phases_ok(Ss, I + 1, N) ).

def stroke.last_up :: array(stroke_sample) -> bool.
stroke.last_up(Ss) :=
    case(phase(array.at(Ss, array.len(Ss) - 1)), [ Up() => true, _ => false ]).

def stroke.times_from :: array(stroke_sample) -> int -> bool.
stroke.times_from(Ss, I) :=
    ( I >= array.len(Ss) -> true
    ; t_us(array.at(Ss, I)) >= t_us(array.at(Ss, I - 1)) and stroke.times_from(Ss, I + 1) ).

def stroke.span_ok :: array(stroke_sample) -> bool.
stroke.span_ok(Ss) :=
    ( array.len(Ss) == 0 -> true
    ; t_us(array.at(Ss, array.len(Ss) - 1)) >= t_us(array.at(Ss, 0))
      and t_us(array.at(Ss, array.len(Ss) - 1)) - t_us(array.at(Ss, 0)) =< 3600000000 ).

def stroke.eraser_same :: array(stroke_sample) -> int -> bool -> bool.
stroke.eraser_same(Ss, I, E) :=
    ( I >= array.len(Ss) -> true
    ; eraser(array.at(Ss, I)) == E and stroke.eraser_same(Ss, I + 1, E) ).

def stroke.points_invalid :: array(stroke_sample) -> bool -> bool.
stroke.points_invalid(Ss, LastUp) :=
    ( array.len(Ss) == 0 -> false
    ; (\+ stroke.samples_ok(Ss, 0))
      or (\+ stroke.phases_ok(Ss, 0, array.len(Ss)))
      or (\+ stroke.times_from(Ss, 1))
      or (\+ stroke.span_ok(Ss))
      or (\+ stroke.eraser_same(Ss, 1, eraser(array.at(Ss, 0))))
      or (LastUp and (\+ stroke.last_up(Ss))) ).

def stroke.invalid_point :: stroke_input -> bool.
stroke.invalid_point(P) := stroke.points_invalid(points(P), true).

def stroke.too_many_points :: stroke_input -> int -> int -> int -> bool.
stroke.too_many_points(P, All, Poly, CurveMax) :=
    Count is array.len(points(P)),
    ( Count > All -> true
    ; case(tool(P), [ Polygon() => Count > Poly, Curve() => Count > CurveMax, _ => false ]) ).

def stroke.is_shape_tool :: tool_id -> bool.
stroke.is_shape_tool(T) :=
    case(T, [ Rectangle() => true, FilledRectangle() => true, Ellipse() => true, FilledEllipse() => true, _ => false ]).

def stroke.rotation_bad :: stroke_input -> bool.
stroke.rotation_bad(P) :=
    (\+ stroke.in_closed(rotation(P), 0.0 - math.pi, math.pi))
    or ((\+ (rotation(P) == 0.0)) and (\+ stroke.is_shape_tool(tool(P)))).

def stroke.closed_bad :: stroke_input -> bool.
stroke.closed_bad(P) := closed(P) and (\+ stroke.is_polygon(tool(P))).

def stroke.is_polygon :: tool_id -> bool.
stroke.is_polygon(T) := case(T, [ Polygon() => true, _ => false ]).

def stroke.axis_missing :: symmetry_settings -> bool.
stroke.axis_missing(Sym) :=
    (horizontal(Sym) and option.is_none(axis_x2(Sym)))
    or (vertical(Sym) and option.is_none(axis_y2(Sym)))
    or (symmetry.diag_on(Sym) and (option.is_none(axis_x2(Sym)) or option.is_none(axis_y2(Sym)))).

def stroke.brush_body_mismatch :: stroke_input -> bool.
stroke.brush_body_mismatch(P) :=
    case(brush_source(settings(P)),
         [ Library(_) => (\+ option.is_some(brush_body(P))),
           BuiltIn(_) => option.is_some(brush_body(P)) ]).

def stroke.eraser_tool_bad :: stroke_input -> bool.
stroke.eraser_tool_bad(P) :=
    ( array.len(points(P)) == 0 -> false
    ; eraser(array.at(points(P), 0))
      and (\+ (tool(P) == Eraser() and tool(settings(P)) == Eraser())) ).

def stroke.builtin_diameter_bad :: tool_settings -> bool.
stroke.builtin_diameter_bad(S) :=
    case(brush_source(S),
         [ BuiltIn(B) => diameter(B) < limit.brush_dim_min or diameter(B) > limit.brush_dim_max,
           Library(_) => false ]).

def stroke.vertices_bad :: stroke_input -> bool.
stroke.vertices_bad(P) :=
    Count is array.len(points(P)),
    case(tool(P),
         [ Line() => Count \== 2,
           Rectangle() => Count \== 2,
           FilledRectangle() => Count \== 2,
           Ellipse() => Count \== 2,
           FilledEllipse() => Count \== 2,
           Curve() => Count < 2 or Count > limit.stroke_curve_points_max,
           Polygon() => Count < 2 or Count > limit.polygon_points_max,
           _ => false ]).

def brush.geom_bad :: u16 -> u16 -> (u16, u16) -> int -> bool.
brush.geom_bad(W, H, Anchor, Cells) :=
    W < 1 or W > 256 or H < 1 or H > 256 or W * H > 65536
    or case(Anchor, [ Mk(AX, AY) => AX >= W or AY >= H ])
    or Cells \== W * H.

def brush.body_invalid :: brush_body -> bool.
brush.body_invalid(B) :=
    case(B,
         [ Silhouette(S) => brush.geom_bad(width(S), height(S), anchor(S), array.len(alpha(S))),
           Pattern(I) => brush.geom_bad(width(I), height(I), anchor(I), width(I) * height(I)) ]).

def stroke.brush_tool_not_custom :: stroke_input -> bool.
stroke.brush_tool_not_custom(P) :=
    tool(P) == Brush() and case(brush_source(settings(P)), [ Library(_) => false, BuiltIn(_) => true ]).

def stroke.is_stroke_tool :: tool_id -> bool.
stroke.is_stroke_tool(T) :=
    case(T, [ Pencil() => true, Eraser() => true, Spray() => true, Brush() => true, Line() => true, Curve() => true,
              Rectangle() => true, FilledRectangle() => true, Ellipse() => true, FilledEllipse() => true,
              Contour() => true, Polygon() => true, Blur() => true, Jumble() => true, _ => false ]).

def stroke.invalid_settings :: stroke_input -> bool.
stroke.invalid_settings(P) :=
    stroke.brush_body_mismatch(P)
    or (case(brush_body(P), [ Some(Body) => brush.body_invalid(Body), None() => false ]))
    or (\+ stroke.is_stroke_tool(tool(P)))
    or (tool(P) \== tool(settings(P)))
    or stroke.rotation_bad(P)
    or stroke.closed_bad(P)
    or stroke.axis_missing(symmetry(P))
    or stroke.eraser_tool_bad(P)
    or stroke.brush_tool_not_custom(P)
    or stroke.builtin_diameter_bad(settings(P))
    or stroke.spray_density_out(settings(P))
    or stroke.vertices_bad(P).

def stroke.spray_density_out :: tool_settings -> bool.
stroke.spray_density_out(S) :=
    spray_density(S) < limit.spray_density_min or spray_density(S) > limit.spray_density_max.

def draw.shade_ramp_invalid :: tool_settings -> bool.
draw.shade_ramp_invalid(S) :=
    ( array.len(shade_ramp(S)) > 0
      and ( array.len(shade_ramp(S)) < limit.shade_ramp_min
            or array.len(shade_ramp(S)) > limit.shade_ramp_max
            or (\+ pixel_values_one_variant(shade_ramp(S)))
            or pixel_values_repeat(shade_ramp(S)) ) )
    or ( ink(S) == Shading() and array.len(shade_ramp(S)) < limit.shade_ramp_min ).

def draw.settings_out_of_range :: tool_settings -> bool.
draw.settings_out_of_range(S) :=
    draw.shade_ramp_invalid(S)
    or dynamics_invalid(S)
    or (\+ stroke.in_closed(shape_rotation(S), 0.0 - math.pi, math.pi)).

def draw.setting_out_of_range :: stroke_input -> bool.
draw.setting_out_of_range(P) :=
    draw.settings_out_of_range(settings(P)) or symmetry.max_abs_axis(symmetry(P)) > limit.symmetry_axis_max.

def stroke.setting_combination_invalid :: stroke_input -> bool.
stroke.setting_combination_invalid(P) :=
    pixel_perfect(settings(P)) == true and (\+ (tool(settings(P)) == Pencil() or tool(settings(P)) == Eraser())).

def stroke.seg_len :: stroke_sample -> stroke_sample -> f64.
stroke.seg_len(P, Q) :=
    Dx is x(Q) - x(P), Dy is y(Q) - y(P), f64.sqrt(Dx * Dx + Dy * Dy).

def stroke.len_from :: array(stroke_sample) -> int -> f64 -> f64.
stroke.len_from(Ss, I, Acc) :=
    ( I >= array.len(Ss) -> Acc
    ; stroke.len_from(Ss, I + 1, Acc + stroke.seg_len(array.at(Ss, I - 1), array.at(Ss, I))) ).

def stroke.copy_factor :: symmetry_settings -> f64.
stroke.copy_factor(Sym) := f64.of_int(array.len(symmetry.elements(Sym))).

def stroke.points_f :: array(stroke_sample) -> int -> f64 -> f64.
stroke.points_f(Ss, I, Acc) :=
    ( I >= array.len(Ss) -> Acc
    ; stroke.points_f(Ss, I + 1, Acc + 1.0) ).

def stroke.sample_bound :: stroke_input -> f64.
stroke.sample_bound(P) :=
    stroke.copy_factor(symmetry(P)) * (2.0 * stroke.len_from(points(P), 1, 0.0) + stroke.points_f(points(P), 0, 0.0)).

def stroke.samples_exceeded :: stroke_input -> f64 -> bool.
stroke.samples_exceeded(P, Max) := stroke.sample_bound(P) > Max.
def stroke.work_exceeded :: stroke_input -> int -> int -> int -> bool.
stroke.work_exceeded(P, SampleMax, StampMax, CentreMax) :=
    stroke.samples_exceeded(P, f64.of_int(SampleMax)) or stroke.stamp_work_exceeded(P, StampMax, CentreMax).
```

The sample bound is computed in binary64 under the float rule, per copy, and multiplied by the copy count (section 2.2 of `symmetry-dynamics.md`).
The predicate `stroke.stamp_work_exceeded` (the mask cells visited and the centre path of section 6) and `draw.receipt` are not written here: they need the stamp pipeline of section 4 (step 2 of the stroke work).

### type:DrawQuery — Payload enum of the `draw` namespace

- **Owner:** PXL

One variant per `qry:draw.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum DrawQuery {
    Preview(StrokeInput),
    TextPreview(TextDrawInput),
}
```

### qry:draw.preview — Compute the pixel changes of a stroke

- **Satisfies:** REQ-PXL-042
- **Gating:** REQ-PXL-003, REQ-PXL-040, REQ-PXL-042, REQ-PXL-043, REQ-PXL-050
- **Limits:** limit.command_body_max, limit.preview_points_max, limit.stroke_curve_points_max, limit.stroke_sample_bound_max, limit.stamp_cells_max, limit.centre_path_max, limit.preview_changes_max
- **Generator:** gen.StrokePreviewInput
- **Parameters:** `StrokeInput` (type:StrokeInput).
- **Result:** `DrawPreview` (type:DrawPreview), with `changes` listing only pixels whose final value differs from their value before the stroke, one entry per such pixel, in first-write order along the path, with `before` the stroke-start value and `after` the final value. A pixel that is visited but ends with its original value is not listed.
- **Undo:** None (a query changes no state).
- **Surfaces:** MCP tool `draw.preview` (ADR-0010); CLI `eidovra draw preview --input <file.json>`; the viewport's live stroke preview is the UI's use of this query. UI: none.
- **Errors:** err:draw.stroke_empty, err:draw.too_many_points, err:draw.invalid_point, err:draw.invalid_settings, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.target_not_found, err:draw.layer_not_paintable, err:draw.work_limit_exceeded, err:draw.payload_too_large, err:tool.setting_out_of_range, err:tool.invalid_combination, err:override.layer_not_found, err:override.target_not_found, err:override.host_mismatch, err:override.frame_out_of_range, err:override.pixel_mode_mismatch, err:override.pixel_view_mismatch, err:override.pixel_entry_parked, err:override.limit_exceeded. The override codes are those of `cmd:draw.stroke`, for an `Override` target only, err:draw.not_supported.
[checks: AC-PXL-1470.2, AC-PXL-1470.3, AC-PXL-1470.4, AC-PXL-042.1]

The live preview of a stroke that the viewport issues while the pointer is down is therefore bounded to 1,000 points
per query. A committed stroke (`cmd:draw.stroke`) has the 65,536-point limit of §6. The limit is a property of the
query, not of the stroke: the same stroke is committed in full. `input-to-photon.md` §2 must state how a longer
stroke is previewed (DEF-PERF-R3-300). The boundary's behaviour past 1,000 points is `navigation-picking.md` §4 rule 10.
This area defines no incremental preview of a new segment against an earlier preview: `qry:draw.preview` takes the whole
stroke so far, and 1,000 points is the largest preview it supports (DEF-PXL-R2-765). The preview of a longer stroke is
therefore the last preview that was accepted, as rule 10 states. PERF's criteria for that path are AC-PERF-051.5 (no
preview query past the 1000th point) and AC-PERF-051.6 (frame cost past the 1000th point) of
`performance/input-to-photon.md` (PERF's side of DEF-PERF-R3-300). AC-PERF-051.3 covers strokes of up to 1,000
points only and is not cited for longer previews. [checks: PC-C2-62, AC-PXL-1467.7, AC-PXL-043.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | REQ-PXL-043 |
| 2 | `array.len(Points) == 0` | `err:draw.stroke_empty` | REQ-PXL-042, `REQ-PXL-003` |
| 3 | `stroke.preview_too_many_points(Payload, limit.preview_points_max, limit.stroke_curve_points_max)` | `err:draw.too_many_points` | REQ-PXL-042 |
| 4 | `stroke.invalid_point(Payload)` | `err:draw.invalid_point` | REQ-PXL-003 |
| 5 | `stroke.invalid_settings(Payload)` | `err:draw.invalid_settings` | REQ-PXL-050 |
| 6 | `target.is_cel(Target) and draw.colour_mismatch(State, Target, colour(Payload))` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 7 | `target.is_cel(Target) and draw.palette_index_bad(State, Target, colour(Payload))` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 8 | `target.is_cel(Target) and \+ target.cel_target_exists(State, Target)` | `err:draw.target_not_found` | REQ-PXL-040 |
| 9 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | REQ-PXL-040, `REQ-PXL-416` |
| 10 | `stroke.work_exceeded(Payload, limit.stroke_sample_bound_max, limit.stamp_cells_max, limit.centre_path_max) or stroke.changed_pixels_exceeded(Payload, limit.preview_changes_max)` | `err:draw.work_limit_exceeded` | REQ-PXL-043, `AC-PXL-043.3` |
| 11 | `draw.setting_out_of_range(Payload)` | `err:tool.setting_out_of_range` | REQ-PXL-050 |
| 12 | `stroke.setting_combination_invalid(Payload)` | `err:tool.invalid_combination` | REQ-PXL-050 |
| 13 | `target.is_override(Target) and override.layer_missing(State, Target)` | `err:override.layer_not_found` | REQ-EDIT-009 |
| 14 | `target.is_override(Target) and override.binding_missing(State, Target)` | `err:override.target_not_found` | REQ-EDIT-009 |
| 15 | `target.is_override(Target) and override.host_mismatch(State, Target)` | `err:override.host_mismatch` | REQ-EDIT-009 |
| 16 | `target.is_override(Target) and override.frame_outside(State, Target)` | `err:override.frame_out_of_range` | REQ-EDIT-009 |
| 17 | `target.is_override(Target) and draw.colour_mismatch(State, Target, colour(Payload))` | `err:override.pixel_mode_mismatch` | REQ-EDIT-009, `ADR-0453` |
| 18 | `target.is_override(Target) and override.entry_parked_view(State, Target)` | `err:override.pixel_view_mismatch` | REQ-EDIT-009 |
| 19 | `target.is_override(Target) and override.entry_parked_other(State, Target)` | `err:override.pixel_entry_parked` | REQ-EDIT-009 |
| 20 | `target.is_override(Target) and override.stroke_limit_hit(State, Target, Payload)` | `err:override.limit_exceeded` | REQ-EDIT-009 |
| 21 | `\+ draw.slice_supported(State, Payload)` | `err:draw.not_supported` | REQ-PXL-002 |
| 22 | `true` | `ok(draw.preview_result(State, Payload))` | REQ-PXL-042, `AC-PXL-042.1` |
The rows follow the `Errors` line, with the payload decoder first. `err:draw.layer_locked` is not returned: a preview of a locked layer is allowed. A preview takes the same payload as `cmd:draw.stroke`, so the rules of that section apply to it, with three differences that the rows show: the points bound is `limit.preview_points_max` (1,000, section 5), the last-phase rule of `cmd:draw.stroke` (section 2 rule 7) does not apply, and a locked layer is previewed. `stroke.changed_pixels_exceeded` is counted while the preview computes its pixels, and writes nothing (section 6). The outcome is the `DrawPreview` of the Result line, with `changes` listing only the pixels whose value changes (`REQ-PXL-042`, `INV-PXL-004`). The changed-pixel count of a preview is the only check of this query that the command does not share (`limit.preview_changes_max`).

```noema gen.StrokePreviewInput
def gen.StrokePreviewInput :: u64 -> u64 -> draw_target -> pixel_value -> u64 -> u64 -> stroke_input.
gen.StrokePreviewInput(Seed, Case, Target, Colour, Width, Height) :=
    StrokeInput(Target, Pencil(), tool.default_settings(Pencil()), symmetry.disabled(), Colour,
        rand.pick(seed.derive(Seed, "button"), Case, [Primary(), Secondary()]), None(),
        [ StrokeSample(rand.range(seed.derive(Seed, "x0"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y0"), Case, 0, Height - 1), 1, Down(), Tilt(0, 0), false, 0),
          StrokeSample(rand.range(seed.derive(Seed, "x1"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y1"), Case, 0, Height - 1), 1, Up(), Tilt(0, 0), false, 1000) ],
        false, 0, seed.derive(Seed, "stroke"), Colour, Off()).
```

## 6. Limits

| Limit | Value | Enforced by |
|---|---|---|
| Points per stroke | 65,536 (polygon: 10,000; curve: 4) | err:draw.too_many_points |
| Points per `qry:draw.preview` | 1,000 | err:draw.too_many_points |
| Rotation of a shape | `[−π, π]` radians | err:draw.invalid_settings |
| Coordinate range | `[-65536.0, 65536.0]` per axis | err:draw.invalid_point |
| Duration span of `t_us` | 3,600,000,000 µs (1 hour) | err:draw.invalid_point |
| Serialised request body | 4,194,304 bytes (4 MiB), one command envelope (rulings-r1 R2.11), measured on the request bytes in any encoding (canonical postcard, JSON for MCP and CLI). The canonical encoding of one `StrokeSample` is at most 52 bytes and at least 43 bytes, so the points of a 200,000-point stroke alone exceed the limit. A canonical stroke of 65,536 points is at most 3,407,872 bytes, so the point-count limit is the rule that applies to every canonical stroke that is in range; in JSON (200 bytes per sample) a stroke of more than 20,971 points exceeds the body limit first. A 10,000-point stroke fits in both | err:draw.payload_too_large, returned by the envelope decoder before `transition` (`errors.md`) |
| Brush diameter | 1 to 256 pixels (257 returns err:draw.invalid_settings in a payload; err:tool.setting_out_of_range applies only to `tool.set_settings` and `brush.set_active`, `errors.md`) | err:draw.invalid_settings |
| Spray dots per tick | 1 to 100 | err:draw.invalid_settings |
| Changed pixels for one preview | 1,000,000 | err:draw.work_limit_exceeded, counted during the preview's pixel computation (no state is written). The preview result is at most 20,000,000 bytes canonically: each `PixelChange` encodes in at most 20 bytes (`x` and `y` as zig-zag varints of at most 5 bytes each, and `before` and `after` as `PixelValue`s of at most 5 bytes each: a 1-byte tag and 4 colour bytes) |
| Stamp work per command | 50,000,000 mask cells visited | err:draw.work_limit_exceeded |
| Centre path entries of one copy, when pixel-perfect is active | 1,048,576 (RAS `PATH_MAX_ENTRIES`, 2^20, `raster/raster-algorithms.md` §7) | err:draw.work_limit_exceeded, counted from the centre path of §4 step 6 before the filter runs; a stroke with a longer centre path and pixel-perfect active is refused whole |
| Samples per stroke (upper bound) | `2 · Σ segment lengths + points` per symmetry copy, at most 8 copies (4 without a diagonal toggle, `symmetry-dynamics.md` §2.2.1) | err:draw.work_limit_exceeded when the bound exceeds 20,000,000 |
[checks: AC-PXL-1472.1, AC-PXL-1472.2, AC-PXL-1472.3, AC-PXL-1472.4, AC-PXL-1472.5, AC-PXL-1472.6]

The sample bound is checked before sampling. Per segment, `n = max(1, ceil(2·len))` samples are
produced, and `ceil(2·len) ≤ 2·len + 1`, so the bound is an exact upper bound computed from the
points alone. The stamp-work count is computed exactly from the centre path (§4 step 6) before any
stamp is applied: it is the sum over centre elements of the mask cell count for the element's
diameter or body (`brushes.md` §3 gives the counts; a Silhouette or Pattern body uses its cell count). The sample
bound and the stamp-work count compute no pixel. The changed-pixel limit of the preview is checked while the preview
computes its pixels, and it writes nothing. [checks: AC-PXL-1473.1, AC-PXL-1473.2, AC-PXL-1473.3]

## 7. Invariants

#### INV-PXL-001 — Stroke results are platform-independent

- **Statement:** For a fixed state and envelope, `draw.stroke` and `qry:draw.preview` produce bit-identical results on every supported platform (ADR-0008).
- **Verification:** replay

```test
kind := replay.
given := [targets([native_x86_64, native_aarch64, wasm32]), fixed_state("pxl.fixture_state"), fixed_envelope("cmd:draw.stroke"), fixed_envelope("qry:draw.preview")].
do := [cmd:draw.stroke(state, replica, payload), qry:draw.preview(state, payload)].
expect := [bytes_equal(result_bytes(native_x86_64), result_bytes(native_aarch64)), bytes_equal(result_bytes(native_x86_64), result_bytes(wasm32))].
```

#### INV-PXL-002 — Session settings do not leak into strokes

- **Statement:** The core never reads session tool settings or session colour state while it applies a stroke; changing them with the payload fixed leaves the result unchanged.
- **Verification:** property

```formal
statement := all(OS, tool_settings, all(OC, pixel_value, all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               S2 is fx.after(cmd:tool.set_settings(fixture.project(F), OS, state(F)), state(F)),
               S3 is fx.after(cmd:color.set_foreground(OC, None(), S2), S2),
               cmd:draw.stroke(target(P), points(P), P, fx.replica, S3) == fx.stroke(F, P)))))).
evidence := universal.
```

#### INV-PXL-003 — Strokes stay inside their clip

- **Statement:** A stroke never changes a pixel outside the sprite canvas, the target cel bounds after growth, or the active selection mask.
- **Verification:** property

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           case(fx.stroke_receipt(F, P), [ Ok(RC) => case(bounds(RC), [ Some(B) => draw.rect_x(B) >= 0 and draw.rect_y(B) >= 0
                                                                          and draw.rect_x(B) + draw.rect_w(B) =< 32
                                                                          and draw.rect_y(B) + draw.rect_h(B) =< 32,
                                                                       None() => true ]),
                                          Err(_) => false ])
           and array.all(raster.changed_cells(F, P), Cell => raster.rect_contains(draw.cel_bounds_after(F, P), Cell) and selection.contains(F, P, Cell))))).
evidence := universal.
```

#### INV-PXL-004 — Preview and execution agree

- **Statement:** `qry:draw.preview` and `cmd:draw.stroke` with the same payload change exactly the same pixels to exactly the same values.
- **Verification:** property

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           Before is obs.layer_image(state(F), F, layer(F), 32, 32),
           After is obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32),
           fx.preview(F, P) == Ok(DrawPreview(raster.pixel_changes(Before, After), raster.changes_bounds(Before, After)))))).
evidence := universal.
```

#### INV-PXL-005 — Undo round trip is bit-exact

- **Statement:** Undoing a stroke and then redoing it restores bit-identical tile contents.
- **Verification:** round-trip

```test
kind := round_trip.
given := [any_stroke_on_any_tile_state("pxl_stroke_case")].
forward := [cmd:draw.stroke(state, replica, payload)].
backward := [undo(), redo()].
expect := [tile_contents_after_redo == tile_contents_after_stroke].
```

## 8. Edge cases

- A single-point stroke with Pencil paints one pixel: the centre path has one element.
- Two identical consecutive points produce one centre path element (duplicates are removed in §4 step 6).
- A stroke entirely outside the canvas succeeds with `changed_pixels = 0` and `bounds = None`. It creates no cel. The history records it as an entry flagged `empty` (PER owns the flag).
- A stroke whose time span is 0 has zero velocity after its first sample: each later sample reuses the previous velocity (§4 step 4).
- A mirrored copy that falls outside the canvas is clipped like any other pixel.
[checks: AC-PXL-1474.1, AC-PXL-1474.2, AC-PXL-1474.3, AC-PXL-1474.4]

## 9. Acceptance criteria and testing requirements

The acceptance criteria of this model's requirements and the testing requirements (the TEST identifiers that verify them) are in `stroke-model-criteria.md`, which holds sections 9 and 10 of this model. They are identified by their IDs, which do not change.

### REQ-PXL-1460 — Limit constants of the stroke model

- **Statement:** Every limit of §6 that bounds a stroke, a preview or a request has the value stated in the limits table, and a stroke that exceeds a limit is refused with the code of §6.
- **Priority:** must

#### AC-PXL-1460.1 — Command body limit

- **Criterion:** `limit.command_body_max` is 4194304 bytes, and every stroke command whose serialised body is larger than that is refused with err:draw.payload_too_large. Fails when the limit is not 4194304, or a larger body is decoded or returns another code.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.command_body_max == 4194304)
    & all(P, stroke_input,
        holds(draw.payload_bytes(P) > limit.command_body_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.payload_too_large"))).
evidence := [concrete, universal].
```

#### AC-PXL-1460.2 — Stroke point limit

- **Criterion:** `limit.stroke_points_max` is 65536 points. Fails when the limit is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.stroke_points_max == 65536).
evidence := concrete.
```

#### AC-PXL-1460.3 — Polygon vertex limit

- **Criterion:** `limit.polygon_points_max` is 10000 vertices. Fails when the limit is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.polygon_points_max == 10000).
evidence := concrete.
```

#### AC-PXL-1460.4 — Curve point limit

- **Criterion:** `limit.stroke_curve_points_max` is 4 points. Fails when the limit is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.stroke_curve_points_max == 4).
evidence := concrete.
```

#### AC-PXL-1460.5 — Preview point limit

- **Criterion:** `limit.preview_points_max` is 1000 points. Fails when the limit is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.preview_points_max == 1000).
evidence := concrete.
```

#### AC-PXL-1460.6 — Sample bound limit

- **Criterion:** `limit.stroke_sample_bound_max` is 20000000 samples, and a stroke whose sample bound is above it is refused with err:draw.work_limit_exceeded. Fails when the limit is any other value, or a stroke above it is not refused with that code.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.stroke_sample_bound_max == 20000000)
    & all(P, stroke_input,
        holds(stroke.samples_exceeded(P, f64.of_int(limit.stroke_sample_bound_max)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.work_limit_exceeded"))).
evidence := [concrete, universal].
```

#### AC-PXL-1460.7 — Stamp work limit

- **Criterion:** `limit.stamp_cells_max` is 50000000 cells, and a stroke whose stamp work is above it is refused with err:draw.work_limit_exceeded. Fails when the limit is any other value, or a stroke whose counted stamp work exceeds it is not refused with that code.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.stamp_cells_max == 50000000)
    & all(P, stroke_input,
        holds(draw.stamp_work(P) > limit.stamp_cells_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.work_limit_exceeded"))).
evidence := [concrete, universal].
```

#### AC-PXL-1460.8 — Centre path limit

- **Criterion:** `limit.centre_path_max` is 1048576 entries. Fails when the limit is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.centre_path_max == 1048576).
evidence := concrete.
```

### REQ-PXL-1461 — Tool registry of the stroke model

- **Statement:** The `ToolId` registry has the variants and indices that §2 states, and it has no filled Contour or filled Polygon variant and no rounded rectangle variant.
- **Priority:** must

#### AC-PXL-1461.1 — Variant count and appended indices

- **Criterion:** The `ToolId` registry has 29 variants, and the variants appended by ADR-1181 and ADR-1552 have indices 24 (EllipticalMarquee), 25 (PolygonalLasso), 26 (Text), 27 (Brush) and 28 (SelectByColor). Fails when the count is not 29, or any of the five variants has another index.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(tool.variants()) == 29
    and tool.variant_index(EllipticalMarquee()) == 24 and tool.variant_index(PolygonalLasso()) == 25
    and tool.variant_index(Text()) == 26 and tool.variant_index(Brush()) == 27
    and tool.variant_index(SelectByColor()) == 28).
evidence := static("the ToolId declaration in stroke-model.md section 2").
```

#### AC-PXL-1461.2 — No filled contour, filled polygon or rounded rectangle variant

- **Criterion:** The `ToolId` registry has no variant named FilledContour, FilledPolygon or RoundedRectangle; rounded rectangles are the `corner_radius` setting of Rectangle, FilledRectangle and RectangularMarquee. Fails when any of the three names is a variant of `ToolId`, or one of the three tools has no `corner_radius` setting.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.count(tool.variant_names(), N => N == "FilledContour" or N == "FilledPolygon" or N == "RoundedRectangle") == 0)
    & holds(corner_radius(fx.settings(fx.fresh, Rectangle())) >= 0
        and corner_radius(fx.settings(fx.fresh, FilledRectangle())) >= 0
        and corner_radius(fx.settings(fx.fresh, RectangularMarquee())) >= 0).
evidence := [static("the ToolId declaration in stroke-model.md section 2"), concrete].
```

### REQ-PXL-1462 — Stroke tools and the point counts they accept

- **Statement:** The stroke tools are exactly the fourteen tools of §3.1, and each tool accepts the point count and meaning that §3.2 states.
- **Priority:** must

#### AC-PXL-1462.1 — Stroke tool classification

- **Criterion:** For every `ToolId`, it is a stroke tool exactly when it is Pencil, Eraser, Spray, Brush, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon, Blur or Jumble. Fails when a tool outside that list is classified as a stroke tool, or a tool in that list is not.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, tool_id,
        holds(stroke.is_stroke_tool(T) == (T == Pencil() or T == Eraser() or T == Spray() or T == Brush()
            or T == Line() or T == Curve() or T == Rectangle() or T == FilledRectangle()
            or T == Ellipse() or T == FilledEllipse() or T == Contour() or T == Polygon()
            or T == Blur() or T == Jumble()))).
evidence := exhaustive.
```

#### AC-PXL-1462.2 — Freehand samples of Pencil, Eraser and Brush

- **Criterion:** For each payload of Pencil, Eraser or Brush with at least one point, the samples are the freehand path samples: the sample path starts at the first point. Fails when a payload of those tools with at least one point has a sample path whose first element is not the first point.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((tool(settings(P)) == Pencil() or tool(settings(P)) == Eraser() or tool(settings(P)) == Brush())
              and array.len(points(P)) >= 1)
        => holds(array.at(stroke.sample_path(points(P)), 0)
                 == (x(array.at(points(P), 0)), y(array.at(points(P), 0))))).
evidence := universal.
```

#### AC-PXL-1462.3 — Freehand samples and seed use of Blur, Jumble and Spray

- **Criterion:** For each payload of Blur, Jumble or Spray with at least one point, the sample path starts at the first point, and the dots of a Spray or Jumble payload depend on its `seed`. Fails when the first-point rule fails for such a payload, or the dots of a Spray or Jumble payload do not depend on its seed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((tool(settings(P)) == Blur() or tool(settings(P)) == Jumble() or tool(settings(P)) == Spray())
              and array.len(points(P)) >= 1)
        => holds(array.at(stroke.sample_path(points(P)), 0)
                 == (x(array.at(points(P), 0)), y(array.at(points(P), 0)))))
    & all(P, stroke_input,
        holds(tool(settings(P)) == Spray() or tool(settings(P)) == Jumble())
        => holds(stroke.dots_depend_on_seed(P))).
evidence := [universal, universal].
```

#### AC-PXL-1462.4 — Contour closure and fill

- **Criterion:** For each Contour payload with at least one point, the path is closed by a segment from the last sample to the first, and the fill of the interior follows `settings.shape_filled`. Fails when the closing segment is absent, or the fill decision differs from `shape_filled`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Contour() and array.len(points(P)) >= 1)
        => holds(shape.contour_closed(P)
                 and shape.contour_fill(P) == shape_filled(settings(P)))).
evidence := universal.
```

#### AC-PXL-1462.5 — Line takes exactly two points

- **Criterion:** A Line payload with exactly two points is not refused for its point count, and a Line payload with any other count is refused. Fails when a Line with two points returns err:draw.too_many_points, or a Line with another count is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Line() and array.len(points(P)) \== 2)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "")))
    & all(P, stroke_input,
        holds(tool(settings(P)) == Line() and array.len(points(P)) == 2)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "draw.too_many_points"))).
evidence := [universal, universal].
```

#### AC-PXL-1462.6 — Curve takes two, three or four points

- **Criterion:** A Curve payload with two, three or four points is not refused for its point count, and a Curve payload with one point or with five or more points is refused. Fails when a Curve with two to four points returns err:draw.too_many_points, or a Curve with one point or five or more points is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Curve() and array.len(points(P)) >= 2 and array.len(points(P)) =< 4)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "draw.too_many_points")))
    & all(P, stroke_input,
        holds(tool(settings(P)) == Curve() and (array.len(points(P)) == 1 or array.len(points(P)) >= 5))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := [universal, universal].
```

#### AC-PXL-1462.7 — Rectangle and ellipse take exactly two corners

- **Criterion:** A Rectangle, FilledRectangle, Ellipse or FilledEllipse payload with exactly two points is not refused for its point count, and one with any other count is refused. Fails when a payload of those tools with two points returns err:draw.too_many_points, or one with another count is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((tool(settings(P)) == Rectangle() or tool(settings(P)) == FilledRectangle()
               or tool(settings(P)) == Ellipse() or tool(settings(P)) == FilledEllipse())
              and array.len(points(P)) \== 2)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "")))
    & all(P, stroke_input,
        holds((tool(settings(P)) == Rectangle() or tool(settings(P)) == FilledRectangle()
               or tool(settings(P)) == Ellipse() or tool(settings(P)) == FilledEllipse())
              and array.len(points(P)) == 2)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "draw.too_many_points"))).
evidence := [universal, universal].
```

#### AC-PXL-1462.8 — Polygon takes two to 10000 vertices

- **Criterion:** A Polygon payload with at least 2 and at most `limit.polygon_points_max` vertices is not refused for its count, and one with fewer than 2 or more than `limit.polygon_points_max` vertices is refused. Fails when a Polygon with a count in that range returns err:draw.too_many_points, or a Polygon with a count outside it is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Polygon() and array.len(points(P)) >= 2
              and array.len(points(P)) =< limit.polygon_points_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "draw.too_many_points")))
    & all(P, stroke_input,
        holds(tool(settings(P)) == Polygon()
              and (array.len(points(P)) < 2 or array.len(points(P)) > limit.polygon_points_max))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := [universal, universal].
```

### REQ-PXL-1463 — Pipeline properties of draw.stroke

- **Statement:** The pipeline of §4 is a set of pure steps whose stroke is one synchronous transition, bounded by the counts of §6, and a dry run returns the receipt without a state change.
- **Priority:** must

#### AC-PXL-1463.1 — Steps are pure functions

- **Criterion:** Each step of §4 is a pure function of the previous step's output, and its noema definition reads no value other than that output and the explicit parameters. Fails when a step definition reads any other value, such as session state or a clock.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(draw.pipeline_reads_only_inputs()).
evidence := static("the noema definitions of stroke-model.md sections 4 and 4.0").
```

#### AC-PXL-1463.2 — Synchronous, total stroke result

- **Criterion:** `draw.stroke_result` returns one result that carries the new state and the effects, bounded by the counts of §6, and no step returns control to the caller before the result. Fails when the signature of `draw.stroke_result` is not `result(pair(app_state, array(effect)), str)`, or a step of §4 is asynchronous.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(draw.stroke_result_signature() == result(pair(app_state, array(effect)), str)
    and draw.pipeline_is_synchronous()).
evidence := static("the signature of draw.stroke_result in stroke-model.md section 5 and the steps of section 4").
```

#### AC-PXL-1463.3 — Bresenham segment cell count

- **Criterion:** The cell bound 131073 is below 2^20 (1048576), and for two cells both within [-65536, 65536] on each axis, the Bresenham line between them has at most 131073 cells. Fails when the bound 131073 is not below 1048576, or a line between two in-range cells has more than 131073 cells.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(131073 < 1048576)
    & all(A, (range(int, -65536, 65536), range(int, -65536, 65536)),
        all(B, (range(int, -65536, 65536), range(int, -65536, 65536)),
            holds(array.len(stroke.bresenham(A, B)) =< 131073))).
evidence := [concrete, universal].
```

#### AC-PXL-1463.4 — Dry run returns the receipt and keeps the state

- **Criterion:** For every stroke, `ExecutionMode::DryRun` returns the same receipt that execution returns and leaves the state unchanged. Fails when the dry-run receipt differs from the execution receipt, or the dry run changes the state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               draw.dry_run_receipt(F, P) == fx.stroke_receipt(F, P)
               and draw.dry_run_state(F, P) == state(F)))).
evidence := universal.
```

### REQ-PXL-1464 — Clip, growth and commit of a stroke

- **Statement:** A visit is written only inside the canvas and the selection, the cel grows to the smallest rectangle that holds its bounds and every written visit, and a stroke commits as one history entry that is undone and redone exactly.
- **Priority:** must

#### AC-PXL-1464.1 — Written visits lie inside the canvas and the selection

- **Criterion:** Every cell that a stroke writes is inside the sprite canvas and inside the active selection mask, and a visit outside either is discarded. Fails when a written cell lies outside the canvas or the selection, or a visit inside both is not written.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           array.all(raster.written_cells(F, P),
               Cell => 0 =< draw.cell_x(Cell) and draw.cell_x(Cell) < 32 and 0 =< draw.cell_y(Cell) and draw.cell_y(Cell) < 32
                       and selection.contains(F, P, Cell))))).
evidence := universal.
```

#### AC-PXL-1464.2 — Growth contains every written visit and the cel

- **Criterion:** After a stroke, the frame of the cel contains its old bounds and every clipped visit, and its edges are the smallest such edges. Fails when a clipped visit or an old cel pixel lies outside the frame, or a frame edge is further out than the nearest such cell or pixel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           S2 is fx.after(fx.stroke(F, P), state(F)),
           array.all(raster.written_cells(F, P), Cell => raster.rect_contains(draw.cel_bounds_after(F, P), Cell))
           and raster.rect_contains_rect(draw.cel_bounds_after(F, P), draw.cel_bounds(F))
           and raster.frame_is_minimal(draw.cel_bounds_after(F, P), draw.cel_bounds(F), raster.written_cells(F, P))))).
evidence := universal.
```

#### AC-PXL-1464.3 — No growth when every visit lies inside the cel

- **Criterion:** When an existing cel contains every clipped visit of a stroke, the frame equals the cel bounds and the pixel copy is skipped. Fails when a cel exists, every clipped visit lies inside its bounds, and the frame differs from the cel bounds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           draw.visits_inside_cel(F, P)))
    => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           draw.cel_bounds_after(F, P) == draw.cel_bounds(F)))).
evidence := universal.
```

#### AC-PXL-1464.4 — One history entry and a receipt per committed stroke

- **Criterion:** A stroke that succeeds adds exactly one history entry and returns the state with its receipt. Fails when a successful stroke adds a number of history entries other than one, or its result does not carry the applied state, the receipt and no effects.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == ""))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  history.entries_added(F, P) == 1
                  and array.len(fx.effects(fx.stroke(F, P))) == 0
                  and fx.refused(fx.stroke_receipt(F, P)) == ""))).
evidence := universal.
```

#### AC-PXL-1464.5 — Undo and redo of a stroke with a changed cel

- **Criterion:** A stroke that changes the cel bounds is one history entry; undo restores the pre-stroke tile contents and the old bounds and position, and redo restores the post-stroke contents and the grown bounds and position. Fails when any of the four restored values differs from the value it should return. The check is a round trip, not a formula, because the claim names an observed sequence of undo and redo.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, "pxl_stroke_case"), fixture("cel-bounds-changed-by-stroke")].
forward := [cmd:draw.stroke(state, replica, payload)].
backward := [undo(), redo()].
expect := [tiles_after_undo == tiles_before_stroke, bounds_after_undo == bounds_before_stroke,
    tiles_after_redo == tiles_after_stroke, bounds_after_redo == bounds_after_stroke].
```

#### AC-PXL-1464.6 — Undo of a growing stroke restores the old position

- **Criterion:** Undo of a stroke that grew the cel restores the old cel position and bounds, in the same history entry as the pixels. Fails when the position or bounds after undo differ from those before the stroke.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("cel-grown-left-or-above-by-stroke")].
forward := [cmd:draw.stroke(state, replica, payload)].
backward := [undo()].
expect := [cel_position_after_undo == cel_position_before_stroke, cel_bounds_after_undo == cel_bounds_before_stroke].
```

#### AC-PXL-1464.7 — Growth to the left or above keeps every old pixel in place

- **Criterion:** When a written visit lies inside the canvas but outside the cel bounds to the left or above, the cel position moves to the new top-left, and every old pixel keeps its canvas position. Fails when the new top-left is not the minimum of the old position and the clipped visits, or an old pixel is at another canvas position after the stroke.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           S2 is fx.after(fx.stroke(F, P), state(F)),
           draw.cel_top_left_after(F, P) == raster.min_top_left(draw.cel_top_left(F), raster.clipped_visits(F, P))
           and raster.old_pixels_keep_position(state(F), S2, F, P)))).
evidence := universal.
```

#### AC-PXL-1464.8 — Tiled drawing folds every visit before the clip

- **Criterion:** With `tiled` other than Off, every visited cell is folded into the canvas on the wrapped axes before the clip, so every folded cell lies inside the canvas. Fails when `tiled` is not Off and a folded visit lies outside the canvas on a wrapped axis.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tiled(P) \== Off())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  array.all(stroke.folded_visits(F, P),
                      Cell => 0 =< draw.cell_x(Cell) and draw.cell_x(Cell) < 32 and 0 =< draw.cell_y(Cell) and draw.cell_y(Cell) < 32)))).
evidence := universal.
```

### REQ-PXL-1465 — Sampling, centre path and dynamics of a stroke

- **Statement:** The sample path, the time interpolation, the velocity, the symmetry copies, the centre path and the stamp order follow §4 steps 3 to 8.
- **Priority:** must

#### AC-PXL-1465.1 — Consecutive samples at most half a pixel apart

- **Criterion:** For every stroke, each pair of successive samples of the sample path of §4 step 3 is at most 0.5 pixel apart, measured in f64. Fails when any successive pair of samples is more than 0.5 pixel apart.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.all(array.range(1, array.len(stroke.sample_path(points(P))) - 1),
                K => stroke.step_within(0.5, stroke.sample_path(points(P)), K)))).
evidence := universal.
```

#### AC-PXL-1465.2 — Integer time interpolation

- **Criterion:** Each interpolated sample time is `t = t_p + floor((t_q - t_p) * k / n)` computed with 128-bit intermediate arithmetic, where `n = max(1, ceil(2 * |q - p|))` and `k` runs from 1 to `n`. Fails when an emitted time differs from that integer for any consecutive pair and any `k`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.all(array.range(0, array.len(points(P)) - 2), J =>
                array.all(array.range(1, stroke.seg_steps(array.at(points(P), J), array.at(points(P), J + 1))), K =>
                    stroke.sample_time(points(P), J, K)
                    == t_us(array.at(points(P), J))
                       + ((t_us(array.at(points(P), J + 1)) - t_us(array.at(points(P), J)))
                          * K) / stroke.seg_steps(array.at(points(P), J), array.at(points(P), J + 1)))))).
evidence := universal.
```

#### AC-PXL-1465.3 — Velocity from distance over elapsed milliseconds

- **Criterion:** The first sample of a stroke has velocity 0; a later sample with a non-zero elapsed time has velocity equal to the distance from the previous sample divided by the elapsed time in milliseconds; a later sample with zero elapsed time reuses the previous velocity. Fails when the first velocity is not 0, a velocity differs from distance over milliseconds, or a zero-elapsed sample does not reuse the previous velocity.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.len(points(P)) >= 2) => holds((stroke.velocity_at(points(P), 0) == 0.0
                and array.all(array.range(1, array.len(points(P)) - 1),
                    K => ((stroke.elapsed_ms(points(P), K) == 0
                            => stroke.velocity_at(points(P), K) == stroke.velocity_at(points(P), K - 1))
                        and (stroke.elapsed_ms(points(P), K) \== 0
                            => stroke.velocity_at(points(P), K)
                                == stroke.seg_len(array.at(points(P), K - 1), array.at(points(P), K))
                                   / f64.of_int(stroke.elapsed_ms(points(P), K)))))))).
evidence := universal.
```

#### AC-PXL-1465.4 — Symmetry copies keep the sample's d, a and time

- **Criterion:** Each symmetry copy of a stroke keeps, for every sample, the time, the diameter `d` and the ink alpha `a8` of the original sample. Fails when a copy's sample has a different time, `d` or `a8` from the sample it was made from.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.all(symmetry.copies(P), Copy =>
            array.all(array.range(0, array.len(points(P)) - 1), K =>
                t_us(array.at(points(Copy), K)) == t_us(array.at(points(P), K))
                and draw.dynamics_d(Copy, K) == draw.dynamics_d(P, K)
                and draw.dynamics_a8(Copy, K) == draw.dynamics_a8(P, K))))).
evidence := universal.
```

#### AC-PXL-1465.5 — A sample at the previous centre emits nothing

- **Criterion:** A sample whose integer centre equals the centre of the previous sample emits no element of the centre path, and its `d`, `a8` and time are not used. Fails when such a sample emits an element into the centre path.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.all(array.range(1, array.len(stroke.sample_path(points(P))) - 1),
                K => ((\+ (stroke.floor_at(stroke.sample_path(points(P)), K)
                        == stroke.floor_at(stroke.sample_path(points(P)), K - 1)))
                    or (stroke.emitted_by_sample(points(P), K) == 0))))).
evidence := universal.
```

#### AC-PXL-1465.6 — Pixel-perfect only removes centre elements

- **Criterion:** When pixel-perfect is active, the function of §4 step 7 only removes elements from the centre path of the non-mirrored copy, and every kept element is one of the original elements. Fails when the output contains an element that the centre path did not contain.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(draw.pixel_perfect_active(P))
        => holds(array.all(raster.pixel_perfect(stroke.centre_path(points(P))),
                E => array.any(stroke.centre_path(points(P)), G => G == E)))).
evidence := universal.
```

#### AC-PXL-1465.7 — Stamp visits in row-major order, one ink application each

- **Criterion:** At each centre element the brush mask is visited in its fixed row-major order, and the ink is applied once per visit in path order. Fails when a mask is visited in another order, or the number of ink applications differs from the number of mask visits.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               brush.visit_order(P) == brush.row_major_cells(P)
               and draw.ink_applications(F, P) == brush.visit_count(P)))).
evidence := universal.
```

#### AC-PXL-1465.8 — Blur and Jumble read the stroke-start snapshot

- **Criterion:** For a Blur or Jumble stroke, every source value read at a stamp is a value of the cel at stroke start, and no pixel written earlier in the same stroke is read. Fails when a stamp reads a value that is not the stroke-start value of its cell.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Blur() or tool(settings(P)) == Jumble())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  array.all(draw.stamp_source_reads(F, P),
                      R => R == draw.stroke_start_value(F, P, raster.cell_of(R)))))).
evidence := universal.
```

### REQ-PXL-1466 — Payload construction and validation of the boundary fields

- **Statement:** The payload fields that the boundary fills (brush body, colour end, seed, rotation, phases, tilt) have the values and effects that §2 and §5 state.
- **Priority:** must

#### AC-PXL-1466.1 — Brush body present exactly for a library brush

- **Criterion:** `brush_body` is Some if and only if `settings.brush.source` is the Library source, and a present body passes INV-PXL-007; a Library source with no body, or a BuiltIn source with a body, is refused. Fails when the body is present for a non-library source, absent for a library source, a present body fails INV-PXL-007, or such a mismatch is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((brush_body(P) \== None()) \== (case(brush_source(settings(P)), [ Library(_) => true, _ => false ])))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== "")))
    & all(P, stroke_input,
        holds(case(brush_body(P), [ Some(B) => brush.body_invalid(B), None() => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := [universal, universal].
```

#### AC-PXL-1466.2 — Deleting a library brush changes no stored stroke

- **Criterion:** The core never looks up the brush library, so a stroke result is the same whether or not its library brush is still in the library. Fails when removing the library brush from the state changes the result of a stroke.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               fx.stroke(F, P) == fx.stroke(tool.without_library_brush(F, brush_body(P)), P)))).
evidence := universal.
```

#### AC-PXL-1466.3 — Rotation outside the finite range is refused

- **Criterion:** A payload whose `rotation` is not finite or lies outside [-π, π] is refused with an error. Fails when such a rotation is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(((\+ f64.finite(rotation(P))) or rotation(P) < 0.0 - 3.141592653589793 or rotation(P) > 3.141592653589793))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := universal.
```

#### AC-PXL-1466.4 — Seed is stored as given and ignored by other tools

- **Criterion:** For a tool other than Spray and Jumble, the `seed` is stored as given and the result does not depend on it. Fails when the stored seed differs from the payload seed, or two payloads that differ only in seed give different changes for such a tool.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, all(S2, seed,
        holds(tool(settings(P)) \== Spray() and tool(settings(P)) \== Jumble())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  draw.stored_seed(F, P) == seed(P)
                  and fx.stroke(F, P) == fx.stroke(F, stroke.with_seed(P, S2)))))).
evidence := universal.
```

#### AC-PXL-1466.5 — Colour end of another mode is refused with its code

- **Criterion:** A payload whose `colour_end` has a variant of a colour mode other than the sprite's mode, and that is otherwise valid for points and settings, returns err:draw.color_mode_mismatch. Fails when such a payload returns another code or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(CE, pixel_value,
        holds(case(CE, [ Rgba(_) => false, _ => true ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(3, 3), (9, 9)]),
                  fx.refused(fx.stroke(F, stroke.with_colour_end(P, CE))) == "draw.color_mode_mismatch"))).
evidence := universal.
```

#### AC-PXL-1466.6 — A preview of a stroke that is still in progress is computed

- **Criterion:** `qry:draw.preview` computes a preview for a payload whose last sample is not Up, when the settings are valid. Fails when such a payload with valid settings returns an error.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((array.len(points(P)) >= 1) and (\+ stroke.last_up(points(P))) and (\+ stroke.invalid_settings(P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(fx.preview(F, P), [ Ok(_) => true, Err(_) => false ])))).
evidence := universal.
```

#### AC-PXL-1466.7 — Tilt does not change any pixel

- **Criterion:** Changing the `tilt` values of every sample of a payload, within the valid range, leaves every changed pixel and its value unchanged. Fails when a changed pixel or its value differs after the tilt change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, all(T, (range(f64, -90.0, 90.0), range(f64, -90.0, 90.0)),
        holds(\+ stroke.invalid_point(P))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.stroke(F, P) == fx.stroke(F, stroke.with_tilt(P, T)))))).
evidence := universal.
```

### REQ-PXL-1467 — Gestures, tool switching and boundary construction

- **Statement:** Pointer gestures, modifier keys and the boundary construct payloads as §3.3, §4 and §5 state: only the committed payload reaches the core, Alt and Space are tool switches, and the boundary fills the payload fields.
- **Priority:** must

#### AC-PXL-1467.1 — Eyedropper, Hand, Zoom and Move change no pixel

- **Criterion:** Using the Eyedropper, Hand, Zoom or Move tool with pointer input sends no `draw.*` command. Fails when any `draw.*` command is sent while one of those four tools is selected.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-canvas-session"), panel("ui:panel.viewport")].
do := [select_tool("Eyedropper"), drag("ui:panel.viewport", 10, 10, 40, 40), select_tool("Hand"), drag("ui:panel.viewport", 10, 10, 40, 40),
    select_tool("Zoom"), click("ui:panel.viewport", 20, 20), select_tool("Move"), drag("ui:panel.viewport", 10, 10, 40, 40)].
expect := [draw_commands_sent_for("Eyedropper") == 0, draw_commands_sent_for("Hand") == 0,
    draw_commands_sent_for("Zoom") == 0, draw_commands_sent_for("Move") == 0].
```

#### AC-PXL-1467.2 — Alt and Space are tool switches and reach no payload

- **Criterion:** Holding Alt or Space during a drawing gesture switches the tool and never adds a value to a payload. Fails when a payload sent during or after the hold contains an Alt or Space value, or the hold does not switch the tool.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-canvas-session"), tool_selected("Pencil")].
do := [press("ui:panel.viewport", 10, 10), hold_key("Alt"), drag("ui:panel.viewport", 20, 20, 30, 30), release_key("Alt"),
    hold_key("Space"), drag("ui:panel.viewport", 30, 30, 40, 40), release_key("Space"), release("ui:panel.viewport", 40, 40)].
expect := [payloads_containing_modifier == 0, tool_switch_events == 2].
```

#### AC-PXL-1467.3 — The core ignores modifier keys

- **Criterion:** A payload applied with any combination of modifier keys held gives the same result as the same payload applied with none. Fails when the two results differ.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [payload_fixture("pencil-stroke-10-points"), modifier_keys(["Shift", "Ctrl", "Alt", "Space"])].
do := [draw_stroke_with_modifiers(payload, modifier_keys), draw_stroke_without_modifiers(payload)].
expect := [result_with_modifiers == result_without_modifiers].
```

#### AC-PXL-1467.4 — The payload is sent once at commit

- **Criterion:** A stroke tool's payload is sent once, when the gesture commits, and not during the gesture. Fails when a `draw.stroke` envelope is sent before the release, or more than one is sent for one gesture.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-canvas-session"), tool_selected("Pencil")].
do := [press("ui:panel.viewport", 10, 10), move("ui:panel.viewport", 20, 20), move("ui:panel.viewport", 30, 30), release("ui:panel.viewport", 30, 30)].
expect := [draw_stroke_envelopes_before_release == 0, draw_stroke_envelopes == 1].
```

#### AC-PXL-1467.5 — Paint advance commands share the stroke's envelope

- **Criterion:** With `anim.set_paint_advance` on, the advance commands follow the stroke command in the same envelope, so one undo step covers both. Fails when an advance command is in another envelope, precedes the stroke command, or is undone by a separate step.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), setting("anim.set_paint_advance", on), payload_fixture("pencil-stroke-10-points")].
do := [commit_stroke(payload)].
expect := [envelope_commands_after_stroke == advance_plan, envelope_count == 1, undo_steps_for_envelope == 1].
```

#### AC-PXL-1467.6 — A single stroke comes from the toolbar and the viewport pointer only

- **Criterion:** A single stroke is drawn with a toolbar tool button and the viewport pointer handlers, and no menu item draws a single stroke. Fails when a stroke starts from a menu item, or the viewport pointer does not produce the stroke.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-canvas-session")].
do := [click("ui:tool.pencil"), press("ui:panel.viewport", 10, 10), move("ui:panel.viewport", 20, 20), release("ui:panel.viewport", 20, 20)].
expect := [stroke_commands_from_pointer == 1, menu_items_starting_a_single_stroke == 0].
```

#### AC-PXL-1467.7 — A preview longer than 1000 points stays at the last accepted preview

- **Criterion:** While the pointer is down, a stroke longer than 1000 points keeps the preview of the last accepted 1000 points, as navigation-picking §4 rule 10 states. Fails when the preview after the 1001st point differs from the preview after the 1000th.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-preview-session"), generated(1001, "pointer_samples")].
do := [press("ui:panel.viewport", 10, 10), move_each_sample("ui:panel.viewport", generated)].
expect := [preview_after_1001_points == preview_after_1000_points, preview_points_shown == 1000].
```

#### AC-PXL-1467.8 — The boundary builds the payload from the pointer stream at stroke start

- **Criterion:** When a stroke begins, the boundary builds the payload from the pointer stream recorded and from the session settings as they are at that moment. Fails when the payload differs from the one built from the recorded pointer stream and the settings at the start, or a later settings change alters it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), pointer_stream_recorded("pencil-stroke-10-points"), settings_at_start("pencil")].
do := [begin_stroke(), change_settings("pencil", "size", 9), end_stroke()].
expect := [payload == boundary_payload(pointer_stream_recorded, settings_at_start), payload.settings == settings_at_start].
```

#### AC-PXL-1467.9 — The boundary fills symmetry from ToolState

- **Criterion:** The boundary fills the `symmetry` field of a payload from `ToolState`, with `Some` axes in every enabled direction. Fails when the payload's symmetry differs from the session's `ToolState.symmetry`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), symmetry_enabled("horizontal")].
do := [begin_stroke(), end_stroke()].
expect := [payload.symmetry == tool_state.symmetry, axes_present_in_enabled_directions == true].
```

#### AC-PXL-1467.10 — A UI press draws a fresh seed from OS entropy

- **Criterion:** When the UI press begins a Spray or Jumble stroke, the UI draws a fresh seed from OS entropy. Fails when the seed is not drawn from OS entropy, or two presses give the same seed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pxl-canvas-session"), tool_selected("Spray")].
do := [press("ui:panel.viewport", 10, 10), release("ui:panel.viewport", 10, 10), press("ui:panel.viewport", 10, 10), release("ui:panel.viewport", 10, 10)].
expect := [seed_source_of_each_press == "os_entropy", seed_of_first_press \== seed_of_second_press].
```

#### AC-PXL-1467.11 — An MCP or CLI payload without a seed receives a fresh seed

- **Criterion:** When an MCP or CLI caller omits the `seed` field of a Spray or Jumble payload, the boundary draws a fresh seed and places it in the payload. Fails when the stored payload has no seed, or the seed is the value the caller did not send.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), mcp_request_without_seed("spray-stroke-10-points")].
do := [submit_mcp_request()].
expect := [payload_seed_present == true, payload_seed_drawn_by == "boundary"].
```

#### AC-PXL-1467.12 — The pen eraser end builds an eraser payload whatever tool is selected

- **Criterion:** A stroke from the eraser end of a pen builds an eraser payload with the Eraser's own settings, whatever tool is selected (checked for each `ToolId` as the selected tool), and the selected tool does not change. Fails when the payload's tool is not Eraser, its settings are not the Eraser's, or the selected tool changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), for_each(T, tool.ids()), tool_selected(T), pen_eraser_end_samples(10)].
do := [begin_stroke(), end_stroke()].
expect := [payload.tool == Eraser(), payload.settings == tool_settings("Eraser"), tool_selected == T].
```

### REQ-PXL-1468 — First slice of the pipeline

- **Statement:** The first slice of `draw.stroke` accepts the stated tools, ink and brush, and each centre element or filled cell receives the stated number of ink applications.
- **Priority:** must

#### AC-PXL-1468.1 — The first slice accepts its eight tools

- **Criterion:** A stroke of each of Pencil, Eraser, Brush, Line, Rectangle, FilledRectangle, Ellipse and FilledEllipse with Simple ink in RGBA mode, a 1-pixel round brush, symmetry off, no dynamics and no pixel-perfect is accepted. Fails when any of the eight is refused in that configuration.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pxl-canvas-session"), settings("simple_ink", "rgba", brush("round", 1), symmetry_off, no_dynamics, no_pixel_perfect)].
do := [stroke("Pencil"), stroke("Eraser"), stroke("Brush"), stroke("Line"), stroke("Rectangle"),
    stroke("FilledRectangle"), stroke("Ellipse"), stroke("FilledEllipse")].
expect := [accepted_count == 8].
```

#### AC-PXL-1468.2 — The eraser clears alpha on a transparent layer

- **Criterion:** An Eraser applied to an RGBA sprite on a transparent layer at `a8 = 255` sets the alpha to 0 and canonicalises the colour by the mask-colour rule. Fails when the alpha after the erase is not 0, or the colour is not the canonical transparent value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
       F1 is FixtureSprite(fx.after(fx.stroke(F, fx.stroke_input(F, Pencil(), Rgba(Rgba8(255, 0, 0, 255)), [(3, 3)])), state(F)),
                           document(F), sprite(F), frame(F), layer(F), layers(F)),
       fx.refused(fx.stroke(F1, fx.stroke_input(F1, Eraser(), Rgba(Rgba8(0, 0, 0, 0)), [(3, 3)]))) == ""
       and obs.pixel(fx.after(fx.stroke(F1, fx.stroke_input(F1, Eraser(), Rgba(Rgba8(0, 0, 0, 0)), [(3, 3)])), state(F1)),
                     F1, layer(F1), 3, 3) == Ok(Rgba(Rgba8(0, 0, 0, 0))))).
evidence := concrete.
```

#### AC-PXL-1468.3 — One ink application per centre element of a Pencil, Eraser or Brush stroke

- **Criterion:** For a Pencil, Eraser or Brush stroke in the first slice, each centre element of §4 step 6 receives exactly one ink application, at its cell, in path order. Fails when the number of ink applications differs from the number of centre elements.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               (tool(settings(P)) == Pencil() or tool(settings(P)) == Eraser() or tool(settings(P)) == Brush())
               and draw.slice_supported_for(F, P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  draw.ink_applications(F, P) == array.len(stroke.centre_path(points(P)))))).
evidence := universal.
```

#### AC-PXL-1468.4 — One ink application per cell of a filled shape

- **Criterion:** A FilledRectangle or FilledEllipse in the first slice writes one ink application per cell of §4, and skips step 8. Fails when the number of ink applications differs from the number of cells of the shape.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               (tool(settings(P)) == FilledRectangle() or tool(settings(P)) == FilledEllipse())
               and draw.slice_supported_for(F, P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  draw.ink_applications(F, P) == array.len(draw.slice_cells(P))
                  and draw.stamp_work(P) == 0))).
evidence := universal.
```

### REQ-PXL-1469 — Ink source, opacity and override targets

- **Statement:** The ink source of a stroke is the colour, the body tint or the pattern pixel according to the brush body, the alpha is the dynamics alpha scaled by the ink opacity, and an override target reads and writes its pixel entry as §4.2 states.
- **Priority:** must

#### AC-PXL-1469.1 — A built-in brush takes its ink from the colour

- **Criterion:** A Round, Square or Line built-in brush stamps with the ink source `colour`, and `colour` is read. Fails when the ink source of a built-in brush is not the payload colour.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(case(brush_source(settings(P)), [ BuiltIn(X) => shape(X) == Round() or shape(X) == Square() or shape(X) == Line(), _ => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), draw.ink_source(F, P) == colour(P)))).
evidence := universal.
```

#### AC-PXL-1469.2 — A Silhouette body takes its ink from the tint

- **Criterion:** A Silhouette body stamps with the body tint converted to the sprite mode, and the payload colour is not read. Fails when the ink source is not the converted tint, or the payload colour is read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(case(brush_body(P), [ Some(B) => brush.is_silhouette(B), None() => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(brush_body(P), [ Some(B) => draw.ink_source(F, P) == colour_in_mode(brush.tint(B), Rgba())
                                                   and draw.ink_reads_colour(F, P) == false,
                                        None() => false ])))).
evidence := universal.
```

#### AC-PXL-1469.3 — A Pattern body takes its ink from the pattern pixel at each visit

- **Criterion:** A Pattern body stamps, at each visit, with the pattern pixel at that visit, RGBA with its own alpha, converted to the sprite mode, and the payload colour is not read. Fails when a visit's ink source is not that pattern pixel, or the payload colour is read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(case(brush_body(P), [ Some(B) => brush.is_pattern(B), None() => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(brush_body(P), [ Some(B) => array.all(draw.visits(F, P),
                                                      V => draw.ink_source_at_visit(F, P, V) == colour_in_mode(brush.pattern_pixel_at(B, V), Rgba()))
                                                   and draw.ink_reads_colour(F, P) == false,
                                        None() => false ])))).
evidence := universal.
```

#### AC-PXL-1469.4 — A Silhouette stroke paints the stored tint

- **Criterion:** Every pixel a Silhouette stroke paints takes the stored tint, not the foreground colour. Fails when a painted value equals the foreground colour and not the converted stored tint.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(case(brush_body(P), [ Some(B) => brush.is_silhouette(B), None() => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(brush_body(P), [ Some(B) => array.all(draw.painted_values(F, P), V => V == colour_in_mode(brush.tint(B), Rgba())),
                                        None() => false ])))).
evidence := universal.
```

#### AC-PXL-1469.5 — Ink alpha is the dynamics alpha scaled by the ink opacity

- **Criterion:** The `a8` of every stroke visit equals `ink.effective_a8` of the dynamics alpha of its sample and the tool's `ink_opacity`, as ink-modes §2.6 states. Fails when the `a8` of any visit differs from that value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               array.all(array.range(0, array.len(points(P)) - 1), K =>
                   draw.ink_a8_at(F, P, K) == ink.effective_a8(draw.dynamics_a8(P, K), ink_opacity(settings(P))))))).
evidence := universal.
```

#### AC-PXL-1469.6 — Shading uses the button for its direction and reads no source value

- **Criterion:** The Shading ink takes its direction from `button` and reads no source value. Fails when the direction is not the button's, or a source value is read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(ink(settings(P)) == Shading())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  draw.shading_direction(F, P) == button(P) and draw.ink_reads_source(F, P) == false))).
evidence := universal.
```

#### AC-PXL-1469.7 — Spray places single dots and uses no body

- **Criterion:** Every dot of a Spray stroke is a single pixel, and a Spray payload uses no brush body. Fails when a dot covers more than one pixel, or a Spray payload has a brush body.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Spray())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  brush_body(P) == None()
                  and array.all(draw.spray_dot_cells(F, P), D => draw.dot_mask_cells(D) == 1)))).
evidence := universal.
```

#### AC-PXL-1469.8 — An override stroke's raster is the view raster of its binding

- **Criterion:** The raster of an Override stroke is the view raster of its binding, and step 9 clips to it. Fails when the raster of the stroke differs from the view raster of the binding.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(target.is_override(target(P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  draw.stroke_raster(F, P) == override.view_raster(F, target(P))))).
evidence := universal.
```

#### AC-PXL-1469.9 — Blur, Jumble and the paint bucket read the stroke-start values of an override entry

- **Criterion:** Blur, Jumble and the paint bucket read the stroke-start values of the pixel entry of an override target, and a cell without coverage reads as transparent. Fails when such a read returns a value that is not the stroke-start value, or a cell without coverage reads any value other than transparent.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(target.is_override(target(P)) and (tool(settings(P)) == Blur() or tool(settings(P)) == Jumble()))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  array.all(draw.override_reads(F, P),
                      R => R == draw.stroke_start_entry_value(F, P, raster.cell_of(R))
                           and ((\+ override.has_coverage(F, target(P), raster.cell_of(R))) => draw.read_value(R) == transparent()))))).
evidence := universal.
```

#### AC-PXL-1469.10 — An override stroke commits one pixel-paint transition

- **Criterion:** An Override stroke commits as one `override.pixel_paint` transition of EDIT, whose coverage is the changed pixels and whose pixels are their post-stroke values. Fails when the stroke commits more or fewer than one transition, or the coverage or pixels differ from the changed pixels and their post-stroke values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(target.is_override(target(P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  array.len(draw.override_transitions(F, P)) == 1
                  and override.transition_name(draw.override_transitions(F, P)) == "override.pixel_paint"
                  and override.coverage(draw.override_transitions(F, P)) == raster.changed_cells(F, P)
                  and override.pixels(draw.override_transitions(F, P)) == raster.post_stroke_values(F, P)))).
evidence := universal.
```

#### AC-PXL-1469.11 — The receipt counts the tiles touched by the pixel entry write

- **Criterion:** `DrawReceipt.tiles_touched` of an Override stroke counts the tiles that the pixel-entry write touched. Fails when `tiles_touched` differs from the number of tiles the pixel-entry write touched.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(target.is_override(target(P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(fx.stroke_receipt(F, P), [ Ok(RC) => tiles_touched(RC) == override.pixel_entry_tiles_touched(F, P), Err(_) => false ])))).
evidence := universal.
```

### REQ-PXL-1470 — Effects and the query of a stroke

- **Statement:** A draw command records its write as one history entry and emits no effect of its own, a preview reports each changed pixel once in first-write order, a preview changes no state, and the preview query is exposed through the generated surfaces.
- **Priority:** must

#### AC-PXL-1470.1 — A writing stroke is one history entry and emits no effect of its own

- **Criterion:** For a cel target and for an `Override` target, a `cmd:draw.stroke` that writes pixels returns the effect list `[]` (row 23 of its decision table, Effects `none`) and adds exactly one history entry to the document (ADR-1643 item 11). Fails when the effect list is not empty, or the number of added history entries is not one.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_stroke_case,
        holds(draw.writes_pixels(state(C), payload(C))
              => effects(cmd:draw.stroke(payload(C), replica(C), state(C))) == []
                 and history.entries_added(state(C), cmd.next(cmd:draw.stroke(payload(C), replica(C), state(C)))) == 1)).
evidence := universal.
```

#### AC-PXL-1470.2 — A preview lists each changed pixel once, in first-write order

- **Criterion:** `qry:draw.preview` lists each pixel whose final value differs from its stroke-start value once, in first-write order along the path, with `before` the stroke-start value and `after` the final value, and lists no unchanged pixel. Fails when a listed pixel has `before` equal to `after`, a changed pixel is missing, or the order differs from the first-write order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((\+ stroke.invalid_point(P)) and (\+ stroke.invalid_settings(P)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  case(fx.preview(F, P), [ Ok(DP) => (array.all(changes(DP), E => \+ (before(E) == after(E)))
                                                     and array.map(draw.change_cell, changes(DP)) == raster.changed_cells(F, P)),
                                           Err(_) => false ])))).
evidence := universal.
```

#### AC-PXL-1470.3 — A preview changes no state

- **Criterion:** `qry:draw.preview` returns its changes and leaves the application state unchanged. Fails when the state after the query differs from the state before it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_stroke_case,
        holds(qry.state_after(draw.preview_query(state(C), payload(C))) == state(C))).
evidence := universal.
```

#### AC-PXL-1470.4 — The preview query is exposed through the generated surfaces

- **Criterion:** The MCP tool list contains `draw.preview` and the CLI lists `eidovra draw preview`, both generated from the Rust definitions. Fails when either surface is missing `draw.preview`, or the CLI command has another name.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated_surfaces("rust_definitions_of_qry_draw_preview")].
do := [list_mcp_tools(), list_cli_subcommands("draw")].
expect := [mcp_tools_contain("draw.preview"), cli_subcommands_contain("preview")].
```

### REQ-PXL-1472 — Refusal codes of the stroke limits

- **Statement:** A stroke that exceeds a point, rotation, span, brush, spray or sample limit of §6 is refused with the code that §6 names for that limit.
- **Priority:** must

#### AC-PXL-1472.1 — Too many points is refused

- **Criterion:** A stroke of more than 65536 points, a Polygon of more than 10000 vertices, or a Curve of more than 4 points is refused with err:draw.too_many_points, when its serialised body is within the body limit. Fails when such a payload returns another code or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((\+ (draw.payload_bytes(P) > limit.command_body_max))
              and stroke.too_many_points(P, limit.stroke_points_max, limit.polygon_points_max, limit.stroke_curve_points_max))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.too_many_points"))).
evidence := universal.
```

#### AC-PXL-1472.2 — A rotation outside [-π, π] returns err:draw.invalid_settings

- **Criterion:** A shape rotation that is not finite or lies outside [-π, π] radians is refused with err:draw.invalid_settings. Fails when such a rotation returns another code or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, f64,
        holds((\+ f64.finite(R)) or R < 0.0 - 3.141592653589793 or R > 3.141592653589793)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(3, 3), (9, 9)]),
                  fx.refused(fx.stroke(F, stroke.with_rotation(P, R))) == "draw.invalid_settings"))).
evidence := universal.
```

#### AC-PXL-1472.3 — A time span above one hour returns err:draw.invalid_point

- **Criterion:** A payload whose `t_us` span, from the first to the last sample, is above 3600000000 microseconds is refused with err:draw.invalid_point. Fails when such a span is accepted or returns another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.len(points(P)) >= 1
              and (t_us(array.at(points(P), array.len(points(P)) - 1)) - t_us(array.at(points(P), 0)) > 3600000000))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.invalid_point"))).
evidence := universal.
```

#### AC-PXL-1472.4 — Brush diameter 257 returns err:draw.invalid_settings

- **Criterion:** The brush diameter lies in 1 to 256 pixels, and a payload with a diameter of 257 returns err:draw.invalid_settings. Fails when the bounds are not 1 and 256, or diameter 257 returns another code or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.brush_dim_min == 1 and limit.brush_dim_max == 256)
    & all(S, tool_settings,
        holds(tool(S) == Pencil() and case(brush_source(S), [ BuiltIn(X) => diameter(X) == limit.brush_dim_max + 1, _ => false ]))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(3, 3), (9, 9)]),
                  fx.refused(fx.stroke(F, fx.with_settings(P, S))) == "draw.invalid_settings"))).
evidence := [concrete, universal].
```

#### AC-PXL-1472.5 — Spray density outside 1 to 100 returns err:draw.invalid_settings

- **Criterion:** A spray density of dots per tick in `limit.spray_density_min` to `limit.spray_density_max`, that is 1 to 100, is accepted, and any other density in a payload returns err:draw.invalid_settings. Fails when the bounds are not 1 and 100, or an out-of-range density returns another code or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.spray_density_min == 1 and limit.spray_density_max == 100)
    & all(S, tool_settings,
        holds(tool(S) == Spray() and stroke.spray_density_out(S))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  P is fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), [(3, 3), (9, 9)]),
                  fx.refused(fx.stroke(F, fx.with_settings(P, S))) == "draw.invalid_settings"))).
evidence := [concrete, universal].
```

#### AC-PXL-1472.6 — Sample bound formula with at most eight copies

- **Criterion:** The sample bound of a stroke is `2 · Σ segment lengths + points` for each symmetry copy, and a stroke has at most 8 copies. Fails when the bound differs from that sum per copy, or a stroke has more than 8 copies.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(stroke.sample_bound(P)
              == 2.0 * stroke.len_from(points(P), 0, 0.0) + f64.of_int(array.len(points(P)))
              and stroke.copy_factor(symmetry(P)) =< 8.0)).
evidence := universal.
```

### REQ-PXL-1473 — Order of the admission checks

- **Statement:** The sample bound is an upper bound computed from the points alone before sampling, the stamp work is counted exactly before any stamp, and the preview limit is checked while the preview computes and writes nothing.
- **Priority:** must

#### AC-PXL-1473.1 — The sample bound is an upper bound on the sampled path

- **Criterion:** The sample bound is computed from the points alone, and it is an upper bound on the number of samples the sample path of §4 step 3 produces. Fails when a stroke's sample path has more samples than its sample bound.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(f64.of_int(array.len(stroke.sample_path(points(P)))) =< stroke.sample_bound(P))).
evidence := universal.
```

#### AC-PXL-1473.2 — The stamp work is counted exactly from the centre path

- **Criterion:** The stamp work of a stroke is the sum over the centre elements of the mask cell count of each element's diameter or body, computed from the centre path before any stamp. Fails when the counted stamp work differs from that sum.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(draw.stamp_work(P) == brush.total_mask_cells(stroke.centre_path(points(P)), P))).
evidence := universal.
```

#### AC-PXL-1473.3 — The preview changed-pixel limit writes nothing

- **Criterion:** A preview whose changed-pixel count is above `limit.preview_changes_max` is refused with err:draw.work_limit_exceeded while it computes its pixels, and the state is unchanged. Fails when such a preview returns another code, or the state after it differs from the state before.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), array.len(raster.changed_cells(F, P)) > limit.preview_changes_max))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.preview(F, P) == Err("draw.work_limit_exceeded")))).
evidence := universal.
```

### REQ-PXL-1474 — Degenerate strokes

- **Statement:** A single-point stroke paints one pixel, two identical points give one centre element, a stroke entirely outside the canvas changes nothing, and a stroke with a zero time span gives zero velocity after its first sample.
- **Priority:** must

#### AC-PXL-1474.1 — A single-point Pencil stroke paints one pixel

- **Criterion:** A Pencil stroke with one point paints exactly one pixel, and its centre path has one element. Fails when the number of changed cells is not 1 or the centre path has another number of elements.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
       P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(3, 3)]),
       case(fx.stroke_receipt(F, P), [ Ok(RC) => changed_pixels(RC) == 1, Err(_) => false ])
       and array.len(stroke.centre_path(points(P))) == 1)).
evidence := concrete.
```

#### AC-PXL-1474.2 — Two identical consecutive points give one centre element

- **Criterion:** Two identical consecutive points produce one centre path element. Fails when the centre path of the two points has another number of elements.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(stroke.centre_path(fx.mouse_points([(3, 3), (3, 3)]))) == 1).
evidence := concrete.
```

#### AC-PXL-1474.3 — A stroke entirely outside the canvas changes nothing

- **Criterion:** A stroke whose every visit lies outside the canvas succeeds with `changed_pixels = 0`, `bounds = None`, and no cel created. Fails when such a stroke changes a pixel, reports bounds, or creates a cel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 40, 60), range(int, 40, 60)), 1, 8),
    holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
           P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
           case(fx.stroke_receipt(F, P), [ Ok(RC) => changed_pixels(RC) == 0
                                                     and case(bounds(RC), [ None() => true, Some(_) => false ]),
                                           Err(_) => false ])
           and obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
               == obs.layer_image(state(F), F, layer(F), 32, 32)))).
evidence := universal.
```

#### AC-PXL-1474.4 — A zero time span gives zero velocity after the first sample

- **Criterion:** A stroke whose first and last samples have the same time has velocity 0 at its first sample, and every later sample reuses the previous velocity. Fails when the first velocity is not 0 or a later velocity differs from the previous one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((array.len(points(P)) >= 2
               and t_us(array.at(points(P), array.len(points(P)) - 1)) == t_us(array.at(points(P), 0))))
        => holds((stroke.velocity_at(points(P), 0) == 0.0
                  and array.all(array.range(1, array.len(points(P)) - 1),
                        K => stroke.velocity_at(points(P), K) == stroke.velocity_at(points(P), K - 1))))).
evidence := universal.
```

### REQ-PXL-1475 — Validation before any state change

- **Statement:** Every numeric field is validated before use, a payload that fails any rule of §5 or §6 returns an error without a state change, and a payload carries no file, path or process field.
- **Priority:** must

#### AC-PXL-1475.1 — An invalid numeric field is refused

- **Criterion:** A payload with an invalid numeric field returns an error, and the state is not changed by it. Fails when a payload with an invalid numeric field is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(stroke.numeric_field_invalid(P))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := universal.
```

#### AC-PXL-1475.2 — A failing validation returns an error with no state change

- **Criterion:** Any failure of the validation of §5 or the limits of §6 returns the error with no state change. Fails when a payload that fails one of those rules is accepted, or returns a success value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(stroke.invalid_point(P) or stroke.invalid_settings(P)
              or stroke.too_many_points(P, limit.stroke_points_max, limit.polygon_points_max, limit.stroke_curve_points_max)
              or stroke.work_exceeded(P, limit.stroke_sample_bound_max, limit.stamp_cells_max, limit.centre_path_max))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), fx.refused(fx.stroke(F, P)) \== ""))).
evidence := universal.
```

#### AC-PXL-1475.3 — No payload field names a file, a path or a process

- **Criterion:** No field of `StrokeInput`, `StrokeSample` or the settings types named by them is named for a file, a path or a process. Fails when a field of those types has a name that denotes a file, a path or a process.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(stroke.payload_field_names(),
        N => (\+ (N == "file")) and (\+ (N == "path")) and (\+ (N == "process")))).
evidence := static("the field lists of type:StrokeInput and type:StrokeSample in stroke-model.md section 2").
```

### TEST-PXL-1460 — Verification of AC-PXL-1460.1 to AC-PXL-1460.8

- **Verifies:** AC-PXL-1460.1, AC-PXL-1460.2, AC-PXL-1460.3, AC-PXL-1460.4, AC-PXL-1460.5, AC-PXL-1460.6, AC-PXL-1460.7, AC-PXL-1460.8
- **Method:** unit for the constant checks (AC-PXL-1460.2 to 1460.5 and 1460.8); property for the refusal checks (AC-PXL-1460.1, 1460.6 and 1460.7).

### TEST-PXL-1461 — Verification of AC-PXL-1461.1 and AC-PXL-1461.2

- **Verifies:** AC-PXL-1461.1, AC-PXL-1461.2
- **Method:** static-analysis of the ToolId declaration in section 2 of the model.

### TEST-PXL-1462 — Verification of AC-PXL-1462.1 to AC-PXL-1462.8

- **Verifies:** AC-PXL-1462.1, AC-PXL-1462.2, AC-PXL-1462.3, AC-PXL-1462.4, AC-PXL-1462.5, AC-PXL-1462.6, AC-PXL-1462.7, AC-PXL-1462.8
- **Method:** exhaustive over `ToolId` for AC-PXL-1462.1; property over generated payloads for the others.

### TEST-PXL-1463 — Verification of AC-PXL-1463.1 to AC-PXL-1463.4

- **Verifies:** AC-PXL-1463.1, AC-PXL-1463.2, AC-PXL-1463.3, AC-PXL-1463.4
- **Method:** static-analysis of the §4 definitions for AC-PXL-1463.1 and 1463.2; property for AC-PXL-1463.3 and 1463.4.

### TEST-PXL-1464 — Verification of AC-PXL-1464.1 to AC-PXL-1464.8

- **Verifies:** AC-PXL-1464.1, AC-PXL-1464.2, AC-PXL-1464.3, AC-PXL-1464.4, AC-PXL-1464.5, AC-PXL-1464.6, AC-PXL-1464.7, AC-PXL-1464.8
- **Method:** property over generated stroke cases; round-trip of undo and redo for AC-PXL-1464.5 and 1464.6.

### TEST-PXL-1465 — Verification of AC-PXL-1465.1 to AC-PXL-1465.8

- **Verifies:** AC-PXL-1465.1, AC-PXL-1465.2, AC-PXL-1465.3, AC-PXL-1465.4, AC-PXL-1465.5, AC-PXL-1465.6, AC-PXL-1465.7, AC-PXL-1465.8
- **Method:** property over generated strokes.

### TEST-PXL-1466 — Verification of AC-PXL-1466.1 to AC-PXL-1466.7

- **Verifies:** AC-PXL-1466.1, AC-PXL-1466.2, AC-PXL-1466.3, AC-PXL-1466.4, AC-PXL-1466.5, AC-PXL-1466.6, AC-PXL-1466.7
- **Method:** property over generated payloads.

### TEST-PXL-1467 — Verification of AC-PXL-1467.1 to AC-PXL-1467.12

- **Verifies:** AC-PXL-1467.1, AC-PXL-1467.2, AC-PXL-1467.3, AC-PXL-1467.4, AC-PXL-1467.5, AC-PXL-1467.6, AC-PXL-1467.7, AC-PXL-1467.8, AC-PXL-1467.9, AC-PXL-1467.10, AC-PXL-1467.11, AC-PXL-1467.12
- **Method:** ui-interaction for AC-PXL-1467.1, 1467.2, 1467.4, 1467.6, 1467.7 and 1467.10; integration for AC-PXL-1467.3, 1467.5, 1467.8, 1467.9, 1467.11 and 1467.12.

### TEST-PXL-1468 — Verification of AC-PXL-1468.1 to AC-PXL-1468.4

- **Verifies:** AC-PXL-1468.1, AC-PXL-1468.2, AC-PXL-1468.3, AC-PXL-1468.4
- **Method:** integration for AC-PXL-1468.1; unit for AC-PXL-1468.2; property for AC-PXL-1468.3 and 1468.4.

### TEST-PXL-1469 — Verification of AC-PXL-1469.1 to AC-PXL-1469.11

- **Verifies:** AC-PXL-1469.1, AC-PXL-1469.2, AC-PXL-1469.3, AC-PXL-1469.4, AC-PXL-1469.5, AC-PXL-1469.6, AC-PXL-1469.7, AC-PXL-1469.8, AC-PXL-1469.9, AC-PXL-1469.10, AC-PXL-1469.11
- **Method:** property over generated stroke cases.

### TEST-PXL-1470 — Verification of AC-PXL-1470.1 to AC-PXL-1470.4

- **Verifies:** AC-PXL-1470.1, AC-PXL-1470.2, AC-PXL-1470.3, AC-PXL-1470.4
- **Method:** AC-PXL-1470.1 has no block yet (owner question); property for AC-PXL-1470.2 and 1470.3; mcp-contract for AC-PXL-1470.4.

### TEST-PXL-1472 — Verification of AC-PXL-1472.1 to AC-PXL-1472.6

- **Verifies:** AC-PXL-1472.1, AC-PXL-1472.2, AC-PXL-1472.3, AC-PXL-1472.4, AC-PXL-1472.5, AC-PXL-1472.6
- **Method:** property over generated payloads, with the constant bounds checked as concrete values.

#### AC-PXL-1473.4 — The peak memory of the largest admitted stroke is bounded

- **Criterion:** `WL-STK-MAX` (`performance/workloads.md`: a 65 536-point stroke on a 4096 × 4096 RGBA cel, the largest the limits of §6 admit) applied by `cmd:draw.stroke` raises the process working set (`performance/memory.md` §1 sample points) by at most 512 MiB (536 870 912 bytes) on `HW-A` and `HW-B`, and by at most 256 MiB (268 435 456 bytes) on `HW-C-GPU`, measured as the maximum over the sample points of the run minus the working set before the command. n = 10 runs, worst run counts. The bound is sized from the limits: the cel image is 64 MiB, the stroke-start snapshot and the post-stroke image 64 MiB each, the history tiles at most 64 MiB, and the sample and centre-path buffers the rest (ADR-1643 item 12). Fails when any run exceeds the bound.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-STK-MAX".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 536870912), perf.bound_at("HW-B", 100, 536870912), perf.bound_at("HW-C-GPU", 100, 268435456)].
runs := 10.
expect := [points == 65536, command_admitted == true, working_set_delta_is_the_maximum_over_sample_points == true].
```

### TEST-PXL-1473 — Verification of AC-PXL-1473.1 to AC-PXL-1473.4

- **Verifies:** AC-PXL-1473.1, AC-PXL-1473.2, AC-PXL-1473.3, AC-PXL-1473.4
- **Method:** property over generated stroke cases.

### TEST-PXL-1474 — Verification of AC-PXL-1474.1 to AC-PXL-1474.4

- **Verifies:** AC-PXL-1474.1, AC-PXL-1474.2, AC-PXL-1474.3, AC-PXL-1474.4
- **Method:** unit for AC-PXL-1474.1 and 1474.2; property for AC-PXL-1474.3 and 1474.4.

### TEST-PXL-1475 — Verification of AC-PXL-1475.1 to AC-PXL-1475.3

- **Verifies:** AC-PXL-1475.1, AC-PXL-1475.2, AC-PXL-1475.3
- **Method:** property over generated payloads for AC-PXL-1475.1 and 1475.2; static-analysis of the field lists for AC-PXL-1475.3.

## 11. Performance

The stroke pipeline is synchronous and bounded by the counts of §6 (ADR-0471). The reference workload
is 10,000 stroke points with a 16-pixel round brush on a 1024 × 1024 cel. The budget is a p95 commit of at most 50 ms
on HW-A, and the largest admitted stroke (50,000,000 stamp cells) has a p95 budget of 2,000 ms. Both are the
requirement REQ-PXL-039 and are verified by TEST-PXL-049. The numbers are specification thresholds; no measured
result is claimed here. [checks: AC-PXL-039.1]

## 12. Security

The payload is untrusted input from agents. Every numeric field is validated before use (§4
step 1). Allocation is bounded by §6, and the peak memory of the largest admitted stroke is bounded by AC-PXL-1473.4 (ADR-1643 item 12). No field names a file, a path or a process. [checks: AC-PXL-1475.1, AC-PXL-1475.3, AC-PXL-1473.4]

## 13. References

- Bresenham (1965), S13 in `baseline.md`.
- ADR-0008 (numerics), ADR-0009 (tiled storage), ADR-0010 (generated MCP tools), ADR-0450 (stroke as one command), ADR-0452 (resolved brush body in the payload).
- RAS: `raster/pixel-buffer.md` (`PixelValue`, `RasterRect`), `raster/colour-modes.md`.


## 14. Generated cases of the criteria

The record types below are the cases that the generators of this model's criteria produce (`stroke-model-criteria.md`, `shapes.md`, `symmetry-dynamics.md`, `navigation-picking.md`). They are verification inputs, not part of the product model; a criterion draws its parts with the accessors named here.

### Calls of the tables and results of an applied stroke

The criteria of this model call `cmd:draw.stroke` and `qry:draw.preview` with the arguments of their tables (`Target`, `Points`, `Payload`, then the context variables, section 3.3 of the forms document); the two definitions below are those calls for a payload `P`, so that a criterion names the state, the replica and the payload once. The cells and pixel changes of an applied stroke are the ones that the receipt of §4.0 counts: a clipped visit whose pixel differs from its value before the stroke, once per cell, in first-write order.

```noema draw.results
def draw.stroke_result :: app_state -> replica_id -> stroke_input -> result(pair(app_state, array(effect)), str).
draw.stroke_result(S, R, P) := cmd:draw.stroke(target(P), points(P), P, R, S).

def draw.preview_query :: app_state -> stroke_input -> result(draw_preview, str).
draw.preview_query(S, P) := qry:draw.preview(target(P), points(P), P, S).

def draw.target_sprite :: app_state -> stroke_input -> sprite.
draw.target_sprite(S, P) :=
    case(target.sprite(S, target(P)),
         [ None() => unreachable("draw.target-checked-by-row"),
           Some(Sp) => Sp ]).

def draw.changed_cells :: app_state -> replica_id -> stroke_input -> array((int, int)).
draw.changed_cells(S, R, P) :=
    Sp is draw.target_sprite(S, P),
    Vis is draw.slice_cells(P),
    draw.changed_from(draw.clipped(Sp, Vis),
                      draw.base_image(Sp, target(P)), draw.origin_x(Sp, target(P)), draw.origin_y(Sp, target(P)),
                      draw.final_image(Sp, target(P), draw.ink_template(S, P), Vis),
                      draw.frame_x0(Sp, target(P), Vis), draw.frame_y0(Sp, target(P), Vis)).

def draw.pixel_change :: pixel_buffer -> pixel_buffer -> int -> int -> (int, int) -> pixel_change.
draw.pixel_change(Base, Final, OX, OY, Cell) :=
    case(Cell, [ Mk(X, Y) => PixelChange(X, Y, ras.pixel_at(Base, X - OX, Y - OY), ras.pixel_at(Final, X - OX, Y - OY)) ]).

def draw.executed_changes :: app_state -> replica_id -> stroke_input -> array(pixel_change).
draw.executed_changes(S, R, P) :=
    Sp is draw.target_sprite(S, P),
    Vis is draw.slice_cells(P),
    array.map(draw.pixel_change(draw.grown_base(Sp, target(P), Vis),
                                draw.final_image(Sp, target(P), draw.ink_template(S, P), Vis),
                                draw.frame_x0(Sp, target(P), Vis), draw.frame_y0(Sp, target(P), Vis)),
              draw.changed_cells(S, R, P)).

def draw.centre_cells :: stroke_input -> array((int, int)).
draw.centre_cells(P) := stroke.centre_path(points(P)).
```

### type:PxlStrokeCase

- **Owner:** PXL

One stroke applied to one application state.

```rust
pub struct PxlStrokeCase {
    pub state: AppState,           // the state the stroke is applied to
    pub replica: ReplicaId,        // the writer namespace of the command
    pub payload: StrokeInput,      // the drawing payload
}
```

### type:PxlStrokeSessionCase

- **Owner:** PXL

One stroke applied to one state, together with another session tool-settings value and another foreground colour that must not change the result (INV-PXL-002).

```rust
pub struct PxlStrokeSessionCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub payload: StrokeInput,
    pub other_settings: ToolSettings,
    pub other_colour: PixelValue,
}
```
