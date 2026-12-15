# Shapes: line, curve, rectangle, ellipse, contour and polygon

Owner: PXL (Part A). Each outline tool is a stroke tool: its outline becomes the centre path of
`cmd:draw.stroke` (`stroke-model.md` §4 step 3), and the brush stamps it. Filled rectangle and
filled ellipse are area tools: they write cells directly (§4). Contour and Polygon write their interior as well as their outline
(§4.2, REQ-PXL-831), and Rectangle and FilledRectangle have rounded corners when `corner_radius` is not 0 (§4.3, REQ-PXL-832).
All of them produce their change through `cmd:draw.stroke`, so one shape is one undo step (REQ-PXL-004). [checks: PC-C2-34, PC-C2-35, PC-C2-36]

Sources of REQ-PXL-831 and REQ-PXL-832 (read 2026-12-12): the pixel editor Context Bar page lists Corner Radius, in pixels, for the rectangle tools and the Rectangular Marquee, with the key `C` held during the drag
(https://www.pixel-editor.org/docs/context-bar/); release 1.3.17-beta1 added rounded rectangles (https://www.pixel-editor.org/release-notes/); the tool definitions of the pixel editor's `data/gui.xml` give Contour and Polygon the
attribute `fill="always"` (and the rectangle tool `optional`, `filled_rectangle` `always`), so they are filled shapes and single tools. The Drawing page names only "Countour (D key)" and "Polygon (Shift+D key)" and says nothing of fill;
the fill rule, the pass order and the rounding rule below are therefore Eidovra decisions (ADR-1182, ADR-1183).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.corner_radius_arc_min` | `2` | segments | `REQ-PXL-832` |
[checks: AC-PXL-832.6]

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-008 | Line |
| Requirement | REQ-PXL-009 | Curve (Bézier, 2 to 4 points) |
| Requirement | REQ-PXL-010 | Rectangle and filled rectangle |
| Requirement | REQ-PXL-011 | Ellipse and filled ellipse |
| Requirement | REQ-PXL-012 | Contour (closed freehand) |
| Requirement | REQ-PXL-013 | Polygon |
| Requirement | REQ-PXL-831 | Contour and Polygon fill their interior; the outline form is kept as an option |
| Requirement | REQ-PXL-832 | Corner radius of Rectangle and FilledRectangle, including rotation |
| Type | type:ShapeConstraint | Shift, Ctrl and the boundary's translation (§1.2) |

### 1.1 Shape kinds

| Tool | Input points (stroke-model §3.2) | Outline | Area |
|---|---|---|---|
| Line | 2 | segment | none |
| Curve | 2, 3 or 4 | Bézier | none |
| Rectangle | 2 corners | closed rectangle, may be rotated, corners rounded by `corner_radius` (§4.3) | none |
| FilledRectangle | 2 corners | closed rectangle, corners rounded by `corner_radius` (§4.3) | cells inside |
| Ellipse | 2 corners | closed ellipse, may be rotated | none |
| FilledEllipse | 2 corners | closed ellipse | cells inside |
| Contour | freehand, closed | closed polyline | interior when `shape_filled` (the default, §4.2), else none |
| Polygon | 2 to 10,000 vertices | closed when `closed = true` | interior of the implicitly closed path when `shape_filled` (the default, §4.2), else none |
[checks: AC-PXL-832.7, AC-PXL-832.8, AC-PXL-008.1]

Freehand Contour uses the same path rule as the Pencil (`stroke-model.md` §3.2); its outline is the
samples plus the closing segment. [checks: AC-PXL-012.2]

### 1.2 Constraint meanings

The boundary translates Shift and Ctrl into a constraint with the table of `navigation-picking.md` §5.3. The
constraint is applied to the second point (or to the corners) before the payload is sent. The core never reads keys. [checks: AC-PXL-033.1]

### type:ShapeConstraint — Constraint values

- **Owner:** PXL

The boundary translates modifiers into the payload (`navigation-picking.md` §5). The core never reads
keys. [checks: AC-PXL-033.1]

```rust
pub enum ShapeConstraint { None, Square, Centred, SquareCentred }
```

- `Square` (Shift on Rectangle, FilledRectangle): the second corner moves so that
  `|dx| = |dy| = min(|dx|, |dy|)` on the integer cell offsets, keeping the sign of each component (ADR-1246; pixel editor takes the smaller extent, and the rule before ADR-1246 took the larger).
- `Square` on Ellipse and FilledEllipse makes a circle with the same rule.
- Shift on Line (and on Gradient): the second point is snapped to one of five directions per quadrant by the pixel editor's thresholds (`classic-gaps/action-modifiers.md` §6, `gesture.snap_point`, ADR-1245); the rule before ADR-1245 was the nearest multiple of 45°, which pixel editor does not have. The snapped point is a cell, and the payload carries its centre.
- `Centred` (Ctrl on Rectangle and Ellipse): the first point is the centre and the second point is a
  corner relative to it; the boundary sends the corners `c − (p2 − c)` and `p2`, where `c = p1`.
- `SquareCentred` is the combination.
[checks: PC-C2-37, AC-PXL-1044.1]

`type:ShapeConstraint` is computed by the boundary and encoded as the second point of the payload; it is not a
payload field.

## 2. Coordinates

Input points are continuous raster positions (contracts.md §7.2). Shape code uses the **cell** of a
point: `cell(p) = (floor p.x, floor p.y)`. This is the stroke-model rule (§4 step 6). Shapes are
computed in continuous coordinates and then reduced to cells.

Corners of a rectangle with input points `p0`, `p1`: `x0 = min`, `x1 = max`, `y0 = min`, `y1 = max` of the
two points (`f64`). The rectangle spans `[x0, x1] × [y0, y1]` in continuous coordinates. Its outline
corners are `(x0, y0)`, `(x1, y0)`, `(x1, y1)`, `(x0, y1)`, reduced to cells by `floor`.

`rotation` (radians, `f64`) rotates the rectangle and ellipse about the centre
`c = ((x0 + x1)/2, (y0 + y1)/2)`. The rotation matrix is `R(θ) = [[cos θ, −sin θ], [sin θ, cos θ]]` with
libm trigonometry.

## 3. Outline paths

Every outline is a sequence of **outline samples**, each a continuous position with a pressure and a time, and
then the same centre-path rule as a stroke (stroke-model §4 step 6, with `ALG-BRESENHAM`). Each Bresenham fill-in
cell takes the attributes of the outline sample that ends its segment, so outline elements never take attributes of
a sample that did not produce them. The outline samples and their attributes are: [checks: PC-C2-38, AC-PXL-008.4]

| Outline | Outline samples (in order) | Pressure of a sample | Time of a sample |
|---|---|---|---|
| Line | the two inputs | the input's pressure | the input's time |
| Curve | `N + 1` samples at `t_k = k/N` (§3.2) | `(1 − t_k)·p_start + t_k·p_end` (f64) | `t_start + floor((t_end − t_start)·k/N)` (integer) |
| Polygon, Contour | one sample per input vertex, then the closing return to the first vertex | the vertex's own pressure | the vertex's own time; the closing return takes the first vertex's values |
| Rectangle | the corners `k = 0..3`, then the return to corner 0 | `(p0 + p1)/2` for every sample | `t0 + floor((t1 − t0)·k/4)`; the return takes corner 0's time |
| Ellipse | `N` samples of §3.4, `k = 0..N−1`, then the return to sample 0 | `(p0 + p1)/2` | `t0 + floor((t1 − t0)·k/N)`; the return takes sample 0's time |
[checks: AC-PXL-010.6, AC-PXL-011.9, AC-PXL-009.2]

`p0`, `p1` are the pressures and `t0`, `t1` the times of the two inputs (the first and second points of the
payload). Control points of a Curve carry no attributes that the outline uses. Mouse input has pressure 1.0, so
the pressure rules are constant there.

### 3.1 Line (REQ-PXL-008)

`centres = [cell(p0), cell(p1)]`. Consecutive connection is Bresenham. [checks: AC-PXL-008.1]

### 3.2 Curve (REQ-PXL-009)

Points: `p0` start, `p1` end, and 0, 1 or 2 control points (stroke-model §3.2). With 2 points the curve is the
line of §3.1. With 3 points it is the quadratic `B(t) = (1−t)²·p0 + 2(1−t)t·q + t²·p1`, `q = p2`. With 4
points it is the cubic `B(t) = (1−t)³·p0 + 3(1−t)²t·q1 + 3(1−t)t²·q2 + t³·p3`, `q1 = p2`, `q2 = p3`.
Let `L` be the length of the control polygon (sum of segment lengths). The sample count is
`N = max(2, ceil(2·L))`, with `t_k = k / N` for `k = 0..=N`. Centres are `cell(B(t_k))`. Consecutive
centres are connected by Bresenham. The curve is not clamped to the canvas: points outside are clipped at
step 9. [checks: AC-PXL-009.3, AC-PXL-009.1]

### 3.3 Rectangle (REQ-PXL-010)

With `settings.corner_radius` not 0 and `rr > 0`, the outline is the rounded one of §4.3. With `rotation = 0` and `rr = 0`: the four corner cells in the order above, closed. With `rotation ≠ 0`: the corners
`c + R(θ)·(corner − c)`, reduced to cells by `floor`, closed. Edges are Bresenham between consecutive
corners. [checks: AC-PXL-010.4, AC-PXL-010.1]

### 3.4 Ellipse (REQ-PXL-011)

Let `a = (x1 − x0)/2`, `b = (y1 − y0)/2`, centre `c`. Sample count `N = max(8, ceil(4·(a + b)))`.
The samples are `k = 0..N−1` (N samples, none at angle 2π): `φ_k = 2π·k/N` and the point `c + R(θ)·(a·cos φ_k, b·sin φ_k)`. Its cell is `floor`.
The sequence is closed by a return segment: the Bresenham connection of sample `N−1` to sample 0 is included. The return is not a sample; it adds no centre and takes sample 0's pressure and time, as the §3 table states. With `a = 0`
or `b = 0` the outline collapses to a segment, which the same procedure produces. [checks: AC-PXL-011.8, AC-PXL-011.6]

### 3.5 Contour (REQ-PXL-012)

The freehand samples of the payload, each reduced to its cell, then the closing connection from the last
cell to the first. Duplicates are removed (stroke-model §4 step 6). The closing segment is the Bresenham
line between the last and first cells. [checks: AC-PXL-012.1]

### 3.6 Polygon (REQ-PXL-013)

Vertices `v_0 … v_{n−1}` with `2 ≤ n ≤ 10,000` (stroke-model §3.2). Cells `floor(v_i)`. Edges are
Bresenham between consecutive vertices. If `closed = true`, the edge from `v_{n−1}` to `v_0` is added. If
`closed = false`, the path is open. The polygon has no ink-dependent geometry. [checks: AC-PXL-013.4, AC-PXL-013.5]

## 4. Filled shapes

Filled rectangle and filled ellipse write each cell whose centre is inside the shape; the brush is not used. [checks: AC-PXL-010.1]

- **Cell centre** of cell `(i, j)` is `(i + 0.5, j + 0.5)`.
- **Filled rectangle (REQ-PXL-010):** unrotated, the cells with `x0 ≤ i + 0.5 ≤ x1` and
  `y0 ≤ j + 0.5 ≤ y1`. Rotated, let `q = R(−θ)·(centre − c)`; the cell is inside when
  `|q.x| ≤ (x1 − x0)/2 + 1e−9` and `|q.y| ≤ (y1 − y0)/2 + 1e−9`.
- **Filled ellipse (REQ-PXL-011):** `q = R(−θ)·(centre − c)`; inside when
  `(q.x / a)² + (q.y / b)² ≤ 1 + 1e−9` when `a > 0` and `b > 0`. The degenerate cases are decided by these
  exact rules, and no division by zero is evaluated:
  - `a = 0` and `b = 0`: inside iff `|q.x| ≤ 1e−9` and `|q.y| ≤ 1e−9`;
  - `a = 0`, `b > 0`: inside iff `|q.x| ≤ 1e−9` and `|q.y| ≤ b + 1e−9`;
  - `b = 0`, `a > 0`: inside iff `|q.y| ≤ 1e−9` and `|q.x| ≤ a + 1e−9`.
  Here `a` and `b` are the half-widths of §3.4 (`(x1 − x0)/2`, `(y1 − y0)/2`), and `q` is in the ellipse's own frame.
- **Ink.** Each cell gets one `ink_apply` (`ink-modes.md` §2) with `src = colour` and `a8 = ink.effective_a8(255, ink_opacity)` (`ink-modes.md` §2.6), in row-major
  order (`j` outer, `i` inner). Dynamics do not apply to filled shapes.
- **Clip.** Stroke-model §4 step 9 applies to every cell.
- **Pipeline.** A filled shape runs stroke-model §4 steps 1 (validate), 2 (resolve the target), 5 (symmetry), 9 (clip)
  and 10 (commit), and skips steps 3, 4, 6, 7 and 8 (sample path, dynamics, centre pixels, pixel-perfect and stamp).
  Step 5 acts on the shape, not on samples: each enabled copy of `symmetry-dynamics.md` §2.2, in the order original, H, V,
  HV, is a filled shape with the mirrored centre, the same half-widths `a` and `b`, and the rotation of
  `symmetry-dynamics.md` §2.6. The cells of each copy are computed by the rules of this section from that copy's centre and
  rotation (not by mirroring cells), the ink of each copy is applied in the row-major order above, and the copies are
  applied in the order above. A cell inside several copies receives one ink application per copy, as a pixel visited twice
  by a stroke does (stroke-model §4 step 8). With `rotation = 0` and integer `axis_x2`, the cells of a copy are exactly the
  cell mirrors of the original cells (`symmetry-dynamics.md` §2.3).
[checks: PC-C2-39, AC-PXL-010.5, AC-PXL-1440.1, AC-PXL-1440.2]

### 4.1 Shape cells as blocks (first slice)

The block restates the cell rule of §2, the corner path of §3.3 and the filled cells of §4 for an unrotated rectangle
(rotation 0). A rotated rectangle has no cells in this slice (ledger WG-6781-C, "Remaining"), and neither has a rectangle with a non-zero `corner_radius` (§4.3); `cmd:draw.stroke` and `qry:draw.preview` refuse both with `err:draw.not_supported` before the cells are asked for (WG-6877). The row-major order of §4 is the order of `frect_rows` (`j` outer, `i` inner). The cell range of a filled
rectangle is `floor(x0) - 1 .. floor(x1) + 1` by `floor(y0) - 1 .. floor(y1) + 1`, a superset of the cells whose centre is
inside, and the exact test of §4 decides each cell (ledger WG-6781-C, row 26). [checks: PC-C2-40, PC-C2-41, AC-PXL-1441.1]

```noema shape.slice
def shape.cell_xy :: f64 -> f64 -> (int, int).
shape.cell_xy(X, Y) := (f64.floor_to_i64(X), f64.floor_to_i64(Y)).

def shape.min_f :: f64 -> f64 -> f64.
shape.min_f(A, B) := ( A < B -> A ; B ).

def shape.max_f :: f64 -> f64 -> f64.
shape.max_f(A, B) := ( A > B -> A ; B ).

def shape.point_cell :: stroke_sample -> (int, int).
shape.point_cell(P) := shape.cell_xy(x(P), y(P)).

def shape.corner_cells :: stroke_sample -> stroke_sample -> array((int, int)).
shape.corner_cells(P0, P1) :=
    X0 is shape.min_f(x(P0), x(P1)), X1 is shape.max_f(x(P0), x(P1)),
    Y0 is shape.min_f(y(P0), y(P1)), Y1 is shape.max_f(y(P0), y(P1)),
    [ shape.cell_xy(X0, Y0), shape.cell_xy(X1, Y0), shape.cell_xy(X1, Y1), shape.cell_xy(X0, Y1), shape.cell_xy(X0, Y0) ].

def shape.rect_outline :: stroke_input -> array((int, int)).
shape.rect_outline(P) :=
    ( corner_radius(settings(P)) == 0 and rotation(P) == 0.0 -> stroke.cells_centre(shape.corner_cells(draw.first(P), draw.second(P)))
    ; [] ).

def shape.frect_inside :: f64 -> f64 -> f64 -> f64 -> int -> int -> bool.
shape.frect_inside(X0, X1, Y0, Y1, I, J) :=
    X0 =< f64.of_int(I) + 0.5 and f64.of_int(I) + 0.5 =< X1 and Y0 =< f64.of_int(J) + 0.5 and f64.of_int(J) + 0.5 =< Y1.

def shape.frect_row_step :: f64 -> f64 -> f64 -> f64 -> int -> array((int, int)) -> int -> array((int, int)).
shape.frect_row_step(X0, X1, Y0, Y1, J, Acc, I) :=
    ( shape.frect_inside(X0, X1, Y0, Y1, I, J) -> array.concat(Acc, [ (I, J) ]) ; Acc ).

def shape.frect_row :: f64 -> f64 -> f64 -> f64 -> int -> int -> int -> array((int, int)).
shape.frect_row(X0, X1, Y0, Y1, J, I, IHI) :=
    array.fold(shape.frect_row_step(X0, X1, Y0, Y1, J), array.empty(), array.tabulate(max(0, IHI - I + 1), K, I + K)).

def shape.frect_rows_step :: f64 -> f64 -> f64 -> f64 -> int -> int -> array((int, int)) -> int -> array((int, int)).
shape.frect_rows_step(X0, X1, Y0, Y1, ILO, IHI, Acc, J) :=
    array.concat(Acc, shape.frect_row(X0, X1, Y0, Y1, J, ILO, IHI)).

def shape.frect_rows :: f64 -> f64 -> f64 -> f64 -> int -> int -> int -> int -> array((int, int)).
shape.frect_rows(X0, X1, Y0, Y1, J, JHI, ILO, IHI) :=
    array.fold(shape.frect_rows_step(X0, X1, Y0, Y1, ILO, IHI), array.empty(), array.tabulate(max(0, JHI - J + 1), K, J + K)).

def shape.frect_box :: f64 -> f64 -> f64 -> f64 -> array((int, int)).
shape.frect_box(X0, X1, Y0, Y1) :=
    shape.frect_rows(X0, X1, Y0, Y1, f64.floor_to_i64(Y0) - 1, f64.floor_to_i64(Y1) + 1,
                     f64.floor_to_i64(X0) - 1, f64.floor_to_i64(X1) + 1).

def shape.frect_cells :: stroke_input -> array((int, int)).
shape.frect_cells(P) :=
    ( corner_radius(settings(P)) == 0 and rotation(P) == 0.0 ->
        shape.frect_box(shape.min_f(x(draw.first(P)), x(draw.second(P))), shape.max_f(x(draw.first(P)), x(draw.second(P))),
                        shape.min_f(y(draw.first(P)), y(draw.second(P))), shape.max_f(y(draw.first(P)), y(draw.second(P))))
    ; [] ).
```

The Ellipse and the FilledEllipse of §3.4 and §4 are blocks of their own (WG-6909). Both take the press and the release of the
payload as the corners of the bounding box: `X0`, `X1`, `Y0`, `Y1` are the min and max of the two points, the centre is
`c = ((X0 + X1)/2, (Y0 + Y1)/2)`, the half-widths are `a = (X1 - X0)/2` and `b = (Y1 - Y0)/2`, and `θ` is `rotation(P)`. Both
run for every rotation in `[−π, π]`. The cells of the Ellipse outline are the `N` sample cells of §3.4 followed by the return to
sample 0, joined by Bresenham (`stroke.cells_centre`). The FilledEllipse writes the cells of its bounding circle's box (radius
`max(a, b)` about `c`, one cell of margin) that pass the exact test of §4, in row-major order; the margin is a superset and the
test decides each cell. Both are pure functions of the payload's two points and rotation, so the live preview of WG-6889 and the
commit compute the same cells (`draw.slice_cells`, `stroke-model.md` §4.0). [checks: PC-C2-42]

```noema shape.ellipse
def shape.f64_ceil :: f64 -> int.
shape.f64_ceil(X) := ( f64.of_int(f64.floor_to_i64(X)) == X -> f64.floor_to_i64(X) ; f64.floor_to_i64(X) + 1 ).

def shape.ell_n :: f64 -> f64 -> int.
shape.ell_n(A, B) := max(8, shape.f64_ceil(4.0 * (A + B))).

def shape.ell_sample :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> stroke_sample -> stroke_sample -> stroke_sample.
shape.ell_sample(CX, CY, A, B, TH, N, K, S0, S1) :=
    Phi is 2.0 * math.pi * f64.of_int(K) / f64.of_int(N),
    Ex is A * math.cos(Phi),
    Ey is B * math.sin(Phi),
    StrokeSample(CX + math.cos(TH) * Ex - math.sin(TH) * Ey, CY + math.sin(TH) * Ex + math.cos(TH) * Ey,
                 (pressure(S0) + pressure(S1)) / 2.0, Move(), (0.0, 0.0), false,
                 t_us(S0) + (t_us(S1) - t_us(S0)) * K / N).

def shape.ellipse_outline_samples :: stroke_sample -> stroke_sample -> f64 -> array(stroke_sample).
shape.ellipse_outline_samples(S0, S1, TH) :=
    X0 is shape.min_f(x(S0), x(S1)), X1 is shape.max_f(x(S0), x(S1)),
    Y0 is shape.min_f(y(S0), y(S1)), Y1 is shape.max_f(y(S0), y(S1)),
    CX is (X0 + X1) / 2.0, CY is (Y0 + Y1) / 2.0,
    A is (X1 - X0) / 2.0, B is (Y1 - Y0) / 2.0,
    N is shape.ell_n(A, B),
    Ss is array.tabulate(N, K, shape.ell_sample(CX, CY, A, B, TH, N, K, S0, S1)),
    array.concat(Ss, [ array.at(Ss, 0) ]).

def shape.ellipse_outline :: stroke_input -> array((int, int)).
shape.ellipse_outline(P) :=
    stroke.cells_centre(array.map(shape.point_cell,
                                  shape.ellipse_outline_samples(draw.first(P), draw.second(P), rotation(P)))).

def shape.ell_inside :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> bool.
shape.ell_inside(CX, CY, A, B, TH, I, J) :=
    DX is f64.of_int(I) + 0.5 - CX, DY is f64.of_int(J) + 0.5 - CY,
    QX is math.cos(TH) * DX + math.sin(TH) * DY,
    QY is math.cos(TH) * DY - math.sin(TH) * DX,
    ( A > 0.0 and B > 0.0 -> (QX / A) * (QX / A) + (QY / B) * (QY / B) =< 1.000000001
      ; ( A == 0.0 and B == 0.0 -> f64.abs(QX) =< 0.000000001 and f64.abs(QY) =< 0.000000001
        ; ( A == 0.0 -> f64.abs(QX) =< 0.000000001 and f64.abs(QY) =< B + 0.000000001
          ; f64.abs(QY) =< 0.000000001 and f64.abs(QX) =< A + 0.000000001 ) ) ).

def shape.ell_inside_of :: stroke_input -> int -> int -> bool.
shape.ell_inside_of(P, I, J) :=
    X0 is shape.min_f(x(draw.first(P)), x(draw.second(P))), X1 is shape.max_f(x(draw.first(P)), x(draw.second(P))),
    Y0 is shape.min_f(y(draw.first(P)), y(draw.second(P))), Y1 is shape.max_f(y(draw.first(P)), y(draw.second(P))),
    shape.ell_inside((X0 + X1) / 2.0, (Y0 + Y1) / 2.0, (X1 - X0) / 2.0, (Y1 - Y0) / 2.0, rotation(P), I, J).

def shape.ell_row_step :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> array((int, int)) -> int -> array((int, int)).
shape.ell_row_step(CX, CY, A, B, TH, J, Acc, I) :=
    ( shape.ell_inside(CX, CY, A, B, TH, I, J) -> array.concat(Acc, [ (I, J) ]) ; Acc ).

def shape.ell_row :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> int -> array((int, int)).
shape.ell_row(CX, CY, A, B, TH, J, ILO, IHI) :=
    array.fold(shape.ell_row_step(CX, CY, A, B, TH, J), array.empty(), array.tabulate(max(0, IHI - ILO + 1), K, ILO + K)).

def shape.ell_rows_step :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> array((int, int)) -> int -> array((int, int)).
shape.ell_rows_step(CX, CY, A, B, TH, ILO, IHI, Acc, J) :=
    array.concat(Acc, shape.ell_row(CX, CY, A, B, TH, J, ILO, IHI)).

def shape.ell_rows :: f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> int -> int -> array((int, int)).
shape.ell_rows(CX, CY, A, B, TH, JLO, JHI, ILO, IHI) :=
    array.fold(shape.ell_rows_step(CX, CY, A, B, TH, ILO, IHI), array.empty(), array.tabulate(max(0, JHI - JLO + 1), K, JLO + K)).

def shape.ellipse_fill_cells :: stroke_input -> array((int, int)).
shape.ellipse_fill_cells(P) :=
    X0 is shape.min_f(x(draw.first(P)), x(draw.second(P))), X1 is shape.max_f(x(draw.first(P)), x(draw.second(P))),
    Y0 is shape.min_f(y(draw.first(P)), y(draw.second(P))), Y1 is shape.max_f(y(draw.first(P)), y(draw.second(P))),
    CX is (X0 + X1) / 2.0, CY is (Y0 + Y1) / 2.0,
    A is (X1 - X0) / 2.0, B is (Y1 - Y0) / 2.0,
    M is shape.max_f(A, B),
    shape.ell_rows(CX, CY, A, B, rotation(P),
                   f64.floor_to_i64(CY - M) - 1, f64.floor_to_i64(CY + M) + 1,
                   f64.floor_to_i64(CX - M) - 1, f64.floor_to_i64(CX + M) + 1).
```

The two checks of the rotation and attribute criteria (AC-PXL-010.2, AC-PXL-013.3) are definitions so that a criterion can pass them as functions:

```noema shape.outline_checks
def shape.corner_error :: stroke_input -> int -> f64.
shape.corner_error(P, K) :=
    shape.distance_to_cell(x(array.at(shape.rotated_corners(P), K)), y(array.at(shape.rotated_corners(P), K)),
                           array.at(shape.outline_corners(P), K)).

def shape.corner_within :: f64 -> stroke_input -> int -> bool.
shape.corner_within(Bound, P, K) := shape.corner_error(P, K) =< Bound.

def shape.cell_filled :: stroke_input -> (int, int) -> bool.
shape.cell_filled(P, Cell) := array.any(shape.fill_cells(P), draw.same_cell(Cell)).

def shape.attrs_equal :: (f64, f64) -> (f64, f64) -> bool.
shape.attrs_equal(V, A) := A == V.

def shape.edge_carries :: stroke_input -> int -> (f64, f64) -> bool.
shape.edge_carries(P, I, V) := array.all(shape.edge_cell_attributes(P, I), shape.attrs_equal(V)).

def shape.edge_carries_next :: stroke_input -> int -> bool.
shape.edge_carries_next(P, I) := shape.edge_carries(P, I, shape.vertex_attributes(array.at(points(P), I + 1))).
```

### 4.2 Filled Contour and Polygon (REQ-PXL-831)

Contour and Polygon with `settings.shape_filled = true` (the default, ADR-1182) write the interior of their path and then its outline. [checks: AC-PXL-831.4]

- **The path.** For Polygon, the vertices `v_0 … v_{n−1}` of the payload; for Contour, the freehand samples. The path is closed by the implicit edge from the last vertex to the first, whatever the value of `closed`:
  `closed` decides only whether the outline pass draws that edge (§3.6). A path with fewer than 3 distinct snapped vertices, or whose snapped vertices are collinear, has an empty interior and is not an error
  (`selection/shapes-and-wand.md` §2.3 step 4 decides degeneracy; the outline pass still draws).
- **The interior.** The interior `I(V)` is the even-odd centre test of `selection/shapes-and-wand.md` §2.3 on the snapped vertices (ADR-0480: each coordinate `c` is replaced by `round_half_even(c · 65536) / 65536`): a cell is in the interior
  when the number of edges `(a, b)` with `(a.y > py) ≠ (b.y > py)` and crossing abscissa `xc > px` is odd, with `(px, py) = (i + 0.5, j + 0.5)` the cell centre. A self-crossing path therefore leaves the overlap uncovered, and a path traced
  twice has an empty interior. The test is evaluated per row: for the row of `py` every edge's `xc` is computed once, in the order of §2.3, and the cells of the row are decided from those values (the result is the per-cell test).
  Only cells inside the clip of `stroke-model.md` §4 step 9 are evaluated, and their count counts toward `limit.stamp_cells_max` (err:draw.work_limit_exceeded).
- **Passes.** Step 5 (symmetry) acts on the path: each enabled copy of `symmetry-dynamics.md` §2.2, in the order original, H, V, HV, has the mirrored vertices. (1) Interior pass: for each copy in that order, each
  interior cell in row-major order receives one `ink_apply` (`ink-modes.md` §2) with `src = colour` and `a8 = ink.effective_a8(255, ink_opacity)` (`ink-modes.md` §2.6); the brush and the dynamics are not used. (2) Outline pass: the outline of §3.5 or §3.6 runs through steps 3 to 8
  of `stroke-model.md` §4 exactly as for `shape_filled = false`, with the brush, the ink and the dynamics of the payload. A cell in the interior and on the outline therefore receives two applications, as a cell visited twice by
  a stroke does (step 8). Steps 9 and 10 apply to both passes.
- **`shape_filled = false`.** The interior pass does not run, and the result is the outline of REQ-PXL-012 and REQ-PXL-013 unchanged (area "none" of §1.1). This form is an Eidovra addition (ADR-1182).
- **Pixel-perfect** is not offered for these tools (`pencil-eraser-spray.md` §2.2), so the outline pass is never thinned.
[checks: PC-C2-43, AC-PXL-831.5, AC-PXL-831.6, AC-PXL-831.7, AC-PXL-831.8, AC-PXL-831.9, AC-PXL-831.10, AC-PXL-831.11, AC-PXL-831.12]

```noema shape.filled_path
def shape.snap_coord :: f64 -> f64.
shape.snap_coord(C) := f64.of_int(f64.round_half_even(C * 65536.0)) / 65536.0.

def shape.edge_crosses_right :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> bool.
shape.edge_crosses_right(Ax, Ay, Bx, By, Px, Py) :=
    ( (Ay > Py) \== (By > Py) -> Ax + (Py - Ay) * (Bx - Ax) / (By - Ay) > Px ; false ).

def shape.edge_cross :: array((f64, f64)) -> int -> f64 -> f64 -> bool.
shape.edge_cross(Vs, K, Px, Py) :=
    shape.edge_crosses_right(fst(array.at(Vs, K)), snd(array.at(Vs, K)),
                             fst(array.at(Vs, (K + 1) rem array.len(Vs))), snd(array.at(Vs, (K + 1) rem array.len(Vs))), Px, Py).

def shape.interior_cell :: array((f64, f64)) -> int -> int -> bool.
shape.interior_cell(Vs, I, J) :=
    Px is f64.of_int(I) + 0.5,
    Py is f64.of_int(J) + 0.5,
    array.count(array.tabulate(array.len(Vs), K, shape.edge_cross(Vs, K, Px, Py)), F => F) rem 2 == 1.

def shape.filled_path_cells :: stroke_input -> array((int, int)).
shape.filled_path_cells(P) :=
    ( shape_filled(settings(P)) == false -> draw.centre_cells(P)
    ; array.concat(shape.interior_cells_all_copies(P), draw.centre_cells(P)) ).
```

### 4.3 Rounded rectangles: corner radius (REQ-PXL-832)

Rectangle and FilledRectangle read `settings.corner_radius` (`u16`, pixels, default 0). With `a = (x1 − x0)/2`, `b = (y1 − y0)/2` (the half-widths of §3.4) the **effective radius** is
`rr = min(corner_radius, a, b)` in `f64`, so a radius that is larger than half the shorter side is the largest radius that fits, and every value is valid (no error code exists for the radius). [checks: AC-PXL-832.9, AC-PXL-832.2]

- **Radius 0 and `rr = 0`.** `rr = 0` is the unrounded rectangle: §3.3 and §4 apply unchanged, bit for bit. A radius of 0 changes nothing.
- **The shape.** The rounded rectangle is the set of points at distance at most `rr` from the inner rectangle `[x0 + rr, x1 − rr] × [y0 + rr, y1 − rr]`, in the rectangle's own frame (centre `c`). It is rounded first and then
  rotated about `c` by `rotation` with the matrix of §2, so the radius is the same in the rotated shape and `shape_rotation` does not change it.
- **Filled cells (FilledRectangle).** With `q = R(−θ)·(centre − c)` as in §4, `ex = max(|q.x| − (a − rr), 0.0)` and `ey = max(|q.y| − (b − rr), 0.0)`, the cell is inside when `ex² + ey² ≤ rr² + 1e−9`. The ink and clip rules of §4 apply,
  and so does the symmetry rule of §4 (each copy is a rounded rectangle with the same `rr`, the rotation of `symmetry-dynamics.md` §2.6 and the mirrored centre).
- **Outline (Rectangle).** The outline samples are, for the corners in the order top-left, top-right, bottom-right, bottom-left (the order of §3.3), the points of the quarter arc about the corner centre
  `(±(a − rr), ±(b − rr))`: `c + R(θ)·(corner centre + rr·(cos φ_m, sin φ_m))`, `m = 0..=Na`, `Na = max(limit.corner_radius_arc_min, ceil(2·rr))`, with `φ` running over `[π, 3π/2]`, `[3π/2, 2π]`, `[0, π/2]`, `[π/2, π]`
  for the four corners in that order, `φ_m = φ_start + (π/2)·m/Na`, and `cos`, `sin` from libm. The outline is the 4·(Na + 1) samples in that order, then the return to the first, joined by Bresenham as in §3 (a straight edge is the
  Bresenham line between the last point of one arc and the first point of the next). Pressure of every sample is `(p0 + p1)/2` and the time of sample `m` of `M = 4·(Na + 1)` is `t0 + floor((t1 − t0)·m/M)`, the return taking sample 0's
  values (the rule of the Ellipse in §3).
- **Interaction with rotation.** Rotation applies to the arcs and the straight edges together, and the filled test rotates the cell centre into the shape's frame, so a rounded rectangle at rotation θ equals the rounded rectangle at rotation 0 rotated by θ.
- **Other tools.** `corner_radius` is stored for every tool and read only by Rectangle, FilledRectangle and RectangularMarquee (`colour.md` §3 rule 7); on any other tool it has no effect. The marquee has its own rule
  (`selection/shapes-and-wand.md` §2.4 and ADR-1183 item 3).
[checks: PC-C2-45, AC-PXL-832.13, AC-PXL-832.10, AC-PXL-832.11, AC-PXL-832.12, AC-PXL-832.2]

The cell rule is defined for `rr > 0` only; `rr = 0` is the rule of §4, so the function is not reached with it. [checks: PC-C2-46]

```noema shape.rounded
def shape.eff_radius :: f64 -> f64 -> f64 -> f64.
shape.eff_radius(R, A, B) := shape.min_f(R, shape.min_f(A, B)).

def shape.rounded_inside :: f64 -> f64 -> f64 -> f64 -> f64 -> bool.
shape.rounded_inside(Qx, Qy, A, B, Rr) :=
    Ex is shape.max_f(f64.abs(Qx) - (A - Rr), 0.0),
    Ey is shape.max_f(f64.abs(Qy) - (B - Rr), 0.0),
    Ex * Ex + Ey * Ey =< Rr * Rr + 1.0e-9.

def shape.rounded_sdf :: f64 -> f64 -> f64 -> f64 -> f64 -> f64.
shape.rounded_sdf(Qx, Qy, A, B, Rr) :=
    Ex is f64.abs(Qx) - (A - Rr),
    Ey is f64.abs(Qy) - (B - Rr),
    f64.sqrt(shape.max_f(Ex, 0.0) * shape.max_f(Ex, 0.0) + shape.max_f(Ey, 0.0) * shape.max_f(Ey, 0.0))
        + shape.min_f(shape.max_f(Ex, Ey), 0.0) - Rr.

def shape.rounded_cell_inside :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> int -> int -> bool.
shape.rounded_cell_inside(X0, X1, Y0, Y1, Theta, Radius, I, J) :=
    A is (X1 - X0) / 2.0,
    B is (Y1 - Y0) / 2.0,
    Dx is f64.of_int(I) + 0.5 - (X0 + X1) / 2.0,
    Dy is f64.of_int(J) + 0.5 - (Y0 + Y1) / 2.0,
    Qx is math.cos(Theta) * Dx + math.sin(Theta) * Dy,
    Qy is math.cos(Theta) * Dy - math.sin(Theta) * Dx,
    Rr is shape.eff_radius(Radius, A, B),
    ( Rr == 0.0 -> unreachable("shape.rounded.zero-radius") ; shape.rounded_inside(Qx, Qy, A, B, Rr) ).
```

## 5. Symmetry and dynamics for shapes

- Symmetry applies to every outline (§3): each mirrored copy is built from the mirrored input points and gets
  its own path (`symmetry-dynamics.md` §2). Filled shapes are mirrored too, as the pipeline of §4 states:
  the cells of each copy are written.
- The rotation of a mirrored copy is the rotation of `symmetry-dynamics.md` §2.6: `−rotation` for the H and V
  copies and `+rotation` for the HV copy.
- Dynamics apply to outlines by stroke-model §4 step 4 with the velocity of the outline path. Filled shapes use
  `a8 = ink_opacity` (`ink-modes.md` §2.6; 255 at the default), and size dynamics do not change their area.
[checks: AC-PXL-1440.3, AC-PXL-1440.4, AC-PXL-028.4]

## 6. Acceptance criteria

### REQ-PXL-008 — Line

- **Statement:** The Line writes the Bresenham cells between the two input cells, with the brush, ink and colour of the payload.
- **Priority:** must

#### AC-PXL-008.1 — Line cells

- **Criterion:** For 10,000 random pairs of input points in `[0, 512)²`, with a 1-pixel Round brush and Simple ink, the changed cells equal the Bresenham cells from `cell(p0)` to `cell(p1)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 511), range(int, 0, 511)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(512, 512), Rgba()), P is fx.stroke_input(F, Line(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               E is stroke.bresenham(shape.point_cell(draw.first(P)), shape.point_cell(draw.second(P))),
               (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))).
