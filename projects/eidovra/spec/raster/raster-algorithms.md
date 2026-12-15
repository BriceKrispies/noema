# Raster algorithms: lines, pixel-perfect filter, rectangles, ellipses, outline

Owner: RAS. The pixel sets produced by the geometric primitives used by drawing tools. Each primitive is defined
as an exact set of pixels. An implementation may use any algorithm that produces that set; the definition, not the
algorithm, is normative, and AC-RAS-050..054 check the sets directly. Flood fill, magic wand and masks are in
`fill-and-masks.md`.

## 6. Data structures

### type:OutlineSide

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OutlineSide { Outer, Inner }
```

### type:Connectivity

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Connectivity { Four, Eight }
```

`Connectivity` is also used by flood fill (`fill-and-masks.md`).

### type:PixelPath

- **Owner:** RAS

An ordered list of pixel coordinates, consecutive entries 8-connected (or equal, which the filter removes).

```rust
pub struct PixelPath {
    points: Vec<(i32, i32)>,   // every coordinate in the coordinate range; len >= 1
}
```

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `line_pixels(x0, y0, x1, y1)` | `i32` x4 | `Vec<(i32, i32)>` from start to end inclusive (§8.1) | `raster.coord_out_of_range`, `raster.area_limit_exceeded` (`M + 1 > LINE_MAX_PIXELS`) |
| `pixel_perfect(path)` | `PixelPath` | `PixelPath` (§8.2) | `raster.coord_out_of_range`, `raster.path_not_connected`, `raster.area_limit_exceeded` (`points.len() > PATH_MAX_ENTRIES`) |
| `rect_pixels(a, b, filled)` | two corners `(i32, i32)`, `bool` | `Vec<(i32, i32)>` (§8.3) | `raster.coord_out_of_range`, `raster.dimension_limit` (an axis above `SHAPE_AXIS_MAX`), `raster.area_limit_exceeded` (`W * H > SHAPE_MAX_PIXELS`) |
| `ellipse_pixels(a, b, filled)` | two corners, `bool` | `Vec<(i32, i32)>` (§8.4) | `raster.coord_out_of_range`, `raster.dimension_limit`, `raster.area_limit_exceeded` |
| `outline(buf, colour, side, connectivity)` | `&PixelBuffer`, `PixelValue`, `OutlineSide`, `Connectivity` | `PixelBuffer` (§8.5) | `raster.mode_mismatch`, `raster.empty_colour`, `raster.tile_limit_exceeded` (`outline` takes no coordinates and never returns `raster.coord_out_of_range`; §8.5 clips instead) |

Pixel-set functions return sets as vectors in the order of §8; an empty set is never returned for valid corners
(each corner pair produces at least one pixel).

Constants (all checked before any allocation, §8.6):

| Constant | Value | Used by |
|---|---|---|
| `LINE_MAX_PIXELS` | 2^20 (1 048 576) | `line_pixels`: a line of `M + 1` pixels with `M + 1 > 2^20` is rejected |
| `PATH_MAX_ENTRIES` | 2^20 | `pixel_perfect` input length |
| `SHAPE_AXIS_MAX` | 65 535 | `rect_pixels`, `ellipse_pixels`: each box axis |
| `SHAPE_MAX_PIXELS` | 2^24 (16 777 216) | filled area of a rectangle or ellipse box; the output of 2^24 pairs is 128 MiB |

The rectangle and ellipse limits are lower than `MAX_RASTER_AREA` (2^28, `fill-and-masks.md`) because these functions return
a vector of pixel pairs (8 bytes each), not a tile set, and must fit wasm32 memory.

## 8. Functional transformations and algorithms

### 8.1 Integer line (LINE)

Input: endpoints `(x0, y0)` and `(x1, y1)` in the coordinate range. Let `dx = x1 - x0`, `dy = y1 - y0`,
`M = max(|dx|, |dy|)`, `m = min(|dx|, |dy|)`. The major axis is x when `|dx| >= |dy|`, otherwise y.

- If `M == 0`: the set is `{(x0, y0)}`.
- Otherwise, for `i` in `0..=M`, the major coordinate is `major0 + sign(major1 - major0) * i`, and the minor coordinate
  is `minor0 + sign(minor1 - minor0) * q(i)` with

```
q(i) = (2 * i * m + M) div 2M          // round(i * m / M), half up; exact integer division of non-negative values
```

The pixel at step `i` is the pixel of the ideal line nearest to the major coordinate, with ties rounded toward the
endpoint's minor direction. The sequence runs from `(x0, y0)` to `(x1, y1)`. Length `M + 1`. Computation in `i64`.

Every consecutive pair is 8-connected, because `q` changes by at most 1 per step (since `m <= M`).

Before any allocation, `M + 1` is computed in `i64`; when it exceeds `LINE_MAX_PIXELS` the call returns
`raster.area_limit_exceeded`. The longest permitted line has `M = 2^20 - 1` (AC-RAS-050.3).

The formulas of this section restate the integer line above as blocks. `int` is the exact integer of the kernel, so the
`i64` of the text is not needed; `div` is truncating and both operands are non-negative where it is used (`M > 0`).

