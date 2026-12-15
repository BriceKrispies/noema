# Selection shapes, magic wand and select-by-color: algorithms

Owner: PXL (Part B). The commands that use these algorithms are in `commands.md`; the state they produce is in
`state.md`. Every algorithm here is a pure function from its payload (and, for the wand and colour selections, the
sampled pixels) to a `RasterMask`. Boolean combination with the current selection is the rule of `state.md` §3.2.

Requirements and acceptance criteria for these algorithms are in `commands.md` §8 (REQ-PXL-201, -202, -203, -205,
-206, -209). This file states the algorithms those criteria check.

## 1. Conventions

- Pixel `(i, j)` covers `[i, i+1) × [j, j+1)` and its centre is `(i + 0.5, j + 0.5)` (contracts §7.2).
- A `RasterMask` is a set of pixels. A shape produces the set of pixels of the canvas that it covers under the rule of
  its section. Pixels outside the canvas are never in a mask produced by a command: the result is intersected with the
  canvas rectangle `[0, W) × [0, H)` before it is stored.
- Floating-point values are `f64`, used only with `+ − × ÷` and comparisons, which are correctly rounded (contracts
  §10.2). No transcendental function is used in this file.

## 2. Geometric shapes

### 2.1 Rectangle

For `RasterRect { x, y, w, h }` (`w, h ≥ 1`, else err:mask.invalid_rect), the covered set is
`{ (i, j) : x ≤ i < x+w, y ≤ j < y+h }`. Coordinates are computed in `i64`. The set is intersected with the canvas.

### 2.2 Ellipse (exact integer centre test)

The ellipse is inscribed in `R = {x, y, w, h}`. With centre `(cx, cy) = (x + w/2, y + h/2)` and semi-axes `(w/2, h/2)`,
the pixel `(i, j)` is covered iff its centre is inside or on the ellipse. Using doubled integer offsets, with
`dx = (2i + 1) − (2x + w)` and `dy = (2j + 1) − (2y + h)` (both `i64`), the test is

```
covered(i, j)  ⇔  dx² · h² + dy² · w² ≤ w² · h²
```

evaluated in `i128`. This is exact: it is the inequality `(dx/w)² + (dy/h)² ≤ 1` multiplied by `w² h² > 0`. There is no
floating-point rounding. Pixels with `i` or `j` outside `[x, x+w)` or `[y, y+h)` are never covered, which holds
automatically for the inscribed ellipse.

The formula is the rule, and its results at the degenerate sizes are these sets:

- `w = 1`: the only column with `dx = 0` is `i = x`. There `dy²·1 ≤ h²` holds for every row `j` in `[y, y+h)`, because
  `|dy| ≤ h − 1` for those rows. Every other column has `|dx| ≥ 2` and fails the test. The covered set is the whole column
  `x` for its full height `h`.
- `h = 1`: by the same argument the covered set is the whole row `y` for its full width `w`.

These are the required results (AC-PXL-202.1 and TEST-PXL-203). The unit tests of TEST-PXL-203 write these expected sets in
the test and do not compute them with the implementation:

| Rectangle at the origin | Covered pixels (expected set) |
|---|---|
| `w = 1, h = 3` | `(0,0), (0,1), (0,2)` (the whole column 0) |
| `w = 3, h = 1` | `(0,0), (1,0), (2,0)` (the whole row 0) |
| `w = 1, h = 1` | `(0,0)` |
| `w = 2, h = 2` | all four pixels: each pixel has `dx, dy = ±1`, so `1·4 + 1·4 = 8 ≤ 16` |
| `w = 3, h = 3` | all nine pixels: the corners have `dx, dy = ±2`, so `36 + 36 = 72 ≤ 81`; the edge pixels have one offset `0` and the other `±2`, so `36 ≤ 81` |

### 2.4 Rounded rectangle (exact integer centre test)

