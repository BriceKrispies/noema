# pixel editor parity baseline

Owner: ASE (Part A specialist). Identifier range used by this part: REQ-ASE, AC-ASE, INV-ASE and TEST-ASE numbers
001 to 199 (rulings-r1 R6.3; part A uses 001 to 074). ADR numbers: `0450`..`0456` (the first seven ADRs of the ASE
range) and `0471`..`0472`. Parts B, C and D use the exact ADR ranges recorded in `_interfaces.md` §1; the
identifier ranges of parts B, C and D are 200 to 399, 400 to 599 and 600 to 799. See `_interfaces.md`
for the partition the coordinator must confirm.

## 1. Version

| Item | Value |
|---|---|
| Product | pixel editor (animated sprite editor and pixel art tool) |
| Baseline version | **v1.3.18** (stable) |
| Base release date | 23 July (S15, day and month only; **the year is unconfirmed**: the GitHub releases page prints no year, and the year 2026 is taken from the aggregator S14, which is not authoritative) |
| Point releases of 1.3.18 (S15, day and month) | 1.3.18.1 (23 Jul), 1.3.18.2 (11 Aug), 1.3.18.3 (25 Aug), 1.3.18.4 (09 Sep), 1.3.18.5 (09 Sep), 1.3.18.6 (22 Sep, marked "Latest") |
| Previous stable line | v1.3.17, last point release v1.3.17.2 (29 April, S15) |
| Baseline capture date | 2026-12-07 |

The baseline is the **v1.3.18 feature set**. The point-release notes fetched on 2026-12-07 from S15
show these changes: 1.3.18.3 fixes a macOS brush point-versus-stroke bug after undo; 1.3.18.4 fixes
Snap to Grid for brushes larger than one pixel and makes a grayscale PNG load with a grayscale palette;
1.3.18.6 fixes base64 encoding of brushes in `user.pixel-editor-brushes`. The release list records no ink,
symmetry or dynamics change. The three brush-related notes are therefore re-audit triggers under §5
(the brush behaviour they touch is recorded in `brushes.md`, and the parity rows of `parity/part-a.md`
for the brush library are re-checked against them). Point releases that change only crash fixes,
sprite-sheet output details or platform behaviour do not change the parity matrix. A point release that
adds or changes a documented drawing behaviour re-opens the matrix row it touches (see §5).

Release notes of the pre-releases `v1.3.18-beta2` and `v1.3.18-beta3` are not used.

## 2. Sources

