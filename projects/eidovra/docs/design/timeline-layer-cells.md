# Timeline layer columns as cells of the grid (WG-7007, round 9)

Status: design, not implemented. Nothing in `spec/` has been edited. Owner input: the crop
`owner-crop.jpg` ("the eye, lock and mode buttons look floating") and the round-9 choices on WG-7007 (flat icon cells
sharing the grid lines; a fainter or no empty ring; a lighter empty area; options in the header's name cell).
The illustrative mock-up is `mock-r9.png` (before and after, 1x and 3x, dark and light); it is drawn from the rules
below and is not the source of truth.

Points equal pixels at 1920 x 1080 (scale 1). All measurements are from `current-1920.png`, dark theme, Standard
density, body left edge `Bx` = 374.

## 1. Diagnosis

The grid (frame cells) and the layer columns are built by two different mechanisms, so they do not share geometry,
lines, fills or states. Every effect the owner sees has one cause in the spec.

| # | What reads as floating | Measured | Rule and code that produce it |
|---|---|---|---|
| 1 | Each control is its own dark box | box 24 x 24 at x 382, 410, 438 (`Bx + 8, 36, 64`), fill (34,37,42) on a field of (42,46,53); border (58,64,74) | `animation-timeline.md` Metrics "Row controls": "each a 24 x `ROW_H` icon button"; `view.timeline_eye/lock/mode` and the header's three controls are `FaceButton`s. The host paints every button with its own frame (`runtime/noema-host-egui/src/ui.rs`, the `GlyphButton`/`FaceButton` arm: `painter.rect(fr, .., weak_bg_fill, bg_stroke)`), so a button cannot be drawn without a box. The box is darker than the `raised` field, so it reads as a recessed well |
| 2 | Boxes are not on the grid's lines | gaps of 4 between boxes (x 406-409, 434-437); 5 points of field between the outline (x 376) and the first box (x 382) | `view.timeline_ctl_x(k)` = `ds.content_inset + k (ds.control_slot_h + ds.space.xs)` (pitch 28, rule "Controls in a row" of `tokens.md` 4.1): a toolbar spacing rule applied to a grid column. Frame cells use pitch 24 with a shared line |
| 3 | The boxes' edges are a different weight from the grid | box border (58,64,74), about 1.4:1 on the field; grid lines (150,156,168), 4.94:1 | the button frame is the host's `control` style; grid lines are `grid_line` (`view.timeline_lines`). Two line systems in 12 points |
| 4 | Doubled lines | at x 376 (bright outline) and x 382 (dim box edge), 6 apart; under the header the dim box bottom (y 978) is 1 point above the bright row line (y 979) | `view.timeline_body` draws the outer `Panel` outline at `Bx + ds.row_inset`; `view.timeline_header` and `view.timeline_row` then paint boxes over and beside it; `view.timeline_lines` starts every horizontal line at `Gx` (x 582), so no line runs through the layer columns and each box supplies its own |
| 5 | The top outline is broken over the header controls | y 955: bright (150,156,168) at x 520, dim (58,64,74) at x 394 | the header boxes are placed at `HEADER_Y`, the outline's own row, and painted after the `Panel`, so their border replaces the outline pixel |
| 6 | The header does not line up with the rows | header glyphs enabled-bright (`text_primary`), row glyphs disabled-dim; header boxes carry the outline's row as their top, row boxes hide their top under the line | Controls table "Header eye, lock, mode ... `text_primary`" against the disabled rows; two different box/line relationships for the same column |
| 7 | The name cell is a different object | slate (67,77,95) from x 462 with a 2-point blue bar at x 462-463; the three boxes to its left stay on the plain field | Metrics "Active layer row": the tint starts at `NAME_X - ds.space.xs` (x 88), "never under the row's buttons"; the cross-hair is a block that begins after the controls. The name column has no lines (ADR-1648 item 9d), so the name cell is also the only cell without edges |
| 8 | A toggled eye looks pressed | `selected` = visible on the eye (`view.timeline_eye`), lock likewise | the host paints `selected` as the "open" widget look, a second fill state in the one column |

The common cause: the layer columns are three toolbar-style buttons positioned by the toolbar's spacing rules inside
a table whose cells are positioned by its own lines. The fix is not a restyle of the buttons; it is to make the
columns cells of the table, and the control a cell control with no frame of its own.

## 2. Target: rules

These are rules of the design system for any grid, with the timeline as the first user. Terms: a **grid** is a
table drawn with shared 1-point `grid_line` lines; a **cell** is the area between two adjacent column lines and two
adjacent row lines, `pitch` wide and `ROW_H` high including its left and top line; its **interior** is the cell minus
that left and top line (the existing convention: "fills start 1 point in").

**R1. Columns of a row are cells.** Every column of a grid row, whatever it holds (an icon control, a name, a cel),
is a cell with a column line on its left and right and a row line above and below. No control is placed by the toolbar
spacing rules inside a grid.

**R2. One line per edge.** Every cell edge is drawn once, as one 1-point `grid_line` line shared by the two cells it
separates. The grid's outer edge is the outline: the outline's left and top are the first column line and the first
row line (not a second line beside them). No two grid-line pixels are adjacent across a line's width, and no control
paints a pixel on a line.

**R3. No per-control box at rest.** An icon cell control draws nothing at rest but its glyph, on the grid's field
(or the row tint). No fill, no border, no radius, no gap, no inset.

**R4. Hover and pressed fill the whole interior.** Hover: the cell's whole interior in `hover`. Pressed (held):
the whole interior in `pressed`, glyph not offset. Disabled: no state fill, glyph in `icon_disabled`. The control's hit
area is the interior (23 x 23 at Standard density), so what is filled is what is clickable.

**R5. State is the glyph, or the same fill family as the other cells.** A control whose state is a different glyph
(eye and closed eye, lock and unlock, the three layer modes) has no `selected` fill, ever. A control with a latched
state and one glyph (onion skin) shows it as the whole interior in `pressed` at rest. Hovering a latched cell shows
`hover`; the latched fill returns on exit.

**R6. The active row is one band.** The active layer's row is tinted `grid_cross` across every cell of the row,
icon cells and name cell included, with the same 2-point `accent` bar the current frame's header cell carries, at the
row's left edge (the first cell's left interior edge, x 3 to 5 from the grid's left). The active cel keeps `cel_active`.
The name cell is plain: text, indent and nothing else; it has no fill or bar of its own. Hover over a cell in the
active row shows `hover` (not the tint) for that cell only.

**R7. Header cells are the rows' cells.** The header row uses the same column lines at the same x as the rows below,
the same cell interior, the same glyph centring and the same hover rule. Header icons are drawn in the same palette
slot as the row icons of the same state (enabled `text_primary`, disabled `icon_disabled`). The header's frame-number
cells and icon cells are told apart by their content only.

**R8. One outline around the grid.** One 1-point `grid_line` outline encloses the grid and the `raised` field beside
and below it (as today, ADR-1648 item 12c). Its left and top edges are the grid's first column line and header top line.

**R9. Pt metrics (Standard density, Compact in brackets).** Row height `ROW_H` = `ds.control_slot_h` = 24 (20); header
row 24 (20). Icon column width = `ROW_H` = 24 (20): cells are square. Grid origin `GX0` = `ds.row_inset` = 2 from the
body's left. Column lines at `GX0`, `GX0 + 24`, `GX0 + 48`, `GX0 + 72` (x 2, 26, 50, 74). Name cell from x 74 to
`NAME_COL_W` (208, resizable 160 to 320): 134 wide at the default. Name text starts at the cell's left plus
`ds.content_inset` (`NAME_X` = 82, was 92) and ends `ds.space.xs` before the right line (name width 122 at depth 0,
was 112). Frame columns as now (`column_w` 24, lines at 208, 232, ...). Row lines at `HEADER_Y + ROW_H k`, running from
x 2 across every cell to the grid's right end (the name column included, R2). Glyphs are centred in the interior at
their own size.

**R10. Both themes.** Only existing tokens: `raised`, `grid_line`, `grid_cross`, `cel_active`, `hover`, `pressed`,
`icon_disabled`, `text_primary`, `accent`. No colour is written in the view. Contrast already recorded in `color.md`
4.2 holds; add rows for `hover` and `pressed` on `raised` and on `grid_cross` as tints (dark `hover` on `raised`
about 1.1:1, a surface step like `grid_cross`; the cell is also told by its lines).

**R11. Header options.** The header's name cell (x 74 to 208, one cell, no inner lines) holds the timeline's option
icon cells, left-aligned from its left interior edge: each a 24 x `ROW_H` cell control with R3 to R5 (no frame at rest,
whole-interior hover). They stand in the cell as flat cells without lines between them. The set is a one-way choice
(section 5). A row cell that holds no control (a group row's mode cell) is an empty cell: lines, no glyph, no hover.

**R12. General, not timeline-specific.** The rules apply to any grid row that carries cell controls: the timeline's
layer rows and header, and follow-ups in the layer hierarchy panel rows and the vector shapes list
(`panels/edit-vector.md`, `[eye][lock]` rows), which today use framed buttons beside a list. A grid or list
row that has cells uses cell controls; framed buttons stay for toolbars, bars and forms (rule "Controls in a row").

**Round-9 items not covered by these rules.** The lighter empty area (owner item 3) is the surface outside the outline
of R8: the cells stay `raised` and the area beside and below the grid takes a distinctly lighter grey; it needs a
token step in both themes (light `raised` is already white, so the cells cannot get darker without losing the
light theme's field), which the implementation round fixes together with the ring (choice 7) and records in
`color.md`. It does not interact with R1 to R12.

## 3. Noema std.ui need

The host paints a frame for every button node (`Button`, `IconButton`, `GlyphButton`, `FaceButton`), and no node
reports hover to the program, so a program cannot build a flat cell from existing nodes: `Region` + `Fill` has no
hover or pressed state, and `GlyphButton` always paints `weak_bg_fill` and `bg_stroke`. A general capability is missing.

Proposed Noema change (general, no Eidovra names):

- New node `CellButton(at: At, Rect, Label, Face, enabled: bool, selected: bool, tip: str, help: str)` in
  `std.ui.Node` (`Noema/Lib/Stdlib/Ui.lean`; host: `runtime/noema-host-egui/src/{ui,address,model,script,layoutcheck}.rs`).
  The rectangle is the cell interior. At rest it paints nothing but its face. Hover paints the whole rectangle in
  `Style.cell.hover`; held in `Style.cell.pressed` with no offset; `selected` (latched) in `Style.cell.latched` at
  rest; disabled paints the face in the disabled icon slot and no fill. Keyboard focus paints the style's focus ring
  inside the rectangle. It is a leaf of the layout rule like `FaceButton`: it carries `At`, `Label`, tip and help and
  emits `Click(id)`; `layoutcheck` treats it as a control (undersized and overlap checks), with no minimum size.
- `Style` gains `cell: CellStyle` (`hover`, `pressed`, `latched`: `Color`). Programs that do not draw cells set it
  to their `hover`, `pressed` and `pressed`.
- Face glyph colours come from the existing `icons` palette in the node's state, as for `GlyphButton`.

Everything Eidovra-specific stays in Eidovra: which cells exist, their ids and names (`timeline/layer#<id>/eye`
unchanged), the geometry, and the choice of tokens for `Style.cell`.

One-way surface: the node set. Alternatives are in section 5.

## 4. Spec edits (implementation will make these; criteria are pixel-checkable)

Paths are under `projects/eidovra/spec/`.

**4.1 `frontend/panels/animation-timeline.md`**

- Layout diagram: eye, lock, mode drawn as three columns with shared lines; header options in the name cell.
- Metrics table, rows replaced: "Row controls" (eye, lock, mode cells at x 2, 26, 50, each `ds.control_slot_h` x `ROW_H`,
  no gap, no frame), `NAME_X` (82), `NAME_COL_W` (name cell 74 to 208), "Grid lines" (row and column lines run from x 2
  through every cell of every row; one line per edge; outline edges are the grid's first lines), "Active layer row"
  (R6), "Header name cell" (R11), "Selection colour" (the active row's bar at the row's left edge), "Toolbar groups"
  and "Toolbar, narrow" (the controls moved to the header leave the toolbar; widths recomputed from
  `view.timeline_pitch`).
- Controls table: ids 42040 to 42042, `40000 + 2 r`, `40001 + 2 r`, `41000 + r`, and the moved options become
  `CellButton`s; the `selected` column of eye and lock is false.
- Section 7: items 3 (header), 4 (rows), 5 (lines); the code of `view.timeline_ctl_x`, `view.timeline_eye`,
  `view.timeline_lock`, `view.timeline_mode`, `view.timeline_header`, `view.timeline_lines`, `view.timeline_row`
  (fills now span the whole row), `view.timeline_body` (outline coincides with the grid's first lines).
- Acceptance criteria:
  - AC-UI-2427.1: the mode cell interior is x 51 to 74 (23 wide) by `ROW_H - 1` at each image-layer row (was a
    24 x `ROW_H` button at x 64); group and tilemap rows have an empty cell.
  - AC-UI-2427.4: name width `max(0, 208 - 82 - 4 - panel.indent_w * D)`.
  - AC-UI-400.1 (metric golden): updated for the new `NAME_X` and line set.
  - New REQ-UI-2430 "Row icon cells" with these checks on a golden render of one layer, active, dark and light:
    1. no pixel inside the interiors of the eye, lock and mode cells of an inactive row differs from `raised`
       except glyph pixels (no box);
    2. vertical `grid_line` runs exist at exactly x 2, 26, 50, 74, 208 from y `HEADER_Y` to the last row's bottom, each
       exactly 1 point wide, and horizontal runs at each row edge from x 2, each 1 point high (no doubled line:
       no `grid_line` pixel has a `grid_line` neighbour across the line's width);
    3. the pixel at the outline's top row above each header icon cell is `grid_line`;
    4. hovering the lock cell fills x 27 to 49, y `row + 1` to `row + 23` with `hover` and changes no other pixel
       outside the glyph; pressing fills it `pressed` with the glyph at the same position;
    5. a disabled cell: no state fill on hover; the glyph colour is `icon_disabled`;
    6. the active row: every interior pixel of every cell in the row that is not a glyph, dot, ring, bar or the
       active cel is `grid_cross`; the 2-point `accent` bar at x 3 to 4 spans the row interior height; the name cell has
       no pixel of `accent`;
    7. eye and lock cells have the same pixels in the rest state for `visible` true and false apart from the glyph;
    8. the header icon cells' interior rectangles equal the rows' (same x, width) and the header glyph centre equals
       the cell centre, header and row;
    9. at Compact (`ROW_H` 20) the icon cells are 20 x 20 and the checks hold with 20 for 24;
    10. the same checks hold with the light theme tokens.

**4.2 `frontend/design-system/tokens.md` section 4.1** (rules table): amend "Rows of one list" (a list row's cells,
icon cells included, meet at shared lines); amend "Controls in a row" (it applies to bars, not grid rows); add
"Cell controls" (R3 to R5 and R12) and amend "Bands by surface" (the name column has lines like the others,
reversing ADR-1648 item 9d's name-column clause). Add the Style cell tokens to the style section.

**4.3 `frontend/design-system/chrome.md`** (the sentence "Rows, cells and menu items are not buttons"): add the
cell control state table (rest, hover, pressed, latched, disabled, focus).

**4.4 `frontend/design-system/color.md` 4.2**: rows for `hover` and `pressed` on `raised` and `grid_cross`, both
themes (recorded as tints).

**4.5 `frontend/application-shell/view-models.md`**: the layout rule that reads through `Region` and `Scoped`
(`view.leaves`) lists `CellButton` as a leaf; the element-address sentence needs no change (names are kept).

**4.6 `decisions/ADR-1648.md`**: item 13, the owner decisions of this round (section 5 choices), amending items 9c,
9d and 12b (the bar's place) as stated; `traceability/registry.json` is regenerated, not hand-edited.

**4.7 Noema**: `Ui.lean` node list and prose, host files in section 3, a Noema ADR, and a host test that a
`CellButton` paints no pixel at rest.

## 5. One-way choices for the owner

1. **Lines through the name column.** Today the name column has no row lines (ADR-1648 item 9d).
   - A. Row lines cross every cell, name cell included (R2, R9). Recommended: it is what makes the icon columns and the
     name read as one table; with B the icon columns would have lines and the name would not.
   - B. Lines through the three icon columns only; the name cell stays open to the field.
   - C. No lines in the layer columns at all (icons float on the field, as the owner objected).
2. **Where the active row's accent bar sits.**
   - A. At the row's left edge, over the first cell (R6). Recommended: the name cell stops being special, the whole row
     is one marker, and it matches the current frame's header cell (bar on its edge). The eye glyph must stay at 18
     points or less so the bar does not touch it.
   - B. On the name cell's left edge (today), with the row tint extended under the icon cells.
3. **Header options.** The name cell holds option icon cells, but the toolbar already has Onion skin (42020), Layer
   properties (42043) and Expand or collapse all groups (42044); an id must not appear twice.
   - A. Move those three into the header's name cell; the toolbar keeps playback, frame and layer editing, Loop,
     Zoom, Configure. Recommended: they act on the grid's rows and frames, and it frees toolbar width at 1024 x 640.
   - B. Move only Onion skin (the owner's example).
   - C. Leave the name cell empty (round 8's state).
4. **Hover and pressed colours.** Existing `hover` and `pressed` are a faint step on `raised` (about 1.1:1 dark).
   - A. Use them (one hover everywhere). Recommended for consistency; the cell edges are visible lines.
   - B. A stronger new token pair (`cell_hover`, `cell_pressed`) for grids only.
5. **The Noema node.**
   - A. New `CellButton` node (section 3). Recommended: additive, no change to existing constructors.
   - B. A `frame: bool` field on `FaceButton` and `GlyphButton`: changes every call site of both nodes.
6. **Compact density.** A. Icon columns equal `ROW_H` (20), square cells (R9). Recommended. B. Keep 24-wide icon
   columns at 20-high rows.
7. **Empty ring.** Owner item (2) said fainter or none; this design leaves the ring as round 8 has it and does not
   change it, because the rule set concerns the layer columns. Options: A. Drop it, only cels carry a mark (reverses
   ADR-1648 item 11a); B. keep it, fainter (a 1-point edge in a token already in the ladder between `raised` and `text_disabled`; no new token).
   Recommended: A, since with the lines the cell is visible without it. Needs the owner's word because item 11a was
   itself an owner decision.
