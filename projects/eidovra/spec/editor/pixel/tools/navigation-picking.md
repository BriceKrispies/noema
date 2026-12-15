# Pointer, stylus, modifiers, eyedropper, hand, zoom and tool keys

Owner: PXL (Part A) for the drawing-related interaction rules. The boundary adapter (PLAT) and the UI owner
(UI) implement the device handling. Viewport state (pan, zoom level, canvas position) is UI state; Part A
states only what drawing tools do with it and which commands they issue. The core never reads keys, buttons
or device events: the boundary translates them into the payloads of `stroke-model.md`, `fill-gradient-effects.md`
and the colour and tool commands of `colour.md`.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-020 | Eyedropper: sampling and assignment interaction |
| Requirement | REQ-PXL-021 | Hand and Zoom: no pixel change |
| Requirement | REQ-PXL-022 | Move tool: no drawing command |
| Requirement | REQ-PXL-030 | Stylus and pointer input model |
| Requirement | REQ-PXL-031 | Pointer button selects foreground or background |
| Requirement | REQ-PXL-032 | Modifier semantics and temporary tool switching |
| Requirement | REQ-PXL-033 | Shape constraint modifiers |
| Requirement | REQ-PXL-034 | Default tool keys |
| Requirement | REQ-PXL-041 | Gesture states of each tool (§4A) |
| Requirement | REQ-PXL-837 | Tool registry rows of Elliptical Marquee, Polygonal Lasso and Text; the corner-radius key (ADR-1181, ADR-1183) |

Device samples are PLAT's `PointerSample` and `PointerKind` (`platforms/types.md` §5; rulings-r1 R5.4 and R5.5).
This part defines neither; it consumes them and produces `StrokeSample` (`stroke-model.md` §2).

## 2. Eyedropper (REQ-PXL-020)

- **Activation:** tool Eyedropper (key `I`, or `Alt` held as a temporary tool, §5.2; S2, S8).
- **Source and pick mode:** the tool reads `pick_source` and `pick_mode` of its settings entry (`colour.md` §3): All Layers (the
  visible composite at the active frame, the default; `qry:color.sample` with `source = SampleSource::VisibleComposite`,
  colour.md §6), Current Layer (the raw cel of the active layer) or First Reference Layer, and the colour model RGB (the default), HSV or HSL in which the
  pick is held. The tool sends `cmd:color.pick` (`classic-gaps/tool-options.md` §3, REQ-PXL-850 and REQ-PXL-851); with the default
  settings the assigned pixel is the composite sample. Picking a colour from outside the application window is not in this section.
- **Phase mapping:** the eyedropper reads `PointerSample.phase` (`platforms/types.md` §5, `PointerPhase`) as follows.
  `Down` is the Press below, `Move` is the Drag below, `Up` is the Release below, and `Cancel` ends the gesture with
  no colour assigned. A cancelled gesture changes no colour that its earlier `Down` or `Move` samples did not already
  assign, and the colour assigned last is kept, as after a Release. The same mapping applies to the right button
  (Secondary), which assigns the background.
- **Press** (`Down`): a left press samples the cell under the pointer and assigns the result to the foreground colour
  with `cmd:color.pick` and `slot = Foreground` (the assignment of `cmd:color.set_foreground` with the pick mode of the settings). A right press assigns the background with `slot = Background`.
- **Drag** (`Move`): while the button stays down, each pointer move that enters a new cell re-samples and re-assigns.
- **Release** (`Up`): the last assigned colour stays. Nothing is written to any layer.
- **Outside the canvas:** a sample outside the canvas assigns nothing and returns err:color.sample_out_of_bounds
  to the boundary, which shows no notification.
- **Undo:** none (colour changes are session state, colour.md §6).
- **Surfaces:** the Eyedropper tool in the toolbar; the `Alt` temporary switch; MCP `color.sample`,
  `color.set_foreground`, `color.set_background`; CLI `eidovra color sample`.
[checks: PC-C2-1, PC-C2-2, PC-C2-3, PC-C2-4, AC-PXL-020.2, AC-PXL-020.3, AC-PXL-020.4, AC-PXL-020.5, AC-PXL-020.6, AC-PXL-020.7, AC-PXL-020.8, AC-PXL-020.9, AC-PXL-020.10, AC-PXL-036.2, AC-PXL-020.11, AC-PXL-034.1]

## 3. Hand and Zoom (REQ-PXL-021)

- **Hand** (key `H`; `Space` held as a temporary tool, S8). A drag pans the viewport. The pan is a UI viewport
  change (`ui:viewport` owner UI; Part A consumes it through `_interfaces.md`). The Hand issues no `draw.*`,
  `layer.*` or `cel.*` command.
- **Zoom** (key `Z`, S2). A left click zooms in one level and a right click zooms out one level, about the
  pointer position. A drag defines a zoom rectangle, in canvas pixels, that the viewport fits by the rule of `frontend/viewport/state.md` §3.5.1: the largest level of `DISPLAY_ZOOM_STEPS` at which the rectangle fits the view, centred on the rectangle (the pixel editor's zoom-rectangle behaviour; ADR-1643 item 8). The levels are UI-owned. [checks: AC-PXL-021.7]
  The Zoom issues no document command.
- **Requirement:** For every tool of §2 and §3, the document state before and after the tool's interaction is
  equal, except for the colour and tool state named in §2.
[checks: PC-C2-5, AC-PXL-021.2, AC-PXL-021.3, AC-PXL-021.4, AC-PXL-034.1]

## 4. Stylus and pointer input (REQ-PXL-030)

The fields this part uses are PLAT's `pos` (logical points, mapped by the UI viewport transform to raster
coordinates), `pressure`, `source`, `kind` (`PointerKind`), `eraser` and `phase` (`PointerPhase`), as rulings-r1 R5.4
and R5.5 require. The boundary computes the stroke time `t_us` of each `StrokeSample` from `PointerSample.time_us`
(`platforms/types.md` §5, the host pointer clock in microseconds): `t_us = time_us - press_time_us`, where
`press_time_us` is the `time_us` of the first sample of the stroke (the `Down` sample), so the first sample has
`t_us = 0`. A stroke belongs to the `device` of its `Down` sample; a sample of another device during the stroke is
not used. PLAT stores `time_us` as given and does not check its order, so this boundary does.

| `PointerKind` and flags | Pressure | Button | Notes |
|---|---|---|---|
| `Mouse` | 1.0 always | Primary (left), Secondary (right) | Velocity dynamics apply (symmetry-dynamics §3.1). Pressure dynamics evaluate at 1.0. |
| `Touch` (one finger) | 1.0 | Primary | Two or more fingers are a viewport gesture (pan, zoom), never a drawing input. |
| `Pen`, tip | device value | Primary | Pressure dynamics apply. |
| `Pen`, barrel button, where PLAT reports one | device value | Secondary | Secondary acts like the right mouse button. |
| `Pen`, `eraser = true` (the eraser end) | device value | Secondary | Secondary acts like the right mouse button. The gesture is an erase stroke whatever tool is selected: the boundary builds it with `tool` and `settings.tool` set to Eraser (stroke-model §2 rule 8), and the selected tool does not change. Requirement R5.4: the eraser end is delivered by PLAT. |
| `Trackpad` (pointer) | 1.0 | Primary | A one-finger drag on the trackpad surface is a pointer drag and maps like Mouse. A click with the button on the trackpad is Primary; a secondary click (two-finger click or the physical right button) is Secondary. Two- and multi-finger gestures (scroll, pinch) are viewport gestures and never samples. |

A pen without pressure (PLAT `PressureSource::Fallback`, rulings-r1 R5.4) draws with pressure 1.0. [checks: AC-PXL-030.5]

Rules:

1. A sample PLAT drops (non-finite coordinate or pressure, `PointerSample::new` returns none) is not used. The
   boundary records the drop in its diagnostic log (ARCH `diag`), not in the document.
2. A pressure outside `[0, 1]` is clamped to that range before the sample is used (PLAT clamps it; the rule is
   restated here because the stroke depends on it).
3. Order is monotone per device: a sample whose `time_us` is lower than the previous sample's `time_us` of the same
   device (or lower than `press_time_us`) gets the `t_us` of the previous sample (0 for the first), so `t_us` never
   decreases along the stroke. Equal times are allowed. The boundary records each clamp in its diagnostic log. A payload
   built by the boundary therefore never reaches `err:draw.invalid_point` for a decreasing `t_us`.
4. Every remaining sample becomes one `StrokeSample` in arrival order, with `(x, y, pressure, phase, tilt, eraser)`
   copied from the `PointerSample` and `t_us` attached (stroke-model §2). The boundary does not thin the path or drop a valid sample. The one smoothing it may apply is
   the Stabilizer of `classic-gaps/stabilizer.md` (REQ-PXL-1101, ADR-1260), which replaces only the position of the
   `Move` and `Up` samples of a single-drag gesture, one sample for one sample, when the setting is on; with it off, with
   factor 0 or in the gestures it does not cover, no coordinate changes (AC-PXL-030.3).
5. At 65,536 points the boundary stops adding points, commits the stroke with the points it has, and posts
   a notification (UI). The core enforces the same limit (stroke-model §6), which keeps every committed stroke
   inside one 4 MiB command envelope (rulings-r1 R2.11).
6. A stroke begins at press and ends at release. Leaving the canvas does not end it; samples outside the
   canvas are kept and clipped by stroke-model §4 step 9.
7. A sample whose `x` or `y` lies outside `[−65536, 65536]` is dropped by the boundary, like rule 1, with a
   diagnostic log entry. The stroke continues with its remaining samples. The core's err:draw.invalid_point
   is therefore reached only by a payload that was not built by the boundary (for example an agent's direct
   `draw.stroke`). The boundary never clamps a coordinate, because clamping would move the path.
8. The seed of a Spray or Jumble stroke is drawn by the boundary once per stroke at the press, from OS entropy
   for the UI, and is supplied or omitted by the MCP and CLI caller (stroke-model §2 rule 5). It is a payload
   field, so no other state changes the dots.
9. The `phase` of a gesture's samples is `Down` for the press, `Move` for each drag sample and `Up` at release, as
   the host reports them (`platforms/types.md` §5). A `Cancel` ends the gesture with no command. The `eraser` value of
   the press applies to every sample of the gesture: if the eraser end leaves the surface during a stroke, the boundary
   copies the press value into the later samples, so one payload is one erase stroke or one ordinary stroke
   (stroke-model §2 rules 7 to 9). `tilt` is copied unchanged from each sample.
10. The live preview of a gesture is one `qry:draw.preview` per dab while the gesture has at most 1,000 points
    (stroke-model §5 and §6). From the 1,001st point the boundary issues no further preview for that gesture, and the
    viewport keeps the last preview it received until the committed stroke replaces it at release. The committed
    stroke is unaffected by this rule.
[checks: PC-C2-7, PC-C2-8, AC-PXL-030.6, AC-PXL-030.7, AC-PXL-030.8, AC-PXL-030.9, AC-PXL-030.10, AC-PXL-030.11, AC-PXL-030.12, AC-PXL-030.13, AC-PXL-030.14, AC-PXL-030.15, AC-PXL-030.16, AC-PXL-030.17, AC-PXL-030.18, AC-PXL-030.19, AC-PXL-030.20, AC-PXL-030.1]

## 4A. Gestures of each tool (REQ-PXL-041)

The boundary runs one gesture per tool. Its states and transitions decide when, and with what payload, the one
command of the tool is sent. A cancelled gesture sends no command and changes no state. The core sees only the
committed payload. [checks: PC-C2-9, PC-C2-10]

### 4A.1 Single-drag tools

Line, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Pencil, Eraser, Spray, Blur, Jumble and Contour.

| State | Event | Next state | Effect |
|---|---|---|---|
| Idle | press (Primary or Secondary) | Dragging | start the samples (or the two corners); fix `button`, the seed (rule 8), the symmetry and settings snapshots |
| Dragging | move | Dragging | append a sample (or move the second corner, with the constraint of §5.3) |
| Dragging | release | Idle | send `cmd:draw.stroke` with the samples |
| Dragging | Escape | Idle | cancel; no command |
| Dragging | tool switch request | Idle | cancel; no command |
[checks: AC-PXL-041.4, AC-PXL-041.5, AC-PXL-041.1]