The rounded rectangle is inscribed in `R = {x, y, w, h}` with an integer corner radius `r` (`u16`, `cmd:mask.select_rounded_rect`). Let `R2 = min(2·r, w, h)` (the doubled effective radius: the radius is clamped to half the shorter side),
`hx = w − R2` and `hy = h − R2`. With the doubled offsets of §2.2, `dx = |(2i + 1) − (2x + w)|` and `dy = |(2j + 1) − (2y + h)|` (both `i64`), let `ex = max(dx − hx, 0)` and `ey = max(dy − hy, 0)`. The pixel `(i, j)` is covered iff

```
ex² + ey²  ≤  R2²
```

evaluated in `i128`. This is exact: it says that the pixel centre is at distance at most `R2/2` (the effective radius) from the inner rectangle, multiplied by 4. There is no floating-point rounding. Results:

- `r = 0` gives `R2 = 0`, `hx = w`, `hy = h`, so `ex = ey = 0` for every pixel of `R` (`dx ≤ w − 1`): the whole rectangle, the set of §2.1.
- A square (`w = h`) with `2r ≥ w` gives `R2 = w`, `hx = hy = 0`, `ex = dx`, `ey = dy` and the test `dx² + dy² ≤ w²`, which is the ellipse test of §2.2 for `w = h` (`dx²·h² + dy²·w² ≤ w²·h²` divided by `w²`): the ellipse of the same rectangle.
Unit sets (written in the test, as in §2.2), for `w = h = 4`: `r = 1` gives `R2 = 2`, `hx = hy = 2`; a corner pixel has `dx = dy = 3`, `ex = ey = 1`, `1 + 1 ≤ 4`, so all 16 pixels are covered. `r = 2` gives `R2 = 4`,
`hx = hy = 0`; a corner pixel has `9 + 9 = 18 > 16` and is excluded, an edge pixel with `(dx, dy) = (3, 1)` has `10 ≤ 16` and is covered, so 12 pixels are covered. `w = 5, h = 3, r = 1` gives `R2 = 2`, `hx = 3`, `hy = 1`; the corner pixel
`(0, 0)` has `dx = 4`, `dy = 2`, `ex = 1`, `ey = 1`, `2 ≤ 4`, covered: all 15 pixels are covered.

### 2.3 Polygon and lasso (even-odd centre test)

Input: vertices `v_0 … v_{n−1}` (`Vec2`), `n ≥ 3`, closed implicitly (edge `v_{n−1} → v_0`). Validation:

1. Every coordinate is finite and in `[−65536, 65536]`, else err:mask.invalid_point.
2. `n ≤ 10,000` for a polygon (err:mask.too_many_vertices), `n ≤ 200,000` for a lasso (err:mask.too_many_points).
3. Snapping (ADR-0480): each coordinate `c` is replaced by `q / 65536`, where
   `q = round_half_even(c · 65536)` as `i64` (contracts §10.7). The product `c · 65536` is exact in `f64` (a power-of-two
   scaling), so the snapped values are exact dyadic numbers, and every later step uses the snapped vertices, including the
   coverage test below.
4. Degeneracy is decided in exact integer arithmetic on the snapped points `Q_k = (qx_k, qy_k)`, with `i128` products. If
   every `Q_k` equals `Q_0`, the shape is degenerate. Otherwise let `m` be the first index with `Q_m ≠ Q_0`; the shape is
   degenerate iff `cross(Q_m − Q_0, Q_k − Q_0) = 0` for every `k`, where `cross((ax, ay), (bx, by)) = ax·by − ay·bx`. Any
   two distinct points are collinear, so a lasso with fewer than three distinct points is degenerate under this rule. The
   result is `err:mask.degenerate_shape`. The `f64` signed-area test is not used.

Coverage of pixel `(i, j)` with centre `(px, py) = (i + 0.5, j + 0.5)`, using the snapped vertices: count the edges `(a, b)` with
`(a.y > py) ≠ (b.y > py)` whose crossing abscissa `xc = a.x + (py − a.y) · (b.x − a.x) / (b.y − a.y)` satisfies
`xc > px`. The pixel is covered iff the count is odd (even-odd rule).