evidence := sampled(10000).
```

#### AC-PXL-008.3 — Bresenham is direction-symmetric and golden

- **Criterion:** For 10,000 random endpoint pairs in `[0, 512)²`, `bresenham(A, B)` equals `bresenham(B, A)` reversed, element for element, and equals RAS `line_pixels(A.x, A.y, B.x, B.y)` when `A ≤ B` in lexicographic order and its reverse otherwise (the line has one owner, RAS). The golden case `bresenham((0,0), (4,2))` equals `[(0,0),(1,1),(2,1),(3,2),(4,2)]`, and the slope-minus-one-half golden `bresenham((0,0), (4,−2))` equals `[(0,0),(1,−1),(2,−1),(3,−2),(4,−2)]`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Ends, array((range(int, 0, 511), range(int, 0, 511)), 2, 2),
        holds((A is array.at(Ends, 0), B is array.at(Ends, 1),
               stroke.bresenham(A, B) == stroke.reversed(stroke.bresenham(B, A))
               and stroke.bresenham(A, B) == ( (fst(A) < fst(B) or (fst(A) == fst(B) and snd(A) =< snd(B)))
                      -> raster.line_pixels(fst(A), snd(A), fst(B), snd(B))
                      ; stroke.reversed(raster.line_pixels(fst(B), snd(B), fst(A), snd(A))) ))))
    & holds(stroke.bresenham((0, 0), (4, 2)) == [(0, 0), (1, 1), (2, 1), (3, 2), (4, 2)])
    & holds(stroke.bresenham((0, 0), (4, -2)) == [(0, 0), (1, -1), (2, -1), (3, -2), (4, -2)]).
evidence := [sampled(10000), concrete, concrete].
```