Contour is a single drag: its release closes the freehand path (`shapes.md` §3.5). [checks: AC-PXL-041.6, AC-PXL-041.1]

### 4A.2 Curve

| State | Event | Next state | Effect |
|---|---|---|---|
| Idle | press | Dragging | points `[p0]` |
| Dragging | move | Dragging | the second point follows the pointer |
| Dragging | release | Placing | points `[p0, p1]`: straight line preview |
| Placing | press (no drag) | Placing | append a control point at the press position while there are 2 or 3 points; the 4th point is the last control point |
| Placing | press with a drag | Placing | the same, and the drag moves the new point until release |
| Placing | Enter | Idle | send `cmd:draw.stroke` with 2, 3 or 4 points |
| Placing | Escape | Idle | cancel; no command |
| Placing | tool switch request | Idle | cancel; no command |
[checks: AC-PXL-041.7, AC-PXL-041.8, AC-PXL-041.9, AC-PXL-041.2, AC-PXL-041.10, AC-PXL-041.11, AC-PXL-041.2]

A press in Placing with 4 points already present is ignored. [checks: AC-PXL-041.2]

### 4A.3 Polygon

| State | Event | Next state | Effect |
|---|---|---|---|
| Idle | press | Placing | vertices `[v0]` |
| Placing | press at a new point | Placing | append a vertex; refused without a command once 10,000 vertices exist (err:draw.too_many_points) |
| Placing | press within 2 canvas pixels of `v0`, with at least 3 vertices | Idle | close: `closed = true`, send `cmd:draw.stroke` |
| Placing | Enter | Idle | open polygon, `closed = false`, send `cmd:draw.stroke` with at least 2 vertices |
| Placing | Escape | Idle | cancel; no command |
| Placing | tool switch request | Idle | cancel; no command |
[checks: AC-PXL-041.12, AC-PXL-041.23, AC-PXL-041.13, AC-PXL-041.14]

### 4A.4 Paint Bucket and Gradient

| Tool | Press | Drag | Release | Escape |
|---|---|---|---|---|
| Paint Bucket | Primary fills with the foreground colour; Secondary fills with the background colour (`FillInput.button`). The seed cell is the press cell | none | none: the command is sent at press | none (the command has already been sent) |
| Gradient | Primary: start colour = foreground, end colour = background. Secondary: start = background, end = foreground | the end point follows the pointer; a live preview line from start to end is drawn by the UI | sends `cmd:draw.gradient` with `start` and `end` | cancel before release; no command |
[checks: PC-C2-11, AC-PXL-041.15, AC-PXL-041.16, AC-PXL-041.17, AC-PXL-041.3]

The gradient's end point is the pointer position, and Shift constrains the angle of `start → end` by the angle snap of
`classic-gaps/action-modifiers.md` §6 (the Line rule). A release outside the canvas still sends the command: the gradient covers the
canvas cells in the mask, and the points outside are not written. A press outside the canvas sends no paint bucket
command (`err:draw.point_out_of_canvas` is then the boundary's own refusal, shown as no action), except under Tiled Mode
on a wrapped axis, where the press over a copy sends the command and the seed is folded (`classic-gaps/tiled-drawing.md` §4.2). A press with Ctrl held
on either tool is the temporary Move of §5.2 (neither tool is among the four rectangle and ellipse tools): it sends no
fill and no gradient, and the release restores the bucket or the gradient. During the drag of a gradient, Ctrl pressed after the press is Draw From Center (`action-modifiers.md` §3, ADR-1246). [checks: PC-C2-12, AC-PXL-033.3, AC-PXL-041.18, AC-PXL-041.19, AC-PXL-041.20]

### 4A.5 Selection tools and Text

The four selection tools do not send `cmd:draw.*`; each sends one `cmd:mask.*` command at its release or close, and a cancelled gesture sends none. Their gestures are the interaction rules of
`selection/shapes-and-wand.md` section 6: the drag of RectangularMarquee (`select_rect`, or `select_rounded_rect` when `corner_radius` is not 0) and EllipticalMarquee (`select_ellipse`), the freehand
drag of Lasso (`select_lasso`), and the click sequence of PolygonalLasso (`select_polygon`). The Text tool's gesture is the edit session of `text-tool.md` section 5, whose command is `cmd:draw.text`. [checks: PC-C2-13, PC-C2-14, AC-PXL-041.21, AC-PXL-041.22]

## 5. Modifiers (REQ-PXL-032, REQ-PXL-033)

This section is the **single source** of modifier meanings for every part (parts B, C and D cite it). Each
modifier has one meaning per phase, and each phase is listed once.

### 5.1 Phases

- **Press phase:** the modifiers held at the press decide the tool switches of §5.2 and whether Ctrl is a
  constraint of §5.3. They are read once, at the press.
- **Drag phase:** the constraints of §5.3 are read on every sample of the drag. A tool-switch modifier pressed
  during a drag has no effect until the next press.
[checks: AC-PXL-032.1, AC-PXL-032.6]

### 5.2 Tool switches (press phase only)

| Modifier at press | Tools it applies to | Effect | Restore | Source |
|---|---|---|---|---|
| `Alt` | every tool | Temporary Eyedropper | release restores the previous tool | S8; ADR-0472 |
| `Space` | every tool | Temporary Hand | release restores the previous tool | S8; ADR-0472 |
| `Ctrl` (`⌘` on macOS) | every tool **except** Rectangle, FilledRectangle, Ellipse and FilledEllipse | Temporary Move, which moves the cel under the pointer | release restores the previous tool | S2 (Move Cel: Ctrl) |
| `Shift` | none | never a switch | — | — |
[checks: AC-PXL-032.7, AC-PXL-032.1]

On the four rectangle and ellipse tools, `Ctrl` at press is the `Centred` constraint of §5.3 and is never a tool
switch, so a press with `Ctrl` on those tools begins a centred shape. Move is reached on those tools with `V`. This resolves the conflict between §5.2 and §5.3 for those
four tools only; the rule is consistent with ADR-0454 item 4. [checks: PC-C2-15, AC-PXL-032.8, AC-PXL-032.3]

**The selection tools (ADR-1194).** When the active tool is one of the five selection tools (the Rectangular and Elliptical Marquees, the Lasso, the Polygonal Lasso and the Magic Wand), a press with `Shift` held is never a switch,
and `Alt` and `Ctrl` are switches only when held alone: `Alt+Shift` is Subtract, `Ctrl+Shift` is Intersect and `Shift` is Add
(`selection/drop-and-modifiers.md` §5, which states the whole rule and supersedes ADR-0018). For every other tool the table above is unchanged. [checks: PC-C2-16, PC-C2-17, AC-PXL-032.9, AC-PXL-032.10, AC-PXL-032.11]

A temporary switch is `cmd:tool.select` with `temporary = true` at the press, and `cmd:tool.restore` at the release
(`colour.md` §6, ADR-0472). Both are session commands; no drawing command is issued by the switch itself. [checks: PC-C2-18, AC-PXL-032.12, AC-PXL-032.5]

**A second temporary switch while one is active.** `ToolState.previous` holds one tool, so switches do not nest. While
`previous` is `Some`, a press whose modifier would start another temporary switch (for example Space pressed while Alt is
held, or Alt while Space is held) is ignored: the boundary issues no `cmd:tool.select`, the first switch stays active, and
`previous` keeps the tool that was active before the first switch. The release of the ignored modifier issues no command.
The release of the first modifier issues `cmd:tool.restore` and returns the tool that was active before the first switch;
if the second modifier is still held then, it starts nothing, because a switch is decided at a press (§5.1). The core
enforces the same rule: `cmd:tool.select` with `temporary = true` while `previous` is `Some` returns
err:tool.temporary_active and changes no state (AC-PXL-032.5). [checks: PC-C2-19, AC-PXL-032.5, AC-PXL-032.13, AC-PXL-032.5]

Resolution rules that other parts cite (DEF-PXL-R1-611 and DEF-PXL-R1-012):

- **Ctrl while Move is active.** When Move is the active tool, a Ctrl press starts no switch, records no `previous`,
  and its release issues no `cmd:tool.restore`. Ctrl then has no effect beyond the Move tool's own behaviour.
- **Ctrl on the other tools** of the §5.2 row (Eyedropper and Zoom included) is the temporary Move, with the same
  press and release rules as for any other tool.
- **Alt** is the temporary Eyedropper on every tool, and **Space** is the temporary Hand on every tool. Neither has a
  meaning during a drag (§5.1). `Space` never changes a shape's angle, and `Alt` changes one only as Rotate Shape on the six shapes of the next bullet; on every other tool neither changes a shape's angle (ADR-1643 item 9).
- **Rotate Shape** (ADR-1246). The shape angle is `settings.shape_rotation` (`colour.md` §3), set by the option bar, until
  `Alt` is pressed **after** the press of a Rectangle, FilledRectangle, Ellipse, FilledEllipse or marquee drag: then the angle
  of the shape follows the pointer (`classic-gaps/action-modifiers.md` §4). `Alt` at the press stays the temporary Eyedropper
  (the first bullet of this list), and a modifier that decided the press is not read again until it is released and pressed again
  (`action-modifiers.md` §5.3).
- **Shift** is never a tool switch. On a Pencil, Eraser, Spray, Contour, Blur or Jumble press with a last drawing point, Shift is
  Straight Line from the last point (with Ctrl, with the angle snap) and without a last point it has no meaning
  (`classic-gaps/action-modifiers.md` §3, ADR-1245).
[checks: PC-C2-20, AC-PXL-032.14, AC-PXL-032.15, AC-PXL-032.16, AC-PXL-032.17, AC-PXL-032.18, AC-PXL-032.4]

### 5.3 Shape constraints (drag phase, REQ-PXL-033)

| Modifier | Tools | Constraint (`shapes.md` §1.2) |
|---|---|---|
| `Shift` | Rectangle, FilledRectangle, Ellipse, FilledEllipse, the two marquees, Slice, Text | `Square` (the smaller extent, `action-modifiers.md` §4) |
| `Shift` | Line, Gradient | angle snap (`action-modifiers.md` §6: 0, 26.565, 45, 63.435 and 90 degrees) |
| `Ctrl` (press or drag) | Rectangle, FilledRectangle, Ellipse, FilledEllipse | `Centred` |
| `Ctrl` (after the press) | Line, Gradient, the two marquees, Slice, Text | `Centred` |
| `Shift` + `Ctrl` | the shape tools above | `SquareCentred` (angle snap with centring on Line and Gradient) |
| `Alt` (after the press) | Rectangle, FilledRectangle, Ellipse, FilledEllipse, the two marquees | Rotate Shape (§5.2, `action-modifiers.md` §4) |
| `Space` (during the drag) | Line, Curve, Polygon, PolygonalLasso, the shape tools, Gradient, the two marquees, Slice, Text | Move Origin (`action-modifiers.md` §4) |
| `Shift` (press) | Pencil, Eraser, Spray, Contour, Blur, Jumble | straight line from the last point; with `Ctrl` angle snapped (`action-modifiers.md` §3) |
| any | Paint Bucket, Magic Wand, Lasso, and the freehand tools during a drag | none |
[checks: PC-C2-21, AC-PXL-033.2, AC-PXL-033.3, AC-PXL-033.4, AC-PXL-033.5, AC-PXL-032.16, AC-PXL-033.7, AC-PXL-033.8]

The full decision tables, for the press phase and the drag phase of every tool class, are `classic-gaps/action-modifiers.md` §3 (ADR-1245, ADR-1246, ADR-1247).

**The corner-radius key (ADR-1183).** While `C` is held during the drag of Rectangle, FilledRectangle or RectangularMarquee, the corner radius follows the pointer: with `x_c` the canvas x of the pointer at the
moment `C` went down, `r_c` the radius at that moment and `x` the canvas x of the pointer now, the live radius is `max(0, r_c + floor(x - x_c))` (one pixel of radius per canvas pixel of horizontal
movement, Eidovra decision: the pixel editor pages name the key and not the rate). The shape follows the live radius in the preview. At the release the boundary sends `cmd:tool.set_settings` with the live radius
in `corner_radius` (so the field shows it, as the pixel editor's field does), then the shape command with that radius in its settings snapshot. A cancelled drag restores the radius that the field held at the press.
`C` is a drag-phase modifier like Shift and Ctrl and not a binding row of `shortcuts/index.md` section 5. It has no meaning on any other tool, and the core never reads it. [checks: PC-C2-22, AC-PXL-837.4, AC-PXL-837.5, AC-PXL-837.3, AC-PXL-837.3]

Constraint modifiers are read on every sample of a drag; the final payload's second point carries the constraint
(`shapes.md` §1.2), so the constraint is part of the stroke's data and replay needs no key state. [checks: AC-PXL-033.1]

The pixel editor Keyboard Shortcuts page documents the modifiers of this table (Straight Line from Last Point, Angle Snap from Last Point, Square Aspect, Draw From Center, Rotate Shape, Move Origin); their arithmetic is read from the pixel editor's source (`action-modifiers.md`). Curve `Shift+L` and Polygon
`Shift+D` are key shortcuts and not modifiers.

## 6. Default tool keys (REQ-PXL-034)

| Tool | Key | Source |
|---|---|---|
| Pencil | `B` | S2 (S8 lists `P`; decision in ADR-0455) |
| Eraser | `E` | S2 |
| Line | `L` | S2 |
| Curve | `Shift+L` | S2 |
| Rectangle | `U` (a second press selects Filled Rectangle) | S2, S8 |
| Filled Rectangle | `U`, second press (no separate key) | S2; `FilledRectangle` is the second state of the Rectangle key |
| Ellipse | `Shift+U` (a second press selects Filled Ellipse) | Eidovra decision, same rule as Rectangle |
| Filled Ellipse | `Shift+U`, second press (no separate key) | Eidovra decision; `FilledEllipse` is the second state of the Ellipse key |
| Contour | `D` | S2 (spelled "Countour" on the page) |
| Polygon | `Shift+D` | S2 |
| Eyedropper | `I` (and `Alt` while held) | S2, S8 |
| Hand | `H` (and `Space` while held) | S8 |
| Zoom | `Z` | S2 |
| Move | `V` (and `Ctrl` while held) | S2 |
| Rectangular Marquee | `M` | S2 (fetched 2026-12-07; selection behaviour is part B) |
| Elliptical Marquee | `Shift+M` | `data/gui.xml` of the pixel editor repository, read 2026-12-12 (ADR-1181) |
| Lasso | `Q` | `data/gui.xml`, same reading |
| Polygonal Lasso | `Shift+Q` | `data/gui.xml`, same reading |
| Magic Wand | `W` | `data/gui.xml`, same reading (S2 and S8 name no key) |
| Text | `T` | S2 text-tool page and `data/gui.xml` (ADR-1181) |
| Slice | `Shift+C` | S2 (fetched 2026-12-07; behaviour is part C) |
| Tile draw | none | no default is documented; part C |
| Spray | `Shift+B` | `data/gui.xml`, same reading (S2 and S8 name no key) |
| Paint Bucket | `G` | `data/gui.xml`, same reading |
| Gradient | `Shift+G` | `data/gui.xml`, same reading |
| Blur | `R` (a second press selects Jumble) | `data/gui.xml`, same reading; the second press follows the rule of Rectangle |
| Jumble | `R`, second press (no separate key) | `data/gui.xml` binds `R` to both tools; `Jumble` is the second state of the Blur key |
| Brush | none | no default key: `B` is the Pencil's; the strip button and the Tools menu select it (ADR-1552) |
| Select by Colour | none | no default key; the strip button and the Tools menu select it (ADR-1552) |

Before WG-6836 this table said that S2 and S8 document no key for Lasso, Magic Wand, Spray, Paint Bucket, Gradient, Blur and Jumble. The pixel editor
repository's `data/gui.xml` (read 2026-12-12) binds `Q`, `W`, `Shift+B`, `G`, `Shift+G` and `R` (Blur and Jumble) to them, and the rows above adopt those keys.

Every `ToolId` variant of `stroke-model.md` §2 appears in this table, with a key or the explicit `none`. Its
toolbar surface is the tool button of the UI (`frontend/`), which lists every variant. Shortcut bindings can be
changed by the shortcut configuration of part D; this table is the default. Part D must cite §5 and this table for
the modifier and key meanings; its conflicting lines are listed in `_interfaces.md`. [checks: PC-C2-23, AC-PXL-1480.1, AC-PXL-034.2]

## 7. Move tool (REQ-PXL-022)

The Move tool moves cel content and selection content. Its pixel effect is specified by parts B and C. Part A
states these rules:

1. The Move tool never issues `draw.stroke`, `draw.fill` or `draw.gradient`.
2. Its tool identity is `ToolId::Move`, so `cmd:tool.select` and the temporary switch of §5.2 apply to it.
3. Its options are Auto Select Layer (`move_auto_select`; the Ctrl switch always runs with it on) and the multi-cel drag of the timeline cel selection, both in
   `classic-gaps/tool-options.md` §5 (REQ-PXL-852, REQ-PXL-853); a drag of the selected content uses `cmd:transform.move_drop`
   (`selection/drop-and-modifiers.md` §3), and Shift locks the drag to one axis.
[checks: PC-C2-24, PC-C2-25, AC-PXL-022.2, AC-PXL-022.3, AC-PXL-022.4, AC-PXL-022.1]

## 8. Acceptance criteria

### REQ-PXL-020 — Eyedropper

- **Statement:** The Eyedropper samples the visible composite (with its default settings; the pick mode and the other sample choices are REQ-PXL-850 and REQ-PXL-851 of `classic-gaps/tool-options.md`) and assigns it to the foreground (left) or background (right) colour, with no document change.
- **Priority:** must

#### AC-PXL-020.1 — Sample and assign

- **Criterion:** For 10,000 random pointer presses on random canvases in each mode, the assigned colour equals the composite value of §2 (the `qry:color.sample` result) and only the foreground (left) or background (right) changes. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_pointer_press_case,
        holds(colour_assigned(after_press(P)) == qry:color.sample(sprite(P), frame(P), VisibleComposite(), None(), x(P), y(P), state(P)))
        & holds(if(button(P) == Primary(),
                   background(after_press(P)) == background(state(P)),
                   foreground(after_press(P)) == foreground(state(P))))).
evidence := sampled(gen.PointerPress, 10000).
```

#### AC-PXL-020.2 — Alt is a temporary Eyedropper

- **Criterion:** While `Alt` is held with another tool active, the Eyedropper is the active tool, and it stays active until `Alt` is released. Fails when the active tool during the hold is not the Eyedropper, or the Eyedropper is still the active tool after `Alt` is released.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with the Pencil tool selected")].
do := [key_down("Alt"), key_up("Alt")].
expect := [tool_after_alt_down == Eyedropper(), tool_after_alt_up \== Eyedropper()].
```

#### AC-PXL-020.3 — Pick source and pick mode of the settings entry

- **Criterion:** For each `pick_source` (All Layers, Current Layer, First Reference Layer) and each `pick_mode` (RGB, HSV, HSL) of the Eyedropper settings entry, a left press samples with that source and holds the pick in that colour model. Fails when the sample for a setting combination is taken from another source, or the pick is held in another colour model.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_settings_combination(pick_source, pick_mode)].
do := [press_primary(cell_under_pointer)].
expect := [sample_source == settings_pick_source, pick_mode_held == settings_pick_mode].
```

#### AC-PXL-020.4 — Current Layer samples the raw cel

- **Criterion:** With `pick_source` set to Current Layer, a press samples the raw cel of the active layer, and the assigned colour is that cel's pixel at the press cell. Fails when the assigned colour is the visible composite of the layers instead of the raw cel pixel of the active layer.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := ["sprite with two visible layers", "active layer whose cel differs from the composite at the press cell", "pick_source Current Layer"].
do := [press_primary(press_cell)].
expect := [assigned_colour == raw_cel_pixel(active_layer, press_cell), assigned_colour \== visible_composite(press_cell)].
```