| ID | Source | URL | Used for | Verified on 2026-12-07 |
|---|---|---|---|---|
| S1 | pixel editor blog, v1.3.18 announcement | https://blog.pixel-editor.org/2026/07/22/pixel-editor-v1318/ | Cited for the announcement only; its date is superseded by S15 | Not fetched; the release date is taken from S15 |
| S2 | pixel editor docs: Drawing | https://www.pixel-editor.org/docs/drawing/ | Tool list and shortcut keys: Pencil B, Line L, Curve Shift+L, Rectangle U, Ellipse Shift+U, Contour D, Polygon Shift+D, Eraser E, Eyedropper Alt or I, Rectangular Marquee M, Move Cel Ctrl/⌘ or V, Slice Shift+C, Zoom Z; left click paints with foreground, right click with background. Drawing helpers listed by name only, with no description: Preview Window, Tiled Mode (ADR-1201, REQ-ASE-053), Symmetry (REQ-ASE-028). The page links per-tool pages only for Eraser, Eyedropper, Selecting, Move, Slices and Zoom; it names no Paint Bucket, Gradient, Blur or Jumble page, and lists Contour, Polygon and Curve with no page | Fetched 2026-12-07 (re-fetched 2026-12-07 for the per-tool search) |
| S3 | pixel editor docs: Ink | https://www.pixel-editor.org/docs/ink/ | Five inks: Simple (default), Alpha Compositing, Copy Alpha+Color, Lock Alpha, Shading | Fetched 2026-12-07 |
| S4 | pixel editor docs: Shading | https://www.pixel-editor.org/docs/shading/ | Shading ink: gradient from palette colours; left click moves toward the left end, right click toward the right end | Fetched 2026-12-07 |
| S5 | pixel editor docs: Brushes | https://www.pixel-editor.org/docs/brushes/ | Round (default), Square and Line with angle; Custom brushes via Edit > New Brush (Ctrl+B); pattern alignment (source, destination, paint brush); colour saved with brush | Fetched 2026-12-07 |
| S6 | pixel editor docs: Dynamics | https://www.pixel-editor.org/docs/dynamics/ | Pressure column (pen only), velocity column (pen or mouse); sensor thresholds; min/max; rows for size, shape and gradient | Fetched 2026-12-07 |
| S7 | pixel editor docs: Symmetry | https://www.pixel-editor.org/docs/symmetry/ | View > Symmetry Options; horizontal and vertical toggles; draggable axis handle; Reset Symmetry to Center; no diagonal mode documented on the page (the diagonal modes are in the release notes of v1.3.11-beta1: REQ-ASE-870, ADR-1197) | Fetched 2026-12-07 |
| S8 | pixel editor docs: Keyboard shortcuts | https://www.pixel-editor.org/docs/keyboard-shortcuts/ | Pencil P (conflicts with S2 B), Rectangle U, Hand H, Eyedropper Alt; Ctrl (⌘) with Move selects the layer under the cursor; other tools not listed | Fetched 2026-12-07 |
| S9 | pixel editor file format specification | https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md | Part D only (not used by Part A) | Not fetched by Part A |
| S10 | pixel editor command-line documentation | https://www.pixel-editor.org/docs/cli/ | Part D only | Not fetched by Part A |
| S11 | pixel editor scripting API documentation | https://www.pixel-editor.org/api/ | Parity of scripted tool calls (ADR-1237) | Fetched 2026-12-12 by `parity-gaps/scripting.md` |
| S12 | Zingl, "A Rasterizing Algorithm for Drawing Curves" (2012) | https://zingl.github.io/bresenham.html | Curve family reference only. Eidovra does not use a Zingl algorithm: outlines are Bresenham connections and sampled Béziers (`tools/shapes.md` §3) | Not fetched on 2026-12-07; cited for context only; no algorithm is copied or adapted |
| S13 | Bresenham, "Algorithm for computer control of a digital plotter" (1965) | https://doi.org/10.1147/sj.41.0025 | Integer line rasterization | Published method |
| S15 | pixel editor GitHub releases list | https://github.com/pixel-editor/pixel-editor/releases | Stable release numbers and day-month dates (v1.3.18 on 23 Jul; v1.3.18.6 on 22 Sep, "Latest"); release-note text for 1.3.18.3, .4 and .6 (§1) | Fetched 2026-12-07; no year printed on the page |
| S16 | pixel editor Quick Reference | https://www.pixel-editor.org/quickref/ | Not used for any claim in this part. An earlier fetch returned navigation text only, so no claim rests on it | Not relied upon |
| S17 | pixel editor docs: Layers | https://www.pixel-editor.org/docs/layers/ | Layer operations the page describes: New Layer (Shift+N), New Tilemap Layer (Space+N), Properties (Shift+P), Visible (Shift+X), Locked, Continuous, Convert To Background, Layer and Tilemap, Layer groups (linked, not explained), New Layers from Selection (Ctrl+J copy, Ctrl+Shift+J cut), Background layer rules (opaque, immovable, always at the bottom, one per sprite). It does not describe Merge Down, Duplicate, Delete, Flatten or reference layers | Fetched 2026-12-08 |
| S14 | Changelog aggregator (whatsnew.fyi) | https://whatsnew.fyi/product/pixel-editor | Not authoritative. Only source for the year 2026 of the release dates, which is therefore unconfirmed | Search result text only |