#### AC-PXL-008.2 — Shift snap

- **Criterion:** For 10,000 random second points with the Shift constraint, the snapped second point is the cell centre of `gesture.snap_point` of the cell of the first point and the cell of the second point (`classic-gaps/action-modifiers.md` §6), and the direction of the snapped segment is one of the five directions of its quadrant. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(shape.shift_snap(draw.first(P), draw.second(P)) == shape.reference_shift_snap(draw.first(P), draw.second(P)))
        & holds(gesture.snap_direction(shape.shift_snap(draw.first(P), draw.second(P)), draw.first(P)) == true)).
evidence := sampled(gen.ShiftLineStroke(512), 10000).
```

#### AC-PXL-008.4 — Line outline attributes

- **Criterion:** For every Line stroke, each outline sample has the pressure and the time of the input it comes from, as the Line row of the §3 attribute table states. Fails when an outline sample's pressure or time differs from those of its input.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Line()) => holds(array.all(shape.line_outline_samples(P), S => pressure(S) == pressure(shape.source_input(P, S)) and t_us(S) == t_us(shape.source_input(P, S))))).
evidence := universal.
```

### REQ-PXL-009 — Curve

- **Statement:** The Curve is the quadratic or cubic Bézier of §3.2 with the sample count of §3.2.
- **Priority:** must