#### AC-PXL-020.5 — A gesture ending with Cancel assigns no colour

- **Criterion:** A gesture of the Eyedropper that consists of a `Cancel` sample alone leaves both colour slots unchanged. Fails when the foreground or the background changes on that `Cancel`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Eyedropper selected, foreground and background set")].
do := [pointer_cancel(any_cell)].
expect := [foreground_after == foreground_before, background_after == background_before, colours_assigned == 0].
```

#### AC-PXL-020.6 — A cancelled gesture keeps the colour assigned last

- **Criterion:** After a gesture of `Down` and `Move` samples that each assign a colour, a `Cancel` keeps the colour assigned last and assigns nothing itself. Fails when the foreground after the `Cancel` differs from the colour of the last `Down` or `Move` sample, or the `Cancel` assigns a colour.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Eyedropper selected"), gesture_samples(["Down", "Move", "Cancel"])].
do := [pointer_down(first_cell), pointer_move(second_cell), pointer_cancel()].
expect := [foreground_after_cancel == sample_at(second_cell), assignments_by_cancel == 0].
```

#### AC-PXL-020.7 — A right press assigns the background

- **Criterion:** A right (Secondary) press with the Eyedropper assigns the sampled colour to the background with `slot = Background`, and the foreground does not change. Fails when the background does not receive the sampled colour, or the foreground changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Eyedropper selected, foreground and background set")].
do := [pointer_press(any_cell, Secondary())].
expect := [background_after == sample_at(any_cell), foreground_after == foreground_before].
```

#### AC-PXL-020.8 — A drag re-samples each cell entered

- **Criterion:** While the primary button is held with the Eyedropper, each pointer move into a new cell re-samples that cell and re-assigns the foreground colour. Fails when a move into a new cell assigns no colour, or the colour assigned after it is not the sample of the cell entered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Eyedropper selected"), cells(["first", "second", "third"])].
do := [pointer_down(first_cell), pointer_move(second_cell), pointer_move(third_cell)].
expect := [foreground_after_each_move == [sample_at(second_cell), sample_at(third_cell)], assignments_after_down_and_moves == 3].
```

#### AC-PXL-020.9 — The last assigned colour stays after release

- **Criterion:** On release (`Up`) the foreground keeps the colour that the gesture assigned last. Fails when the foreground after the release differs from the colour assigned by the last sample before it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Eyedropper selected"), gesture_ending_on("last_cell")].
do := [pointer_down(first_cell), pointer_move(last_cell), pointer_up(last_cell)].
expect := [foreground_after_release == sample_at(last_cell)].
```

#### AC-PXL-020.10 — An Eyedropper gesture writes no layer

- **Criterion:** An Eyedropper gesture (`Down`, `Move`, `Up`) issues no `layer.*` or `cel.*` command and leaves every cel unchanged. Fails when a `layer.*` or `cel.*` command is issued, or a cel pixel differs before and after the gesture.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := ["sprite with layers and cels", "Eyedropper selected"].
do := [pointer_down(any_cell), pointer_move(any_other_cell), pointer_up(any_other_cell)].
expect := [layer_or_cel_commands == 0, cel_pixels_after == cel_pixels_before].
```

#### AC-PXL-020.11 — A press outside the canvas assigns nothing

- **Criterion:** A press outside the canvas with the Eyedropper assigns no colour to either slot and shows no notification. Fails when the foreground or the background changes, or a notification is shown, for that press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite, Eyedropper selected, foreground and background set")].
do := [pointer_press(outside_canvas_point, Primary())].
expect := [foreground_after == foreground_before, background_after == background_before, notifications_shown == 0].
```

### REQ-PXL-021 — Hand and Zoom

- **Statement:** The Hand and Zoom change only viewport state.
- **Priority:** must

#### AC-PXL-021.1 — No document change

- **Criterion:** For 1,000 random Hand and Zoom interaction sequences, the document state hash before and after is equal. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl.hand_or_zoom_sequence_case,
        holds(sprite_of(interaction.final_state(I), document(I), sprite(I)) == sprite_of(state(I), document(I), sprite(I)))
        & holds(pxl.history_length(interaction.final_state(I)) == pxl.history_length(state(I)))).
evidence := sampled(gen.HandZoomSequence, 1000).
```

#### AC-PXL-021.2 — The Hand issues no document command

- **Criterion:** For every Hand interaction of the case, the command log holds no command whose identifier starts with `draw.`, `layer.` or `cel.`. Fails when a Hand drag or click issues any command with one of those prefixes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl.hand_interaction_case,
        holds(array.count(interaction.command_log(I), E => (string.starts_with(command_id(E), "draw.") or string.starts_with(command_id(E), "layer.") or string.starts_with(command_id(E), "cel."))) == 0)).