```noema raster.line
def raster.iabs :: int -> int.
raster.iabs(X) := ( X < 0 -> 0 - X ; X ).

def raster.sgn :: int -> int.
raster.sgn(X) := ( X > 0 -> 1 ; ( X < 0 -> 0 - 1 ; 0 ) ).

def raster.line_q :: int -> int -> int -> int.
raster.line_q(I, Mn, Mj) := (2 * I * Mn + Mj) / (2 * Mj).

def raster.line_cell :: int -> int -> int -> int -> int -> int -> int -> int -> int -> (int, int).
raster.line_cell(X0, Y0, X1, Y1, Dx, Dy, M, Mn, I) :=
    Q is raster.line_q(I, Mn, M),
    ( raster.iabs(Dx) >= raster.iabs(Dy)
      -> (X0 + raster.sgn(Dx) * I, Y0 + raster.sgn(Dy) * Q)
      ;  (X0 + raster.sgn(Dx) * Q, Y0 + raster.sgn(Dy) * I) ).

def raster.line_from :: int -> int -> int -> int -> int -> int -> int -> int -> int -> array((int, int)).
raster.line_from(X0, Y0, X1, Y1, Dx, Dy, M, Mn, I) :=
    array.tabulate(max(0, M - I + 1), K, raster.line_cell(X0, Y0, X1, Y1, Dx, Dy, M, Mn, I + K)).

def raster.line_pixels :: int -> int -> int -> int -> array((int, int)).
raster.line_pixels(X0, Y0, X1, Y1) :=
    Dx is X1 - X0, Dy is Y1 - Y0,
    M is max(raster.iabs(Dx), raster.iabs(Dy)),
    Mn is min(raster.iabs(Dx), raster.iabs(Dy)),
    ( M == 0 -> [(X0, Y0)]
    ; raster.line_from(X0, Y0, X1, Y1, Dx, Dy, M, Mn, 0) ).
```

The golden cells of the text hold for this block: `raster.line_pixels(0, 0, 4, 2)` is `[(0,0),(1,1),(2,1),(3,2),(4,2)]`, because `q(i) = (4i + 4) div 8` gives 0, 1, 1, 2, 2.

### 8.2 Pixel-perfect filter (PERFECT)

Input: a path `p_0 .. p_n` of pixels. The precondition is that consecutive entries are equal or 8-adjacent
(`max(|dx|, |dy|) <= 1`). Stroke input with a larger step is not repaired silently.

0. Validate. If `n + 1 > PATH_MAX_ENTRIES`, return `raster.area_limit_exceeded`. If any consecutive pair has
   `max(|dx|, |dy|) > 1`, return `raster.path_not_connected` and no output. Coordinates are checked by §7 first.
   A caller that holds a gapped freehand stroke must fill the gaps itself with `line_pixels` between the gap's
   endpoints and pass the joined path; RAS does not join gaps.
1. Remove consecutive duplicates: an entry equal to the previous kept entry is dropped.
2. Let `q` be the resulting sequence. The endpoints `q_0` and `q_last` are never removed.
3. Greedy pass from left to right. Let `last` be the most recently kept entry, starting at `q_0`. For each interior
   index `i` in increasing order, let `nxt` be the original entry `q_{i+1}`. Remove `q_i` when all hold:
   - `last` and `nxt` are diagonal to each other: `|dx| = 1` and `|dy| = 1` between them, and
   - `q_i` is 4-adjacent to both `last` and `nxt` (`|dx| + |dy| = 1` to each).

   If `q_i` is removed, `last` is unchanged. Otherwise `last = q_i`. This removes the corner of an L-shaped step,
   where a 4-connected corner can be replaced by a diagonal step without changing the line.
4. The output is the kept entries in their original order, including `q_0` and `q_last`.

Why the greedy pass keeps the path 8-connected: when `q_i` is removed, `last` and `nxt` are diagonal, hence 8-adjacent;
when `q_i` is kept, it becomes `last`. By induction every consecutive pair of the output is 8-adjacent. A two-entry path
is returned unchanged.

Example: `(0,0), (1,0), (1,1), (2,1)`. For `i = 1`, `last = (0,0)` and `nxt = (1,1)` are diagonal and `(1,0)` is
4-adjacent to both, so `(1,0)` is removed. For `i = 2`, `last = (0,0)` and `nxt = (2,1)` are not diagonal, so `(1,1)` is
kept. The output is `(0,0), (1,1), (2,1)` (AC-RAS-051.3).

### 8.3 Rectangle (RECT)

Input: corners `a = (ax, ay)` and `b = (bx, by)`. Let `x0 = min(ax, bx)`, `x1 = max(ax, bx)`, `y0 = min(ay, by)`,
`y1 = max(ay, by)`, both corners inclusive. The filled set is every `(x, y)` with `x0 <= x <= x1` and `y0 <= y <= y1`.
The outline set is the filled set restricted to `x == x0 || x == x1 || y == y0 || y == y1`. A rectangle of width 1 or
height 1 is a line; its outline and fill sets are equal.

### 8.4 Ellipse (ELLIPSE)

Input: corners `a`, `b` as in §8.3 defining the bounding box `[x0, x1] x [y0, y1]`, inclusive. Let
`W = x1 - x0 + 1`, `H = y1 - y0 + 1`. Work in doubled pixel-centre coordinates:

