# Parity gaps: freehand and shape action modifiers

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-1040 to REQ-PXL-1048 and TEST-PXL-1040 to TEST-PXL-1048. Decisions: ADR-1245, ADR-1246 and ADR-1247.
These are boundary rules of the pointer (`tools/navigation-picking.md` section 5); they add no command and no core state. Every modifier decision ends in a payload that is already specified (`cmd:draw.stroke`, `cmd:mask.select_rect`, `cmd:mask.select_rounded_rect`, `cmd:mask.select_ellipse`, `cmd:mask.select_polygon`), so replay needs no key state (REQ-PXL-033).

Sources, read 2026-12-12. The pixel editor Keyboard Shortcuts page (https://www.pixel-editor.org/docs/keyboard-shortcuts/, Action Modifiers) lists, for the Freehand Tool, Straight Line from Last Point (Shift) and Angle Snap from Last Point (Ctrl) and, for the Shape Tool, Square Aspect (Shift), Draw From Center (Ctrl), Rotate Shape (Alt) and Move Origin (Space). The page states that the keys can be changed.
The Preferences page (https://www.pixel-editor.org/docs/preferences/, Editor tab) has the option "Preview straight line immediately on Pencil tool": the preview of the line appears as soon as Shift is pressed and not only after the button. The Drawing and Context Bar pages (https://www.pixel-editor.org/docs/drawing/, https://www.pixel-editor.org/docs/context-bar/) do not state the arithmetic of any modifier.
The arithmetic below is read from the pixel editor source repository (https://github.com/pixel-editor/pixel-editor, `data/gui.xml`, `data/pref.xml`, `src/app/tools/controllers.h`, `src/app/tools/intertwiners.h`, `src/app/tools/tool_loop_manager.cpp`, `src/app/ui/editor/editor.cpp`, `drawing_state.cpp`) and from the release notes (https://www.pixel-editor.org/release-notes/: the stabilizer is disabled while a straight line is previewed; a straight line with Shift on Tiled mode is fixed; the rectangular marquee is rotated by Alt and a regression where Alt+Shift rotated it was fixed). Where the source and the pages differ, a statement below says which it follows. pixel editor works on integer pixel positions; Eidovra's pointer is continuous, and section 2 states how the two meet.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1040 | Straight line from the last point with the freehand paint tools |
| Requirement | REQ-PXL-1041 | The angle snap rule shared by Line, Gradient and the freehand straight line |
| Requirement | REQ-PXL-1042 | The last drawing point of a document |
| Requirement | REQ-PXL-1043 | Preview of the straight line, and its preference |
| Requirement | REQ-PXL-1044 | Square Aspect and Draw From Center on the two-point tools |
| Requirement | REQ-PXL-1045 | Rotate Shape |
| Requirement | REQ-PXL-1046 | Move Origin |
| Requirement | REQ-PXL-1047 | The press resolution table of the non-selection tools and the consumed-modifier rule |
| Requirement | REQ-PXL-1048 | The rectangular and elliptical marquee under the shape modifiers, including the rotated marquee |
| Type | type:CellPoint, type:TwoPointGesture | the gesture state of section 4 |

## 2. Cells, and when a payload carries cell centres

The two-point gesture of section 4 runs on integer cells, as the pixel editor's does: a pointer position `p` is the cell `(floor p.x, floor p.y)`. A gesture has a flag `modified`, which is false at the press and becomes true at the first sample at which any modifier of this file is effective (section 5.3). When `modified` is false at the release the payload carries the continuous positions of the press and of the last sample, exactly as before this file (so every existing golden is unchanged). When it is true the payload carries `(cx + 0.5, cy + 0.5)` for each cell point `(cx, cy)` of the gesture. The cell of a centre is the cell itself, so the shape tools of `tools/shapes.md` section 2 see the same cells that pixel editor draws.

## 3. Which tools have which modifier (decision table)

The tool classes: **F** freehand paint tools (Pencil, Eraser, Spray, Contour, Blur, Jumble: the pixel editor's tools whose controller is freehand and whose ink paints); **L** Line; **R** Rectangle, FilledRectangle, Ellipse, FilledEllipse; **G** Gradient; **S** RectangularMarquee and EllipticalMarquee; **T** Slice and Text (box tools); **C** Curve; **P** Polygon and PolygonalLasso; **O** every other tool (Paint Bucket, Magic Wand, Lasso, Eyedropper, Hand, Zoom, Move), which reads none of the modifiers of this file.

**Table 3.1 Press phase.** Held at the press, in the order of the rows; the first row that matches decides. `HasLast` is true when the document has a last drawing point (section 7). The selection tools are decided first by the exact-chord rule of `selection/drop-and-modifiers.md` section 5 and never reach this table.

| # | Held at the press | Tool class | Meaning | Source |
|---|---|---|---|---|
| 1 | `Space` (with anything) | every tool | temporary Hand | `navigation-picking.md` section 5.2 |
| 2 | `Alt` (alone or with anything but Space) | every tool that is not a selection tool | temporary Eyedropper | section 5.2 |
| 3 | exactly `Ctrl`, Move tool, press inside the mask | Move | `CopyTranslate` | `selection/drop-and-modifiers.md` section 5 |
| 4 | `Shift` and `Ctrl` | F, with `HasLast` | straight line from the last point with angle snap (`StraightLine(snap = true)`, REQ-PXL-1040) | pixel editor: Straight Line from Last Point and Angle Snap from Last Point |
| 5 | `Shift` | F, with `HasLast` | straight line from the last point (`StraightLine(snap = false)`) | pixel editor: Straight Line from Last Point |
| 6 | `Shift`, with or without `Ctrl` | F, without `HasLast` | `Plain` (an ordinary stroke; a chord with Shift is never a tool switch) | Eidovra decision, the rule of ADR-1194 that a chord with Shift is never a switch |
| 7 | `Ctrl` | R | `Plain`, and `Ctrl` is read as Draw From Center during the drag (the press is never a switch) | `navigation-picking.md` section 5.2 |
| 8 | `Ctrl` | every other tool except Move | temporary Move | section 5.2 |
| 9 | anything else | every tool | `Plain` | |

`Shift` alone, on every tool that is not in class F, has no press meaning: it is the constraint of the drag (Table 3.2). `Alt` and `Space` at the press are consumed (section 5.3).

**Table 3.2 Drag phase.** Read on every sample from the modifiers that are effective (section 5.3) at that sample. A blank cell means the modifier has no meaning for the class.

| Modifier | F | L | R | S | G | T | C (first drag) | P |
|---|---|---|---|---|---|---|---|---|
| `Shift` | | angle snap (section 6) | Square Aspect (section 4) | Square Aspect | angle snap | Square Aspect | | |
| `Ctrl` | | Draw From Center | Draw From Center | Draw From Center | Draw From Center | Draw From Center | | |
| `Alt` | | | Rotate Shape (section 4) | Rotate Shape | | | | |
| `Space` | | Move Origin | Move Origin | Move Origin | Move Origin | Move Origin | Move Origin | Move Origin |
| `C` | | | corner radius (Rectangle and FilledRectangle only, ADR-1183) | corner radius (RectangularMarquee only) | | | | |

Class F has no drag-phase modifier: its straight line is decided at the press. `Alt` on L and G has no effect, because their controllers snap by angle and take no shape angle (the pixel editor controller does the same). `Alt` on T has no effect because the Slice and Text boxes take no angle. A blank cell is a modifier with no effect and never an error.

## 4. The two-point gesture

Tools of classes L, R, G, S and T share one gesture. Its state is `TwoPointGesture`; the step function `gesture.step` is the rule, and it follows the pixel editor's two-points controller (`controllers.h`) with these Eidovra decisions: the payload carries cell centres (section 2); the starting angle of the live rotation comes from the option `shape_rotation` (below); and the corner-radius step of ADR-1183 stays where pixel editor has it, between the origin step and the rotation step.

### type:CellPoint

- **Owner:** PXL

```rust
pub struct CellPoint { pub x: i64, pub y: i64 }   // an integer cell of the raster
```

### type:TwoPointGesture

- **Owner:** PXL

```rust
pub struct TwoPointGesture {
    pub first: CellPoint,    // the press cell, moved by Move Origin
    pub centre: CellPoint,   // the pivot of Rotate Shape; the press cell until Alt is used
    pub p0: CellPoint,       // first corner of the shape
    pub p1: CellPoint,       // second corner of the shape
    pub last: CellPoint,     // the cell of the previous sample, for Move Origin
    pub angle: f64,          // radians; 0.0 until Rotate Shape is used; the live rotation when |angle| > 0.001
    pub modified: bool,      // section 2
}
```

The steps of one sample, in order; the first that applies ends the step, and every branch sets `last` to the pointer cell:

1. **Move Origin** (`Space` effective). `d = P - last`; `first`, `centre`, `p0` and `p1` all move by `d`. The shape keeps its size and its position relative to the pointer (REQ-PXL-1046).
2. **Corner radius** (`C` effective on Rectangle, FilledRectangle and RectangularMarquee): the rule of `tools/navigation-picking.md` section 5.3 (ADR-1183), no corner changes.
3. **Rotate Shape** (`Alt` effective, tool in R or S). The pivot is `first` when `Ctrl` is effective and otherwise the midpoint of `p0` and `p1` (integer division truncating toward zero). `angle = atan2(P.y - pivot.y, P.x - pivot.x)`; `centre` takes the pivot; the corners do not change (REQ-PXL-1045).
4. **Size.** `p0 = first`, `p1 = P`. With `Shift` effective: on L and G `p1` is the angle snap of section 6; on every other class `p1 = first + (sgn(dx) * m, sgn(dy) * m)` with `m = min(|dx|, |dy|)` (Square Aspect; the smaller extent, which is the pixel editor's rule: the earlier Eidovra rule took the larger). Then, when `|angle| > 0.001`, the shape is symmetric about `centre`: with `r = p1 - centre`, `p0 = centre - r` and `p1 = centre + r`. Otherwise, with `Ctrl` effective, the shape is symmetric about `first`: with `r = p1 - first`, `p0 = first - r` (plus 1 on the odd side for the two snapped angles of section 6, as pixel editor does) and `p1 = first + r`.

```noema gesture.snap
def gesture.sgn :: int -> int.
gesture.sgn(V) := ( V < 0 -> 0 - 1 ; ( V > 0 -> 1 ; 0 ) ).

def gesture.imin :: int -> int -> int.
gesture.imin(A, B) := ( A < B -> A ; B ).

def gesture.imax :: int -> int -> int.
gesture.imax(A, B) := ( A > B -> A ; B ).

def gesture.angle_deg :: int -> int -> f64.
gesture.angle_deg(Dx, Dy) :=
    ( Dx == 0 -> 90.0
    ; 180.0 * math.atan(f64.of_int(abs(Dy)) / f64.of_int(abs(Dx))) / math.pi ).

def gesture.snap_point :: cell_point -> cell_point -> cell_point.
gesture.snap_point(F, P) :=
    Dx is x(P) - x(F),
    Dy is y(P) - y(F),
    Lo is gesture.imin(abs(Dx), abs(Dy)),
    Hi is gesture.imax(abs(Dx), abs(Dy)),
    A is gesture.angle_deg(Dx, Dy),
    ( A < 18.0 -> CellPoint(x(P), y(F))
    ; A < 36.0 -> CellPoint(x(F) + gesture.sgn(Dx) * Hi, y(F) + gesture.sgn(Dy) * (Hi / 2))
    ; A < 54.0 -> CellPoint(x(F) + gesture.sgn(Dx) * Lo, y(F) + gesture.sgn(Dy) * Lo)
    ; A < 72.0 -> CellPoint(x(F) + gesture.sgn(Dx) * (Hi / 2), y(F) + gesture.sgn(Dy) * Hi)
    ; CellPoint(x(F), y(P)) ).

def gesture.iso_snapped :: cell_point -> cell_point -> bool.
gesture.iso_snapped(F, P) :=
    Dx is x(P) - x(F),
    Dy is y(P) - y(F),
    A is gesture.angle_deg(Dx, Dy),
    ( A >= 18.0 and A < 36.0 ) or ( A >= 54.0 and A < 72.0 ).

def gesture.square_point :: tool_id -> cell_point -> cell_point -> cell_point.
gesture.square_point(T, F, P) :=
    Dx is x(P) - x(F),
    Dy is y(P) - y(F),
    Lo is gesture.imin(abs(Dx), abs(Dy)),
    ( T == Line() or T == Gradient() -> gesture.snap_point(F, P)
    ; CellPoint(x(F) + gesture.sgn(Dx) * Lo, y(F) + gesture.sgn(Dy) * Lo) ).
```

```noema gesture.two_points
def gesture.snaps_by_angle :: tool_id -> bool.
gesture.snaps_by_angle(T) := ( T == Line() or T == Gradient() ).

def gesture.rotates :: tool_id -> bool.
gesture.rotates(T) :=
    ( T == Rectangle() or T == FilledRectangle() or T == Ellipse() or T == FilledEllipse()
      or T == RectangularMarquee() or T == EllipticalMarquee() ).

def gesture.has_angle :: f64 -> bool.
gesture.has_angle(A) := f64.abs(A) > 0.001.

def gesture.press :: cell_point -> two_point_gesture.
gesture.press(P) := TwoPointGesture(P, P, P, P, P, 0.0, false).

def gesture.moved :: two_point_gesture -> cell_point -> two_point_gesture.
gesture.moved(S, P) :=
    Dx is x(P) - x(last(S)),
    Dy is y(P) - y(last(S)),
    TwoPointGesture(CellPoint(x(first(S)) + Dx, y(first(S)) + Dy),
                    CellPoint(x(centre(S)) + Dx, y(centre(S)) + Dy),
                    CellPoint(x(p0(S)) + Dx, y(p0(S)) + Dy),
                    CellPoint(x(p1(S)) + Dx, y(p1(S)) + Dy),
                    P, angle(S), true).

def gesture.pivot :: two_point_gesture -> bool -> cell_point.
gesture.pivot(S, FromCentre) :=
    ( FromCentre -> first(S)
    ; CellPoint((x(p0(S)) + x(p1(S))) / 2, (y(p0(S)) + y(p1(S))) / 2) ).

def gesture.rotated :: two_point_gesture -> bool -> cell_point -> two_point_gesture.
gesture.rotated(S, FromCentre, P) :=
    C is gesture.pivot(S, FromCentre),
    TwoPointGesture(first(S), C, p0(S), p1(S), P,
                    math.atan2(f64.of_int(y(P) - y(C)), f64.of_int(x(P) - x(C))), true).

def gesture.sized :: tool_id -> held_modifiers -> cell_point -> two_point_gesture -> two_point_gesture.
gesture.sized(T, H, P, S) :=
    F is first(S),
    End is ( shift(H) -> gesture.square_point(T, F, P) ; P ),
    Iso is ( shift(H) and gesture.snaps_by_angle(T) and gesture.iso_snapped(F, P) ),
    Rx is x(End) - x(F),
    Ry is y(End) - y(F),
    Cx is x(End) - x(centre(S)),
    Cy is y(End) - y(centre(S)),
    ( gesture.has_angle(angle(S)) ->
        TwoPointGesture(F, centre(S),
                        CellPoint(x(centre(S)) - Cx, y(centre(S)) - Cy),
                        CellPoint(x(centre(S)) + Cx, y(centre(S)) + Cy),
                        P, angle(S), modified(S) or shift(H) or ctrl(H))
    ; ctrl(H) ->
        TwoPointGesture(F, centre(S),
                        CellPoint(x(F) - Rx + ( Iso and abs(Rx) > abs(Ry) -> gesture.sgn(Rx) * (abs(Rx) rem 2) ; 0 ),
                                  y(F) - Ry + ( Iso and abs(Rx) < abs(Ry) -> gesture.sgn(Ry) * (abs(Ry) rem 2) ; 0 )),
                        CellPoint(x(F) + Rx, y(F) + Ry),
                        P, angle(S), true)
    ; TwoPointGesture(F, centre(S), F, End, P, angle(S), modified(S) or shift(H)) ).

def gesture.step :: tool_id -> held_modifiers -> cell_point -> two_point_gesture -> two_point_gesture.
gesture.step(T, H, P, S) :=
    ( space(H) -> gesture.moved(S, P)
    ; alt(H) and gesture.rotates(T) -> gesture.rotated(S, ctrl(H), P)
    ; gesture.sized(T, H, P, S) ).
```

**The angle of the shape.** At the release the payload `rotation` (R tools) is `angle` of the gesture when `|angle| > 0.001`, and `settings.shape_rotation` otherwise. The boundary writes the same value into `shape_rotation` of the settings snapshot of the payload, so `rotation == settings.shape_rotation` (`tools/stroke-model.md` section 2) holds; it sends no `cmd:tool.set_settings`, so the option does not change (the pixel editor's angle is per shape and returns to 0 at the next press; the persistent option field is Eidovra's addition and stays the starting angle when Rotate Shape was not used). `atan2` is the libm function (the float rule of `traceability/mechanical-forms.md` section 2); an angle in `(-pi, pi]` is within the range of `shape_rotation`.

## 5. Gestures and modifiers

### 5.1 Straight line from the last point (REQ-PXL-1040)

A press of a class-F tool whose Table 3.1 meaning is `StraightLine(snap)` builds the stroke samples as follows. `L` is the last drawing point of the document (section 7), as the cell centre `(Lx + 0.5, Ly + 0.5)`; `P` is the press cell.

- `snap = false`: the samples are `L` (phase `Down`), the press sample (phase `Move`, at the continuous press position), and then every later sample of the drag as an ordinary freehand sample. The stroke is one `cmd:draw.stroke`, so the segment and the freehand continuation are one undo step. The segment takes the pressure, tilt, eraser flag and `t_us` of the press sample (the sample added for `L` copies them), so the segment has constant attributes.
- `snap = true` (pixel editor continues with lines and does not switch to freehand while the angle-snap key is held at the press): the stroke is the segment from `L` to `E`, where `E` is `gesture.snap_point(L, pointer cell)` evaluated on every sample of the drag, as the cell centre. Only the final `E` is in the payload (two samples). The drag never appends freehand samples.
- The button of the press decides the colour as for every stroke: Primary the foreground colour, Secondary the background colour.
- The press of the other button during the preview of section 8 (before the press) starts the line with that button, cancelling the preview of the first (pixel editor does the same).
- Dynamics, ink, brush, symmetry, pixel-perfect and the target are those of the session at the press, as for any stroke; the segment goes through the same centre-path rule as any pair of consecutive samples (`tools/stroke-model.md` section 4, `ALG-BRESENHAM`). The boundary does not stabilise or smooth the samples of a gesture that starts as a straight line, with the Stabilizer on or off (`classic-gaps/stabilizer.md` section 3 rule 5, REQ-PXL-1102; pixel editor disables the stabilizer for the line preview of Shift).
- On Tiled Mode the segment is drawn to the pointer cell as the press reports it (the wrapped copies of `classic-gaps/tiled-drawing.md` section 4 apply to the stroke as to any other); pixel editor fixed a straight line on Tiled Mode in a release, and the rule here is that the segment is a stroke like any other.
- A stroke made with `StraightLine` sets the last drawing point to the last cell of the stroke (section 7), like any freehand stroke.

### 5.2 Shape gestures

Table 3.2 and section 4 define the gesture of L, R, G, S and T, and sections 3 and 4 of `tools/shapes.md` define the shapes; the modifiers change only the two corner points (and `rotation`) of the payload. Curve and Polygon take Move Origin only: for the Curve the first drag (the two end points) and then each control point as the gesture of `navigation-picking.md` section 4A.2 goes, Space held during any drag moves every point entered so far by the pointer delta (`MoveOriginCapability` of pixel editor); for Polygon, Space held moves every vertex entered so far, including the one that follows the pointer.

### 5.3 The consumed-modifier rule

A modifier that decided the press (Table 3.1 rows 1 to 6 and 8, and the combine chords of `selection/drop-and-modifiers.md` section 5) is **consumed**: it is not read as a drag modifier until it has been released and pressed again. The gesture keeps a set `consumed`; at the press it is the modifiers that the press meaning used (Space for the Hand; Alt for the Eyedropper; Shift, Alt and Ctrl for a combine chord; Shift and Ctrl for `StraightLine`; Ctrl for a temporary Move), and at every sample `consumed = consumed intersected with the modifiers held now`. The effective modifiers at a sample are the held ones minus `consumed`. Ctrl at the press of a R tool is not consumed (row 7), so it is effective from the first sample; `Shift` at the press of a non-class-F tool is not consumed either. This is the pixel editor's rule: a modifier used at the mouse press for a selection mode does not start the square aspect or the rotation until it is pressed again.

## 6. The angle snap rule (REQ-PXL-1041)

`gesture.snap_point(F, P)` of section 4 is the rule for Line (`Shift`), Gradient (`Shift`) and the freehand straight line (`Shift` and `Ctrl`). It reads the integer cell offsets `(dx, dy)` of `P` from `F` and the angle `a = 180 * atan(|dy| / |dx|) / pi` in degrees (`a = 90` when `dx = 0`), and gives:

| Angle `a` | Snapped cell | Direction |
|---|---|---|
| below 18 | `(P.x, F.y)` | horizontal |
| 18 to below 36 | `(F.x + sgn(dx) * Hi, F.y + sgn(dy) * (Hi div 2))` | slope 1 over 2 (26.565 degrees) |
| 36 to below 54 | `(F.x + sgn(dx) * Lo, F.y + sgn(dy) * Lo)` | 45 degrees |
| 54 to below 72 | `(F.x + sgn(dx) * (Hi div 2), F.y + sgn(dy) * Hi)` | slope 2 over 1 (63.435 degrees) |
| 72 and above | `(F.x, P.y)` | vertical |

with `Lo = min(|dx|, |dy|)`, `Hi = max(|dx|, |dy|)` and `sgn(0) = 0`. This replaces the Line rule of `tools/shapes.md` section 1.2 (a multiple of 45 degrees at any length), which pixel editor does not have; the five directions per quadrant (0, 26.565, 45, 63.435 and 90 degrees) are the pixel-art line slopes of the pixel editor's own source. The snapped point is a cell; the payload carries its centre (section 2).

## 7. The last drawing point (REQ-PXL-1042)

pixel editor keeps one last drawing point per document, set by every committed stroke of a freehand paint tool and undone with it. Eidovra keeps `last_drawing_point: Option<CellPoint>` per open document as viewport boundary state: it is not a field of the document, is not saved, is not part of any command payload and is not in the project store.

- Set: when the boundary sends a `cmd:draw.stroke` of class F (including a `StraightLine` stroke) and the command succeeds, the value becomes the cell of the last sample of the stroke. A shape tool, a fill, a selection command or a transform leaves it unchanged.
- History: the boundary remembers, for each class-F stroke it sent, the value before and the value after; `cmd:history.undo` of that entry sets the value to the one before, and `cmd:history.redo` to the one after, so the value always agrees with the document state. A history change by any other entry leaves it unchanged.
- Cleared: when the document is closed or reloaded, when the active sprite changes to another sprite of the document, and when the document's tiled mode changes (pixel editor shifts the point by the move of the main tile; the cleared value is the simple rule here, an Eidovra decision, since Eidovra does not move the main tile).
- Not available: with no value `HasLast` is false (Table 3.1 row 6).
- Agents: the value is a convenience of the pointer boundary. An agent draws a straight line with `draw.stroke` of two samples or with the Line tool, which the same commands express.

## 8. Preview of the straight line, and the preference (REQ-PXL-1043)

The preference `editor.preview_straight_line` (`classic/part-d-preferences.md` section 1.6) is on by default (the pixel editor's `data/pref.xml` sets `straight_line_preview` to true; the earlier Eidovra default was off). Its label is "Preview straight line immediately on Pencil tool". When it is on, with a class-F tool active, `HasLast` true, no button pressed and the pointer over the canvas, holding `Shift` shows the live preview: `qry:draw.preview` of the two samples `L` and the pointer cell (the snapped point when `Ctrl` is held with `Shift`), refreshed on every pointer move and every change of `Ctrl`. Releasing `Shift` removes the preview and sends nothing. When the preference is off nothing is previewed and the press behaves as in section 5.1. After the release of a straight-line stroke, with the preference on and `Shift` still held, the preview restarts from the new last point (so a chain of lines can be drawn by clicking with Shift held). The preview never changes the document (REQ-PXL-042).

## 9. Marquees under the shape modifiers (REQ-PXL-1048)

The RectangularMarquee and EllipticalMarquee gestures are the two-point gesture of section 4 with the effective modifiers of section 5.3. Their drag modifiers are therefore Shift for a square (or circle) selection, Ctrl for a selection drawn from the press cell, Space to move the origin, Alt to rotate (and `C` for the corner radius of the rectangular one). Because `Shift`, `Alt` and `Ctrl` held at the press are combine chords of `selection/drop-and-modifiers.md` section 5, they are consumed (section 5.3): a square or centred marquee that also combines starts the gesture with the combine chord and presses or re-presses the shape modifier after the press, exactly as pixel editor documents for its marquees.

The command sent at the release depends on the gesture's `angle` and the marquee tool:

| Tool | `angle` effective | `corner_radius` | Command |
|---|---|---|---|
| RectangularMarquee | no | 0 | `cmd:mask.select_rect` with the rectangle of `p0` and `p1` (inclusive cells: `x = min`, `w = |dx| + 1`) |
| RectangularMarquee | no | above 0 | `cmd:mask.select_rounded_rect` (unchanged) |
| EllipticalMarquee | no | | `cmd:mask.select_ellipse` (unchanged) |
| any of the three | yes | any | `cmd:mask.select_polygon` with the vertices below |

The vertices of a rotated marquee are the outline samples that the drawing shape of the same kind produces (`tools/shapes.md` section 3.3 for the rectangle, with the rounded outline of section 4.3 when `corner_radius` is above 0, and section 3.4 for the ellipse), taken as continuous points before the Bresenham step, with the rotation `R(angle)` about the rectangle's centre of `shapes.md` section 2. The count of an ellipse's vertices is `min(N, 10,000)` with `N` of `shapes.md` section 3.4, because `select_polygon` accepts at most 10,000 vertices (`selection/shapes-and-wand.md` section 2.3). The even-odd rule and the snapping of that section then decide the pixels. `ADR-1183`'s sentence that the rectangular marquee has no rotation is superseded by ADR-1247.

## 10. Requirements and criteria

### REQ-PXL-1040 — Straight line from the last point with the freehand paint tools

- **Statement:** With a freehand paint tool (Pencil, Eraser, Spray, Contour, Blur, Jumble) and a last drawing point, a press with Shift draws a stroke whose first two samples are the last point and the press, continued by the drag as freehand; a press with Shift and Ctrl draws the single segment from the last point to the angle-snapped pointer cell; without a last point the press is an ordinary stroke.
- **Priority:** must

#### AC-PXL-1040.1 — Press resolution for the freehand tools

- **Criterion:** For each of the 6 class-F tools, each of the 16 subsets of Shift, Alt, Ctrl and Space held, both press buttons and both values of `HasLast`, the press meaning equals Table 3.1: Space is the Hand, Alt is the Eyedropper, Shift with Ctrl and a last point is `StraightLine(snap = true)`, Shift with a last point is `StraightLine(snap = false)`, Shift without a last point is `Plain`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, freehand_paint_tool, all(H, held_modifiers, all(B, pointer_button, all(L, bool,
        holds(modifier.press_resolved(T, H, B, OutsideMask(), L) == modifier.reference_freehand_meaning(T, H, L)))))).
evidence := exhaustive.
```

#### AC-PXL-1040.2 — The stroke of a straight line

- **Criterion:** For 1,000 generated documents with a last drawing point and a Shift press followed by a drag of 0 to 200 samples, the payload's first sample is the last point's cell centre with phase `Down`, its second sample is the press sample, the remaining samples are the drag samples in order, and replaying the payload without key state gives the same pixels. For 1,000 presses with Shift and Ctrl the payload has exactly two samples and the second is the cell centre of `gesture.snap_point` of the last point and the final pointer cell. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_straight_line_case,
        holds(draw.straight_line_samples(G) == draw.reference_straight_line_samples(G))
        & holds(stroke.after_image(state(G), replica(G), draw.straight_line_payload(G)) == stroke.after_image(state(G), replica(G), draw.without_key_state(draw.straight_line_payload(G))))).
evidence := sampled(gen.StraightLineCase, 1000).
```

#### AC-PXL-1040.3 — One undo step and the colour of the button

- **Criterion:** In the application, with the Pencil, a last drawing point, then a Shift press with the primary button and a Shift press with the secondary button, each drag ending in one release, the history grows by one entry per stroke, the first stroke paints with the foreground colour and the second with the background colour, and one undo removes the whole of each stroke (segment and freehand continuation). Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite 32 by 32 with a Pencil stroke ending at the cell (4, 4)"), tool("pencil"), foreground("#ff0000"), background("#0000ff")].
do := [hold("Shift"), press("viewport", "cell(20, 4)", "primary"), drag("viewport", "cell(24, 10)"), release("viewport"), press("viewport", "cell(8, 20)", "secondary"), release("viewport"), release("Shift"), key("Mod+Z")].
expect := [history_growth_after_first_release == 1, history_growth_after_second_release == 1, first_stroke_colour == "#ff0000", second_stroke_colour == "#0000ff", pixels_after_undo_equal_pixels_after_first_stroke].
```

### REQ-PXL-1041 — The angle snap rule shared by Line, Gradient and the freehand straight line

- **Statement:** The snap of Shift on the Line and Gradient tools and of Shift with Ctrl on the freehand straight line is `gesture.snap_point`: five directions per quadrant, by the angle thresholds 18, 36, 54 and 72 degrees.
- **Priority:** must

#### AC-PXL-1041.1 — The five directions

- **Criterion:** For 10,000 random cell offsets `(dx, dy)` in `[-512, 512]`, the snapped point equals the table of section 6 (horizontal below 18, 26.565 degrees from 18 to 36, 45 degrees from 36 to 54, 63.435 degrees from 54 to 72, vertical from 72) and is one of the five directions of its quadrant; the snap of an already snapped point is itself. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, pxl_cell_offset,
        holds(gesture.snap_point(CellPoint(0, 0), CellPoint(x(O), y(O))) == gesture.reference_snap(x(O), y(O)))
        & holds(gesture.snap_point(CellPoint(0, 0), gesture.snap_point(CellPoint(0, 0), CellPoint(x(O), y(O)))) == gesture.snap_point(CellPoint(0, 0), CellPoint(x(O), y(O))))).
evidence := sampled(gen.CellOffset(512), 10000).
```

#### AC-PXL-1041.2 — Line, Gradient and the freehand segment use it

- **Criterion:** For 1,000 drags of the Line tool with Shift, 1,000 of the Gradient tool with Shift and 1,000 freehand presses with Shift and Ctrl, the payload's second point is the cell centre of `gesture.snap_point` of the first and the final pointer cell. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_snap_drag_case,
        holds(draw.second_cell(payload(D)) == gesture.snap_point(draw.first_cell(payload(D)), pointer_cell(D)))).
evidence := sampled(gen.SnapDrag, 3000).
```

### REQ-PXL-1042 — The last drawing point of a document

- **Statement:** The boundary keeps one last drawing point per open document, set by a successful class-F stroke, restored by undo and redo, and cleared when the document is closed or reloaded, the sprite changes or the tiled mode changes; it is never saved.
- **Priority:** must

#### AC-PXL-1042.1 — Set, undo and redo

- **Criterion:** For 500 generated sequences of class-F strokes, shape strokes, undos and redos, the last drawing point after each step equals the last sample cell of the most recent applied class-F stroke entry (none when no such entry is applied), and a saved and reopened project has no last drawing point. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, pxl.last_point_sequence(freehand_strokes, shape_strokes, undos, redos))].
do := [apply_sequence(), save_and_reopen()].
expect := [last_point_after_each_step == last_cell_of_latest_applied_freehand_entry, last_point_after_reopen == none, mismatches == 0].
```

### REQ-PXL-1043 — Preview of the straight line, and its preference

- **Statement:** With `editor.preview_straight_line` on (the default), holding Shift with a class-F tool, a last point and no button pressed shows the preview of the line from the last point to the pointer (snapped with Ctrl), and releasing Shift removes it; with the preference off nothing is previewed.
- **Priority:** must

#### AC-PXL-1043.1 — Preview follows the preference

- **Criterion:** In the application with the Pencil and a last drawing point, with the preference on, holding Shift and moving the pointer shows the preview of the line on every move, adding Ctrl shows the snapped line, releasing Shift removes the preview and sends no `cmd:draw.stroke`; with the preference off no preview appears. The default value of the preference is on. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite 32 by 32 with a Pencil stroke ending at the cell (4, 4)"), tool("pencil"), preference("editor.preview_straight_line", "on")].
do := [hold("Shift"), move("viewport", "cell(20, 6)"), move("viewport", "cell(22, 12)"), hold("Ctrl"), move("viewport", "cell(22, 13)"), release("Ctrl"), release("Shift"), set_preference("editor.preview_straight_line", "off"), hold("Shift"), move("viewport", "cell(20, 6)"), release("Shift")].
expect := [preview_shown_after_each_move_with_preference_on, preview_after_ctrl_equals_snapped_segment, preview_removed_after_shift_release, draw_stroke_commands_sent == 0, preview_shown_with_preference_off == false, default_of("editor.preview_straight_line") == "on"].
```

### REQ-PXL-1044 — Square Aspect and Draw From Center on the two-point tools

- **Statement:** During the drag of Rectangle, FilledRectangle, Ellipse, FilledEllipse, the two marquees and the box tools, Shift makes the second corner `first + (sgn(dx) * m, sgn(dy) * m)` with `m = min(|dx|, |dy|)`; Ctrl makes the press cell the centre of the shape; both together give a centred square; on Line and Gradient Ctrl is Draw From Center with the snap of REQ-PXL-1041.
- **Priority:** must

#### AC-PXL-1044.1 — Square and centred corners

- **Criterion:** For 5,000 random drags of each tool of classes L, R, G, S and T with each subset of Shift and Ctrl effective, the two corner cells equal `gesture.step` of the section 4, and for the R, S and T tools with Shift the corner offsets are equal in absolute value and equal to the smaller of the unconstrained offsets. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_two_point_case,
        holds(draw.corner_cells(payload(G)) == gesture.reference_corners(tool(G), samples(G), modifiers(G)))
        & (holds(square_tool(tool(G)) and shift_effective(G)) => holds(abs(draw.corner_dx(payload(G))) == abs(draw.corner_dy(payload(G)))))).
evidence := sampled(gen.TwoPointCase, 5000).
```

### REQ-PXL-1045 — Rotate Shape

- **Statement:** While Alt is effective during the drag of Rectangle, FilledRectangle, Ellipse, FilledEllipse or either marquee, the corners stay and the shape angle is `atan2` of the pointer from the pivot (the centre of the corners, or the press cell with Ctrl effective); a non-zero angle makes the shape symmetric about the pivot; the payload carries the angle in `rotation` and in the snapshot's `shape_rotation`, and the session option is unchanged.
- **Priority:** must

#### AC-PXL-1045.1 — The rotation

- **Criterion:** For 2,000 random drags in which Alt becomes effective at a random sample, the payload `rotation` equals `atan2` of the pointer cell from the pivot at the last Alt sample within 1e-12 radians, the corners are those the shape had when Alt was first used while Alt is held, the shape after Alt is symmetric about the pivot, and `settings.shape_rotation` of the snapshot equals `rotation`. When Alt was never effective, `rotation` equals the session option. After the release the session option is unchanged. Zero differences.
- **Verification:** property
- **Class:** approximate (1e-12 rad)

```formal
statement := all(G, pxl_rotate_case,
        holds(f64.abs(draw.payload_rotation(G) - gesture.reference_angle(G)) =< 1.0e-12)
        & holds(draw.snapshot_rotation(G) == draw.payload_rotation(G))
        & holds(draw.session_rotation_after(G) == draw.session_rotation_before(G))
        & (holds(\+ alt_ever_effective(G)) => holds(draw.payload_rotation(G) == draw.session_rotation_before(G)))).
evidence := sampled(gen.RotateCase, 2000).
```

#### AC-PXL-1045.2 — Alt at the press is the Eyedropper

- **Criterion:** In the application, Alt held at the press of a Rectangle drag starts the temporary Eyedropper and no shape, and Alt pressed after the press rotates the shape without any tool switch. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite 64 by 64"), tool("rectangle")].
do := [hold("Alt"), press("viewport", "cell(10, 10)", "primary"), release("viewport"), release("Alt"), press("viewport", "cell(10, 10)", "primary"), drag("viewport", "cell(30, 20)"), hold("Alt"), drag("viewport", "cell(30, 40)"), release("viewport"), release("Alt")].
expect := [active_tool_during_first_press == "eyedropper", shape_commands_from_first_press == 0, active_tool_during_second_drag == "rectangle", rotation_of_second_payload \== 0.0, tool_switches_during_second_drag == 0].
```

### REQ-PXL-1046 — Move Origin

- **Statement:** While Space is effective during the drag of Line, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Gradient, the marquees, the box tools, Curve and Polygon, the whole shape (every point entered so far) moves by the pointer delta; when Space is released the second point follows the pointer again from the moved origin.
- **Priority:** must

#### AC-PXL-1046.1 — The origin moves with the pointer

- **Criterion:** For 2,000 random drags in which Space is effective for a random run of samples, the corners after each Space sample equal the corners before it translated by the pointer delta, the size of the shape is unchanged by the run, and after the run the second corner equals the pointer cell again. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_move_origin_case,
        holds(draw.corner_cells_after_space_run(G) == gesture.reference_move_origin(G))
        & holds(draw.shape_size_after_space_run(G) == draw.shape_size_before_space_run(G))).
evidence := sampled(gen.MoveOriginCase, 2000).
```

### REQ-PXL-1047 — The press resolution table of the non-selection tools and the consumed-modifier rule

- **Statement:** `modifier.press_resolved` is the press meaning of Table 3.1 (the switches of `navigation-picking.md` section 5.2 plus the straight-line rows); a modifier that decided the press is not read as a drag modifier until it has been released and pressed again.
- **Priority:** must

#### AC-PXL-1047.1 — Table 3.1 for every tool

- **Criterion:** For each of the 24 tools that are not selection tools, each of the 16 subsets of Shift, Alt, Ctrl and Space held, both press targets, both buttons and both values of `HasLast`, `modifier.press_resolved` equals `modifier.press_meaning` except exactly where Table 3.1 rows 4 to 6 apply (a class-F tool with Shift held and no Alt or Space), where it is the straight-line meaning or `Plain`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, non_selection_tool, all(H, held_modifiers, all(G, press_target, all(B, pointer_button, all(L, bool,
        holds(modifier.press_resolved(T, H, B, G, L) == modifier.reference_resolved(T, H, B, G, L))))))).
evidence := exhaustive.
```

#### AC-PXL-1047.2 — Consumed modifiers

- **Criterion:** In the application, with the RectangularMarquee, a press with Shift held and the Shift key kept down during the drag makes the selection `Add` and not square; releasing Shift and pressing it again makes the rest of the drag square; with the Rectangle tool, Ctrl held at the press centres the shape from the first sample. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite 64 by 64 with a rectangular selection"), tool("rectangular_marquee")].
do := [hold("Shift"), press("viewport", "cell(10, 10)", "primary"), drag("viewport", "cell(30, 20)"), release("Shift"), hold("Shift"), drag("viewport", "cell(30, 22)"), release("viewport"), release("Shift")].
expect := [combine_of_command == "Add", rectangle_after_first_drag_is_not_square, rectangle_of_command_is_square, square_side == 12].
```

### REQ-PXL-1048 — The marquees under the shape modifiers, including the rotated marquee

- **Statement:** The RectangularMarquee and EllipticalMarquee honour Square Aspect, Draw From Center, Move Origin and Rotate Shape; a rotated marquee is selected by `cmd:mask.select_polygon` of the outline vertices of the same shape rotated, and an unrotated one by the unchanged commands.
- **Priority:** must

#### AC-PXL-1048.1 — The command and its vertices

- **Criterion:** For 1,000 random marquee drags with each tool, corner radius 0 or above 0 and Alt used or not, the command is `cmd:mask.select_rect`, `cmd:mask.select_rounded_rect` or `cmd:mask.select_ellipse` when the angle is 0 (or not effective) and `cmd:mask.select_polygon` otherwise, with the outline vertices of section 9 (the count of an ellipse capped at 10,000), and the selected mask equals the even-odd mask of those vertices. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_marquee_case,
        holds(mask.sent_command(G) == mask.reference_command(G))
        & (holds(alt_used(G) and angle_effective(G)) => holds(mask.sent_vertices(G) == mask.reference_vertices(G)))).
evidence := sampled(gen.MarqueeCase, 1000).
```

## 11. Tests

### TEST-PXL-1040 — Verification of the straight line

- **Verifies:** AC-PXL-1040.1, AC-PXL-1040.2, AC-PXL-1040.3
- **Method:** exhaustive table test of the press resolution, a property test over generated documents against a reference sample builder, and a UI interaction test with the history.

### TEST-PXL-1041 — Verification of the angle snap

- **Verifies:** AC-PXL-1041.1, AC-PXL-1041.2
- **Method:** property test against a reference that evaluates the table of section 6 in exact integer arithmetic on the thresholds' tangent ratios, written in the test and not computed with the implementation.

### TEST-PXL-1042 — Verification of the last drawing point

- **Verifies:** AC-PXL-1042.1
- **Method:** replay test over generated sequences of strokes, undos and redos, with a save and reopen.

### TEST-PXL-1043 — Verification of the preview

- **Verifies:** AC-PXL-1043.1
- **Method:** UI interaction test with the preference on and off.

### TEST-PXL-1044 — Verification of Square Aspect and Draw From Center

- **Verifies:** AC-PXL-1044.1
- **Method:** property test against a reference of `gesture.step` written from the pixel editor's controller, over every tool class and modifier subset.

### TEST-PXL-1045 — Verification of Rotate Shape

- **Verifies:** AC-PXL-1045.1, AC-PXL-1045.2
- **Method:** property test with tolerance for the angle; UI interaction test of the press and the later Alt.

### TEST-PXL-1046 — Verification of Move Origin

- **Verifies:** AC-PXL-1046.1
- **Method:** property test with a reference that translates the stored points.

### TEST-PXL-1047 — Verification of the press table and the consumed rule

- **Verifies:** AC-PXL-1047.1, AC-PXL-1047.2
- **Method:** exhaustive comparison with the reference of Table 3.1; UI interaction test of the consumed Shift.

### TEST-PXL-1048 — Verification of the marquee modifiers

- **Verifies:** AC-PXL-1048.1
- **Method:** property test against a reference that builds the outline vertices with the drawing shape's own functions and evaluates the even-odd mask.

## 12. Changes to other files, and open points

- `selection/drop-and-modifiers.md`: `type:PressMeaning` gains `StraightLine { snap: bool }`, and section 5 gets the function `modifier.press_resolved` (the wrapper of `modifier.press_meaning`, section 13). The Action Modifiers sentence of its section 4 now points here.
- `tools/navigation-picking.md` sections 5.2 and 5.3, `tools/shapes.md` section 1.2 and AC-PXL-008.2, `tools/pencil-eraser-spray.md`, `selection/shapes-and-wand.md` section 6, `shortcuts/index.md` section 3.4, ADR-0454 item 4 and ADR-1183's sentence on the marquee are changed by ADR-1245, ADR-1246 and ADR-1247 and cite this file.
- The user-rebinding of the Action Modifiers is specified in `selection/drop-and-modifiers.md` §4A (a persisted override map in the keymap record, with a conflict check) and covers these rows as well: the defaults here are the starting values.
- The pixel editor pages do not give the arithmetic of the angle snap or of Square Aspect; the rules above are read from the source repository named at the top, which is a stricter reading than the pages. Where the source is silent (the starting angle from the persistent option, cell centres in the payload, the last point after a tiled-mode change, the marquee polygon form) the rule is an Eidovra decision stated where it is made.

## 13. The press wrapper

```noema modifier.freehand
def modifier.is_freehand_paint :: tool_id -> bool.
modifier.is_freehand_paint(T) :=
    ( T == Pencil() or T == Eraser() or T == Spray() or T == Contour() or T == Blur() or T == Jumble() ).

def modifier.press_resolved :: tool_id -> held_modifiers -> pointer_button -> press_target -> bool -> press_meaning.
modifier.press_resolved(T, H, B, Target, HasLast) :=
    ( modifier.is_freehand_paint(T) and shift(H) and (\+ space(H)) and (\+ alt(H)) ->
        ( HasLast -> StraightLine(ctrl(H)) ; Plain() )
    ; modifier.press_meaning(T, H, B, Target) ).
```