evidence := universal.
```

#### AC-PXL-021.3 — The Zoom issues no document command

- **Criterion:** For every Zoom interaction of the case, the document issues no document command. Fails when a Zoom click or drag issues a document command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl.zoom_interaction_case,
        holds(array.len(interaction.document_commands(I)) == 0)).
evidence := universal.
```

#### AC-PXL-021.4 — Every tool of section 2 and 3 changes only colour and tool state

- **Criterion:** For every tool of section 2 and section 3 (Eyedropper, Hand and Zoom), the document state before and after its interaction is equal except for the colour and tool state named in section 2. Fails when any document field other than colour or tool state differs after the interaction.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_documents_for_each_tool(Eyedropper, Hand, Zoom)].
do := [interact_with_each_tool()].
expect := [document_state_without_colour_and_tool_before == document_state_without_colour_and_tool_after].
```

#### AC-PXL-021.5 — Hand drag pans the viewport

- **Criterion:** With the Hand selected, a drag on `ui:panel.viewport` changes the viewport offset. Fails when the viewport offset is the same after the drag.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Hand selected, ui:panel.viewport at offset (0, 0)")].
do := [drag("ui:panel.viewport", cell(10, 4), cell(20, 8))].
expect := [viewport_offset_changed == true].
```

#### AC-PXL-021.6 — Zoom click steps the level about the pointer

- **Criterion:** With the Zoom tool selected on `ui:panel.viewport` at zoom level 3, a left click raises the zoom level by one and a right click lowers it by one, and the cell under the pointer is the same cell after each click. Fails when a click changes the level by another amount, or the cell under the pointer changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Zoom tool selected, ui:panel.viewport at zoom level 3, pointer over cell (10, 4)")].
do := [click_left(cell(10, 4)), click_right(cell(10, 4))].
expect := [zoom_level_after_left_click == 4, zoom_level_after_right_click == 3, cell_under_pointer_after_left_click == cell(10, 4), cell_under_pointer_after_right_click == cell(10, 4)].
```

#### AC-PXL-021.7 — Zoom rectangle fit

- **Criterion:** A drag with the Zoom tool defines a zoom rectangle in canvas pixels, and the viewport shows it at the largest level of `DISPLAY_ZOOM_STEPS` at which the rectangle fits the viewport minus its 16-point margin, with the view centred on the rectangle (`frontend/viewport/state.md` §3.5.1, ADR-1643 item 8). Fails when the zoom is another level, the centre is not the rectangle's centre, or the rectangle is not wholly visible.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 256 x 256, Zoom tool selected, ui:panel.viewport 1000 x 600 logical points at display zoom 1, drag from canvas cell (40, 30) to canvas cell (140, 80)")].
do := [drag_cells(cell(40, 30), cell(140, 80))].
expect := [display_zoom_after == 9.0, view_centre_after == canvas_point(90.0, 55.0), rectangle_wholly_visible_after == true].
```

### REQ-PXL-022 — Move tool

- **Statement:** The Move tool issues no `draw.*` command.
- **Priority:** must

#### AC-PXL-022.1 — No drawing command

- **Criterion:** For 1,000 random Move interaction sequences recorded in the command log, zero entries have a `draw.` namespace. Zero violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl.move_interaction_case,
        holds(array.count(interaction.command_log(I), E => string.starts_with(command_id(E), "draw.")) == 0)).
evidence := sampled(gen.MoveInteractionSequence, 1000).
```

#### AC-PXL-022.2 — cmd:tool.select of Move makes Move active

- **Criterion:** `cmd:tool.select` with the Move tool makes Move the active tool, and a temporary switch to Move makes Move the active tool until its restore. Fails when the active tool after either command is not Move.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite with the Pencil tool selected")].
do := [tool_select(Move()), tool_select_temporary(Move()), tool_restore()].
expect := [active_tool_after_select == Move(), active_tool_after_temporary == Move()].
```

#### AC-PXL-022.3 — Ctrl switch runs with move_auto_select on

- **Criterion:** With `move_auto_select` on, a Ctrl press on each tool of the Ctrl row of section 5.2 starts the temporary switch to Move (`cmd:tool.select` with `temporary = true`). Fails when a Ctrl press with `move_auto_select` on, made with any tool of that row, issues no temporary switch to Move.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [settings(move_auto_select, true), each_tool_of_ctrl_row_of_section_5_2].
do := [press_ctrl()].
expect := [temporary_switches_to_move_issued == 1].
```

#### AC-PXL-022.4 — Shift locks a Move drag to one axis

- **Criterion:** During a Move drag with Shift held, the moved cel changes along one axis only: at release the x displacement or the y displacement is zero. Fails when both the x and the y displacement are non-zero at release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("cel selected with the Move tool active")].
do := [pointer_press(any_cell), key_down("Shift"), pointer_move(moved_point), pointer_release(moved_point)].
expect := [displacement_x == 0 or displacement_y == 0].
```

### REQ-PXL-030 — Stylus and pointer input model

- **Statement:** Samples are converted to stroke points by the rules of §4.
- **Priority:** must

#### AC-PXL-030.1 — Pressure and time rules

- **Criterion:** For 100,000 random samples including NaN, ±∞, pressures in `[−1, 2]` and decreasing `time_us` values and `time_us` values below the press time, the stroke points produced satisfy rules 1 to 3 of §4 exactly: non-finite samples dropped, pressures clamped, the first `t_us` equal to 0, every other `t_us` equal to `time_us - press_time_us` unless clamped to the previous value, and `t_us` non-decreasing. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sample_stream_case,
        holds(array.len(boundary.points(S)) == array.len(boundary.valid_samples(S)))
        & holds(array.all(boundary.points(S), P => f64.finite(x(P)) and f64.finite(y(P)) and 0.0 =< pressure(P) and pressure(P) =< 1.0))
        & holds(array.len(boundary.points(S)) == 0 or t_us(array.get(boundary.points(S), 0)) == 0)
        & holds(array.all(raster.consecutive_pairs(boundary.points(S)), Q => t_us(fst(Q)) =< t_us(snd(Q))))
        & holds(array.all(boundary.time_deltas(S), D => t_us(point(D)) == math.max(t_us(previous(D)), time_us(sample(D)) - press_time_us(S))))).
evidence := sampled(gen.SampleStream, 100000).
```

#### AC-PXL-030.2 — Point limit

- **Criterion:** A stream of 250,000 samples produces a committed stroke of exactly 65,536 points and one notification. Zero deviations in 10 trials.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_point_limit_trial_case,
        holds(array.len(boundary.points(T)) == limit.stroke_points_max)
        & holds(boundary.notifications(T) == 1)).
evidence := sampled(gen.PointLimitTrial, 10).
```

#### AC-PXL-030.3 — No thinning; no smoothing unless the Stabilizer is on

- **Criterion:** For 10,000 random sample streams of 2 to 5,000 valid samples, with the Stabilizer off (or factor 0, or a gesture that the Stabilizer does not cover), the committed points equal the valid samples one for one, in order, with identical `(x, y, pressure, time_us)`. With the Stabilizer on, the count, order, pressure and `t_us` are still identical and only the positions of the `Move` and `Up` samples differ, by AC-PXL-1101.1. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_valid_sample_stream_case,
        holds(array.map(boundary.points(S), P => (x(P), y(P), pressure(P), t_us(P)))
              == array.map(boundary.valid_samples(S), V => (x(V), y(V), pressure(V), boundary.stroke_time(S, V))))).
evidence := sampled(gen.ValidSampleStream, 10000).
```

#### AC-PXL-030.4 — Out-of-range coordinates are dropped, not clamped

- **Criterion:** For 10,000 random streams with coordinates in `(−∞, −65536) ∪ (65536, ∞)` mixed with valid samples, the committed points are the valid samples only, each out-of-range sample produces one diagnostic entry, and no committed coordinate is altered. Zero exceptions. A trackpad sample maps to `PointerKind::Trackpad` with `button = Primary` for a one-finger drag, and two-finger samples are never committed. Zero violations in 1,000 trackpad gestures.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_out_of_range_stream_case,
        holds(boundary.points(S) == array.filter(boundary.valid_samples(S), V => f64.abs(x(V)) =< 65536.0 and f64.abs(y(V)) =< 65536.0))
        & holds(array.len(boundary.diagnostics(S)) == array.count(boundary.valid_samples(S), V => f64.abs(x(V)) > 65536.0 or f64.abs(y(V)) > 65536.0)))
    & all(G, pxl_trackpad_gesture_case,
        holds(boundary.kind(G) == Trackpad() and boundary.button(G) == Primary())
        & holds(array.len(boundary.committed_two_finger_samples(G)) == 0)).
evidence := [sampled(gen.OutOfRangeStream, 10000), sampled(gen.TrackpadGesture, 1000)].
```

#### AC-PXL-030.5 — Pen without pressure draws at pressure 1.0

- **Criterion:** A stroke from a pen whose pressure source is `PressureSource::Fallback` has pressure 1.0 on every sample. Fails when any sample of that stroke has a pressure other than 1.0.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pen_gesture(Fallback(), any_value)].
do := [submit_stroke()].
expect := [array.all(stroke_pressures, P => P == 1.0) == true].
```

#### AC-PXL-030.6 — A dropped sample is logged, not written

- **Criterion:** A sample the boundary drops for a non-finite coordinate or pressure is recorded once in the diagnostic log and does not change the document. Fails when the diagnostic log gains other than one entry for that sample, or the document hash changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pointer_sample_stream(one_sample_with_non_finite_x)].
do := [submit_stream()].
expect := [diagnostic_entries_added == 1, document_hash_after == document_hash_before].
```

#### AC-PXL-030.7 — A pressure outside [0, 1] is clamped before use

- **Criterion:** For every pointer sample whose pressure lies outside [0, 1], the pressure the boundary uses is that pressure clamped to [0.0, 1.0] before the sample is used. Fails when a used pressure differs from the clamped value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, pxl_pointer_sample_case,
        holds(pressure(V) < 0.0 or pressure(V) > 1.0)
        => holds(boundary.used_pressure(V) == f64.min(1.0, f64.max(0.0, pressure(V))))).
evidence := universal.
```

#### AC-PXL-030.8 — Decreasing stroke time builds a valid payload

- **Criterion:** For a stroke whose sample times decrease, the payload the boundary builds does not return `err:draw.invalid_point` when submitted as `cmd:draw.stroke`. Fails when the submitted payload returns `Err("draw.invalid_point")`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pointer_sample_stream(times_decreasing)].
do := [build_payload(), submit_draw_stroke()].
expect := [result_code \== "draw.invalid_point", t_us_non_decreasing == true].
```

#### AC-PXL-030.9 — Stabilizer changes only Move and Up positions

- **Criterion:** For every single-drag gesture with the Stabilizer on, a `Down` sample keeps its position, and every sample keeps its pressure, time and phase; only the positions of `Move` and `Up` samples may change. Fails when a `Down` sample moves, or a sample's pressure, `t_us` or phase changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_stabilized_drag_case,
        holds(array.all(boundary.stabilized_pairs(S),
              Q => ((phase(fst(Q)) == Down() -> (x(fst(Q)) == x(snd(Q)) and y(fst(Q)) == y(snd(Q))) ; true)
                    and pressure(fst(Q)) == pressure(snd(Q)) and t_us(fst(Q)) == t_us(snd(Q)) and phase(fst(Q)) == phase(snd(Q)))))).
evidence := universal.
```

#### AC-PXL-030.10 — A stroke spans press to release

- **Criterion:** A stroke starts with its `Down` sample at the press and ends with its `Up` sample at release, with no sample after the release. Fails when the first sample's phase is not `Down`, the last sample's phase is not `Up`, or a sample is added after the release.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Pencil selected")].
do := [pointer_press(any_cell), pointer_move(any_other_cell), pointer_release(any_other_cell)].
expect := [first_sample_phase == "Down", last_sample_phase == "Up", samples_after_release == 0].
```

#### AC-PXL-030.11 — A stroke leaving the canvas continues