### 2.1 What the official pages do not state

The surveyed pixel editor documentation pages do not state the following. Each is decided by Eidovra
in the owning file and recorded in the parity matrix (`parity/part-a.md`) with status
`specified` and the rationale given there:

- Default brush diameter and default brush angle.
- Whether an image brush type exists (the Brushes page lists Round, Square, Line and Custom only).
- Exact blur and jumble formulas. The Ink page lists five inks and neither Blur nor Jumble among them, so both are specified as tools (ADR-0451).
- Pencil shortcut: S2 gives B and S8 gives P. The decision is recorded in ADR-0455.
- Symmetry diagonal and combined modes: not on the S7 page; added in the release notes of v1.3.11-beta1 and specified by REQ-ASE-870 (ADR-1197).
- Dynamics rows: S6 names size, shape and gradient; angle and opacity as separate dynamics are not documented.
- The step count of a shading ramp and the darker/lighter direction.
- The paint bucket tolerance formula and sample sources.
- The gradient types (linear, radial). Its dithering choice is on the Context Bar page (S18, `parity-gaps/tool-options.md` §7) but its algorithm is not documented.
- The exact pixel-perfect pencil algorithm.
- The curve control-point count and the contour closing rule.
- Whether symmetry settings are per sprite or per session.
- Whether pressure can drive gradients or angles.
- Default keyboard shortcuts for spray, gradient, bucket, blur and jumble (none are listed on S2, and S8 is the only other key source; the S16 claim is withdrawn).

These are the points where the specification makes a decision instead of copying pixel editor. They
are not claims about pixel editor behaviour.
- Layer menu entries that the Layers page (S17) does not describe: Merge Down, Duplicate, Delete, Flatten and reference layers. Their behaviour is decided by part C in `structure/layers.md`, not copied from pixel editor documentation. Merge Down is specified by REQ-ASE-821 to REQ-ASE-823 (`parity-gaps/layer-merge.md`, ADR-1157), which closes gap G10 of `traceability/pixel-editor-parity.md`; its rule is Eidovra's decision because no fetched page describes it. Every other Layer menu entry of the matrix in `traceability/pixel-editor-parity.md` §4.4 (New Layer, New Tilemap Layer, Properties, Visible, Locked, Convert To Background, Layer and Tilemap, Group, New Layers from Selection, Background rules) is described on S17 and has a requirement row.

### 2.2 Search record for the silent items (2026-12-07)