```
u = 2x - (x0 + x1)            // in -(W-1) .. (W-1)
v = 2y - (y0 + y1)            // in -(H-1) .. (H-1)
A = W - 1                     // doubled horizontal semi-axis
B = H - 1                     // doubled vertical semi-axis
inside(x, y)  <=>  u^2 * B^2 + v^2 * A^2 <= A^2 * B^2          // evaluated in i128
```

- If `A == 0` or `B == 0`, the set is the full bounding box (a line or a single pixel).
- The filled set is `{(x, y) : inside(x, y)}`.
- The outline set is the set of inside pixels that have at least one of their four 4-neighbours not inside. (The
  neighbour test uses `inside` evaluated at the neighbour, so it is independent of the bounding box edge.)

Algorithm (one correct realisation): for each row `y` in `y0..=y1`, with `v = 2y - (y0 + y1)`, the inside columns
are the `x` with `|u| <= u_max`, where `u_max = isqrt(floor(A^2 * (B^2 - v^2) / B^2))` (defined when `|v| <= B`, else no
column), and `u` has the parity of `x0 + x1`. The row's columns are then `x = (u + x0 + x1) / 2` for each admissible `u`.
The reference algorithm for testing is the direct evaluation of `inside` over every pixel of the box.

Reference: the integer ellipse of Zingl (2012) is cited as background; the set above is Eidovra's definition and the
algorithm of this paragraph is written from it.

### 8.5 Outline effect (OUTLINE)

Input: a buffer `buf`, a colour value `colour` of the buffer's mode (a canonical value that is not the empty value),
a side and a connectivity. A pixel is **solid** when its alpha is greater than zero (Rgba and Grayscale) or its index
is not the buffer's transparent index (Indexed).

The colour is checked first. If `colour` has a mode other than `buf`'s, return `raster.mode_mismatch`. If `colour` is
not canonical, it is first canonicalised (`colour-modes.md` §8.1); if the result equals the mode's empty value
(for Rgba, alpha 0; for Grayscale, alpha 0; for Indexed, the transparent index), return `raster.empty_colour`. The
empty value is never an outline colour, so an Outer outline can never add a pixel that is empty.

- **Outer**: the result is `buf` extended by one pixel on every side (the bounds grow by 1 in each direction), clipped to
  the coordinate range `[PIXEL_COORD_MIN, PIXEL_COORD_MAX]` on both axes (`pixel-buffer.md` §8.1). Every empty pixel inside
  the coordinate range that has a solid neighbour in the connectivity (4 or 8 neighbours) takes `colour`. Solid pixels are
  unchanged. A pixel that would lie at `PIXEL_COORD_MIN - 1` or `PIXEL_COORD_MAX + 1` on either axis cannot be stored and
  is not written; this is not an error, and `outline` succeeds with the remaining pixels.
- **Inner**: every solid pixel that has an empty neighbour in the connectivity takes `colour`. Other pixels are unchanged.
  The bounds do not change.

Outer and Inner use the neighbours of the source buffer `buf`, not of the partially updated result, so the output
does not depend on the scan order. The result bounds of Outer are the bounds of `buf` grown by one pixel, so the outline is
entirely inside the result, except for the pixels clipped at the coordinate range, which are dropped. The result bounds are
the grown bounds intersected with the coordinate range on each axis. Only tiles that can change are visited: Inner visits the stored tiles of `buf`; Outer visits
the stored tiles and the eight tile neighbours of each (an empty pixel that takes `colour` lies within one pixel of a solid
pixel, hence in such a tile). Every other tile has no solid pixel within reach and stays absent. The output equals the
full computation over the grown bounds; no cost depends on the extent of `bounds`.

## 8.6 Checks before allocation

Each primitive runs its checks in this order, and returns on the first failure with no output built:
coordinate range (§7), then axis limit (`SHAPE_AXIS_MAX`), then the length or area constant of §7 (`LINE_MAX_PIXELS`,
`PATH_MAX_ENTRIES`, `SHAPE_MAX_PIXELS`), then the mode and colour checks of `outline`. The lengths and areas are computed in
`i64` (`W * H` and `M + 1`), so the check itself cannot overflow. Rectangle and ellipse filled area is `W * H` for the box
(both filled and outline calls use the box area, so the cost bound is the same for both).

## 9. Algorithms

- Line: O(M) with one `i64` division per pixel. Bounded by `LINE_MAX_PIXELS`.
- Pixel-perfect: O(n) with a single pass over the path. Bounded by `PATH_MAX_ENTRIES`.
- Rectangle: O(area of the rectangle) for filled, O(perimeter) for outline. Bounded by `SHAPE_MAX_PIXELS`.
- Ellipse: O(H + W) integer square roots, plus O(area) to emit the pixel list. Bounded by `SHAPE_MAX_PIXELS`.
- Outline: Inner O(stored tiles × 4096); Outer O(stored tiles × 9 × 4096) (the tile neighbours of §8.5 are visited),
  each pixel with a constant number of neighbour reads.

Cost and job boundary (contracts.md §14, ADR-0360): every primitive of this file is a bounded synchronous call. Its
worst case is `SHAPE_MAX_PIXELS` output pairs or `PATH_MAX_ENTRIES` path entries, and these constants are the cost
bound. They are not `JobKind`s. Functions over whole buffers (`outline`, and every RAS function that a canonical
render calls) run inside the render job of REN, which checks cancellation between layers (ADR-0360).