- **Criterion:** When the pointer leaves the canvas during a stroke, the stroke continues, the samples outside the canvas are kept in the payload and clipped by stroke-model section 4 step 9, and the stroke ends only at release. Fails when the stroke ends on leaving the canvas, an outside sample is missing from the payload, or an outside cell is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Pencil selected, next to the canvas edge")].
do := [pointer_press(inside_cell), pointer_move(outside_point), pointer_move(further_outside_point), pointer_release(further_outside_point)].
expect := [stroke_open_after_leaving == true, outside_samples_in_payload == outside_samples_sent, outside_cells_written == 0].
```

#### AC-PXL-030.12 — Unbuilt payload with an invalid point is refused

- **Criterion:** For every `draw.stroke` payload that the boundary did not build and that holds a point failing the core point check, `cmd:draw.stroke` returns `Err("draw.invalid_point")`. Fails when such a payload is accepted or returns another error code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, draw_stroke_payload_case,
        holds((\+ boundary.built(P)) and array.any(points(P), Q => stroke.point_invalid(Q)))
        => holds(cmd:draw.stroke(state(P), P) == Err("draw.invalid_point"))).
evidence := universal.
```

#### AC-PXL-030.13 — Seed drawn once per stroke at the press

- **Criterion:** A Spray or Jumble stroke draws its seed once, at the press: from OS entropy for the UI, or as supplied by the MCP or CLI caller. Fails when more than one seed is drawn for the stroke, a seed is drawn at release, or a UI seed does not come from OS entropy.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [spray_stroke_from_ui(), spray_stroke_from_mcp(seed_supplied), jumble_stroke_from_cli(seed_supplied)].
do := [press(), move(), release()].
expect := [seeds_drawn_per_stroke == 1, seed_drawn_at == "press", ui_seed_source == "os_entropy", supplied_seed_used == true].
```

#### AC-PXL-030.14 — Replay dots do not depend on other state

- **Criterion:** Replaying a recorded Spray or Jumble payload with other state changed (colour, tool settings, selection) gives the same dots, because the seed is a field of the payload. Fails when the dots differ after any such state change.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [recorded_payload(spray, recorded_seed)].
do := [change_colour(), change_tool_settings(), change_selection()].
expect := [dots_after_state_change == dots_of_recorded_payload].
```

#### AC-PXL-030.15 — Gesture phases follow the host

- **Criterion:** For a recorded gesture the press sample has phase `Down`, each drag sample `Move` and the release sample `Up`, as the host reports them. Fails when a sample's phase differs from the phase the host reported for its event.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_event_trace(press, drag, release)].
do := [record_gesture()].
expect := [sample_phases == ["Down", "Move", "Up"]].
```

#### AC-PXL-030.16 — A Cancel gesture sends no command

- **Criterion:** A gesture of a stroke tool that ends with `Cancel` sends no command to the core: no `cmd:` call is issued during the gesture and no `cmd:` or `qry:` call after the `Cancel` sample (the live `qry:draw.preview` of the drag is not a command). Fails when any `cmd:` call is issued during the gesture, or any `cmd:` or `qry:` call after the `Cancel` sample.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Pencil selected")].
do := [pointer_press(any_cell), pointer_move(any_other_cell), pointer_cancel()].
expect := [cmd_calls_in_gesture == 0, core_calls_after_cancel == 0].
```

#### AC-PXL-030.17 — Eraser value of the press applies to the gesture

- **Criterion:** When the eraser end leaves the surface during a stroke, every later sample keeps the `eraser` value of the press. Fails when a sample after the leave has an `eraser` value other than the press value.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [recorded_gesture(eraser_end_pressed, leaves_surface)].
do := [replay_gesture()].
expect := [array.all(sample_eraser_values, E => E == eraser_at_press) == true].
```

#### AC-PXL-030.18 — Tilt is copied unchanged

- **Criterion:** Each stroke sample copies its `tilt` unchanged from the pointer sample it came from. Fails when any stroke sample's tilt differs from the tilt of its source sample.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pointer_sample_stream(each_sample_with_tilt)].
do := [submit_stream()].
expect := [stroke_tilts == source_tilts].
```

#### AC-PXL-030.19 — One preview per dab up to 1,000 points

- **Criterion:** For a gesture of up to 1,000 points, the boundary issues one `qry:draw.preview` per dab. Fails when the number of previews issued differs from the number of dabs of that gesture.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [gesture_with_points(1, 1000)].
do := [play_gesture()].
expect := [previews_issued == dabs_of_gesture].
```

#### AC-PXL-030.20 — No preview from the 1,001st point

- **Criterion:** From the 1,001st point of a gesture on, the boundary issues no `qry:draw.preview` for that gesture. Fails when a preview is issued for the 1,001st point or any later point.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [gesture_with_points(1001)].
do := [play_gesture()].
expect := [previews_for_points_from_1001 == 0].
```

### REQ-PXL-031 — Pointer button selects colour

- **Statement:** The Primary button uses the foreground colour and the Secondary button uses the background colour for every painting tool.
- **Priority:** must

#### AC-PXL-031.1 — Button mapping

- **Criterion:** For 1,000 random strokes, the boundary-built `colour` equals the foreground colour when `button = Primary` and the background colour when `button = Secondary`, after conversion to the sprite mode. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_stroke_case,
        holds(colour(boundary.stroke_input(S)) == colour.convert(sprite_mode(S), if(button(S) == Primary(), foreground(state(S)), background(state(S)))))).
evidence := sampled(gen.Stroke, 1000).
```

### REQ-PXL-032 — Modifier semantics

- **Statement:** Tool switches are decided at press time, and drag-time modifiers affect only the shape constraints of §5.3.
- **Priority:** must

#### AC-PXL-032.1 — Press-time switching and restore

- **Criterion:** For 1,000 random sequences in which tool-switch modifiers change during a drag, the tool active during the drag equals the tool decided at press, and after release the active tool equals the previous tool stored at the press (`ToolState.previous`, ADR-0472), not the tool the modifier named. Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.drag_with_modifier_change())].
do := [press(), change_modifiers(), release()].
expect := [tool_during_drag == tool_at_press, tool_after_release == previous_at_press, mismatches == 0].
```

#### AC-PXL-032.2 — Restore without a previous tool

- **Criterion:** A `cmd:tool.restore` issued when `ToolState.previous` is `None` returns err:tool.no_previous and changes no state, for 1,000 random states. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(\+ tool.previous_set(S))
        => holds(cmd:tool.restore(S) == Err("tool.no_previous"))).
evidence := sampled(gen.ToolStateWithoutPrevious, 1000).
```

#### AC-PXL-032.3 — Ctrl on the rectangle tools is never a switch

- **Criterion:** For 1,000 random presses with Ctrl held on Rectangle, FilledRectangle, Ellipse and FilledEllipse, no temporary switch is recorded, and the drag's payload carries `Centred` (or `SquareCentred` with Shift). For the other tools, the same press records a temporary switch to Move. Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.ctrl_press_on_tool(Rectangle, FilledRectangle, Ellipse, FilledEllipse, other_tools))].
do := [press_with_ctrl()].
expect := [rectangle_family_temporary_switches == 0, rectangle_family_constraint == Centred_or_SquareCentred_with_Shift, other_tool_temporary_switch == Move, mismatches == 0].
```

#### AC-PXL-032.5 — A second temporary switch is refused

- **Criterion:** For 1,000 random sequences of two overlapping temporary-switch modifiers (Alt, Space, Ctrl in every ordered pair, with every release order), the boundary issues exactly one `cmd:tool.select` with `temporary = true` (for the first press) and one `cmd:tool.restore` (for the release of the first modifier), and after the sequence the active tool and `previous` equal the values before the first press. A direct `cmd:tool.select` with `temporary = true` while `ToolState.previous` is `Some` returns err:tool.temporary_active and changes no state, in 1,000 of 1,000 random states. Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.overlapping_switch_sequence(every_ordered_pair, every_release_order)), generated(1000, pxl.state_with_previous_some())].
do := [press_and_release_modifiers(), direct_select(temporary_true)].
expect := [issued_count("cmd:tool.select", true) == 1, issued_count("cmd:tool.restore") == 1, tool_after == tool_before, previous_after == previous_before, direct_select_error == "tool.temporary_active", direct_select_state_after == state_before, mismatches == 0].
```

#### AC-PXL-032.4 — Ctrl while Move is active

- **Criterion:** For 1,000 random sequences in which Move is active and Ctrl is pressed and released (with and without a drag), no `tool.select` with `temporary = true` and no `cmd:tool.restore` is issued, `ToolState.previous` is unchanged, and the active tool stays Move. Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.ctrl_while_move_sequence(with_drag, without_drag))].
do := [press_ctrl(), release_ctrl()].
expect := [issued_count("cmd:tool.select", true) == 0, issued_count("cmd:tool.restore") == 0, previous_after == previous_before, tool_after == Move, mismatches == 0].
```

#### AC-PXL-032.6 — Constraint per sample follows the modifiers

- **Criterion:** During a drag the shape constraint applied at each sample equals the one that the Shift and Ctrl state of that sample calls for under section 5.3. Fails when a sample's constraint differs from the constraint its modifiers call for.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Rectangle selected")].
do := [pointer_press(any_cell), pointer_move(first_point), key_down("Shift"), pointer_move(second_point), key_up("Shift"), pointer_move(third_point), pointer_release(third_point)].
expect := [constraint_per_sample == [none(), Square(), none()]].
```

#### AC-PXL-032.7 — Shift never switches the tool

- **Criterion:** Pressing Shift with any tool of section 6 active does not change the active tool and issues no `cmd:tool.select`. Fails when the active tool changes or a `cmd:tool.select` is issued on that press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_tool_of_section_6].
do := [key_down("Shift")].
expect := [tool_after_shift == tool_before, tool_select_commands == 0].
```

#### AC-PXL-032.8 — V on a rectangle or ellipse tool selects Move

- **Criterion:** On the Rectangle, FilledRectangle, Ellipse and FilledEllipse tools, pressing `V` selects the Move tool. Fails when the active tool after `V` is not Move on any of those four tools.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Rectangle selected"), fixture("FilledRectangle selected"), fixture("Ellipse selected"), fixture("FilledEllipse selected")].
do := [key("V")].
expect := [tool_after_v_rectangle == Move(), tool_after_v_filled_rectangle == Move(), tool_after_v_ellipse == Move(), tool_after_v_filled_ellipse == Move()].
```

#### AC-PXL-032.9 — Shift on a selection tool is never a switch

- **Criterion:** With one of the five selection tools active (RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso, MagicWand), a press with Shift held never switches the tool. Fails when the active tool changes, or a `cmd:tool.select` is issued for that press, for any of the five.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_selection_tool(RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso, MagicWand)].
do := [press_with_shift()].
expect := [tool_after_press == tool_before, tool_select_commands == 0].
```

#### AC-PXL-032.10 — Alt or Ctrl with another modifier starts no switch

- **Criterion:** With a selection tool active, pressing `Alt` or `Ctrl` together with another modifier starts no switch. Fails when a `cmd:tool.select` is issued for such a press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_selection_tool(), modifier_combinations(Alt_with_another_modifier, Ctrl_with_another_modifier)].
do := [press_with_combination()].
expect := [tool_select_commands == 0, tool_after_press == tool_before].
```

#### AC-PXL-032.11 — Selection drag modes from the modifier combination

- **Criterion:** A drag with a selection tool and Alt+Shift, Ctrl+Shift or Shift alone sets the selection mode to Subtract, Intersect or Add respectively. Fails when the mode of the resulting selection command differs from that mapping.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_selection_tool(RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso, MagicWand), fixture("drag with each modifier combination")].
do := [drag_with("Alt+Shift"), drag_with("Ctrl+Shift"), drag_with("Shift")].
expect := [mode_alt_shift == Subtract(), mode_ctrl_shift == Intersect(), mode_shift == Add()].
```

#### AC-PXL-032.12 — A temporary switch issues no draw command

- **Criterion:** A temporary switch (`cmd:tool.select` with `temporary = true` and its `cmd:tool.restore`) issues no `draw.` command at the press or the release of the modifier. Fails when a command in the `draw.` namespace is issued during a temporary switch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Pencil selected")].
do := [key_down("Alt"), key_up("Alt"), key_down("Space"), key_up("Space"), key_down("Ctrl"), key_up("Ctrl")].
expect := [draw_commands_issued == 0].
```

#### AC-PXL-032.13 — A second modifier still held starts nothing

- **Criterion:** When the first temporary modifier is released while a second one is still held, the second starts no switch and no `cmd:tool.select` with `temporary = true` is issued. Fails when such a command is issued after the first release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Pencil selected")].
do := [key_down("Alt"), key_down("Space"), key_up("Alt"), key_up("Space")].
expect := [temporary_select_after_first_release == 0].
```