#### AC-PXL-009.1 — Curve samples

- **Criterion:** For 2,000 random curves with 2, 3 and 4 points, the centre cells equal the §3.2 construction, computed in `f64` with the stated formulas. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 4),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, Curve(), Rgba(Rgba8(0, 0, 0, 255)), Cells), draw.centre_cells(P) == shape.curve_centres(P)))).
evidence := sampled(2000).
```

#### AC-PXL-009.2 — Curve outline attributes

- **Criterion:** For 2,000 random curves with 2, 3 and 4 points and random pressures and times, the pressure and time of each outline sample equal the §3 table (`(1 − t_k)·p_start + t_k·p_end` and `t_start + floor((t_end − t_start)·k/N)`) computed in `f64` and integer arithmetic, and the control points do not affect them. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Pts, array(stroke_sample, 2, 4),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()),
               P is fx.with_points(fx.stroke_input(F, Curve(), Rgba(Rgba8(0, 0, 0, 255)), [(0, 0), (1, 1)]), Pts),
               array.len(shape.outline_samples(P)) >= 3
               and array.all(array.range(0, array.len(shape.outline_samples(P)) - 1),
                   K => pressure(array.at(shape.outline_samples(P), K)) == (1.0 - f64.of_int(K) / f64.of_int(array.len(shape.outline_samples(P)) - 1)) * pressure(draw.first(P)) + f64.of_int(K) / f64.of_int(array.len(shape.outline_samples(P)) - 1) * pressure(array.at(points(P), array.len(points(P)) - 1))
                        and t_us(array.at(shape.outline_samples(P), K)) == t_us(draw.first(P)) + f64.floor_to_i64(f64.of_int(t_us(array.at(points(P), array.len(points(P)) - 1)) - t_us(draw.first(P))) * f64.of_int(K) / f64.of_int(array.len(shape.outline_samples(P)) - 1)))))).
evidence := sampled(2000).
```

#### AC-PXL-009.3 — Curve points outside the canvas

- **Criterion:** For every Curve with points outside the canvas, the curve is not clamped to the canvas first, and the points outside are clipped at step 9 of stroke-model §4. Fails when the curve is clamped before clipping or the outside points are clipped at another step.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Curve() and array.any(points(P), Q => shape.outside_canvas(Q))) => holds(shape.clamp_before_clip(P) == false and shape.outside_points_clip_step(P) == 9)).
evidence := universal.
```

### REQ-PXL-010 — Rectangle and filled rectangle

- **Statement:** The Rectangle outlines and the Filled Rectangle covers the cells of §3.3 and §4.
- **Priority:** must

#### AC-PXL-010.1 — Outline and fill

- **Criterion:** For 5,000 random rectangles (rotation 0) of size up to 256, the Rectangle's changed cells equal the four Bresenham edges of §3.3, and the FilledRectangle's changed cells equal the cells of §4. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), Cells), E is shape.rect_outline(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))
        & holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), Cells), E is shape.fill_cells(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))).
evidence := sampled(5000).
```

#### AC-PXL-010.2 — Rotation

- **Criterion:** For 1,000 random rectangles with rotation θ drawn from `[−π, π]` (the range of `StrokeInput.rotation`), every outline corner cell lies within 1 cell of the continuous rotated corner, and the FilledRectangle contains every cell whose centre is at least 1 unit inside the rotated boundary. Zero violations.
- **Verification:** property
- **Class:** approximate (1 cell and 1 unit)

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               array.all(shape.corner_within(1.0, P), array.range(0, 3)))))
    & all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), FilledRectangle(), fx.settings(state(F), FilledRectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               array.all(shape.cells_inside_by(Q, 1.0), C => obs.pixel(fx.after(fx.stroke(F, Q), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C)))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-010.3 — Rotation comes from the tool setting

- **Criterion:** For 1,000 random rectangle drags with `settings.shape_rotation = θ` (θ finite, `|θ| ≤ π`), the payload's `rotation` equals θ exactly; a non-zero `rotation` on Line returns err:draw.invalid_settings. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.with_shape_rotation(fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), snd(D)), rotation(P) == shape_rotation(settings(P)))))
    & all(T, range(f64, -3.141592653589793, 3.141592653589793),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is StrokeInput(fixture.target(F), Line(), fx.settings(state(F), Line()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points([(0, 0), (1, 1)]), false, T, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), fx.refused(fx.stroke(F, P)) == "draw.invalid_settings"))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-010.4 — Rotated outline cells

- **Criterion:** For every unrounded Rectangle (`corner_radius` 0, or `rr` 0) with rotation not 0, the corners are c + R(theta)(corner - c), reduced to cells by floor and closed, and the edges are the Bresenham cells between consecutive corners. Fails when a corner cell is not the floor of the rotated corner or an edge is not the Bresenham line between consecutive corners.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Rectangle() and rotation(P) \== 0.0 and (corner_radius(settings(P)) == 0 or shape.rr(P) == 0.0)) => holds(shape.rect_corner_cells(P) == array.map(shape.floor_cell, shape.rotated_corner_points(P)) and shape.rect_edge_cells(P) == array.map(stroke.bresenham, shape.corner_pairs_closed(P)))).
evidence := universal.
```

#### AC-PXL-010.5 — Rotated filled rectangle test

- **Criterion:** For every FilledRectangle with rotation not 0, a cell is inside when, with q = R(-theta)(centre - c), |q.x| is at most (x1 - x0)/2 + 1e-9 and |q.y| is at most (y1 - y0)/2 + 1e-9, and the filled cells are exactly the cells that pass this test. Fails when a candidate cell passes the test but is not filled, or is filled without passing it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == FilledRectangle() and rotation(P) \== 0.0 and corner_radius(settings(P)) == 0) => holds(array.all(shape.candidate_cells(P), Cell => shape.fill_contains(Cell, P) == ((f64.abs(shape.q_x(P, Cell)) =< (shape.x1(P) - shape.x0(P)) / 2.0 + 1.0e-9) and (f64.abs(shape.q_y(P, Cell)) =< (shape.y1(P) - shape.y0(P)) / 2.0 + 1.0e-9))))).
evidence := universal.
```

#### AC-PXL-010.6 — Rectangle outline attributes

- **Criterion:** For every unrotated or rounded Rectangle outline, the samples are the corners k = 0..3 and then the return to corner 0; each has pressure (p0 + p1)/2, sample k has time t0 + floor((t1 - t0)·k/4), and the return takes the time and pressure of corner 0. Fails when a sample's pressure or time differs from these values, or the sample count is not five.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Rectangle() and (rotation(P) == 0.0 or corner_radius(settings(P)) \== 0)) => holds(array.len(shape.rect_outline_samples(P)) == 5 and array.all(array.range(0, 4), K => pressure(array.at(shape.rect_outline_samples(P), K)) == (pressure(draw.first(P)) + pressure(draw.second(P))) / 2.0 and t_us(array.at(shape.rect_outline_samples(P), K)) == t_us(draw.first(P)) + f64.floor_to_i64(f64.of_int(t_us(draw.second(P)) - t_us(draw.first(P))) * f64.of_int(K) / 4.0)) and pressure(array.at(shape.rect_outline_samples(P), 4)) == (pressure(draw.first(P)) + pressure(draw.second(P))) / 2.0 and t_us(array.at(shape.rect_outline_samples(P), 4)) == t_us(array.at(shape.rect_outline_samples(P), 0)))).
evidence := universal.
```

### REQ-PXL-011 — Ellipse and filled ellipse

- **Statement:** The Ellipse outline and the Filled Ellipse follow §3.4 and §4.
- **Priority:** must

#### AC-PXL-011.1 — Ellipse outline

- **Criterion:** For 1,000 random ellipses with radii up to 128 and rotations in `[−π, π]` (the range of `StrokeInput.rotation`; `stroke-model.md` §2 rule 4), every outline cell's centre `(i + 0.5, j + 0.5)` is within 1.5 pixels of the continuous ellipse, and every continuous ellipse point lies within 1.5 pixels of the square of an outline cell. The continuous ellipse is sampled at 4,096 equal parameter steps (`shape.ell_dense`), so the distances are those of the sampled curve, whose error is far below 0.01 pixel at radii up to 128. The first direction is measured to the cell centre, which is stricter than to the cell area. Zero violations.
- **Verification:** property
- **Class:** approximate (1.5 px)

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is StrokeInput(fixture.target(F), Ellipse(), fx.settings(state(F), Ellipse()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               shape.cells_to_ellipse_distance(P) =< 1.5 and shape.ellipse_to_cells_distance(P) =< 1.5))).
evidence := sampled(1000).
```