The half-open test `(a.y > py) ≠ (b.y > py)` makes a vertex on the scan line belong to exactly one of its two edges, so
the count is well defined for every centre. A centre exactly on an edge is decided by the same rule; it is not
treated as a special case. The evaluation order is fixed: edges in path order, `xc` computed with the expression
above in `f64`.

Coverage is evaluated for the pixels of the polygon's bounding box intersected with the canvas, in row-major order.
Work is the bounding box area (limit in `state.md` §4).

## 3. Combination with the current selection

Each shape produces a `RasterMask` `new`; `commands.md` applies `MaskCombine` with the rule of `state.md` §3.2. The
shape is evaluated before combination and does not depend on `current`.

## 4. Magic wand

### 4.1 Sample

Let `S` be the sample image:

| `SampleSource` | Sample `S` |
|---|---|
| `Layer` | The pixel buffer of the cel at `(target.layer, target.frame)`, in its own mode. An absent cel is fully transparent. |
| `VisibleComposite` | The composite of every visible layer at `target.frame` (RAS `compositing.md`, `flatten`), in the sprite's mode. Hidden layers are excluded. |

`S` is defined on the canvas rectangle `[0, W) × [0, H)` of the sprite. Pixels outside the canvas do not exist.

### 4.2 Reference flood (contiguous) and global match (non-contiguous)

Let `seed = (sx, sy)` and `c = S(sx, sy)`. A pixel `p` *matches* when `D(p, c) ≤ tolerance`, where `D` is the
distance that RAS defines for flood fill (`fill-and-masks.md`, consumed; ADR-0476). For RGBA and Grayscale `D` is an
integer in `0 … 255`; for Indexed it is `0` when the indices are equal and `255` otherwise (RAS `fill-and-masks.md` §8.1).
Tolerance `0 … 254` therefore matches exactly the equal indices, and tolerance `255` matches every index.

- Contiguous (`contiguous = true`): the selection is the set of pixels reachable from `seed` by moves to the four
  edge-adjacent canvas pixels (4-connectivity), where every pixel on the path matches `c`. The seed pixel is always
  selected when it is inside the canvas.
- Non-contiguous (`contiguous = false`): the selection is every canvas pixel that matches `c`, with no connectivity
  requirement.

The fill is a scanline flood fill in RAS; the reference used by the criteria is the breadth-first search over matching
pixels, and the two agree exactly because the result is a set.

Errors: a seed outside the canvas is err:mask.seed_out_of_canvas (checked before sampling). Work is the canvas area
(limit in `state.md` §4).

### 4.3 Seed on transparent pixels

A seed on a transparent pixel is valid. With `SampleSource::Layer` the match value is the transparent value of the mode;
the selection is the transparent region connected to the seed (or all transparent pixels when `contiguous = false`).
This is not an error: selecting empty space is a valid selection.

## 5. Select by colour

### 5.1 Global colour match

Input: `colour` of the sprite mode, `tolerance`, `sample`, and `target`. The selection is
`{ p ∈ canvas : D(p, colour) ≤ tolerance }` where `D` is the distance of §4.2 and the match is global (no connectivity).
An `Indexed` colour is valid only if its index is less than the palette length or equals the transparent index
(`err:mask.palette_index_out_of_range` otherwise).

### 5.2 Relation to the wand

`cmd:mask.select_by_color` with `colour = S(seed)` and `tolerance` equals `cmd:mask.magic_wand` with
`contiguous = false` and the same sample. This equality is part of the acceptance criteria (ADR-0476), so the two
commands cannot disagree.

## 6. Interaction (boundary rules, not core rules)