## 10. State transitions

The primitives are pure. `outline` returns a new buffer and does not mutate its input. Drawing tools apply the returned
pixels as draw commands (ASE).

## 11. Mathematical semantics

- Line: the set is the nearest-pixel rasterisation of the segment, ties rounded half up in the minor coordinate.
- Ellipse: the set is the lattice points of pixel centres inside the closed ellipse with doubled semi-axes `A`, `B`, centred
  at the centre of the bounding box.
- Outline: the outline is the 4- or 8-neighbour boundary of the solid set, on the chosen side.

## 12. Invariants

#### INV-RAS-050 — Primitive sets are exact
- **Statement:** Each primitive returns exactly the set of §8 for its input, with no pixel outside the bounding box and no duplicate.
- **Verification:** exhaustive

```formal
statement := (all(P, ras.primitive_call,
        holds(raster.primitive_emitted(P) == Ok(raster.primitive_reference(P)))))
    & (all(P, ras.primitive_call,
        all(I, int, holds(0 =< I and I < array.len(raster.primitive_pixels(P)))
              => holds(raster.pixel_in_box(array.at(raster.primitive_pixels(P), I), raster.primitive_bounding_box(P))))))
    & (all(P, ras.primitive_call,
        all(I, int, all(J, int, holds(0 =< I and I < J and J < array.len(raster.primitive_pixels(P)))
              => holds(array.at(raster.primitive_pixels(P), I) \== array.at(raster.primitive_pixels(P), J)))))).
evidence := [exhaustive, exhaustive, exhaustive].
```

## 13. Error behaviour

Each primitive returns the codes of §7 for coordinates outside the range, for axes, lengths and areas above the constants
of §7, for a non-connected path, and for the mode and colour checks of `outline`. `outline` returns `raster.tile_limit_exceeded` when the grown result exceeds the tile limit. `outline` never returns `raster.coord_out_of_range`: it takes no coordinates, and an Outer pixel beyond the coordinate range is clipped (§8.5), not rejected.
No primitive returns a partial set.

## 14. Edge cases

- `line_pixels(x, y, x, y)` returns one pixel.
- A line from `(-2^30, 0)` to `(2^30 - 1, 0)` has `M + 1 = 2^31` pixels and is rejected by `LINE_MAX_PIXELS`.
- A gapped path (`(0,0)` then `(2,0)`) is `raster.path_not_connected` (§8.2 step 0).
- An outline colour equal to the empty value is `raster.empty_colour`, not a silent no-op.
- A line with `m == 0` (horizontal or vertical) is the straight run of pixels.
- A rectangle with `ax == bx` is a vertical line of `|ay - by| + 1` pixels.
- An ellipse with `W == 1` is the vertical segment of the box; with `W == H == 1` it is one pixel.
- Pixel-perfect of a path that doubles back (`p_{i+1} == p_{i-1}`): the rule of §8.2 does not apply, since the two
  neighbours are equal, not diagonal; both entries are kept.
- Outline of an all-empty buffer is empty (Outer) and unchanged (Inner).
- Outer outline of a solid pixel at `PIXEL_COORD_MIN` or `PIXEL_COORD_MAX` on an axis: the neighbour pixels beyond the range are dropped, the neighbours inside the range take `colour`, and the call succeeds. A solid pixel at `(PIXEL_COORD_MIN, 0)` with 4-connectivity yields `(PIXEL_COORD_MIN, -1)`, `(PIXEL_COORD_MIN, 1)` and `(PIXEL_COORD_MIN + 1, 0)` and no pixel at `x = PIXEL_COORD_MIN - 1`.
- Outline with `colour` equal to a solid pixel's colour: the solid pixel takes the same value, a no-op for Inner.

## 15. Resource constraints

| Resource | Limit | Enforced by |
|---|---|---|
| Ellipse and rectangle axis | 1 to 65 535 pixels (`SHAPE_AXIS_MAX`) | §8.6; `raster.dimension_limit` |
| Filled box area | `SHAPE_MAX_PIXELS` = 2^24 pixels | §8.6; `raster.area_limit_exceeded` |
| Line length | `LINE_MAX_PIXELS` = 2^20 pixels | §8.1; `raster.area_limit_exceeded` |
| Pixel-perfect path length | `PATH_MAX_ENTRIES` = 2^20 entries | §8.2 step 0; `raster.area_limit_exceeded` |

## 16. Platform considerations

All primitives use integer arithmetic (the ellipse uses `i128`), so results are identical on every platform.

## 17. Security considerations

Coordinates from commands are range-checked before any arithmetic. The `i128` ellipse test cannot overflow:
`A, B <= 131 070` gives `A^2 * B^2 <= 2.9 * 10^20 < 1.7 * 10^38`.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. Shape tools and their modifier keys are ASE (`editor/pixel-editor/tools/`).

## 19. Testing requirements

`TEST-RAS-050` to `TEST-RAS-054` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-050 — Integer lines

- **Statement:** `line_pixels` returns the nearest-pixel rasterisation of §8.1 from start to end, with consecutive pixels 8-connected.
- **Priority:** must