#### AC-PXL-011.2 — Filled ellipse

- **Criterion:** For 1,000 random filled ellipses, the changed cells equal the §4 set exactly, and the set is symmetric under the mirror of the ellipse axes when `rotation = 0`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, FilledEllipse(), Rgba(Rgba8(0, 0, 0, 255)), Cells), (array.all(shape.fill_cells(P), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.fill_cells(P))), Err(_) => false ])))))
    & all(P, stroke_input,
        holds(rotation(P) == 0.0)
        => holds(array.all(shape.fill_cells(P),
                Cell => array.any(shape.fill_cells(P), draw.same_cell(shape.cell_xy((shape.min_f(x(draw.first(P)), x(draw.second(P))) + shape.max_f(x(draw.first(P)), x(draw.second(P)))) - (f64.of_int(draw.cell_x(Cell)) + 0.5), f64.of_int(draw.cell_y(Cell)) + 0.5)))
                        and array.any(shape.fill_cells(P), draw.same_cell(shape.cell_xy(f64.of_int(draw.cell_x(Cell)) + 0.5, (shape.min_f(y(draw.first(P)), y(draw.second(P))) + shape.max_f(y(draw.first(P)), y(draw.second(P)))) - (f64.of_int(draw.cell_y(Cell)) + 0.5))))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-011.3 — Zero-width and zero-height ellipses

- **Criterion:** For 1,000 random filled ellipses with `a = 0` or `b = 0` (or both), the changed cells equal the three-case set of §4 exactly, including the empty set when the centre is not on a cell-centre line. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()),
               P is fx.stroke_input(F, FilledEllipse(), Rgba(Rgba8(0, 0, 0, 255)), [(fst(array.at(Cells, 0)), snd(array.at(Cells, 0))), (fst(array.at(Cells, 0)), snd(array.at(Cells, 1)))]),
               Q is fx.stroke_input(F, FilledEllipse(), Rgba(Rgba8(0, 0, 0, 255)), [(fst(array.at(Cells, 0)), snd(array.at(Cells, 0))), (fst(array.at(Cells, 1)), snd(array.at(Cells, 0)))]),
               (array.all(shape.fill_cells(P), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.fill_cells(P))), Err(_) => false ]))
               and (array.all(shape.fill_cells(Q), C => obs.pixel(fx.after(fx.stroke(F, Q), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, Q), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.fill_cells(Q))), Err(_) => false ]))))).
evidence := sampled(1000).
```

#### AC-PXL-011.4 — Mirrored filled shapes

- **Criterion:** For 1,000 random filled rectangles and filled ellipses (rotation in `[−π, π]`) with each of the three enabled-axis combinations H, V and HV and random integer axes, the written cells equal the union of the cells of each copy computed by §4 from the copy's centre and the rotation of `symmetry-dynamics.md` §2.6. For rotation 0 each copy's cells equal the cell mirrors of the original cells (`symmetry-dynamics.md` §2.3). The recorded number of ink applications at each cell equals the number of copies that contain it. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
    all(K, one_of(int, [0, 1, 2]),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()),
               P is StrokeInput(fixture.target(F), FilledRectangle(), fx.settings(state(F), FilledRectangle()), SymmetrySettings(K == 0 or K == 2, K == 1 or K == 2, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(Cells), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               E is array.fold(shape.concat_cells, [], array.map(shape.fill_cells, symmetry.copies(P))),
               (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))
               and array.all(E, Cell => draw.ink_count(P, Cell) == array.len(array.filter(shape.fill_contains(Cell), symmetry.copies(P)))))))).
evidence := sampled(1000).
```

#### AC-PXL-011.5 — Ellipse sample sequence

- **Criterion:** For the Ellipse with corners `(0.5, 0.5)` and `(4.5, 4.5)`, `rotation = 0`, pressures `p0 = 1.0`, `p1 = 0.5` and times `t0 = 0`, `t1 = 160` ms: `N = 16` and the sample cells in order are `(4,2) (4,3) (3,3) (3,4) (2,4) (1,4) (1,3) (0,3) (0,2) (0,1) (1,1) (1,0) (2,0) (3,0) (3,1) (4,1)`, followed by the return segment from `(4,1)` to `(4,2)`. Every sample has pressure 0.75, sample `k` has time `10·k` ms, and the return carries time 0 and pressure 0.75. The sequence `shape.ellipse_outline_samples` has 17 entries: the 16 samples `k = 0..15` and the return entry, which is sample 0 again (cell `(4,2)`, pressure 0.75, time 0). The formal statement counts those 17 entries.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.map(shape.point_cell, shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0))
                   == [(4, 2), (4, 3), (3, 3), (3, 4), (2, 4), (1, 4), (1, 3), (0, 3), (0, 2), (0, 1), (1, 1), (1, 0), (2, 0), (3, 0), (3, 1), (4, 1), (4, 2)]
                   and array.len(shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0)) == 17
                   and array.all(array.range(0, 16), K => pressure(array.at(shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0), K)) == 0.75 and t_us(array.at(shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0), K)) == 10000 * K)
                   and pressure(array.at(shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0), 16)) == 0.75 and t_us(array.at(shape.ellipse_outline_samples(StrokeSample(0.5, 0.5, 1.0, Down(), (0.0, 0.0), false, 0), StrokeSample(4.5, 4.5, 0.5, Up(), (0.0, 0.0), false, 160000), 0.0), 16)) == 0
                   and stroke.bresenham((4, 1), (4, 2)) == [(4, 1), (4, 2)]).
evidence := concrete.
```

#### AC-PXL-011.6 — Ellipse cells are the §3.4 sequence

- **Criterion:** For 1,000 random Ellipse strokes with rotations in `[−π, π]` (`stroke-model.md` §2 rule 4), the cells the stroke
  writes before clipping (`draw.slice_cells`) equal the closed outline of §3.4 (`shape.ellipse_outline`), entry for entry, and
  the two are computed from the payload alone, so a preview and a commit of the same payload agree (INV-PXL-004). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Ellipse() and draw.cells_supported(P))
        => holds(draw.slice_cells(P) == shape.ellipse_outline(P))).
evidence := sampled(1000).
```

#### AC-PXL-011.7 — Filled ellipse cells are the §4 set, with no stamp work

- **Criterion:** For 1,000 random FilledEllipse strokes, including the degenerate axes `a = 0` and `b = 0`, rotations in `[−π, π]`
  and the default ink, the cells the stroke writes before clipping equal `shape.ellipse_fill_cells` in row-major order, every
  one of them passes the exact test of §4, and `draw.stamp_work` is 0 (step 8 is skipped). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == FilledEllipse() and draw.cells_supported(P))
        => holds(draw.slice_cells(P) == shape.ellipse_fill_cells(P)
                 and array.all(draw.slice_cells(P), Cell => shape.ell_inside_of(P, draw.cell_x(Cell), draw.cell_y(Cell)))
                 and draw.stamp_work(P) == 0)).
evidence := sampled(1000).
```

#### AC-PXL-011.8 — Degenerate ellipse outline

- **Criterion:** For every Ellipse with a = 0 or b = 0, the outline collapses to a segment, and the cells written (draw.slice_cells) are the output of the same procedure as the general outline of §3.4 (shape.ellipse_outline). Fails when the degenerate outline is not a segment or the cells written differ from the output of that procedure.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Ellipse() and (shape.half_width(P) == 0.0 or shape.half_height(P) == 0.0)) => holds(draw.slice_cells(P) == shape.ellipse_outline(P) and shape.is_segment(shape.ellipse_outline(P)))).
evidence := universal.
```

#### AC-PXL-011.9 — Ellipse outline sample attributes

- **Criterion:** For every Ellipse outline with N samples, sample k (k = 0..N-1) has pressure (p0 + p1)/2 and time t0 + floor((t1 - t0)·k/N), and the return entry takes the time and pressure of sample 0. Fails when a sample's pressure or time differs from these values, or the return entry differs from sample 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Ellipse()) => holds(array.all(array.range(0, shape.ellipse_sample_count(P)), K => pressure(array.at(shape.ellipse_outline_samples_of(P), K)) == (pressure(draw.first(P)) + pressure(draw.second(P))) / 2.0 and t_us(array.at(shape.ellipse_outline_samples_of(P), K)) == t_us(draw.first(P)) + f64.floor_to_i64(f64.of_int(t_us(draw.second(P)) - t_us(draw.first(P))) * f64.of_int(K) / f64.of_int(shape.ellipse_sample_count(P)))) and array.at(shape.ellipse_outline_samples_of(P), shape.ellipse_sample_count(P)) == array.at(shape.ellipse_outline_samples_of(P), 0))).
evidence := universal.
```

### Helpers of the criteria of REQ-PXL-010 and REQ-PXL-011

The criteria above name these functions. They are definitions of this section, so that each criterion is checked by its
definitions and not by an assumed one: `shape.fill_cells` is the cell set of the filled shape of the payload's tool (§4),
`draw.ink_count` is the number of ink applications at a cell that §4 prescribes (one per copy that contains it), and the
distances of AC-PXL-011.1 are measured to the sampled continuous ellipse (4,096 steps) and to the cell squares.

```noema shape.criteria
def shape.fill_cells :: stroke_input -> array((int, int)).
shape.fill_cells(P) :=
    case(tool(settings(P)),
         [ FilledRectangle() => shape.frect_cells(P), FilledEllipse() => shape.ellipse_fill_cells(P), _ => [] ]).

def shape.concat_cells :: array((int, int)) -> array((int, int)) -> array((int, int)).
shape.concat_cells(Acc, Cs) := array.concat(Acc, Cs).

def shape.fill_contains :: (int, int) -> stroke_input -> bool.
shape.fill_contains(Cell, P) := array.any(shape.fill_cells(P), draw.same_cell(Cell)).

def symmetry.mirror_fill :: stroke_input -> pxl_symmetry_element -> array((int, int)).
symmetry.mirror_fill(P, E) := array.map(symmetry.element_cell(E, symmetry(P)), shape.fill_cells(P)).

def symmetry.cell_mirrors :: stroke_input -> array(array((int, int))).
symmetry.cell_mirrors(P) := array.map(symmetry.mirror_fill(P), symmetry.elements(symmetry(P))).

def draw.ink_count :: stroke_input -> (int, int) -> int.
draw.ink_count(P, Cell) := array.len(array.filter(shape.fill_contains(Cell), symmetry.copies(P))).

def shape.dist :: f64 -> f64 -> f64 -> f64 -> f64.
shape.dist(AX, AY, BX, BY) := f64.sqrt((AX - BX) * (AX - BX) + (AY - BY) * (AY - BY)).

def shape.ell_dense :: stroke_input -> int -> stroke_sample.
shape.ell_dense(P, K) :=
    X0 is shape.min_f(x(draw.first(P)), x(draw.second(P))), X1 is shape.max_f(x(draw.first(P)), x(draw.second(P))),
    Y0 is shape.min_f(y(draw.first(P)), y(draw.second(P))), Y1 is shape.max_f(y(draw.first(P)), y(draw.second(P))),
    shape.ell_sample((X0 + X1) / 2.0, (Y0 + Y1) / 2.0, (X1 - X0) / 2.0, (Y1 - Y0) / 2.0, rotation(P), 4096, K,
                     draw.first(P), draw.second(P)).