1. Marquee drag: the boundary sends `RectSelect` with the rectangle from the press point to the release point, each
   coordinate floored to an integer pixel boundary (`floor` of the canvas coordinate). The marquee follows the two-point gesture of
   `classic-gaps/action-modifiers.md` §4 (ADR-1247): Shift after the press makes a square (a circle for the elliptical one), Ctrl after the press draws it from the press cell, Space moves the origin and Alt rotates it (a rotated marquee is a `cmd:mask.select_polygon`, §9 of that file).
   Modifiers held at the press decide the combine mode (`state.md` §3.2) and the tool switches of
   `navigation-picking.md` §5.2, by the exact-chord rule of `drop-and-modifiers.md` §5, and are consumed, so a shape modifier is read after the press or after a release and re-press.
2. Elliptical marquee (`ToolId::EllipticalMarquee`, ADR-1181): the same rectangle rule with `EllipseSelect`. The Rectangular Marquee with `settings.corner_radius` above 0 sends `RoundedRectSelect` with the same rectangle and that radius (§2.4); with 0 it sends `RectSelect`. `C` held during either drag sets the radius (`tools/navigation-picking.md` §5.3).
3. Freehand lasso (`ToolId::Lasso`): the boundary samples the pointer path into `points` (one point per pointer event, at most 200,000);
   the core closes the path.
4. Polygonal lasso (`ToolId::PolygonalLasso`, ADR-1181): each click appends a vertex; a click within 4 screen pixels of the first vertex, or a double click,
   closes the polygon. The boundary sends the vertices in order.
5. Magic wand: a press sends `WandSelect` with the seed pixel under the pointer; the tolerance and contiguity come from
   the tool options.
5a. Select by colour (`ToolId::SelectByColor`, ADR-1552): a press sends `cmd:mask.select_by_color` with `colour` the value of the sampled source at the pixel under the pointer (the seed of rule 5, `sample` and `tolerance` from the tool options, the combine mode of the held modifiers as for the wand). It is the wand with contiguity off (§5.2) as a tool of its own, so its options are the tolerance, the sample source and the mask mode, and it has no contiguous toggle. A press outside the canvas sends nothing (no `err:mask.seed_out_of_canvas` reaches the user).

## 7. Edge cases

| Case | Result |
|---|---|
| Rectangle with `w = 0` or `h = 0` | err:mask.invalid_rect |
| Rectangle entirely outside the canvas | empty after clipping; combined by `state.md` §3.2 (`Replace` and `Intersect` give `None`; `Add` and `Subtract` leave the mask unchanged) |
| Ellipse with `w = 1` | the whole column `x` for its full height (§2.2) |
| Ellipse with `h = 1` | the whole row `y` for its full width (§2.2) |
| Polygon with repeated consecutive vertices | Accepted; duplicate edges have zero length and never cross the scan line, so they do not change the parity |
| Polygon with a self-crossing edge | Even-odd rule: the self-overlap region is uncovered |
| Polygon with collinear vertices only, including non-dyadic coordinates | err:mask.degenerate_shape (§2.3 step 4) |
| Wand seed outside canvas | err:mask.seed_out_of_canvas |
| Wand on a sample with no matching neighbours | a selection of exactly the seed pixel (contiguous) |
| Indexed sample with tolerance 255 | every index matches, so the selection is every pixel of the sample, subject to contiguity (§4.2) |

## 8. Invariants

- `covered(i, j)` for the ellipse is a function of the integers `(i, j, x, y, w, h)` only (no floating point).
- The wand selection is a subset of the canvas and is 4-connected when `contiguous = true` (its pixels with the seed
  reach each other through selected pixels).

## 9. References

- Even-odd fill rule and its half-open edge test: standard scan-conversion practice; this file states the exact
  predicate used, so no external algorithm is adopted.
- Flood fill: scanline flood fill as defined by RAS (`fill-and-masks.md`, consumed).
- Snapping and the exact degeneracy test of §2.3 use only integer arithmetic after the snap (ADR-0480).
- pixel editor documentation, selection tools and magic wand: https://www.pixel-editor.org/docs/selecting/ (the page confirms
  the marquee and modifier keys; it does not describe the wand's tolerance or the lasso and ellipse algorithms, which are
  decided here).