#### AC-RAS-050.1 — Line equals the definition

- **Criterion:** For every endpoint pair with coordinates in `[-16, 16]` (33^4 = 1 185 921 pairs), the output equals the sequence of §8.1, the first pixel is the start and the last is the end, and the length is `M + 1`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X0, int, all(Y0, int, all(X1, int, all(Y1, int,
        holds(-16 =< X0 and X0 =< 16 and -16 =< Y0 and Y0 =< 16 and -16 =< X1 and X1 =< 16 and -16 =< Y1 and Y1 =< 16)
        => holds(raster.line_pixels_emitted(X0, Y0, X1, Y1) == Ok(raster.line_pixels(X0, Y0, X1, Y1))
                 and array.at(raster.line_pixels(X0, Y0, X1, Y1), 0) == (X0, Y0)
                 and array.at(raster.line_pixels(X0, Y0, X1, Y1), array.len(raster.line_pixels(X0, Y0, X1, Y1)) - 1) == (X1, Y1)
                 and array.len(raster.line_pixels(X0, Y0, X1, Y1)) == int.max(raster.iabs(X1 - X0), raster.iabs(Y1 - Y0)) + 1))))).
evidence := exhaustive.
```

#### AC-RAS-050.3 — Length limit

- **Criterion:** `line_pixels(0, 0, 2^20 - 1, 0)` returns `2^20` pixels, the first `(0, 0)` and the last `(2^20 - 1, 0)`. `line_pixels(0, 0, 2^20, 0)` returns `raster.area_limit_exceeded` with no output built. `line_pixels(-2^30, 0, 2^30 - 1, 0)` returns `raster.area_limit_exceeded`.
- **Verification:** unit
- **Class:** exact

```formal
statement := (holds(array.len(result.ok(raster.line_pixels_emitted(0, 0, 1048575, 0))) == 1048576
          and array.at(result.ok(raster.line_pixels_emitted(0, 0, 1048575, 0)), 0) == (0, 0)
          and array.at(result.ok(raster.line_pixels_emitted(0, 0, 1048575, 0)), 1048575) == (1048575, 0)))
    & (holds(raster.line_pixels_emitted(0, 0, 1048576, 0) == Err("raster.area_limit_exceeded")
          and raster.line_pixels_allocated(0, 0, 1048576, 0) == 0))
    & (holds(raster.line_pixels_emitted(-1073741824, 0, 1073741823, 0) == Err("raster.area_limit_exceeded"))).
evidence := [concrete, concrete, concrete].
```

#### AC-RAS-050.2 — Symmetry under reversal

- **Criterion:** For every pair in the range of AC-RAS-050.1 whose slope is not ambiguous (no tie), reversing the endpoints reverses the sequence. The tie rounding of §8.1 is the only exception, and the test lists the tie cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X0, int, all(Y0, int, all(X1, int, all(Y1, int,
        holds(-16 =< X0 and X0 =< 16 and -16 =< Y0 and Y0 =< 16 and -16 =< X1 and X1 =< 16 and -16 =< Y1 and Y1 =< 16
              and (\+ raster.line_has_tie(X0, Y0, X1, Y1)))
        => holds(raster.line_pixels(X1, Y1, X0, Y0) == raster.pixels_reverse(raster.line_pixels(X0, Y0, X1, Y1))))))).
evidence := exhaustive.
```

### REQ-RAS-051 — Pixel-perfect stroke filter

- **Statement:** `pixel_perfect` removes exactly the L-corners of §8.2, keeps the endpoints, and returns an 8-connected path.
- **Priority:** must

#### AC-RAS-051.1 — Corner removal rule

- **Criterion:** For 100 000 random paths of 2 to 200 pixels, replaying the greedy pass of §8.2 step 3 with an independent implementation gives the same kept sequence in 100% of cases; every removed entry is interior and satisfies the condition with its `last` and `nxt`; both endpoints are kept.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.path_case,
        holds(2 =< array.len(path(P)) and array.len(path(P)) =< 200 and raster.path_steps_within_one(path(P)))
        => (holds(raster.pixel_perfect_emitted(path(P)) == Ok(raster.pixel_perfect_reference(path(P)))
                 and array.at(raster.pixel_perfect_reference(path(P)), 0) == array.at(raster.dedupe_consecutive(path(P)), 0)
                 and array.at(raster.pixel_perfect_reference(path(P)), array.len(raster.pixel_perfect_reference(path(P))) - 1)
                     == array.at(raster.dedupe_consecutive(path(P)), array.len(raster.dedupe_consecutive(path(P))) - 1))
           & all(I, int,
              holds(0 =< I and I < array.len(raster.pixel_perfect_trace(path(P))) and raster.trace_removed(raster.pixel_perfect_trace(path(P)), I))
              => holds(0 < raster.trace_index(raster.pixel_perfect_trace(path(P)), I)
                       and raster.trace_index(raster.pixel_perfect_trace(path(P)), I) + 1 < array.len(raster.dedupe_consecutive(path(P)))
                       and raster.cheb_dist(raster.trace_last(raster.pixel_perfect_trace(path(P)), I), raster.trace_next(raster.pixel_perfect_trace(path(P)), I)) == 1
                       and raster.manhattan_dist(raster.trace_last(raster.pixel_perfect_trace(path(P)), I), raster.trace_next(raster.pixel_perfect_trace(path(P)), I)) == 2
                       and raster.manhattan_dist(raster.trace_last(raster.pixel_perfect_trace(path(P)), I), raster.trace_entry(raster.pixel_perfect_trace(path(P)), I)) == 1
                       and raster.manhattan_dist(raster.trace_entry(raster.pixel_perfect_trace(path(P)), I), raster.trace_next(raster.pixel_perfect_trace(path(P)), I)) == 1)))).