#### AC-PXL-032.14 — Ctrl while Move is active has no further effect

- **Criterion:** With Move the active tool, pressing and releasing Ctrl leaves Move's behaviour unchanged, so a drag with Ctrl held moves the cel by the same displacement as the same drag without it. Fails when the two displacements differ.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("cel with the Move tool active"), fixture("identical cel with the Move tool active")].
do := [drag_with_ctrl(start_point, end_point), drag_without_ctrl(start_point, end_point)].
expect := [displacement_with_ctrl == displacement_without_ctrl].
```

#### AC-PXL-032.15 — Space during a drag, and Alt on a tool without Rotate Shape, change no shape angle

- **Criterion:** `Space` pressed during a drag on any tool, and `Alt` pressed during a drag on a tool other than Rectangle, FilledRectangle, Ellipse, FilledEllipse and the two marquees, has no effect on the drag, starts no tool switch and leaves `settings.shape_rotation` and the shape angle unchanged; the Alt rotation of those six tools is AC-PXL-032.16 (ADR-1643 item 9). Fails when the shape angle or `settings.shape_rotation` changes after such a press, or a switch starts.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with the Rectangle tool, shape_rotation 0.0, drag in progress"), fixture("sprite with the Line tool, drag in progress"), fixture("sprite with the Pencil tool, drag in progress")].
do := [on_fixture(1, press_during_drag("Space")), on_fixture(2, press_during_drag("Alt")), on_fixture(2, press_during_drag("Space")), on_fixture(3, press_during_drag("Alt")), on_fixture(3, press_during_drag("Space")), release_all_drags()].
expect := [shape_rotation_after == 0.0, tool_switch_commands_sent == 0, stroke_equals_stroke_without_the_presses == true].
```

#### AC-PXL-032.16 — Alt after the press rotates the shape

- **Criterion:** Alt pressed after the press of a Rectangle, FilledRectangle, Ellipse, FilledEllipse or marquee drag makes the shape angle follow the pointer: at release the angle is `atan2(P.y - pivot.y, P.x - pivot.x)` for the pointer cell `P`, the pivot being the midpoint of the press cell and `P` (`classic-gaps/action-modifiers.md` §4, Ctrl not held). Fails when the shape angle at release differs from that angle, or is still `settings.shape_rotation` after the pointer moved while Alt was held.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Rectangle selected, settings.shape_rotation at its value before the drag")].
do := [pointer_press(press_cell), pointer_move(first_point), key_down("Alt"), pointer_move(second_point), pointer_release(second_point)].
expect := [shape_angle_at_release == atan2(second_point.y - pivot.y, second_point.x - pivot.x), pivot == midpoint(press_cell, second_point), shape_angle_at_release \== shape_rotation_before_drag].
```

#### AC-PXL-032.17 — A modifier that decided the press is not read again in the drag

- **Criterion:** A modifier that decided a press is not read again during that drag: releasing it and pressing it again during the drag starts no switch until the next pointer press. Fails when a temporary switch starts during the drag.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Pencil selected")].
do := [key_down("Alt"), pointer_press(any_cell), key_up("Alt"), key_down("Alt"), pointer_move(any_other_cell)].
expect := [switches_started_during_drag == 0].
```

#### AC-PXL-032.18 — Shift on a freehand tool with a last point draws a straight line

- **Criterion:** On Pencil, Eraser, Spray, Contour, Blur or Jumble, a press with Shift and a last drawing point draws a straight line from that point, and with no last point Shift has no effect. Fails when the stroke from a press with a last point is not a straight segment from it, or Shift changes the stroke when there is no last point.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_freehand_tool_with_a_last_drawing_point, fixture_for_each_freehand_tool_without_a_last_point].
do := [key_down("Shift"), pointer_press(any_cell), pointer_move(any_other_cell), pointer_release(any_other_cell)].
expect := [stroke_is_straight_from_last_point == true, stroke_without_last_point_equals_unshifted == true].
```

### REQ-PXL-033 — Shape constraints

- **Statement:** Shift and Ctrl apply the constraints of §5.3 to the shape tools and are encoded in the payload.
- **Priority:** must

#### AC-PXL-033.1 — Constraint encoding

- **Criterion:** For 1,000 random shape drags with each modifier combination, the payload's second point equals the constrained point of shapes.md §1.2 within 1e−9 pixels, and the output of the stroke equals the output of the same payload replayed without any key state. Zero exceptions.
- **Verification:** property
- **Class:** approximate (1e−9 px)

```formal
statement := all(D, pxl_shape_drag_case,
        holds(f64.abs(x(array.get(points(payload(D)), 1)) - x(shape.constrained_point(D))) =< 1.0e-9
              and f64.abs(y(array.get(points(payload(D)), 1)) - y(shape.constrained_point(D))) =< 1.0e-9)
        & holds(stroke.after_image(state(D), replica(D), payload(D)) == stroke.after_image(state(D), replica(D), draw.without_key_state(payload(D))))).
evidence := sampled(gen.ShapeDrag, 1000).
```

#### AC-PXL-033.2 — Shift makes a square of the smaller extent

- **Criterion:** With Shift held during the drag of Rectangle, FilledRectangle, Ellipse, FilledEllipse, RectangularMarquee, EllipticalMarquee, Slice or Text, the second point is constrained to a square whose side is the smaller of the drag's two extents. Fails when the constrained shape's width differs from its height, or its side differs from the smaller extent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_tool(Rectangle, FilledRectangle, Ellipse, FilledEllipse, RectangularMarquee, EllipticalMarquee, Slice, Text)].
do := [pointer_press(any_cell), key_down("Shift"), pointer_move(any_point), pointer_release(any_point)].
expect := [width_of_shape == height_of_shape, side_of_shape == smaller_drag_extent].
```

#### AC-PXL-033.3 — Shift snaps the angle of Line and Gradient

- **Criterion:** With Shift held on Line or Gradient, the angle of the segment from start to end after the release is one of 0, 26.565, 45, 63.435 or 90 degrees. Fails when that angle is none of those five values.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Line selected"), fixture("Gradient selected")].
do := [pointer_press(any_cell), key_down("Shift"), pointer_move(any_point), pointer_release(any_point)].
expect := [angle_after_release == 0 or angle_after_release == 26.565 or angle_after_release == 45 or angle_after_release == 63.435 or angle_after_release == 90].
```

#### AC-PXL-033.4 — Ctrl after the press centres the shape

- **Criterion:** With Ctrl pressed after the press on Line, Gradient, RectangularMarquee, EllipticalMarquee, Slice or Text, the shape is centred on the press point. Fails when the press point is not the centre of the shape after the release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_tool(Line, Gradient, RectangularMarquee, EllipticalMarquee, Slice, Text)].
do := [pointer_press(press_point), key_down("Ctrl"), pointer_move(any_point), pointer_release(any_point)].
expect := [centre_of_shape == press_point].
```

#### AC-PXL-033.5 — Shift and Ctrl together give SquareCentred

- **Criterion:** For every drag of a shape tool with both Shift and Ctrl held, the payload carries the constraint `SquareCentred`. Fails when such a drag's payload carries any other constraint.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_shape_drag_case,
        holds(shape_tool(tool(D)) and held(D, Shift()) and held(D, Ctrl()))
        => holds(constraint(payload(D)) == SquareCentred())).
evidence := universal.
```

#### AC-PXL-033.7 — Space moves the drag origin

- **Criterion:** With Space held during the drag of Line, Curve, Polygon, PolygonalLasso, a shape tool, Gradient, a marquee, Slice or Text, the drag origin moves with the pointer, so the start point changes by the pointer displacement made during the hold. Fails when the start point is unchanged after a pointer displacement made with Space held.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_tool(Line, Curve, Polygon, PolygonalLasso, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Gradient, RectangularMarquee, EllipticalMarquee, Slice, Text)].
do := [pointer_press(press_point), key_down("Space"), pointer_move(moved_point), key_up("Space"), pointer_release(moved_point)].
expect := [start_point_moved_by_space == true].
```

#### AC-PXL-033.8 — Shift and Ctrl on a freehand tool snap the angle

- **Criterion:** On Pencil, Eraser, Spray, Contour, Blur or Jumble, a press with Shift and Ctrl and a last drawing point draws a segment from that point whose angle is one of 0, 26.565, 45, 63.435 or 90 degrees. Fails when that segment is not straight or its angle is none of those five values.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_freehand_tool_with_a_last_drawing_point].
do := [key_down("Shift"), key_down("Ctrl"), pointer_press(any_cell), pointer_move(any_point), pointer_release(any_point)].
expect := [segment_is_straight == true, angle_of_segment == 0 or angle_of_segment == 26.565 or angle_of_segment == 45 or angle_of_segment == 63.435 or angle_of_segment == 90].
```

### REQ-PXL-034 — Default tool keys

- **Statement:** The keys of §6 select the named tools by default.
- **Priority:** must

#### AC-PXL-034.1 — Key table

- **Criterion:** Each key of §6 selects its tool in the default keymap; the tool-key rows of §6 (every row that names a key) match the keymap with zero differences in an automated keymap comparison.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_tool_key_row,
        holds(keymap.tool_for_key(keymap.default_keymap(), key(K)) == tool(K)))
    & holds(array.len(keymap.differing_rows(nav.tool_key_rows(), keymap.default_keymap())) == 0).
evidence := [exhaustive, concrete].
```

#### AC-PXL-034.2 — Every ToolId has a default key or none, and a toolbar surface

- **Criterion:** The set of tools named in the §6 table equals the set of `ToolId` variants of `stroke-model.md` §2 (29 of 29 serial names, zero missing and zero extra), every row has a key or the explicit `none`, and the UI toolbar defines one `ui:tool.<serial name>` element per variant (`frontend/`). Checked by a traceability comparison of the two lists against the registry; zero differences.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.sort(nav.table_tools()) == array.sort(tool.ids()))
    & holds(array.len(nav.table_tools()) == 29)
    & holds(array.all(nav.table_rows(), R => key(R) \== None() or explicit_none(R)))
    & holds(array.all(tool.ids(), T => ui.element_exists(ui.tool_element_id(T)))).
evidence := [static("the section 6 table against stroke-model.md section 2 ToolId variants"), static("the ToolId serial names against the section 6 table"), static("the section 6 table rows for keys or the explicit none"), static("frontend toolbar elements against the ToolId variants")].
```

### REQ-PXL-837 — Tool registry rows of the added tools, the keys of the pixel editor's file, and the corner-radius key

- **Statement:** `ToolId` has the variants `EllipticalMarquee`, `PolygonalLasso` and `Text` at the declaration indices 24, 25 and 26 with the serial names `elliptical_marquee`, `polygonal_lasso` and `text`; the default keys of §6 for them and for the tools whose keys `data/gui.xml` names are bound; and `C` held during a drag of Rectangle, FilledRectangle or RectangularMarquee sets the corner radius by the rule of §5.3.
- **Priority:** must

#### AC-PXL-837.1 — Indices and serial names

- **Criterion:** The array of `ToolId` variants in declaration order has 29 entries; entries 24, 25, 26, 27 and 28 are `EllipticalMarquee`, `PolygonalLasso`, `Text`, `Brush` and `SelectByColor`; the serial name of each is its snake-case name; and the decoding of each of the 29 serial names returns its variant, while `tool.select` of the name `ellipse_marquee` returns err:tool.unknown. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(tool.ids()) == 29
                   and array.at(tool.ids(), 24) == EllipticalMarquee()
                   and array.at(tool.ids(), 25) == PolygonalLasso()
                   and array.at(tool.ids(), 26) == Text()
                   and array.at(tool.ids(), 27) == Brush()
                   and array.at(tool.ids(), 28) == SelectByColor()
                   and tool.name(Brush()) == "brush"
                   and tool.name(SelectByColor()) == "select_by_color"
                   and tool.name(EllipticalMarquee()) == "elliptical_marquee"
                   and tool.name(PolygonalLasso()) == "polygonal_lasso"
                   and tool.name(Text()) == "text"
                   and tool.decode_name("ellipse_marquee") == Err("tool.unknown"))
    & all(T, tool_id,
        holds(tool.decode_name(tool.name(T)) == Ok(T))).
evidence := [concrete, exhaustive].
```

