# Pixel editor classic baseline

Owner: PXL (Part A specialist). Identifier range used by this part: REQ-PXL, AC-PXL, INV-PXL and TEST-PXL numbers
001 to 199 (rulings-r1 R6.3; part A uses 001 to 074). ADR numbers: `0450`..`0456` (the first seven ADRs of the PXL
range) and `0471`..`0472`. Parts B, C and D use the exact ADR ranges recorded in `_interfaces.md` §1; the
identifier ranges of parts B, C and D are 200 to 399, 400 to 599 and 600 to 799. See `_interfaces.md`
for the partition the coordinator must confirm.


## 1. What the classic-editing area covers

The classic-editing area is Eidovra's own pixel-editing feature set: drawing and painting tools, brushes, inks,
pressure and velocity dynamics, symmetry, colour, selection, layers, frames, tags, slices, palettes, sprite sheets,
export formats, shortcuts, preferences, the command line and scripting. The matrix files under `classic/`
(parts A to D) and the files under `classic-gaps/` are the feature set: every row of a matrix is implemented, and
every row names its requirement, its command or query (or `none` with its reason) and a status of `specified` or
`deliberate-difference` with an ADR.

## 2. Decisions the specification makes

Each of the following is decided by Eidovra in the owning file and recorded in the classic-editing matrix
(`classic/part-a.md`) with status `specified` and the rationale given there:

- Default brush diameter and default brush angle.
- Whether an image brush type exists (the brush types are Round, Square, Line and Custom).
- Blur and jumble: both are tools, not inks (ADR-0451); their formulas are in the owning files.
- Pencil shortcut: the decision is recorded in ADR-0455.
- Symmetry diagonal and combined modes: REQ-PXL-870 (ADR-1197).
- Dynamics rows: size, shape and gradient; angle and opacity are not separate dynamics.
- The step count of a shading ramp and the darker/lighter direction.
- The paint bucket tolerance formula and sample sources.
- The gradient types (linear, radial) and the ordered two-colour dither of the gradient (`classic-gaps/tool-options.md` §7, ADR-1190).
- The exact pixel-perfect pencil algorithm.
- The curve control-point count and the contour closing rule.
- Symmetry settings are one session value (ADR-0472).
- Default keyboard shortcuts for spray, gradient, bucket, blur and jumble.
- The stabilizer factor and smoothing (`classic-gaps/stabilizer.md`, ADR-1260).
- Layer operations Merge Down, Duplicate, Delete, Flatten and reference layers are decided by part C in `structure/layers.md`. Merge Down is specified by REQ-PXL-821 to REQ-PXL-823 (`classic-gaps/layer-merge.md`, ADR-1157).

## 3. Scope

In scope for Part A: every drawing and painting tool that changes pixels or only
selects a drawing parameter (pencil, eraser, spray, line, curve, rectangle, filled rectangle,
ellipse, filled ellipse, contour, polygon, paint bucket, gradient, blur, jumble, eyedropper, hand,
zoom, the drawing aspects of move), brushes, inks, pressure and velocity dynamics, symmetry,
foreground and background colour, and colour sampling.

Out of scope for Part A and owned by other parts: selection and magic wand, masks, clipboard,
transform and RotSprite, palette editing, layers, cels, frames, tags, timelines, onion skin,
tilemaps, slices, grid and guides, file formats, CLI, shortcuts configuration, preferences, and
undo storage. Part A references those by their owning identifiers. Parts B, C and D use the numbers 200 to 799 of the same area code (`_interfaces.md` §1).


## 4. Method

1. List the tools and their default keys in `classic/part-a.md`.
2. For each tool, state the options in the owning file.
3. Where a behaviour is a choice, record it in §2 and decide it in the owning file. Every decision carries a
   rationale and, when it is a deliberate difference, an ADR (ADR-0450 to ADR-0456, ADR-0471 and ADR-0472).
4. Map every row to a `REQ-PXL` identifier, a `cmd:` identifier and an acceptance criterion.
5. The matrix is machine-checked: every identifier named in `classic/part-a.md` must be defined by
   `tools/specval.py --check`.

## 5. Numbering

Requirements are never renumbered; a changed behaviour adds an `AC` to the existing `REQ` or supersedes it with
a new `REQ` number.

## 6. Algorithm references

Algorithms are specified from published method descriptions and from Eidovra's own definitions. Each algorithm
that is adapted from a published method cites the method (Bresenham for integer lines; Zingl for the curve
family, for context only: outlines are Bresenham connections and sampled Béziers, `tools/shapes.md` §3).

## 7. References

- Zingl, A. (2012). A Rasterizing Algorithm for Drawing Curves. https://zingl.github.io/bresenham.html
- Bresenham, J. E. (1965). Algorithm for computer control of a digital plotter. IBM Systems Journal 4(1), 25–30. https://doi.org/10.1147/sj.41.0025