evidence := sampled(gen.Path2To200, 100000).
```

#### AC-RAS-051.2 — Output is 8-connected

- **Criterion:** For 100 000 random 8-connected paths, the output has consecutive entries that are 8-adjacent.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.path_case,
        holds(2 =< array.len(path(P)) and raster.path_steps_within_one(path(P)) and raster.path_steps_all_nonzero(path(P)))
        => all(I, int,
              holds(0 =< I and I + 1 < array.len(result.ok(raster.pixel_perfect_emitted(path(P)))))
              => holds(raster.cheb_dist(array.at(result.ok(raster.pixel_perfect_emitted(path(P))), I), array.at(result.ok(raster.pixel_perfect_emitted(path(P))), I + 1)) == 1))).
evidence := sampled(gen.EightConnectedPath, 100000).
```

#### AC-RAS-051.4 — Gapped input is rejected

- **Criterion:** For 100 000 random paths in which exactly one consecutive pair has `max(|dx|, |dy|) >= 2`, `pixel_perfect` returns `raster.path_not_connected` and no path. A path of `2^20 + 1` entries returns `raster.area_limit_exceeded`.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(P, ras.path_case,
        holds(raster.path_gap_count(path(P)) == 1 and array.len(path(P)) =< 1048576)
        => holds(raster.pixel_perfect_emitted(path(P)) == Err("raster.path_not_connected") and raster.pixel_perfect_output_entries(path(P)) == 0)))
    & (holds(raster.pixel_perfect_emitted(array.make(1048577, (0, 0))) == Err("raster.area_limit_exceeded"))).
evidence := [sampled(gen.PathWithOneGap, 100000), concrete].
```

#### AC-RAS-051.3 — Fixed example

- **Criterion:** `pixel_perfect([(0,0), (1,0), (1,1), (2,1)])` returns `[(0,0), (1,1), (2,1)]`: only `(1,0)` is removed, as worked through in §8.2.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(raster.pixel_perfect_emitted([(0, 0), (1, 0), (1, 1), (2, 1)]) == Ok([(0, 0), (1, 1), (2, 1)])).
evidence := concrete.
```

### REQ-RAS-052 — Rectangles

- **Statement:** `rect_pixels` returns the inclusive filled rectangle or its one-pixel outline, for corners given in either order.
- **Priority:** must

#### AC-RAS-052.1 — Rectangle sets

- **Criterion:** For 10 000 random corner pairs in `[-100, 100]^2`, the filled output equals the box of §8.3, the outline output equals its boundary, and swapping the corners gives identical output.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.corner_pair,
        holds(-100 =< ax(Q) and ax(Q) =< 100 and -100 =< ay(Q) and ay(Q) =< 100 and -100 =< bx(Q) and bx(Q) =< 100 and -100 =< by(Q) and by(Q) =< 100)
        => (all(X, int, all(Y, int,
              holds(-100 =< X and X =< 100 and -100 =< Y and Y =< 100)
              => holds(raster.pixels_contain(result.ok(raster.rect_pixels_emitted((ax(Q), ay(Q)), (bx(Q), by(Q)), true)), X, Y)
                       == (int.min(ax(Q), bx(Q)) =< X and X =< int.max(ax(Q), bx(Q)) and int.min(ay(Q), by(Q)) =< Y and Y =< int.max(ay(Q), by(Q)))
                 and raster.pixels_contain(result.ok(raster.rect_pixels_emitted((ax(Q), ay(Q)), (bx(Q), by(Q)), false)), X, Y)
                       == (int.min(ax(Q), bx(Q)) =< X and X =< int.max(ax(Q), bx(Q)) and int.min(ay(Q), by(Q)) =< Y and Y =< int.max(ay(Q), by(Q))
                           and (X == int.min(ax(Q), bx(Q)) or X == int.max(ax(Q), bx(Q)) or Y == int.min(ay(Q), by(Q)) or Y == int.max(ay(Q), by(Q)))))))
            & holds(raster.rect_pixels_emitted((bx(Q), by(Q)), (ax(Q), ay(Q)), true) == raster.rect_pixels_emitted((ax(Q), ay(Q)), (bx(Q), by(Q)), true)
                    and raster.rect_pixels_emitted((bx(Q), by(Q)), (ax(Q), ay(Q)), false) == raster.rect_pixels_emitted((ax(Q), ay(Q)), (bx(Q), by(Q)), false)))).