#### AC-PXL-837.2 — Keys of the added and re-keyed tools

- **Criterion:** In the default keymap `Shift+M` selects EllipticalMarquee, `Q` Lasso, `Shift+Q` PolygonalLasso, `W` MagicWand, `T` Text, `Shift+B` Spray, `G` PaintBucket, `Shift+G` Gradient and `R` Blur, and a second press of `R` selects Jumble; each of these chords occurs once in the Global context of `shortcuts/index.md` §5. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(keymap.tool_for_key(keymap.default_keymap(), "Shift+M") == EllipticalMarquee()
                   and keymap.tool_for_key(keymap.default_keymap(), "Q") == Lasso()
                   and keymap.tool_for_key(keymap.default_keymap(), "Shift+Q") == PolygonalLasso()
                   and keymap.tool_for_key(keymap.default_keymap(), "W") == MagicWand()
                   and keymap.tool_for_key(keymap.default_keymap(), "T") == Text()
                   and keymap.tool_for_key(keymap.default_keymap(), "Shift+B") == Spray()
                   and keymap.tool_for_key(keymap.default_keymap(), "G") == PaintBucket()
                   and keymap.tool_for_key(keymap.default_keymap(), "Shift+G") == Gradient()
                   and keymap.tool_for_key(keymap.default_keymap(), "R") == Blur()
                   and keymap.tool_for_key_second_press(keymap.default_keymap(), "R") == Jumble()).
evidence := concrete.
```

#### AC-PXL-837.3 — Corner radius while `C` is held

- **Criterion:** A drag of the Rectangle tool on a 64 × 32 sprite with the field `corner_radius` at 2, in which `C` goes down when the pointer is at x = 10 and the pointer then moves to x = 17.6 and the button is released, sends `cmd:tool.set_settings` with `corner_radius` 9 (`2 + floor(17.6 - 10)`) and then one `cmd:draw.stroke` whose settings snapshot has `corner_radius` 9; moving the pointer left of the `C` press by 5 pixels with the field at 2 gives 0 (never negative); an Escape during the drag leaves the field at 2 and sends no command; the same drag on a tool other than the three of §5.3 changes nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Rectangle tool selected, corner_radius field 2")].
do := [pointer_press(cell(4, 4)), key_down("C", pointer_at(10, 6)), pointer_move(17.6, 20), pointer_release(17.6, 20)].
expect := [commands_sent == ["cmd:tool.set_settings", "cmd:draw.stroke"], corner_radius_in_set_settings == 9, corner_radius_in_stroke_settings == 9].
```

#### AC-PXL-837.4 — Live corner radius formula while C is held

- **Criterion:** While `C` is held during the drag of Rectangle, FilledRectangle or RectangularMarquee, the live corner radius equals `max(0, r_c + floor(x - x_c))` at every sample, with `x_c` the canvas x when `C` went down, `r_c` the radius then and `x` the canvas x now. Fails when the live radius at any sample differs from that expression.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Rectangle selected, corner_radius field 2"), fixture("FilledRectangle selected, corner_radius field 2"), fixture("RectangularMarquee selected, corner_radius field 2")].
do := [pointer_press(any_cell), key_down("C", pointer_at(10, 6)), pointer_move(17.6, 20), pointer_move(13.2, 20), pointer_move(5, 20)].
expect := [live_radius_per_sample == [max(0, 2 + floor(17.6 - 10)), max(0, 2 + floor(13.2 - 10)), max(0, 2 + floor(5 - 10))]].
```

#### AC-PXL-837.5 — The preview shows the live corner radius

- **Criterion:** While `C` is held during a Rectangle, FilledRectangle or RectangularMarquee drag, the preview shows the live corner radius at every sample. Fails when the preview's corner radius differs from the live radius at any sample.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Rectangle selected, corner_radius field 2")].
do := [pointer_press(any_cell), key_down("C", pointer_at(10, 6)), pointer_move(17.6, 20)].
expect := [preview_corner_radius == live_radius, preview_corner_radius_during_drag == live_radius_during_drag].
```

### REQ-PXL-041 — Gesture states of each tool

- **Statement:** Each tool's gesture follows the states and transitions of §4A; a cancelled gesture issues no command; the command is sent at the transition named in §4A.
- **Priority:** must

#### AC-PXL-041.1 — Single-drag cancellation

- **Criterion:** For 1,000 random single-drag gestures, Escape or a tool-switch request during the drag issues no command and leaves the document hash unchanged; a release issues exactly one `cmd:draw.stroke` (or one `draw.` command for the shape fills). Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.single_drag_gesture())].
do := [escape_or_tool_switch_request_during_drag(), release()].
expect := [issued_on_escape_or_switch == 0, document_hash_after == document_hash_before, issued_count_on_release("draw.") == 1, mismatches == 0].
```

#### AC-PXL-041.2 — Curve and polygon transitions

- **Criterion:** For 1,000 random Curve gestures, the payload has 2, 3 or 4 points as §4A.2 defines after each press and Enter, and a fifth point is ignored. For 1,000 random Polygon gestures, a press within 2 pixels of `v0` with at least 3 vertices closes the polygon with `closed = true`, Enter opens it with `closed = false`, and the 10,001st vertex is refused with err:draw.too_many_points. Zero violations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.curve_gesture()), generated(1000, pxl.polygon_gesture())].
do := [press_and_enter(), press_fifth_point(), press_within_2px_of_v0(), enter(), press_10001st_vertex()].
expect := [curve_points_after_each_step == as_4A_2, curve_fifth_point_ignored, polygon_closed(at_least_3_vertices, within_2px) == true, polygon_closed(enter) == false, polygon_vertex_10001 == Err("draw.too_many_points"), mismatches == 0].
```

#### AC-PXL-041.3 — Paint bucket and gradient press mapping

- **Criterion:** For 1,000 random presses, the Paint Bucket's `FillInput.colour` equals the foreground for Primary and the background for Secondary; the Gradient's `start_colour` and `end_colour` follow the §4A.4 table; a press outside the canvas sends no paint bucket command (Tiled Mode off; with the mode on, the press over a copy sends it, AC-PXL-875.1). Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, pxl.bucket_and_gradient_press())].
do := [press(Primary), press(Secondary), press_outside_canvas()].
expect := [bucket_colour(Primary) == foreground, bucket_colour(Secondary) == background, gradient_colours == table_4A_4, issued_count_on_press_outside_canvas("cmd:draw.fill") == 0, mismatches == 0].
```

#### AC-PXL-041.4 — The press fixes the stroke snapshots

- **Criterion:** At the press of a stroke tool, its `button`, seed, symmetry and settings snapshots are fixed, so a change of symmetry or settings during the drag does not change the payload. Fails when the payload's button, symmetry or settings differ from their values at the press.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Pencil selected, button Primary, symmetry on")].
do := [pointer_press(any_cell), change_symmetry(), change_settings(), pointer_move(any_point), pointer_release(any_point)].
expect := [payload_button == Primary(), payload_symmetry == symmetry_at_press, payload_settings == settings_at_press].
```

#### AC-PXL-041.5 — One sample appended per move of a freehand drag

- **Criterion:** For every freehand drag, the number of samples appended after the press equals the number of move events. Fails when a move event appends zero or more than one sample, or the appended count differs from the move count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_freehand_drag_case,
        holds(array.len(appended_samples(G)) == move_events(G))).
evidence := universal.
```

#### AC-PXL-041.6 — Contour release closes the freehand path

- **Criterion:** On release a Contour freehand path is closed, and the rendered output equals the closed-path reference of shapes.md section 3.5 at every pixel. Fails when the rendered output differs from the reference at any pixel.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("Contour selected, freehand path drawn and released")].
do := [pointer_press(start_cell), pointer_move(any_path_point), pointer_release(start_cell)].
golden := reference("shapes.md section 3.5, closed freehand path").
tolerance := exact.
expect := [path_closed_on_release == true].
```

#### AC-PXL-041.7 — Curve second point follows the pointer

- **Criterion:** During a Curve drag the second point equals the pointer position after each move. Fails when the second point after a move differs from the pointer position of that move.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Curve selected")].
do := [pointer_press(p0), pointer_move(p1), pointer_move(p2)].
expect := [second_point_after_each_move == [p1, p2]].
```

#### AC-PXL-041.8 — Curve release gives a straight preview and Placing

- **Criterion:** A Curve drag released after the press gives the points [p0, p1], shows a straight line preview, and enters Placing. Fails when the points after release are not [p0, p1], the preview is not a straight line, or the state is not Placing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Curve selected")].
do := [pointer_press(p0), pointer_move(p1), pointer_release(p1)].
expect := [points_after_release == [p0, p1], preview_kind == "straight_line", state_after_release == Placing()].
```

#### AC-PXL-041.9 — Placing drag moves the new point until release

- **Criterion:** In Placing, a press with a drag adds a point that follows the drag until release. Fails when the new point after a drag move differs from the pointer, or its position at release differs from the last drag position.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Curve in Placing state with two points")].
do := [pointer_press(p2), pointer_move(p3), pointer_move(p4), pointer_release(p4)].
expect := [new_point_after_each_move == [p3, p4], new_point_at_release == p4].
```

#### AC-PXL-041.10 — Escape in Placing cancels the Curve

- **Criterion:** Escape in Placing sends no command and returns the Curve tool to Idle. Fails when any command is sent on Escape, or the state after Escape is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Curve in Placing state")].
do := [key("Escape")].
expect := [commands_sent_on_escape == 0, state_after_escape == Idle()].
```

#### AC-PXL-041.11 — Tool switch request in Placing cancels the Curve

- **Criterion:** A tool switch request in Placing sends no command and returns the Curve tool to Idle. Fails when any command is sent on the switch request, or the state afterwards is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Curve in Placing state")].
do := [tool_switch_request("Pencil")].
expect := [commands_sent_on_switch == 0, state_after_switch == Idle()].
```

#### AC-PXL-041.12 — Polygon press starts Placing with v0

- **Criterion:** A press with the Polygon tool in Idle starts Placing with the vertex list [v0]. Fails when the vertex list after the first press is not [v0], or the state is not Placing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Polygon selected")].
do := [pointer_press(v0_cell)].
expect := [vertices_after_press == [v0], state_after_press == Placing()].
```

#### AC-PXL-041.13 — Escape in Polygon Placing cancels the polygon

- **Criterion:** Escape in Polygon Placing sends no command and returns the tool to Idle. Fails when any command is sent on Escape, or the state afterwards is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Polygon in Placing state with vertices v0 and v1")].
do := [key("Escape")].
expect := [commands_sent_on_escape == 0, state_after_escape == Idle()].
```

#### AC-PXL-041.14 — Tool switch request in Polygon Placing cancels the polygon

- **Criterion:** A tool switch request in Polygon Placing sends no command and returns the tool to Idle. Fails when any command is sent on the switch request, or the state afterwards is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Polygon in Placing state with vertices v0 and v1")].
do := [tool_switch_request("Pencil")].
expect := [commands_sent_on_switch == 0, state_after_switch == Idle()].
```

#### AC-PXL-041.15 — Paint Bucket seed is the press cell

- **Criterion:** A Paint Bucket press uses the press cell as the seed cell of the fill. Fails when the fill's seed cell is any cell other than the press cell.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Paint Bucket selected")].
do := [pointer_press(press_cell, Primary())].
expect := [fill_seed_cell == press_cell].
```

#### AC-PXL-041.16 — Paint Bucket command is sent at the press

- **Criterion:** A Paint Bucket press sends its command at the press, and no command is added at release. Fails when no fill command is sent at the press, or a fill command is added at release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Paint Bucket selected")].
do := [pointer_press(any_cell, Primary()), pointer_release(any_cell)].
expect := [commands_after_press == 1, commands_added_at_release == 0].
```

#### AC-PXL-041.17 — Gradient release sends draw.gradient with start and end