def shape.cell_centre_gap_step :: stroke_input -> (int, int) -> f64 -> int -> f64.
shape.cell_centre_gap_step(P, Cell, Acc, K) :=
    D is shape.ell_dense(P, K),
    shape.min_f(Acc, shape.dist(f64.of_int(draw.cell_x(Cell)) + 0.5, f64.of_int(draw.cell_y(Cell)) + 0.5, x(D), y(D))).

def shape.cell_to_ellipse :: stroke_input -> (int, int) -> f64.
shape.cell_to_ellipse(P, Cell) :=
    array.fold(shape.cell_centre_gap_step(P, Cell), 1000000.0, array.tabulate(4096, K, K)).

def shape.cell_gap_step :: stroke_input -> f64 -> (int, int) -> f64.
shape.cell_gap_step(P, Acc, Cell) := shape.max_f(Acc, shape.cell_to_ellipse(P, Cell)).

def shape.cells_to_ellipse_distance :: stroke_input -> f64.
shape.cells_to_ellipse_distance(P) :=
    array.fold(shape.cell_gap_step(P), 0.0, shape.ellipse_outline(P)).

def shape.square_dist :: (int, int) -> f64 -> f64 -> f64.
shape.square_dist(Cell, PX, PY) :=
    DX is shape.max_f(0.0, shape.max_f(f64.of_int(draw.cell_x(Cell)) - PX, PX - (f64.of_int(draw.cell_x(Cell)) + 1.0))),
    DY is shape.max_f(0.0, shape.max_f(f64.of_int(draw.cell_y(Cell)) - PY, PY - (f64.of_int(draw.cell_y(Cell)) + 1.0))),
    f64.sqrt(DX * DX + DY * DY).

def shape.point_cells_step :: f64 -> f64 -> f64 -> (int, int) -> f64.
shape.point_cells_step(PX, PY, Acc, Cell) := shape.min_f(Acc, shape.square_dist(Cell, PX, PY)).

def shape.point_to_cells :: stroke_input -> int -> f64.
shape.point_to_cells(P, K) :=
    D is shape.ell_dense(P, K),
    array.fold(shape.point_cells_step(x(D), y(D)), 1000000.0, shape.ellipse_outline(P)).

def shape.dense_step :: stroke_input -> f64 -> int -> f64.
shape.dense_step(P, Acc, K) := shape.max_f(Acc, shape.point_to_cells(P, K)).

def shape.ellipse_to_cells_distance :: stroke_input -> f64.
shape.ellipse_to_cells_distance(P) :=
    array.fold(shape.dense_step(P), 0.0, array.tabulate(4096, K, K)).
```

### REQ-PXL-012 — Contour

- **Statement:** The Contour outlines the closed freehand path by §3.5.
- **Priority:** must

#### AC-PXL-012.1 — Closed path

- **Criterion:** For 1,000 random freehand inputs, the closing segment of the outline (the cells after the last freehand cell, up to and including the first cell) equals the set `bresenham(last cell, first cell)` and runs from the last cell to the first cell. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(tool(settings(P)) == Contour())
        => holds(shape.closing_cells(P) == stroke.bresenham(array.at(shape.contour_cells(P), array.len(shape.contour_cells(P)) - 1), array.at(shape.contour_cells(P), 0)))).
evidence := sampled(1000).
```

#### AC-PXL-012.2 — Freehand Contour path rule

- **Criterion:** For every freehand Contour, its path follows the Pencil path rule of stroke-model §3.2, and its outline is the samples followed by the closing segment. Fails when the Contour path differs from the Pencil path of the same input or the outline is not the samples plus the closing segment.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Contour()) => holds(shape.contour_path_cells(P) == draw.pencil_path_cells(P) and shape.outline_cells(P) == array.concat(shape.contour_cells(P), shape.closing_cells(P)))).
evidence := universal.
```

### REQ-PXL-013 — Polygon

- **Statement:** The Polygon connects its vertices by §3.6 and closes it when `closed` is true.
- **Priority:** must

#### AC-PXL-013.1 — Vertex and closing edges

- **Criterion:** For 1,000 random polygons of 2 to 100 vertices, the changed cells equal the union of Bresenham edges of §3.6 (including the closing edge if `closed`). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 100),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells), E is shape.polygon_cells(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))).
evidence := sampled(1000).
```

#### AC-PXL-013.3 — Polygon and contour outline attributes

- **Criterion:** For 1,000 random polygons of 10 vertices with random pressures and times, each Bresenham fill-in cell of edge `v_i → v_{i+1}` carries the pressure and time of `v_{i+1}`, and the closing edge's cells carry the attributes of `v_0`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Pts, array(stroke_sample, 10, 10),
        all(Cl, bool,
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is StrokeInput(fixture.target(F), Polygon(), fx.settings(state(F), Polygon()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), Pts, Cl, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               array.all(array.range(0, array.len(points(P)) - 2), I => shape.edge_carries_next(P, I))
               and ( closed(P) -> shape.edge_carries(P, array.len(points(P)) - 1, shape.vertex_attributes(draw.first(P))) ; true ))))).
evidence := sampled(1000).
```

#### AC-PXL-013.2 — Vertex limit

- **Criterion:** A polygon with 10,001 vertices returns err:draw.too_many_points; one with 1 vertex returns err:draw.invalid_settings. Zero exceptions in 100 trials each.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), array.map(K => (K rem 32, 0), array.range(0, 10000))),
        fx.refused(fx.stroke(F, P)) == "draw.too_many_points"))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), [(0, 0)]),
        fx.refused(fx.stroke(F, P)) == "draw.invalid_settings")).
evidence := [concrete, concrete].
```

#### AC-PXL-013.4 — Polygon vertex range and cells

- **Criterion:** For every Polygon with 2 to 10,000 vertices, the vertices are accepted, with no error of the draw.too_many_points or draw.invalid_settings kind, and the cell of each vertex v_i is floor(v_i). Fails when a polygon in that range is refused or a vertex cell differs from floor(v_i).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 10000),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               fx.refused(fx.stroke(F, P)) \== "draw.too_many_points"
               and fx.refused(fx.stroke(F, P)) \== "draw.invalid_settings"
               and array.all(array.range(0, array.len(points(P)) - 1), I => shape.vertex_cell(P, I) == shape.floor_cell(array.at(points(P), I)))))).
evidence := sampled(1000).
```

#### AC-PXL-013.5 — Polygon geometry is ink-independent

- **Criterion:** For every Polygon, the polygon geometry does not depend on the ink: the cells are the same for any ink value. Fails when changing the ink of the payload changes the polygon cells.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 10),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P1 is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells), P2 is fx.stroke_input(F, Polygon(), Rgba(Rgba8(255, 255, 255, 255)), Cells), shape.polygon_cells(P1) == shape.polygon_cells(P2)))).
evidence := sampled(1000).
```

### REQ-PXL-831 — Contour and Polygon fill their interior

- **Statement:** With `shape_filled = true` (the default) Contour and Polygon write the even-odd interior of §4.2 and then the outline of REQ-PXL-012 and REQ-PXL-013; with `false` they write the outline only; a degenerate path has an empty interior and is not an error. Filled Contour and filled Polygon are not separate tools.
- **Priority:** must

#### AC-PXL-831.1 — Interior and outline

- **Criterion:** For 1,000 random Contour paths of 3 to 200 samples and 1,000 random closed and open Polygons of 3 to 100 vertices on a 256 × 256 canvas, each with `shape_filled = true`, a 1-pixel Round brush, Simple ink, no dynamics, and every combination of the symmetry axes (none, H, V, HV) with random integer axes, the set of changed cells equals the union of the interior cells of each copy (§4.2) and the outline cells of §3.5 or §3.6. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 3, 100),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells), E is shape.filled_path_cells(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ])))))
    & all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 3, 200),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is fx.stroke_input(F, Contour(), Rgba(Rgba8(0, 0, 0, 255)), Cells), E is shape.filled_path_cells(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-831.2 — The outline form

- **Criterion:** For 1,000 random Contour paths and 1,000 random Polygons with `shape_filled = false`, the changed cells equal the outline cells of REQ-PXL-012 (the freehand cells and the closing segment) and REQ-PXL-013 (the edges, with the closing edge only when `closed`), and no cell outside the outline changes. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 3, 100),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), false, corner_radius(settings(Q)), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), E is draw.centre_cells(P), (array.all(E, C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(E)), Err(_) => false ]))))).
evidence := sampled(1000).
```

#### AC-PXL-831.3 — Degenerate and overlapping paths

- **Criterion:** A Polygon of the vertices `(0,0) (8,0) (8,8) (0,8)` traced twice (eight vertices, closed) with `shape_filled = true` has an empty interior (the outline only); a Polygon of three collinear vertices `(0,0) (4,4) (8,8)` has an empty interior and returns Ok; the closed square `(0,0) (8,0) (8,8) (0,8)` has the interior cells `(i, j)` with `0 <= i <= 7` and `0 <= j <= 7`, 64 cells; a 3-vertex Polygon `(0,0) (8,0) (0,8)` has, by the centre test, the cell `(1, 1)` and not the cell `(7, 7)`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(shape.interior_of([(0.0, 0.0), (8.0, 0.0), (8.0, 8.0), (0.0, 8.0), (0.0, 0.0), (8.0, 0.0), (8.0, 8.0), (0.0, 8.0)])) == 0
       and array.len(shape.interior_of([(0.0, 0.0), (4.0, 4.0), (8.0, 8.0)])) == 0
       and array.len(shape.interior_of([(0.0, 0.0), (8.0, 0.0), (8.0, 8.0), (0.0, 8.0)])) == 64
       and array.any(shape.interior_of([(0.0, 0.0), (8.0, 0.0), (0.0, 8.0)]), C => C == (1, 1))
       and \+ array.any(shape.interior_of([(0.0, 0.0), (8.0, 0.0), (0.0, 8.0)]), C => C == (7, 7))).
evidence := concrete.
```

#### AC-PXL-831.4 — Interior pass before outline pass

- **Criterion:** For every Contour or Polygon with shape_filled true, the interior of its path is written first and then its outline, in that order. Fails when an outline pass is written before the interior pass.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape_filled(settings(P)) and (tool(settings(P)) == Contour() or tool(settings(P)) == Polygon())) => holds(shape.write_passes(P) == [Interior(), Outline()])).
evidence := universal.
```

#### AC-PXL-831.5 — Degenerate paths have an empty interior and are not errors

- **Criterion:** A path with fewer than 3 distinct snapped vertices, or whose snapped vertices are collinear, has an empty interior, and this is not an error. Fails when such a path has any interior cell or returns an error.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.len(shape.distinct_snapped(P)) < 3 or shape.snapped_collinear(P)) => holds(array.len(shape.filled_path_cells(P)) == 0 and shape.is_err(shape.path_result(P)) == false)).
evidence := universal.
```

#### AC-PXL-831.6 — Interior by even-odd rule with ADR-0480 rounding

- **Criterion:** For every filled path, a cell centre (i + 0.5, j + 0.5) of the snapped vertices, rounded as ADR-0480 gives, is in the interior when the number of edges (a, b) with (a.y > py) differing from (b.y > py) and crossing abscissa xc greater than px is odd. Fails when a cell's membership differs from this parity count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape.filled_path_cells(P) == shape.even_odd_cells(shape.snap_adr0480(P)))).
evidence := universal.
```

#### AC-PXL-831.7 — Interior cells count against the stamp limit

- **Criterion:** Only the interior cells inside the clip of stroke-model §4 step 9 are evaluated, and their count counts toward limit.stamp_cells_max; a count above that limit returns err:draw.work_limit_exceeded. Fails when an interior cell outside the clip is evaluated, or a count above the limit does not return err:draw.work_limit_exceeded.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.all(shape.interior_evaluated(P), Cell => draw.in_clip(P, Cell))))
    & all(P, stroke_input,
        holds(shape.interior_count(P) > limit.stamp_cells_max)
        => holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), fx.refused(fx.stroke(F, P)) == "draw.work_limit_exceeded"))).
evidence := [universal, universal].
```

#### AC-PXL-831.8 — Symmetry copies of paths