evidence := sampled(gen.CornerPair, 10000).
```

#### AC-RAS-052.2 — Axis and area limits

- **Criterion:** A box of width 65 536 (height 1) returns `raster.dimension_limit`. A box of 65 535 x 256 (area 16 776 960, below `SHAPE_MAX_PIXELS` = 16 777 216) is accepted, and a box of 65 535 x 257 (area 16 842 495, above `SHAPE_MAX_PIXELS`) returns `raster.area_limit_exceeded`. Each is checked with no output built.
- **Verification:** unit
- **Class:** exact

```formal
statement := (holds(raster.rect_pixels_emitted((0, 0), (65535, 0), true) == Err("raster.dimension_limit") and raster.rect_pixels_allocated((0, 0), (65535, 0), true) == 0))
    & (holds(65535 * 256 == 16776960 and 65535 * 256 =< 16777216 and raster.rect_pixels_emitted((0, 0), (65534, 255), true) \== Err("raster.area_limit_exceeded")))
    & (holds(65535 * 257 == 16842495 and 65535 * 257 > 16777216
             and raster.rect_pixels_emitted((0, 0), (65534, 256), true) == Err("raster.area_limit_exceeded")
             and raster.rect_pixels_allocated((0, 0), (65534, 256), true) == 0)).
evidence := [concrete, concrete, concrete].
```

### REQ-RAS-053 — Ellipses

- **Statement:** `ellipse_pixels` returns the set of §8.4 for the bounding box given by its corners.
- **Priority:** must

#### AC-RAS-053.1 — Ellipse equals the inside test

- **Criterion:** For every bounding box with width and height in `1..=64` and every corner position in `[-32, 32]^2` (the set of boxes is enumerated by size and origin), the algorithm of §8.4 returns the same filled and outline sets as the direct evaluation of `inside` over the box, in 100% of boxes.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(W, int, all(H, int, all(X0, int, all(Y0, int,
        holds(1 =< W and W =< 64 and 1 =< H and H =< 64 and -32 =< X0 and X0 =< 32 and -32 =< Y0 and Y0 =< 32)
        => (all(X, int, all(Y, int,
              holds(X0 =< X and X =< X0 + W - 1 and Y0 =< Y and Y =< Y0 + H - 1)
              => holds(raster.pixels_contain(result.ok(raster.ellipse_pixels_emitted((X0, Y0), (X0 + W - 1, Y0 + H - 1), true)), X, Y)
                       == raster.ellipse_inside(X, Y, X0, Y0, X0 + W - 1, Y0 + H - 1)
                       and raster.pixels_contain(result.ok(raster.ellipse_pixels_emitted((X0, Y0), (X0 + W - 1, Y0 + H - 1), false)), X, Y)
                       == (raster.ellipse_inside(X, Y, X0, Y0, X0 + W - 1, Y0 + H - 1)
                           and ((\+ raster.ellipse_inside(X - 1, Y, X0, Y0, X0 + W - 1, Y0 + H - 1)) or (\+ raster.ellipse_inside(X + 1, Y, X0, Y0, X0 + W - 1, Y0 + H - 1))
                                or (\+ raster.ellipse_inside(X, Y - 1, X0, Y0, X0 + W - 1, Y0 + H - 1)) or (\+ raster.ellipse_inside(X, Y + 1, X0, Y0, X0 + W - 1, Y0 + H - 1)))))))
            & holds(array.len(result.ok(raster.ellipse_pixels_emitted((X0, Y0), (X0 + W - 1, Y0 + H - 1), true))) == raster.ellipse_inside_count(X0, Y0, X0 + W - 1, Y0 + H - 1))))))).
evidence := exhaustive.
```

#### AC-RAS-053.2 — Extreme sizes do not overflow

- **Criterion:** For 1 000 random boxes with width and height in `[1, 65 535]`, the `i128` inside test agrees with an arbitrary-precision evaluation of the same inequality in 100% of sampled pixels on the boundary rows.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.ellipse_extreme_case,
        holds(1 =< w(Q) and w(Q) =< 65535 and 1 =< h(Q) and h(Q) =< 65535)
        => all(R, int,
              holds(R == 0 or R == h(Q) - 1)
              => all(X, int,
                    holds(0 =< X and X < w(Q))
                    => holds(raster.ellipse_inside_i128(X, R, w(Q), h(Q)) == raster.ellipse_inside_bigint(X, R, w(Q), h(Q)))))).
evidence := sampled(gen.EllipseExtremeBoxBoundaryRows, 1000).
```

### REQ-RAS-054 — Outline effect

- **Statement:** `outline` adds a colour on the Outer or Inner side of a solid region, by the rules of §8.5, independent of scan order.
- **Priority:** must

#### AC-RAS-054.1 — Outer and Inner rules

- **Criterion:** For 1 000 random Rgba buffers, each connectivity and side, every pixel of the result equals the §8.5 rule applied to the source buffer's neighbours, in 100% of pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.outline_case,
        all(X, int, all(Y, int,
            holds(raster.pixel_in_outline_bounds(Q, X, Y))
            => holds(ras.pixel_at(result.ok(raster.outline_emitted(source(Q), colour(Q), side(Q), connectivity(Q))), X, Y)
                     == raster.outline_rule(source(Q), colour(Q), side(Q), connectivity(Q), X, Y))))).
evidence := sampled(gen.OutlineCase, 1000).
```

#### AC-RAS-054.3 — Outline colour checks