| Silent item | What was searched | Result |
|---|---|---|
| Paint Bucket, Gradient, Blur, Jumble, Contour, Polygon, Curve | S2 Drawing page, per-tool links | S2 links per-tool pages only for Eraser, Eyedropper, Selecting, Move, Slices and Zoom. No page for the seven tools exists among the linked pages. Their behaviour is therefore decided in the owning files, not documented |
| Default keys of spray, bucket, gradient, blur, jumble | S2 Drawing page | None listed. S8 not re-fetched in this round; its Pencil `P` conflict is already recorded in ADR-0455 |
| Image brush type | S5 Brushes page | Lists Round, Square, Line and Custom only. The scripting API (S11) is **not fetched**, so the claim that no image brush type exists is provisional until S11 is read |
| Gradient dithering | Context Bar page (https://www.pixel-editor.org/docs/context-bar/, fetched 2026-12-12) | The page lists None, Bayer Matrix 2x2, 4x4 and 8x8 and does not describe the algorithm. Specified as an ordered two-colour dither (`parity-gaps/tool-options.md` §7, ADR-1190); this row replaces the earlier decision that it is not offered |
| Symmetry per sprite or per session | S7 Symmetry page | The page describes one View > Symmetry Options setting and no per-sprite storage. Decided as one session value (ADR-0472) |
| Layer menu: Merge Down, Duplicate, Delete, Flatten, reference layer | S17 Layers page (fetched 2026-12-08) | The page describes none of the five. Part C decides them; Merge Down has REQ-ASE-821 to REQ-ASE-823 (`parity-gaps/layer-merge.md`, ADR-1157) |
| Stabilizer | S2 to S8 | The Dynamics page (https://www.pixel-editor.org/docs/dynamics/, fetched 2026-12-12) names the Stabilizer toggle and says it draws the stroke a number of pixels away from the cursor; it gives no factor and no algorithm. The factor and the smoothing are read from the pixel editor's source and specified in `parity-gaps/stabilizer.md` (ADR-1260, which supersedes the earlier exclusion) |

## 3. Scope

In scope for Part A: every drawing and painting tool of v1.3.18 that changes pixels or only
selects a drawing parameter (pencil, eraser, spray, line, curve, rectangle, filled rectangle,
ellipse, filled ellipse, contour, polygon, paint bucket, gradient, blur, jumble, eyedropper, hand,
zoom, the drawing aspects of move), brushes, inks, pressure and velocity dynamics, symmetry,
foreground and background colour, and colour sampling.

Out of scope for Part A and owned by other parts: selection and magic wand, masks, clipboard,
transform and RotSprite, palette editing, layers, cels, frames, tags, timelines, onion skin,
tilemaps, slices, grid and guides, file formats, CLI, shortcuts configuration, preferences, and
undo storage. Part A references those by their owning identifiers. Parts B, C and D use the numbers 200 to 799 of the same area code (`_interfaces.md` §1).

## 4. Method

1. Capture the baseline tool list and the default keys from S2 and S8.
2. For each tool, capture the documented options from S2 through S7.
3. Where a page gives no detail, record the gap in §2.1 and decide in the owning file. Every
   decision carries a rationale and, when it departs from the documented pixel editor behaviour, an
   ADR (ADR-0450 to ADR-0456, ADR-0471 and ADR-0472).
4. Map every row to a `REQ-ASE` identifier, a `cmd:` identifier and an acceptance criterion.
5. The matrix is machine-checked: every identifier named in `parity/part-a.md` must be defined by
   `tools/specval.py --check`.

## 5. Versioning and re-audit

- The matrix header records the baseline version (`v1.3.18`) and capture date.
- A new pixel editor minor release (v1.4 or later) starts a new audit: a new section
  `parity/part-a-<version>.md` is written; the existing matrix is kept, and each changed row is
  marked `superseded by ADR-NNNN` or `revised` with the new REQ id.
- A point release is audited only when its release notes mention a drawing tool, brush, ink,
  pressure, symmetry or colour behaviour.
- Requirements are never renumbered; a changed pixel editor behaviour adds an `AC` to the existing
  `REQ` or supersedes it with a new `REQ` number.

## 6. Licence note

Eidovra is an independent reimplementation. No pixel editor source code is read, copied, translated or
paraphrased by the specification. Only public documentation (§2) and observable behaviour of the
published product are used as input. Algorithms are specified from published method descriptions
(S13) and from Eidovra's own definitions. Each algorithm that is adapted from a published
method cites the method. Behavioural parity is a statement about observable results, not about
code.

the pixel editor's documentation text is copyrighted by its authors. This specification paraphrases it
and cites its URL; it does not quote more than a short phrase.

## 7. References

- pixel editor documentation index: https://www.pixel-editor.org/docs/
- pixel editor blog, v1.3.18: https://blog.pixel-editor.org/2026/07/22/pixel-editor-v1318/
- pixel editor file format specification: https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md
- Zingl, A. (2012). A Rasterizing Algorithm for Drawing Curves. https://zingl.github.io/bresenham.html
- Bresenham, J. E. (1965). Algorithm for computer control of a digital plotter. IBM Systems Journal 4(1), 25–30. https://doi.org/10.1147/sj.41.0025