- **Criterion:** For every Contour or Polygon with symmetry enabled, each enabled copy of symmetry-dynamics §2.2, in the order original, H, V, HV, has the mirrored vertices of the path and its own interior. Fails when a copy is missing, out of that order, or has other vertices or another interior.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == Contour() or tool(settings(P)) == Polygon()) => holds(array.map(symmetry.copy_kind, symmetry.copies(P)) == symmetry.enabled_in_order(P, [Original(), ReflectX(), ReflectY(), Turn180()]) and array.all(symmetry.copies(P), K => shape.copy_vertices(K) == symmetry.mirror_vertices(K, P) and shape.copy_interior(K) == shape.filled_path_cells(K)))).
evidence := universal.
```

#### AC-PXL-831.9 — Interior ink applications

- **Criterion:** For every filled path with shape_filled true, each interior cell in row-major order per copy receives one ink_apply with src = colour and a8 = ink.effective_a8(255, ink_opacity), and the brush and the dynamics are not used. Fails when an interior cell has a different number of applications, another source or a8, or the cells are not in row-major order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape_filled(settings(P))) => holds(shape.interior_applications(P) == array.map(shape.interior_apply(colour(P), ink.effective_a8(255, ink_opacity(settings(P)))), shape.interior_cells_row_major(P)))).
evidence := universal.
```

#### AC-PXL-831.10 — Cells on both passes receive two applications

- **Criterion:** For every filled path with shape_filled true, a cell that is in the interior and on the outline receives two ink applications, one per pass, as a cell visited twice by a stroke does (stroke-model step 8). Fails when such a cell receives a count other than two.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape_filled(settings(P))) => holds(array.all(shape.interior_and_outline_cells(P), Cell => shape.apply_count(P, Cell) == 2))).
evidence := universal.
```

#### AC-PXL-831.11 — Clip and commit apply to both passes

- **Criterion:** For every filled path with shape_filled true, steps 9 and 10 of stroke-model §4 apply to both the interior pass and the outline pass. Fails when either pass is written without the clip or without the commit.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape_filled(settings(P))) => holds(shape.clip_applied(P, Interior()) and shape.clip_applied(P, Outline()) and shape.commit_applied(P, Interior()) and shape.commit_applied(P, Outline()))).
evidence := universal.
```

#### AC-PXL-831.12 — Pixel-perfect is not offered for Contour and Polygon

- **Criterion:** Pixel-perfect is not offered for Contour or Polygon, so the outline pass is never thinned. Fails when the setting is offered for either tool.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(shape.pixel_perfect_offered(Contour()) == false and shape.pixel_perfect_offered(Polygon()) == false).
evidence := concrete.
```

### REQ-PXL-832 — Corner radius of Rectangle and FilledRectangle

- **Statement:** Rectangle and FilledRectangle with `corner_radius > 0` are the rounded rectangle of §4.3 with the effective radius `min(corner_radius, a, b)`; a radius of 0 is the unrounded rectangle bit for bit; rotation rotates the rounded shape; no radius value is an error.
- **Priority:** must

#### AC-PXL-832.1 — Filled cells

- **Criterion:** For 2,000 random FilledRectangle drags with rotation 0, sizes up to 256 and `corner_radius` in `0..=300`, the changed cells equal the cells of §4.3 (`ex² + ey² ≤ rr² + 1e−9`) when `rr > 0` and the cells of §4 when `rr = 0`, in the clip. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 0, 300)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), snd(D), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), (array.all(shape.fill_cells(P), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.fill_cells(P))), Err(_) => false ]))))).
evidence := sampled(2000).
```

#### AC-PXL-832.2 — Radius clamp and zero radius

- **Criterion:** For 2,000 random rectangles, `corner_radius` at least `min(a, b)` gives the same cells as `corner_radius` equal to `ceil(min(a, b))`; `corner_radius = 0` gives the same cells as the payload built by a boundary that has no corner radius field (the cells of §3.3 and §4); and a square with `corner_radius` at least its half width, rotation 0, has the cells of the circle `(q.x² + q.y² ≤ a² + 1e−9)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 0, 127)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)),
               R0 is f64.ceil_to_i64(shape.min_f((x(draw.second(Q)) - x(draw.first(Q))) / 2.0, (y(draw.second(Q)) - y(draw.first(Q))) / 2.0)),
               P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), snd(D), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), P2 is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R0, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               (corner_radius(settings(P)) >= R0) == false or array.sort(shape.fill_cells(P)) == array.sort(shape.fill_cells(P2)))))
    & all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 0, 127)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), 0, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), shape.fill_cells(P) == shape.fill_cells_unrounded(P))))
    & all(S, range(int, 1, 127),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), [(0, 0), (S, S)]), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), S, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), shape.fill_cells(P) == shape.circle_cells(S)))).
evidence := [sampled(2000), sampled(2000), sampled(2000)].
```

#### AC-PXL-832.3 — Rotation

- **Criterion:** For 1,000 random rectangles with rotation θ drawn from `[−π, π]` and `corner_radius` in `0..=64`, the FilledRectangle contains every cell whose centre has a signed distance of at most −1 to the rotated rounded boundary, contains no cell whose centre has a signed distance of at least +1, and the outline corner points of every arc lie within 1 cell of the continuous rotated arc. Zero violations.
- **Verification:** property
- **Class:** approximate (1 cell and 1 unit)

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        all(R, range(int, 0, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), FilledRectangle(), fx.settings(state(F), FilledRectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               array.all(shape.cells_inside_by(P, 1.0), C => array.any(shape.fill_cells(P), X => X == C))
               and array.all(shape.cells_outside_by(P, 1.0), C => (array.any(shape.fill_cells(P), X => X == C)) == false)
               and array.all(array.range(0, 3), K => shape.arc_error(P, K) =< 1.0))))).
evidence := sampled(1000).
```

#### AC-PXL-832.4 — Outline

- **Criterion:** For 1,000 random Rectangles with `corner_radius` in `1..=64`, every outline cell lies within 1.5 pixels of the continuous rounded boundary and every point of the continuous boundary lies within 1.5 pixels of an outline cell; the outline has `4·(Na + 1)` samples with `Na = max(2, ceil(2·rr))`, each of pressure `(p0 + p1)/2` and time `t0 + floor((t1 − t0)·m/M)`. Zero violations.
- **Verification:** property
- **Class:** approximate (1.5 px)

```formal
statement := all(D, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
        all(R, range(int, 1, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), D), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               shape.rounded_cells_to_boundary(P) =< 1.5 and shape.rounded_boundary_to_cells(P) =< 1.5
               and array.len(shape.rounded_outline_samples(P)) == 4 * (shape.arc_segments(P) + 1) + 1
               and array.all(array.range(0, 4 * (shape.arc_segments(P) + 1)),
                   M => pressure(array.at(shape.rounded_outline_samples(P), M)) == (pressure(draw.first(P)) + pressure(draw.second(P))) / 2.0))))).
evidence := sampled(1000).
```

#### AC-PXL-832.5 — The field belongs to three tools

- **Criterion:** For 1,000 random payloads of every stroke tool other than Rectangle and FilledRectangle, changing `settings.corner_radius` from 0 to any `u16` value does not change the result of `cmd:draw.stroke` (the same cells and the same receipt), and no `corner_radius` value returns an error code. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (one_of(tool_id, [Line(), Curve(), Ellipse(), FilledEllipse(), Contour(), Polygon()]), array((range(int, 0, 31), range(int, 0, 31)), 2, 2)),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), Q is StrokeInput(fixture.target(F), fst(D), fx.settings(state(F), fst(D)), fx.symmetry(state(F)), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(snd(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               P2 is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), 12345, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               fx.effects(fx.stroke(F, Q)) == fx.effects(fx.stroke(F, P2))
               and fx.stroke_receipt(F, Q) == fx.stroke_receipt(F, P2)
               and fx.refused(fx.stroke(F, P2)) == ""))).
evidence := sampled(1000).
```

#### AC-PXL-832.6 — Arc limit value

- **Criterion:** The limit limit.corner_radius_arc_min equals 2 segments, the minimum arc count used in the arc sample count of §4.3. Fails when the declared value is not 2.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.corner_radius_arc_min == 2).
evidence := concrete.
```

#### AC-PXL-832.7 — Rectangle outline is closed, rotatable and rounded

- **Criterion:** For every Rectangle, with two opposite corners, any rotation and any corner_radius, the changed cells equal the closed outline of the rectangle, rotated and with corners rounded by corner_radius (§4.3), and no interior cell is written because the Rectangle has no area. Fails when a changed cell is off that outline or an outline cell is missing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        all(R, range(int, 0, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), (array.all(shape.rounded_rect_outline(P), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.rounded_rect_outline(P))), Err(_) => false ])))))).
evidence := sampled(1000).
```

#### AC-PXL-832.8 — FilledRectangle has rounded outline and cells inside it

- **Criterion:** For every FilledRectangle with two corners and any corner_radius, the written cells are the closed outline rounded by corner_radius together with the cells inside it. Fails when an outline cell is missing or a cell inside the outline is not written.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        all(R, range(int, 0, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), FilledRectangle(), fx.settings(state(F), FilledRectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), (array.all(array.dedup(array.concat(shape.rounded_rect_outline(P), shape.fill_cells(P))), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(array.dedup(array.concat(shape.rounded_rect_outline(P), shape.fill_cells(P))))), Err(_) => false ])))))).
evidence := sampled(1000).
```

#### AC-PXL-832.9 — Every corner_radius value is valid for Rectangle and FilledRectangle

- **Criterion:** Every u16 value of corner_radius is valid for Rectangle and FilledRectangle, with no error code for the radius; a radius larger than half the shorter side is the largest radius that fits, that is half the shorter side. Fails when a value returns an error, or a radius above half the shorter side is drawn as anything other than that half.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, u16,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), [(0, 0), (8, 8)]), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), fx.refused(fx.stroke(F, P)) == "")))
    & all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 0, 255)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), snd(D), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               (corner_radius(settings(P)) > shape.half_short_side(P)) == false
               or shape.effective_radius(P) == shape.half_short_side(P)))).
evidence := [exhaustive, sampled(1000)].
```

#### AC-PXL-832.10 — Arc sample count and corner order

- **Criterion:** For every Rectangle outline with corner_radius rr in 1 to 64, the quarter arcs about the corner centres give 4(Na + 1) samples, with Na = max(limit.corner_radius_arc_min, ceil(2 rr)), in the corner order top-left, top-right, bottom-right, bottom-left. Fails when the sample count or the corner order differs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 1, 64)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), snd(D), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               shape.arc_segments(P) == shape.int_max(limit.corner_radius_arc_min, f64.ceil_to_i64(2.0 * f64.of_int(corner_radius(settings(P)))))
               and array.len(shape.rounded_arc_samples(P)) == 4 * (shape.arc_segments(P) + 1)
               and shape.arc_corner_order(P) == [TopLeft(), TopRight(), BottomRight(), BottomLeft()]))).
evidence := sampled(1000).
```

#### AC-PXL-832.11 — Rounded outline pressure and time

- **Criterion:** For every rounded Rectangle outline sample m of M = 4(Na + 1), the pressure is (p0 + p1)/2 and the time is t0 + floor((t1 - t0)·m/M), and the return entry takes the values of sample 0. Fails when a sample's pressure or time differs or the return entry differs from sample 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(int, 1, 64)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), snd(D), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               array.all(array.range(0, 4 * (shape.arc_segments(P) + 1)), M => pressure(array.at(shape.rounded_outline_samples(P), M)) == (pressure(draw.first(P)) + pressure(draw.second(P))) / 2.0
                    and t_us(array.at(shape.rounded_outline_samples(P), M)) == t_us(draw.first(P)) + f64.floor_to_i64(f64.of_int(t_us(draw.second(P)) - t_us(draw.first(P))) * f64.of_int(M) / f64.of_int(4 * (shape.arc_segments(P) + 1))))
               and array.at(shape.rounded_outline_samples(P), 4 * (shape.arc_segments(P) + 1)) == array.at(shape.rounded_outline_samples(P), 0)))).
evidence := sampled(1000).
```

#### AC-PXL-832.12 — Rotation of a rounded rectangle

- **Criterion:** For every rounded Rectangle with rotation theta, the rotation applies to the arcs and the straight edges together, and the result equals the rr-rounded rectangle at rotation 0 rotated by theta. Fails when the rotated rounded rectangle differs from the rotated rr-rounded rectangle at rotation 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        all(R, range(int, 1, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), P0 is fx.with_settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), ToolSettings(tool(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), brush(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), ink(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), pixel_perfect(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), shade_ramp(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), spray_density(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), fill_tolerance(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), fill_contiguous(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), fill_sample(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), gradient_kind(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), shape_rotation(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), dynamics(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), shape_filled(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), R, text(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), pick_mode(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), pick_source(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), move_auto_select(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), fill_connectivity(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), fill_stop_at_grid(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), gradient_dither(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))), ink_opacity(settings(StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()))))),
               shape.rounded_rect_outline(P) == shape.rotate_cells(shape.rounded_rect_outline(P0), rotation(P)))))).