- **Criterion:** A Gradient release sends one `cmd:draw.gradient` carrying the start and the end point of the drag. Fails when the release sends a command other than `cmd:draw.gradient`, or its `start` and `end` differ from the press point and the release point.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Gradient selected")].
do := [pointer_press(start_cell, Primary()), pointer_move(end_cell), pointer_release(end_cell)].
expect := [command_on_release == "draw.gradient", gradient_start == start_cell, gradient_end == end_cell].
```

#### AC-PXL-041.18 — Gradient released outside the canvas still sends the command

- **Criterion:** A Gradient released outside the canvas still sends `cmd:draw.gradient`, and the points outside the canvas are not written. Fails when that release sends no `cmd:draw.gradient`, or any cell outside the canvas is written.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Gradient selected")].
do := [pointer_press(inside_cell, Primary()), pointer_move(outside_point), pointer_release(outside_point)].
expect := [draw_gradient_commands_sent == 1, outside_cells_written == 0].
```

#### AC-PXL-041.19 — Ctrl on Paint Bucket or Gradient starts the temporary Move

- **Criterion:** A press with Ctrl held on Paint Bucket or Gradient starts the temporary Move and sends no fill and no gradient command. Fails when the tool during the press is not Move, or a `cmd:draw.fill` or `cmd:draw.gradient` is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Paint Bucket selected"), fixture("Gradient selected")].
do := [key_down("Ctrl"), pointer_press(any_cell, Primary()), pointer_release(any_cell)].
expect := [tool_during_press == Move(), fill_commands_sent == 0, gradient_commands_sent == 0].
```

#### AC-PXL-041.20 — Ctrl during a Gradient drag draws from the centre

- **Criterion:** Ctrl pressed after the press during a Gradient drag makes the gradient draw from the centre, so the centre of the gradient is the press point. Fails when the gradient's centre is not the press point after Ctrl is pressed during the drag.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Gradient selected")].
do := [pointer_press(press_cell, Primary()), key_down("Ctrl"), pointer_move(any_point), pointer_release(any_point)].
expect := [gradient_centre == press_cell].
```

#### AC-PXL-041.21 — Selection tool gestures send no draw command

- **Criterion:** A gesture of RectangularMarquee, EllipticalMarquee, Lasso or PolygonalLasso sends no `cmd:draw.*` command. Fails when any `cmd:draw.` command is sent during or at the end of the gesture.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_selection_tool(RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso)].
do := [pointer_press(any_cell), pointer_move(any_point), pointer_release(any_point)].
expect := [draw_commands_sent == 0].
```

#### AC-PXL-041.22 — Selection tools send one mask command at release or close

- **Criterion:** Each of the four selection tools RectangularMarquee, EllipticalMarquee, Lasso and PolygonalLasso sends exactly one `cmd:mask.*` command at its release or close, and none before it. Fails when a selection gesture sends zero or more than one `cmd:mask.*` command at its release or close, or any `cmd:mask.*` command before it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_for_each_selection_tool(RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso)].
do := [pointer_press(any_cell), pointer_move(any_point), pointer_release(any_point)].
expect := [mask_commands_at_release_or_close == 1, mask_commands_before_release_or_close == 0].
```

#### AC-PXL-041.23 — Polygon refuses the 10,001st vertex with no command

- **Criterion:** In Polygon Placing with 10,000 vertices, a press at a new point is refused with `Err("draw.too_many_points")` and sends no command. Fails when the refusal code differs, or any command is sent by that press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Polygon in Placing state with 10,000 vertices")].
do := [pointer_press(new_point)].
expect := [result_code == "draw.too_many_points", commands_sent == 0].
```

#### AC-PXL-041.24 — Gradient drag draws a live preview line

- **Criterion:** During a Gradient drag pressed at cell (10, 4) with the pointer moved to cell (30, 20), the UI draws a live preview line whose start is cell (10, 4) and whose end is cell (30, 20). Fails when no preview line is drawn, or its start or its end differs from the press cell or the pointer cell.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Gradient tool selected, foreground (255, 0, 0, 255), background (0, 0, 255, 255)")].
do := [pointer_press(cell(10, 4)), pointer_move(cell(30, 20))].
expect := [preview_line_drawn == true, preview_line_start == cell(10, 4), preview_line_end == cell(30, 20)].
```

### REQ-PXL-1480 — Shortcut configuration selects the bound tool

- **Statement:** A binding changed in the shortcut configuration of part D selects the tool it is bound to.
- **Priority:** must

#### AC-PXL-1480.1 — A rebound shortcut selects its tool

- **Criterion:** After the Pencil's key is rebound from `B` to `J` in the shortcut configuration of part D, pressing `J` selects the Pencil. Fails when pressing `J` selects any other tool, or leaves the active tool unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [shortcut_configuration(default), fixture("Eyedropper selected")].
do := [rebind_shortcut("Pencil", "J"), key("J")].
expect := [active_tool_after_key == Pencil(), configuration_binding_for_pencil == "J"].
```

## 9. Testing requirements

### TEST-PXL-062 — Verification of AC-PXL-020.1

- **Verifies:** AC-PXL-020.1
- **Method:** property test against `qry:color.sample`.

### TEST-PXL-063 — Verification of AC-PXL-021.1

- **Verifies:** AC-PXL-021.1, AC-PXL-021.5, AC-PXL-021.6, AC-PXL-021.7
- **Method:** property test on document hashes.

### TEST-PXL-064 — Verification of AC-PXL-022.1

- **Verifies:** AC-PXL-022.1
- **Method:** unit test on the command log.

### TEST-PXL-065 — Verification of AC-PXL-030.1, AC-PXL-030.3, AC-PXL-030.4

- **Verifies:** AC-PXL-030.1, AC-PXL-030.3, AC-PXL-030.4
- **Method:** property test; trackpad mapping checked on recorded gesture traces.

### TEST-PXL-066 — Verification of AC-PXL-030.2, AC-PXL-041.2

- **Verifies:** AC-PXL-030.2, AC-PXL-041.2
- **Method:** unit test of the point limit; ui-interaction scripts for the curve and polygon gestures.

### TEST-PXL-067 — Verification of AC-PXL-031.1

- **Verifies:** AC-PXL-031.1
- **Method:** property test.

### TEST-PXL-068 — Verification of AC-PXL-032.1, AC-PXL-032.2, AC-PXL-032.3, AC-PXL-032.4, AC-PXL-032.5, AC-PXL-041.1, AC-PXL-041.3

- **Verifies:** AC-PXL-032.1, AC-PXL-032.2, AC-PXL-032.3, AC-PXL-032.4, AC-PXL-032.5, AC-PXL-041.1, AC-PXL-041.3, AC-PXL-041.24
- **Method:** ui-interaction test with scripted input; unit test of the restore command.

### TEST-PXL-069 — Verification of AC-PXL-033.1

- **Verifies:** AC-PXL-033.1
- **Method:** property test.

### TEST-PXL-070 — Verification of AC-PXL-034.1, AC-PXL-034.2

- **Verifies:** AC-PXL-034.1, AC-PXL-034.2
- **Method:** unit test against the keymap; static comparison of the §6 table with the `ToolId` registry and the toolbar.


### TEST-PXL-837 — Verification of AC-PXL-837.1, AC-PXL-837.2, AC-PXL-837.3

- **Verifies:** AC-PXL-837.1, AC-PXL-837.2, AC-PXL-837.3
- **Method:** unit tests of the registry order and of the default keymap; UI interaction script for the corner-radius key.

### TEST-PXL-1480 — Verification of AC-PXL-1480.1

- **Verifies:** AC-PXL-1480.1
- **Method:** integration

### TEST-PXL-1481 — Verification of the Eyedropper criteria

- **Verifies:** AC-PXL-020.2, AC-PXL-020.3, AC-PXL-020.4, AC-PXL-020.5, AC-PXL-020.6, AC-PXL-020.7, AC-PXL-020.8, AC-PXL-020.9, AC-PXL-020.10, AC-PXL-020.11
- **Method:** ui-interaction, integration

### TEST-PXL-1482 — Verification of the Hand and Zoom criteria

- **Verifies:** AC-PXL-021.2, AC-PXL-021.3, AC-PXL-021.4
- **Method:** property, integration

### TEST-PXL-1483 — Verification of the Move tool criteria

- **Verifies:** AC-PXL-022.2, AC-PXL-022.3, AC-PXL-022.4
- **Method:** integration, ui-interaction

### TEST-PXL-1484 — Verification of the stylus and pointer criteria

- **Verifies:** AC-PXL-030.5, AC-PXL-030.6, AC-PXL-030.7, AC-PXL-030.8, AC-PXL-030.9, AC-PXL-030.10, AC-PXL-030.11, AC-PXL-030.12, AC-PXL-030.13, AC-PXL-030.14, AC-PXL-030.15, AC-PXL-030.16, AC-PXL-030.17, AC-PXL-030.18, AC-PXL-030.19, AC-PXL-030.20
- **Method:** property, integration, replay

### TEST-PXL-1485 — Verification of the modifier criteria

- **Verifies:** AC-PXL-032.6, AC-PXL-032.7, AC-PXL-032.8, AC-PXL-032.9, AC-PXL-032.10, AC-PXL-032.11, AC-PXL-032.12, AC-PXL-032.13, AC-PXL-032.14, AC-PXL-032.15, AC-PXL-032.16, AC-PXL-032.17, AC-PXL-032.18
- **Method:** ui-interaction, integration

### TEST-PXL-1486 — Verification of the shape constraint criteria

- **Verifies:** AC-PXL-033.2, AC-PXL-033.3, AC-PXL-033.4, AC-PXL-033.5, AC-PXL-033.7, AC-PXL-033.8
- **Method:** ui-interaction, property

### TEST-PXL-1487 — Verification of the gesture state criteria

- **Verifies:** AC-PXL-041.4, AC-PXL-041.5, AC-PXL-041.6, AC-PXL-041.7, AC-PXL-041.8, AC-PXL-041.9, AC-PXL-041.10, AC-PXL-041.11, AC-PXL-041.12, AC-PXL-041.13, AC-PXL-041.14, AC-PXL-041.15, AC-PXL-041.16, AC-PXL-041.17, AC-PXL-041.18, AC-PXL-041.19, AC-PXL-041.20, AC-PXL-041.21, AC-PXL-041.22, AC-PXL-041.23
- **Method:** ui-interaction, property, golden-image

### TEST-PXL-1488 — Verification of the corner-radius criteria

- **Verifies:** AC-PXL-837.4, AC-PXL-837.5
- **Method:** ui-interaction

## 10. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlPointerPressCase

- **Owner:** PXL

```rust
/// A pointer press of the Eyedropper on a pixel (AC-PXL-020.1).
pub struct PxlPointerPressCase {
    pub state: AppState,
    pub after_press: AppState,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub x: i32,
    pub y: i32,
    pub button: PointerButton,
}
```

### type:PxlSampleStreamCase

- **Owner:** PXL

```rust
/// A stream of raw pointer samples and the time of the press (AC-PXL-030.1).
pub struct PxlSampleStreamCase {
    pub press_time_us: u64,
    pub samples: Vec<PointerSample>,
}
```

### type:PxlPointLimitTrialCase

- **Owner:** PXL

```rust
/// A stream of 250,000 samples (AC-PXL-030.2).
pub struct PxlPointLimitTrialCase {
    pub samples: Vec<PointerSample>,
}
```

### type:PxlValidSampleStreamCase

- **Owner:** PXL

```rust
/// A stream of 2 to 5,000 valid samples (AC-PXL-030.3).
pub struct PxlValidSampleStreamCase {
    pub press_time_us: u64,
    pub samples: Vec<PointerSample>,
}
```

### type:PxlOutOfRangeStreamCase

- **Owner:** PXL

```rust
/// A stream with samples out of the coordinate range (AC-PXL-030.4).
pub struct PxlOutOfRangeStreamCase {
    pub press_time_us: u64,
    pub samples: Vec<PointerSample>,
}
```

### type:PxlTrackpadGestureCase

- **Owner:** PXL

```rust
/// A trackpad gesture (AC-PXL-030.4).
pub struct PxlTrackpadGestureCase {
    pub samples: Vec<PointerSample>,
}
```

### type:PxlShapeDragCase

- **Owner:** PXL

```rust
/// A shape drag with a modifier combination (AC-PXL-033.1).
pub struct PxlShapeDragCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub payload: StrokeInput,
}
```

### type:PxlToolKeyRow

- **Owner:** PXL

```rust
/// One row of the tool-key table of section 6 (AC-PXL-034.1).
pub struct PxlToolKeyRow {
    pub key: KeyCode,
    pub tool: ToolId,
}
```