- **Criterion:** `outline` with an Rgba buffer and a Grayscale colour returns `raster.mode_mismatch`. `outline` with an Rgba buffer and `Rgba8 { r: 9, g: 9, b: 9, a: 0 }` returns `raster.empty_colour` (after canonicalisation it equals the empty value). `outline` with `Rgba8 { r: 1, g: 0, b: 0, a: 1 }` succeeds.
- **Verification:** unit
- **Class:** exact

```formal
statement := (holds(raster.outline_emitted(ras.buffer_of_mode(Rgba()), Gray8(5, 255), Outer(), Connected4()) == Err("raster.mode_mismatch")))
    & (holds(raster.outline_emitted(ras.buffer_of_mode(Rgba()), Rgba8(9, 9, 9, 0), Outer(), Connected4()) == Err("raster.empty_colour")))
    & (holds(result.is_ok(raster.outline_emitted(ras.buffer_of_mode(Rgba()), Rgba8(1, 0, 0, 1), Outer(), Connected4())))).
evidence := [concrete, concrete, concrete].
```

#### AC-RAS-054.2 — Outer outline lies outside the source

- **Criterion:** For 1 000 random buffers, the Outer result has every pixel that differs from the source located at an empty source position, and its bounds are the source bounds grown by one pixel in each direction and intersected with the coordinate range (for sources away from the range extremes, exactly the source bounds grown by one).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.outline_case,
        holds(raster.outline_side_of(Q) == Outer())
        => (all(X, int, all(Y, int,
              holds(ras.pixel_at(result.ok(raster.outline_emitted(source(Q), colour(Q), Outer(), connectivity(Q))), X, Y) \== ras.pixel_at(source(Q), X, Y))
              => holds(ras.pixel_at(source(Q), X, Y) == color_mode.empty_value(mode(source(Q))))))
            & holds(raster.bounds(result.ok(raster.outline_emitted(source(Q), colour(Q), Outer(), connectivity(Q))))
                    == raster.clip_to_coordinate_range(raster.grow_bounds(raster.bounds(source(Q)), 1))))).
evidence := sampled(gen.RandomBuffer, 1000).
```

#### AC-RAS-054.4 — Sparse outline at the extremes of the coordinate range

- **Criterion:** For an Rgba buffer with two solid pixels, at `(PIXEL_COORD_MIN, 0)` and at `(PIXEL_COORD_MAX, 0)`, `outline` with Outer and with Inner, both connectivities, and colour `Rgba8 { 255, 0, 0, 255 }`, returns success (never `raster.coord_out_of_range`) in 100% of cases, with the result of the full definition of §8.5 over the grown bounds clipped to the coordinate range (restricted to the pixels it sets; for Outer the pixels at `x = PIXEL_COORD_MIN - 1` and `x = PIXEL_COORD_MAX + 1` are absent and the 4-connectivity result around `(PIXEL_COORD_MIN, 0)` is exactly `(PIXEL_COORD_MIN, -1)`, `(PIXEL_COORD_MIN, 1)`, `(PIXEL_COORD_MIN + 1, 0)` plus the source pixel), stores only tiles within one tile of a solid pixel's tile, and visits at most 2 x 9 x 4096 pixels for Outer and 2 x 4096 for Inner (instrumented count).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.extreme_outline_case,
        holds(raster.outline_emitted(two_pixel_buffer(Q), Rgba8(255, 0, 0, 255), side(Q), connectivity(Q)) \== Err("raster.coord_out_of_range")
              and result.is_ok(raster.outline_emitted(two_pixel_buffer(Q), Rgba8(255, 0, 0, 255), side(Q), connectivity(Q)))
              and raster.pixels_set_by(result.ok(raster.outline_emitted(two_pixel_buffer(Q), Rgba8(255, 0, 0, 255), side(Q), connectivity(Q))))
                  == raster.outline_rule_pixels_clipped(two_pixel_buffer(Q), Rgba8(255, 0, 0, 255), side(Q), connectivity(Q))
              and raster.stored_tiles_within_one_tile_of_solid(result.ok(raster.outline_emitted(two_pixel_buffer(Q), Rgba8(255, 0, 0, 255), side(Q), connectivity(Q))), two_pixel_buffer(Q))
              and raster.outline_visited_pixel_count(two_pixel_buffer(Q), side(Q), connectivity(Q)) =< ras.outline_visit_bound(side(Q))))
    & holds(raster.pixels_set_by_with_x_at_most(result.ok(raster.outline_emitted(ras.extreme_pair_buffer(), Rgba8(255, 0, 0, 255), Outer(), Connected4())), limit.pixel_coord_min + 1)
            == [(limit.pixel_coord_min, -1), (limit.pixel_coord_min, 0), (limit.pixel_coord_min, 1), (limit.pixel_coord_min + 1, 0)]).
evidence := [universal, concrete].
```

## Provides / depends

See `_interfaces.md`. `Connectivity` and `PixelPath` are consumed by `fill-and-masks.md` and by ASE's stroke tools.

## References

- J. E. Bresenham, "Algorithm for computer control of a digital plotter", IBM Systems Journal 4(1), 1965, https://doi.org/10.1147/sj.41.0025 (background for §8.1).
- A. Zingl, "A Rasterizing Algorithm for Drawing Curves" (2012), https://zingl.github.io/bresenham.html (background for §8.4, not used as the definition).
- ADR-0351, ADR-0358 in `spec/decisions/`.