evidence := sampled(1000).
```

#### AC-PXL-832.13 — Rounded rectangle symmetry copies

- **Criterion:** For every rounded Rectangle or FilledRectangle (`corner_radius` not 0 and `rr` > 0) with symmetry enabled, each enabled copy is a rounded rectangle with the same `rr`, the rotation of symmetry-dynamics §2.6 and the mirrored centre. Fails when a copy has another `rr`, rotation or centre than these.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        all(R, range(int, 1, 64),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(true, true, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), dynamics(settings(Q)), shape_filled(settings(Q)), R, text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))),
               array.all(symmetry.copies(P), K => shape.copy_radius(K) == shape.rr(P) and shape.copy_rotation(K) == symmetry.copy_rotation(K, P) and shape.copy_centre(K) == symmetry.mirror_centre(K, P)))))).
evidence := sampled(1000).
```

### REQ-PXL-1440 — Filled shapes write one ink application per cell at a8 = ink_opacity in row-major order and ignore dynamics

- **Statement:** Filled shapes write one ink application per cell at a8 = ink_opacity in row-major order and ignore dynamics.
- **Priority:** must

#### AC-PXL-1440.1 — Filled cell ink applications

- **Criterion:** For every filled rectangle or filled ellipse stroke, each filled cell gets one ink_apply with src = colour and a8 = ink.effective_a8(255, ink_opacity), in row-major order (j outer, i inner). Fails when a cell gets another source, a8, count or order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
    all(T, one_of(tool_id, [FilledRectangle(), FilledEllipse()]),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), P is StrokeInput(fixture.target(F), T, fx.settings(state(F), T), fx.symmetry(state(F)), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(Cells), false, 0.0, Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()), shape.apply_list(P) == array.map(shape.apply_of(colour(P), ink.effective_a8(255, ink_opacity(settings(P)))), shape.fill_cells_row_major(P)))))).
evidence := sampled(1000).
```

#### AC-PXL-1440.2 — Dynamics do not change filled cells

- **Criterion:** For every filled rectangle or filled ellipse drawn with dynamics configured, the dynamics do not apply to the filled cells, so the changed cells equal those of the same shape without dynamics. Fails when the filled cell set changes under any dynamics setting.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 255), range(int, 0, 255)), 2, 2),
    all(Dyn, dynamics_settings,
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, FilledRectangle(), Rgba(Rgba8(0, 0, 0, 255)), Cells), P is fx.with_settings(Q, ToolSettings(tool(settings(Q)), brush(settings(Q)), ink(settings(Q)), pixel_perfect(settings(Q)), shade_ramp(settings(Q)), spray_density(settings(Q)), fill_tolerance(settings(Q)), fill_contiguous(settings(Q)), fill_sample(settings(Q)), gradient_kind(settings(Q)), shape_rotation(settings(Q)), Dyn, shape_filled(settings(Q)), corner_radius(settings(Q)), text(settings(Q)), pick_mode(settings(Q)), pick_source(settings(Q)), move_auto_select(settings(Q)), fill_connectivity(settings(Q)), fill_stop_at_grid(settings(Q)), gradient_dither(settings(Q)), ink_opacity(settings(Q)))), (array.all(shape.fill_cells(P), C => obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), fst(C), snd(C)) \== obs.pixel(state(F), F, layer(F), fst(C), snd(C))) and case(fx.stroke_receipt(F, P), [ Ok(R) => changed_pixels(R) == array.len(array.dedup(shape.fill_cells(P))), Err(_) => false ])))))).
evidence := sampled(1000).
```

#### AC-PXL-1440.3 — Dynamics on outlines

- **Criterion:** For every outline drawn with dynamics, the dynamics are evaluated by stroke-model §4 step 4 along the outline path, with the velocity of the outline path. Fails when an outline sample's dynamic value differs from the value step 4 gives on the outline path.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape.has_dynamics(P) and shape.is_outline_tool(P)) => holds(array.all(shape.outline_dynamic_values(P), K => shape.dynamic_value(K) == stroke_step4(shape.outline_path(P), K)))).
evidence := universal.
```

#### AC-PXL-1440.4 — Filled shapes: a8 and area under dynamics

- **Criterion:** For every filled rectangle or filled ellipse drawn with any dynamics and ink_opacity, a8 = ink_opacity (255 at the default) and the size dynamics do not change the filled area. Fails when a8 differs from ink_opacity or the filled area differs from the area without dynamics.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == FilledRectangle() or tool(settings(P)) == FilledEllipse()) => holds(shape.filled_a8(P) == ink_opacity(settings(P)) and shape.fill_cells(P) == shape.fill_cells(shape.without_dynamics(P)))).
evidence := universal.
```

### REQ-PXL-1441 — Rotated and rounded rectangles are refused in this slice

- **Statement:** Rotated and rounded rectangles are refused in this slice.
- **Priority:** must

#### AC-PXL-1441.1 — Refusal before any cell is asked for

- **Criterion:** For every Rectangle with rotation not 0 or corner_radius not 0 passed to cmd:draw.stroke or qry:draw.preview in this slice, the result is err:draw.not_supported and no cell is asked for. Fails when either call returns another result or asks for a cell.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, (array((range(int, 0, 255), range(int, 0, 255)), 2, 2), range(f64, -3.141592653589793, 3.141592653589793)),
        holds((F is fixture.sprite(SpriteSize(256, 256), Rgba()), Q is fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(D)), P is StrokeInput(fixture.target(F), Rectangle(), fx.settings(state(F), Rectangle()), SymmetrySettings(false, false, None(), None(), false, false), Rgba(Rgba8(0, 0, 0, 255)), Primary(), None(), fx.mouse_points(fst(D)), false, snd(D), Seed(0), Rgba(Rgba8(0, 0, 0, 255)), Off()),
               (snd(D) == 0.0) or (fx.refused(fx.stroke(F, P)) == "draw.not_supported"
                   and case(fx.preview(F, P), [ Ok(_) => false, Err(C) => C == "draw.not_supported" ])
                   and shape.cells_asked(P) == 0)))).
evidence := sampled(1000).
```

## 7. Testing requirements

### TEST-PXL-036 — Verification of AC-PXL-008.1, AC-PXL-008.3

- **Verifies:** AC-PXL-008.1, AC-PXL-008.3, AC-PXL-008.4
- **Method:** property test; exhaustive golden check of ALG-BRESENHAM (the RAS `line_pixels` wrapper of `stroke-model.md` §4 step 6) against RAS.

### TEST-PXL-037 — Verification of AC-PXL-008.2

- **Verifies:** AC-PXL-008.2
- **Method:** property test with tolerance.

### TEST-PXL-038 — Verification of AC-PXL-009.1, AC-PXL-009.2

- **Verifies:** AC-PXL-009.1, AC-PXL-009.2, AC-PXL-009.3
- **Method:** exhaustive reference comparison; property test of outline attributes.

### TEST-PXL-039 — Verification of AC-PXL-010.1

- **Verifies:** AC-PXL-010.1, AC-PXL-010.6
- **Method:** exhaustive comparison.

### TEST-PXL-040 — Verification of AC-PXL-010.2, AC-PXL-010.3

- **Verifies:** AC-PXL-010.2, AC-PXL-010.3, AC-PXL-010.4, AC-PXL-010.5
- **Method:** property test with tolerance; unit test of the rotation field.

### TEST-PXL-041 — Verification of AC-PXL-011.1

- **Verifies:** AC-PXL-011.1, AC-PXL-011.9
- **Method:** property test with tolerance.

### TEST-PXL-042 — Verification of AC-PXL-011.2, AC-PXL-011.3, AC-PXL-011.4, AC-PXL-011.5

- **Verifies:** AC-PXL-011.2, AC-PXL-011.3, AC-PXL-011.4, AC-PXL-011.5, AC-PXL-011.8
- **Method:** exhaustive comparison, including the degenerate axes; property test of the mirrored copies of filled shapes with an ink-application trace.

### TEST-PXL-1311 — Verification of AC-PXL-011.6, AC-PXL-011.7

- **Verifies:** AC-PXL-011.6, AC-PXL-011.7
- **Method:** property test with fixed seeds, run on the stacked change; the preview and the commit of each payload are compared with INV-PXL-004.

### TEST-PXL-043 — Verification of AC-PXL-012.1

- **Verifies:** AC-PXL-012.1, AC-PXL-012.2
- **Method:** property test.

### TEST-PXL-044 — Verification of AC-PXL-013.1, AC-PXL-013.2, AC-PXL-013.3

- **Verifies:** AC-PXL-013.1, AC-PXL-013.2, AC-PXL-013.3, AC-PXL-013.4, AC-PXL-013.5
- **Method:** property and unit tests.

### TEST-PXL-831 — Verification of AC-PXL-831.1, AC-PXL-831.2, AC-PXL-831.3

- **Verifies:** AC-PXL-831.1, AC-PXL-831.2, AC-PXL-831.3, AC-PXL-831.4, AC-PXL-831.5, AC-PXL-831.6, AC-PXL-831.7, AC-PXL-831.8, AC-PXL-831.9, AC-PXL-831.10, AC-PXL-831.11, AC-PXL-831.12
- **Method:** property tests against a reference even-odd scan (the per-cell test), including symmetry copies; unit cases with their expected sets written in the test.

### TEST-PXL-832 — Verification of AC-PXL-832.1, AC-PXL-832.2, AC-PXL-832.3, AC-PXL-832.4, AC-PXL-832.5

- **Verifies:** AC-PXL-832.1, AC-PXL-832.2, AC-PXL-832.3, AC-PXL-832.4, AC-PXL-832.5, AC-PXL-832.6, AC-PXL-832.7, AC-PXL-832.8, AC-PXL-832.9, AC-PXL-832.10, AC-PXL-832.11, AC-PXL-832.12, AC-PXL-832.13
- **Method:** exhaustive comparison of the cell rule over small rectangles and radii; property tests with tolerance for rotation and the outline; the radius-ignored property over the other tools.

### TEST-PXL-1440 — Verification of AC-PXL-1440.1 to AC-PXL-1440.4

- **Verifies:** AC-PXL-1440.1, AC-PXL-1440.2, AC-PXL-1440.3, AC-PXL-1440.4
- **Method:** property test of the filled cell sets and of the ink applications with a trace; property test of the outline dynamics against stroke-model step 4.

### TEST-PXL-1441 — Verification of AC-PXL-1441.1

- **Verifies:** AC-PXL-1441.1
- **Method:** unit test of the refusal of both commands with a counter of the cells asked for.

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model; a criterion draws the parts of a case with the accessors named here.

### The Shift snap as a definition

The snap of §1.2 as a definition: the second point is the cell centre of the snapped cell of `classic-gaps/action-modifiers.md` §6; the other fields of the sample are those of the second point.

```noema shape.snap
def shape.shift_snap :: stroke_sample -> stroke_sample -> stroke_sample.
shape.shift_snap(A, B) :=
    P is gesture.snap_point(CellPoint(f64.to_int(f64.floor(x(A))), f64.to_int(f64.floor(y(A)))),
                            CellPoint(f64.to_int(f64.floor(x(B))), f64.to_int(f64.floor(y(B))))),
    StrokeSample(f64.of_int(x(P)) + 0.5, f64.of_int(y(P)) + 0.5, pressure(B), phase(B), tilt(B), eraser(B), t_us(B)).
```

### type:PxlEndpointPair

- **Owner:** PXL

Two raster cells `(a_x, a_y)` and `(b_x, b_y)`, the end points of a Bresenham line.

```rust
pub struct PxlEndpointPair {
    pub a_x: i32,
    pub a_y: i32,
    pub b_x: i32,
    pub b_y: i32,
}
```

### type:PxlRectangleDrag

- **Owner:** PXL

A rectangle drag: the payload that the boundary builds from the corners and the session rotation.

```rust
pub struct PxlRectangleDrag {
    pub payload: StrokeInput,
}
```

