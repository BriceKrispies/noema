# Timeline layer columns as cells of the grid (WG-7007, round 9)

Status: design, reviewed, not implemented. Nothing in `spec/` has been edited. Owner input: the crop
`owner-crop.jpg` ("the eye, lock and mode buttons look floating") and the round-9 choices on WG-7007 (flat icon cells
sharing the grid lines; a fainter or no empty ring; a lighter empty area; options in the header's name cell).
The illustrative mock-ups are `mock-r9.png` (the designer's, before review) and `mock-r9-reviewed.png` (after review: the
before panel is the real capture, the after panels use the reviewed rules and tokens). They are drawn from the rules
below and are not the source of truth.

Points equal pixels at 1920 x 1080 (scale 1). All measurements are from `current-1920.png`, dark theme, Standard
density, body left edge `Bx` = 374, one sprite, one layer, one frame. Pixel ranges are inclusive. The review's changes
are listed in "Review changes" at the end.

## 1. Diagnosis

The grid (frame cells) and the layer columns are built by two different mechanisms, so they do not share geometry,
lines, fills or states. Every effect the owner sees has one cause in the spec.

| # | What reads as floating | Measured | Rule and code that produce it |
|---|---|---|---|
| 1 | Each control is its own box | box 24 x 24 at x 382, 410, 438 (`Bx + 8, 36, 64`), y 955 to 978 (header) and 979 to 1002 (row); fill (34,37,42) (the `panel` value) on a field of (42,46,53); border (58,64,74) | `animation-timeline.md` Metrics "Row controls": "each a 24 x `ROW_H` icon button"; `view.timeline_eye/lock/mode` and the header's three controls are `FaceButton`s. The host paints every button with a frame: the `FaceButton` arm (`runtime/noema-host-egui/src/ui/controls.rs`, the `None` branch: `painter.rect(.., weak_bg_fill, bg_stroke)`) and the `GlyphButton` arm (`ui.rs`). A disabled one takes the `noninteractive` visuals (the `panel` fill and `control_border`), so it cannot be drawn without a box, and the box is darker than the `raised` field, so it reads as a recessed well |
| 2 | Boxes are not on the grid's lines | gaps of 4 between boxes (x 406-409, 434-437); 5 points of field between the outline (x 376) and the first box (x 382) | `view.timeline_ctl_x(k)` = `ds.content_inset + k (ds.control_slot_h + ds.space.xs)` (pitch 28, rule "Controls in a row" of `tokens.md` 4.1): a toolbar spacing rule applied to a grid column. Frame cells use pitch 24 with a shared line |
| 3 | The boxes' edges are a different weight from the grid | box border (58,64,74), 1.31:1 on the field; box fill 1.13:1; grid lines (150,156,168), 4.94:1 | the button frame is the host's `noninteractive` style; grid lines are `grid_line` (`view.timeline_lines`). Two line systems in 12 points |
| 4 | Doubled lines, and a missing one | at x 376 (bright outline) and x 382 (dim box edge), 6 apart; under the header the dim box bottom (y 978) is 1 point above the bright line (y 979); the last row's bottom edge is the dim box edge (y 1002) with no line at y 1003 from x 376 to 581 | `view.timeline_body` draws the outer `Panel` outline at `Bx + ds.row_inset`. `view.timeline_lines` draws the vertical lines and every horizontal line from `Gx` (x 582) only, plus **one** more line, under the header row, from `Bx + ds.row_inset` to `Gx` (so y 979 is bright from x 376 to x 606, through the name and layer columns, as the spec's item 10b says). The boxes sit beside that line, so the line is doubled by the box edge above it, and the last row has no line below the layer columns at all |
| 5 | The top outline is broken over the header controls | y 955: bright (150,156,168) at x 520, dim (58,64,74) at x 382 to 405, 410 to 433, 438 to 461 | the header boxes are placed at `HEADER_Y`, the outline's own row, and painted after the `Panel`, so their border replaces the outline pixel |
| 6 | The header and the rows do not line up | header boxes carry the outline's row as their top, row boxes hide their top under the line. **The glyph colours do not differ**: the brightest glyph pixel is (119,125,133) in all six cells | all six `FaceButton`s are drawn disabled in this version (WG-7010, `animation-timeline.md` section 7 item 4), so every glyph is the disabled `icon_disabled` slot whatever token the view passes. The designer's claim that header glyphs are bright and row glyphs dim was wrong; the first mock-up drew it wrongly |
| 7 | The name cell is a different object | slate (67,77,95) from x 464 with a 2-point blue bar at x 462-463; the three boxes to its left stay on the plain field | Metrics "Active layer row": the tint starts at `NAME_X - ds.space.xs` (x 88), "never under the row's buttons"; the cross-hair is a block that begins after the controls. The name column has no row lines other than the one under the header (ADR-1648 item 10b) |
| 8 | **Latent**: a toggled eye will look pressed once enabled | `selected` = visible on the eye (`view.timeline_eye`), lock likewise; invisible today only because the buttons are disabled | an enabled, selected `FaceButton` paints `Controls.selected_fill` and `selected_edge` (`controls.rs`, the active-tool accent look), so every visible layer's eye would become an accent-framed button when WG-7010 enables it. The design must prevent that, not inherit it (R5) |
| 9 | The playback head overwrites a grid line | x 582-583 is accent (61,139,217) from y 955 to 1002, and the top line at x 582-583 | the spec's "Playback head" (2 points at the left edge of the current frame's column, from `HEADER_Y` to the last row's bottom). Not a defect, but every line check must allow for it (AC check 2) |

The common cause: the layer columns are three toolbar-style buttons positioned by the toolbar's spacing rules inside
a table whose cells are positioned by its own lines. The fix is not a restyle of the buttons; it is to make the
columns cells of the table, and the control a cell control with no frame of its own.

## 2. Target: rules

These are rules of the design system for any grid, with the timeline as the first user. Terms: a **grid** is a
table drawn with shared 1-point `grid_line` lines; a **cell** is the area between two adjacent column lines and two
adjacent row lines, `pitch` wide and `ROW_H` high including its left and top line; its **interior** is the cell minus
that left and top line (the existing convention: "fills start 1 point in").

R1 to R8 and R10 are general. R9 and R11 are the timeline's instance of them. R12 states how far the rules reach.

**R1. Columns of a row are cells.** Every column of a grid row, whatever it holds (an icon control, a name, a cel),
is a cell with a column line on its left and right and a row line above and below. No control is placed by the toolbar
spacing rules inside a grid.

**R2. One line per edge.** Every cell edge is drawn once, as one 1-point `grid_line` line shared by the two cells it
separates. The grid's outer edge is the outline: the outline's left and top are the first column line and the first
row line (not a second line beside them). No two grid-line pixels are adjacent across a line's width, and no control
paints a pixel on a line. The one allowed overpaint is the playback head's 2 points on the current frame's left line and
top line (finding 9).

**R3. No per-control box at rest.** An icon cell control draws nothing at rest but its glyph, on the grid's field
(or the row tint). No fill, no border, no radius, no gap, no inset.

**R4. Hover and pressed fill the whole interior.** Hover: the cell's whole interior in `cell_hover`. Pressed (held):
the whole interior in `cell_pressed`, glyph not offset, no bevel. Disabled: no state fill at all (no hover, pressed or
latched fill), glyph in `icon_disabled`. The control's rectangle, and so what is filled, is the interior (23 x 23 at
Standard density, 19 x 19 at Compact). The 1-point line between two cells is not part of either (a click exactly on a
line reaches the row's own select action, which is harmless). Touch raises the rectangle only through the hit rule of
`tokens.md` 5.2, see 4.2.

**R5. State is the glyph, or the same fill family as the other cells.** A control whose state is a different glyph
(eye and closed eye, lock and unlock, the three layer modes) is never `selected`: the view passes `selected = false`,
so no latched fill and no accent look can appear (finding 8). A control with a latched state and one glyph (onion skin)
shows it as the whole interior in `cell_pressed` at rest. Priority: held, then latched, then hover. A hovered latched
cell keeps `cell_pressed` (hover must not make a latched cell look less latched; in the dark theme `cell_hover` is
lighter than `raised` but darker than `cell_pressed`).

**R6. The active row is one band.** The active layer's row is tinted `grid_cross` across every cell of the row,
icon cells and name cell included, with the same 2-point `accent` bar the current frame's header cell carries (there
along its top), here at the row's left edge: the first cell's interior, x 3 and 4 from the body's left, over the full
interior height. The active cel keeps `cel_active`. The name cell is plain: text, indent and nothing else; it has no
fill or bar of its own. Hover and focus over a cell in the active row use `cell_hover` and the focus ring for that cell
only; the bar is painted after them, so the first cell's hover fill shows x 5 to 25. Glyphs stay 13 points wide or less
(measured: eye 12, lock 10, mode 12), so neither the bar nor the focus ring touches a glyph.

**R7. Header cells are the rows' cells.** The header row uses the same column lines at the same x as the rows below,
the same cell interior, the same glyph centring and the same hover rule. A header icon is drawn in the same palette
state as a row icon in the same enabled state: today all six are disabled and so identical (finding 6); when WG-7010
enables them, enabled glyphs use the enabled slot in header and rows alike. The header's frame-number cells and icon
cells are told apart by their content only.

**R8. One outline around the grid.** One 1-point `grid_line` outline encloses the grid and the field beside and below
it (as today, ADR-1648 item 12c). Its left and top edges are the grid's first column line and header top line.

**R9. Pt metrics (Standard density, Compact in brackets).** Row height `ROW_H` = `ds.control_slot_h` = 24 (20); header
row 24 (20). Icon column width = `ROW_H` = 24 (20): cells are square. Grid origin `GX0` = `ds.row_inset` = 2 from the
body's left. Column lines at `GX0`, `GX0 + ROW_H`, `+ 2 ROW_H`, `+ 3 ROW_H` (x 2, 26, 50, 74; Compact 2, 22, 42, 62).
Name cell from x 74 (62) to `NAME_COL_W` (208, resizable 160 to 320): 134 wide at the default. Name text starts at the
cell's left plus `ds.content_inset` (`NAME_X` = 82 (70), was 92) and ends `ds.space.xs` before the right line (name width
122 at depth 0 at Standard, was 112). Frame columns as now (`column_w` 24, lines at 208, 232, ...). Row lines at
`HEADER_Y + ROW_H k`, running from x 2 across every cell to the grid's right end (the name column included, R2).
Glyphs are centred in the interior at their own size (the host floors the offset).

**R10. Tokens, both themes.** The rules use the existing `raised`, `grid_line`, `grid_cross`, `cel_active`,
`icon_disabled`, `text_primary`, `accent` and add three tokens, because the existing `hover` and `pressed` are too faint
on `raised` in the dark theme (1.09:1 and 1.19:1) and the lighter empty area has no existing token (section 5, choices 4
and 7). No colour is written in the view. Values and contrast are in section 5. Add the rows to `color.md` 4.2.

**R11. Header options (the timeline's instance).** The header's name cell (x 74 to 208, one cell, no inner lines) holds
the timeline's option icon cells, left-aligned from its left interior edge: each a `ROW_H` x `ROW_H` cell (interior
23 x 23) with R3 to R5 (no frame at rest, whole-interior hover). They stand in the cell as flat cells without lines
between them: three of them occupy 72 of the 134 (86 at the narrowest `NAME_COL_W`, 160) points. The set is a one-way
choice (section 5). A row cell that holds no control (a group row's mode cell) is an empty cell: lines, no glyph,
no hover.

**R12. Reach.** R1 to R8 apply to any grid with shared lines (the timeline's layer rows and header). The layer
hierarchy panel's rows and the vector shapes list (`panels/edit-vector.md`, `[eye][lock]` rows) are **lists without grid
lines** today: giving them cell controls means first giving them cells and lines (R1), which changes their look
beyond the control, so they are follow-ups with their own decision, not covered here. Framed buttons stay for toolbars,
bars and forms (rule "Controls in a row"). A list row that has no lines keeps framed buttons until it adopts R1.

## 3. Noema std.ui need

The host paints a frame for every button node (`Button`, `IconButton`, `GlyphButton`, `FaceButton`), and no node
reports hover to the program, so a program cannot build a flat cell from existing nodes: `Region` + `Fill` has no
hover or pressed state, and `GlyphButton` / `FaceButton` always paint `weak_bg_fill` and `bg_stroke`. A general
capability is missing, and it is a rendering capability (the look of one node), so it belongs in Noema and not in
Eidovra.

Proposed Noema change (general, no Eidovra names), the smallest that closes the gap:

- New node `CellButton(at: At, Rect, Label, Face, enabled: bool, selected: bool, tip: str, help: str)` in
  `std.ui.Node` (`Noema/Lib/Stdlib/Ui.lean`, the constructor schema list at the `c "FaceButton"` line and the node table;
  host: `runtime/noema-host-egui/src/{ui/controls,address,model,script,layoutcheck}.rs`). It has exactly the fields of
  `FaceButton`, so a call site changes only the constructor name and the program keeps one `Face` type for both.
  At rest it paints nothing but its face. It paints the whole rectangle and nothing else: no stroke, radius, expansion,
  bevel or content offset. Hover: `Style.widgets[hovered].weak_bg_fill`. Held or `selected`:
  `Style.widgets[active].weak_bg_fill`. Disabled: no fill, the face in the disabled colours. Keyboard focus: the ring of
  the choice in section 5 (choice 8), drawn inside the rectangle.
- **`Style` does not change.** The designer's `Style.cell` (`hover`, `pressed`, `latched`) is dropped: the three fills
  already exist in `widgets` (a program sets them per theme as it does for every button, and Eidovra maps
  `widgets[hovered]` to `hover`, `widgets[active]` to `pressed`, `egui-mapping.md`). Adding a field to `Style.Mk` would
  change every program, fixture and golden that builds a `Style`. The consequence for Eidovra: `cell_hover` and
  `cell_pressed` (choice 4) become the values of `widgets[hovered|active].weak_bg_fill`, which also changes every other
  button's fill, so they replace `hover` and `pressed` for the whole application, or the program must set them per
  call (not possible). So choice 4 is: change `hover` and `pressed` themselves (all controls), or add per-node colours
  to `CellButton`. Section 5 states both.
- **Not a duplicate.** `GlyphButton` is a framed icon button whose state selects the glyph palette; `FaceButton` is a
  framed button with a face. `CellButton` takes the same `Face` and glyph palette states and drops the frame: the single
  difference is "no frame, fill the rectangle on state". The alternative, a `frame: bool` on `FaceButton` and
  `GlyphButton`, changes every call site of both nodes (choice 6).
- **Addressing, replay, layout check, accessibility.** It carries `At`, so its address, view-dump line and trace are those
  of a `FaceButton` (`timeline/layer#<id>/eye` unchanged), and replay of `Click(id)` is unchanged; the script's `click`,
  `hold` and `expect selected|enabled` verbs resolve it through `layout.place`. `script.rs` dumps it as its own line kind
  and `address.rs` / `model.rs` decode and refuse it as they do `FaceButton` (a name that is not a literal, a duplicate
  address). `layoutcheck` treats it as a control for the overlap and outside-the-window checks and exempts it from the
  undersized check (like `IconButton` and `GlyphButton`, "exactly their rectangle"). It reports `Role::Button` to the
  accessibility tree with the toggle state of `At`'s role.
- **A script verb is missing for the tests.** Hover is reachable in a script only by `hold`, which also presses. A general
  `hover <id>` verb (an `Input::Move` to the node's centre, no press) is needed to check the hover fill, so the Noema
  change includes it. Without it, no hover pixel criterion in section 4 can run.

Everything Eidovra-specific stays in Eidovra: which cells exist, their ids and names, the geometry, the tokens.

One-way surface: the node set. Alternatives are in section 5.

## 4. Spec edits (implementation will make these; criteria are pixel-checkable)

Paths are under `projects/eidovra/spec/`.

**4.1 `frontend/panels/animation-timeline.md`**

- Layout diagram: eye, lock, mode drawn as three columns with shared lines; header options in the name cell.
- Metrics table, rows replaced: "Row controls" (eye, lock, mode cells at x 2, 26, 50, each `ds.control_slot_h` x `ROW_H`,
  no gap, no frame), `NAME_X` (82), `NAME_COL_W` (name cell 74 to 208), "Grid lines" (row and column lines run from x 2
  through every cell of every row; one line per edge; outline edges are the grid's first lines; the name column no longer
  "has no other lines", reversing ADR-1648 item 10b's clause), "Active layer row" (R6), "Header name cell" (R11),
  "Selection colour" (the active row's bar at the row's left edge), "Grid field" (the lighter empty area, choice 7),
  "Empty crossing" (choice 9), "Toolbar groups" and "Toolbar, narrow" (the controls moved to the header leave the
  toolbar; widths recomputed from `view.timeline_pitch`).
- Controls table: ids 42040 to 42042, `40000 + 2 r`, `40001 + 2 r`, `41000 + r`, and the moved options become
  `CellButton`s; the `selected` column of eye and lock is false.
- Section 7: items 3 (header), 4 (rows), 5 (lines); the code of `view.timeline_ctl_x`, `view.timeline_eye`,
  `view.timeline_lock`, `view.timeline_mode`, `view.timeline_header`, `view.timeline_lines` (the lone header line is
  absorbed into the general line set), `view.timeline_row` (fills now span the whole row), `view.timeline_body`
  (outline coincides with the grid's first lines; the field fill).
- Acceptance criteria that change, all of them (the first pass missed the last four):
  - AC-UI-2427.1: each image layer row has one `CellButton` whose rectangle is x 51 to 73 inclusive (x 51, width 23) by
    `ROW_H - 1` at row `y + 1`, in the view dump; group and tilemap rows have an empty cell and no button.
  - AC-UI-2427.2 and .5 (icon per mode code, tooltip): positions only.
  - AC-UI-2427.3 (icon colour token `text_primary`, zero differences): restated for the enabled state; it cannot hold
    while the cell is disabled (WG-7010), which it already could not (the measured glyph is the disabled slot).
  - AC-UI-2427.4: name width `max(0, 208 - 82 - 4 - panel.indent_w * D)`.
  - AC-UI-400.1 (metric golden): updated for the new `NAME_X` and line set.
  - AC-UI-2697.1 (start-up view): the toolbar control count (16 becomes 13 under choice 3A, with 42020, 42043, 42044
    gone from it), the toolbar x of the remaining controls, `header_name_cell_controls` (3 to 3 `CellButton`s of other
    ids), `row_name_fill_x`, `row_name_bar`, `row_icon_x == [2, 26, 50]`, the grid-line extent.
  - AC-UI-2697.2 (grid lines): `horizontal_grid_lines == rows + 2` and `name_column_lines == 1` become lines through
    every column from x 2; `vertical_grid_lines == cols + 1 + 3`.
  - New requirement **REQ-UI-2700** "Row icon cells" (REQ-UI-2430 is the layer list's loading state and is taken) with
    these checks on a golden render of **three layers**: one active, visible and unlocked; one inactive, hidden and
    locked; one group row (its mode cell empty). Dark and light, 1920 x 1080, Standard:
    1. no pixel inside the interiors of the eye, lock and mode cells of the inactive row differs from `raised` except
       glyph pixels (no box);
    2. vertical `grid_line` runs exist at exactly x 2, 26, 50, 74, 208 from y `HEADER_Y` to the last row's bottom, each
       exactly 1 point wide, and horizontal runs at each row edge from x 2, each 1 point high, **except** the
       playback head's 2 points at the current frame's column (x 208 and 209, and the top line there); no
       `grid_line` pixel has a `grid_line` neighbour across the line's width; no vertical `grid_line` run exists between x 3
       and x 25 (the doubled outline) and none between x 27 and 49 other than the glyphs;
    3. the pixel row at the outline's top above each header icon cell is `grid_line`, and the row below the last row is
       `grid_line` across x 2 to 74 (the bottom edge the design adds);
    4. the view dump gives the header icon cells' rectangles and the first row's the same x and width (header x equals
       row x for each of the three columns), the same height `ROW_H - 1` at their own `y + 1`, and no rectangle of an icon
       cell overlaps another (`expect layout` reports zero findings at 1920 x 1080 and at 1024 x 640);
    5. the glyph's bounding box centre is within 1 point of the interior centre in header and row, and the header
       and row glyph of the same icon have the same offset from their cell's interior origin;
    6. the active row: every interior pixel of every cell in the row that is not a glyph, name text, dot, ring, bar or
       the active cel is `grid_cross`; the 2-point `accent` bar at x 3 to 4 spans the row interior height; the name cell has
       no pixel of `accent`;
    7. eye and lock cells have the same pixels in the rest state for `visible` true and false apart from the glyph (and
       no pixel of `selected_fill` or `selected_edge` appears in either state, enabled or not);
    8. the empty area (x 607 and right of the grid, and below the last row, inside the outline) is `grid_field` in every
       pixel that is not text or a line, and its colour differs from the cells' `raised` by the contrast of section 5;
    9. at Compact (`ROW_H` 20) the icon cells are 20 x 20 and the checks hold with 20 for 24 and the Compact column
       lines;
    10. the same checks hold with the light theme tokens;
    11. at 1024 x 640 the header name cell holds its option cells (ids present in the view dump), none clipped, and the
       toolbar holds no node with an id of a moved option.
  - Checks that need an **enabled** cell run on a Noema host test, not on the Eidovra golden, because the eye, lock and
    mode cells are disabled in this version and a disabled cell has no hover (the same cells give no state change in the
    golden). In the Noema host test (`hover <id>` and `hold <id>` verbs, one `CellButton` in a 24 x 24 tile):
    - hovering fills exactly x 1 to 23, y 1 to 23 of the tile (the rectangle's every pixel, to its edges) with the
      hover fill and changes no pixel outside the rectangle or inside the glyph;
    - holding fills the same rectangle with the pressed fill and the glyph is at the same pixel position as at rest;
    - `selected` fills it with the pressed fill at rest, and a hovered selected cell keeps the pressed fill;
    - disabled: no fill on hover or hold, glyph in the disabled palette; at rest no pixel inside the rectangle differs from
      the surface behind it except glyph pixels;
    - keyboard focus draws the ring inset 2 inside the rectangle (choice 8), on all four sides, and nothing outside it.
  - The Eidovra golden adds the enabled-state variant once WG-7010 lands (a task to be linked then; until then the
    pixel checks of hover in Eidovra are not claimed).

**4.2 `frontend/design-system/tokens.md`**

- Section 4.1 rules table: amend "Rows of one list" (a list row's cells, icon cells included, meet at shared lines);
  amend "Controls in a row" (it applies to bars, not grid rows); add "Cell controls" (R3 to R5 and R12); amend "Bands by
  surface" (the name column has lines like the others, reversing ADR-1648 item 10b's clause).
- Section 5.2 hit rectangles: add the row "Grid cell control": the cell's interior (23 x 23 at Standard, 19 x 19 at
  Compact), class E2 with the timeline cell, so `AC-DS-006.1`'s catalogue check lists it under E2. Without this the
  design shrinks a 24 x 24 target to 23 x 23 (Standard) and 19 x 19 (Compact) against REQ-DS-006. (The previous button
  was already 24 x `ROW_H`, 24 x 20 at Compact; the new cell is 1 point and, at Compact, 5 points smaller in each
  direction.)
- Section 10: the focus indicator is "the only focus indicator in the application" and its inner edge is 1 point
  **outside** the control's rectangle (ADR-0959). On a cell with no gap that ring lands on the grid line and in the
  neighbouring cell. Add the cell rule of choice 8 as an amendment of that single definition.

**4.3 `frontend/design-system/chrome.md`** (the sentence "Rows, cells and menu items are not buttons"): add the
cell control state table (rest, hover, pressed, latched, disabled, focus).

**4.4 `frontend/design-system/color.md`** section 3 table (new tokens `cell_hover`, `cell_pressed`, `grid_field`, both
themes), section 4.2 (their ratios, section 5 below), and the `grid_line` row: its "at least 3:1 on `hover` and
`selection_bg`" clause gains `cell_hover` and `grid_field` (3.85:1 dark on `cell_hover`, 3.97:1 on `grid_field`).

**4.5 `frontend/application-shell/view-models.md`**: the layout rule that reads through `Region` and `Scoped`
(`view.leaves`) lists `CellButton` as a leaf; the element-address sentence needs no change (names are kept).

**4.6 `decisions/ADR-1648.md`**: item 13, the owner decisions of this round (section 5 choices), amending items 9c, 10b,
11a, 11b and 12b (the bar's place) as stated; `traceability/registry.json` is regenerated, not hand-edited.

**4.7 Noema**: `Ui.lean` node table, prose and constructor schema, the host files in section 3, the `hover` script verb,
`docs/design/ui-elements.md` (the element list), a Noema ADR, and the host tests of 4.1.

## 5. One-way choices for the owner

Each choice states what it reverses. The list below it is not a set of choices: they are decisions the owner already made on
WG-7007 that this design keeps.

**Kept (no choice needed):** round 8's active cel with the lighter `cel_active` fill and its dot (R6); the muted
`grid_cross` cross-hair (R6, the whole row, as ADR-1648 item 12b already says); one outer outline (R8); one selection
family, a neutral fill and a 2-point accent bar; a header in the rows' tone (R7); the toolbar as three groups (changed
only by choice 3).

1. **Lines through the name column.** Reverses ADR-1648 item 10b: "the name column has no other lines" (round 8's header
   line decision).
   - A. Row lines cross every cell, name cell included (R2, R9). Recommended: it is what makes the icon columns and the
     name read as one table; with B the icon columns would have lines and the name would not.
   - B. Lines through the three icon columns only; the name cell stays open to the field.
   - C. No lines in the layer columns at all (icons float on the field, as the owner objected).
2. **Where the active row's accent bar sits.** Reverses ADR-1648 item 12b's "the active name cell ... a 2-point `accent`
   bar (the name cell's left edge)".
   - A. At the row's left edge, over the first cell (R6). Recommended: the name cell stops being special, the whole row
     is one marker, and it matches the current frame's header cell (bar on its edge). Caveat: the playback head is also a
     2-point accent bar at a column's left edge, so the two vertical-left accent bars look alike; the row bar is
     horizontal-row-bound, 23 high, the head spans the whole grid.
   - B. On the name cell's left edge (today), with the row tint extended under the icon cells.
3. **Header options.** Reverses ADR-1648 item 9c / 8b (Layer properties and Expand or collapse all groups moved from the
   header name cell into the toolbar, "empties the name cell"). The owner's round-9 item 4 asked for options in the name
   cell, so this is the owner reopening it, with a catch: the toolbar already has Onion skin (42020), Layer properties
   (42043) and Expand or collapse all groups (42044); an id must not appear twice.
   - A. Move those three into the header's name cell; the toolbar keeps playback, frame and layer editing, Loop,
     Zoom, Configure. Recommended: they act on the grid's rows and frames, and it frees toolbar width at 1024 x 640.
   - B. Move only Onion skin (the owner's example).
   - C. Leave the name cell empty (round 8's state).
4. **Hover and pressed colours.** The existing `hover` and `pressed` on `raised`: dark 1.09:1 and 1.19:1, light 1.25:1
   and 1.39:1. A flat cell has no border to carry a 1.09:1 hover, and the glyph's own hover palette changes only slots 2
   to 4 by 14% and leaves the outline slot unchanged (`icons.md` 7.1), so in the dark theme the cell would show **no
   visible hover** except in the active row (where `hover` is darker than `grid_cross`, 1.47:1). About 1.1:1 is not
   acceptable for a control with no frame.
   - A. Use `hover` and `pressed` unchanged. Not recommended (dark hover is invisible on inactive rows).
   - B. Change the application's `hover` and `pressed` in the dark theme to the values below (every button, row and
     tab that uses them changes; light values stay). Needed because the `CellButton` takes `widgets[hovered|active]`
     (section 3).
   - C. Add per-node colours to `CellButton` instead (the program passes the two fills): no application-wide change, but
     a wider node and two more fields on every call.
   - Recommended: **B with these values.** Dark `cell_hover` / `hover` #383F4A (1.28:1 on `raised`, 1.25:1 against
     `grid_cross`), `pressed` #3F4655 (1.44:1 on `raised`, 1.11:1 against `grid_cross`, `text_primary` 7.7:1 on it). Light
     unchanged: `hover` #E2E6EC (1.25:1), `pressed` #D6DBE3 (1.39:1; 1.24:1 against `grid_cross`). Note: dark pressed
     against the active row's `grid_cross` is 1.11:1, so a held cell in the active row barely changes; accepted because the
     held state is short and the glyph does not move. (Only the cell uses the new names `cell_hover` and `cell_pressed`
     if C is chosen.)
5. **The Noema node.**
   - A. New `CellButton` node (section 3), no `Style` change. Recommended: additive, no change to existing constructors
     or to `Style.Mk`.
   - B. A `frame: bool` field on `FaceButton` and `GlyphButton`: changes every call site of both nodes.
6. **Compact density.** A. Icon columns equal `ROW_H` (20), square cells (R9). Recommended. B. Keep 24-wide icon
   columns at 20-high rows. Either way the hit rectangle falls below REQ-DS-006's 24 x 24 at Compact unless 4.2's
   "Grid cell control" class E2 row is accepted (an owner-level spec change, because REQ-DS-006 is a "must").
7. **The lighter empty area (round-9 item 3).** Reverses ADR-1648 item 11b ("the body beside and below the grid is the
   grid's flat field ... so the grid does not read as a dark island") and so reopens the round-8 decision. The
   area outside the cells (right of the last frame, below the last row, the header row's right part, inside the outline)
   takes a new token `grid_field`; the cells stay `raised`.
   - A. New token `grid_field`: dark #373D47 (1.25:1 on `raised`, 1.28:1 against `grid_cross`; `text_secondary` hint
     text 4.62:1; `grid_line` 3.97:1; the hover value above is nearly the same grey, so the empty area and a hovered cell
     read alike, told only by the lines); light #EDEFF3 (1.15:1 on `raised`, 1.35:1 against `grid_cross`; hint text 7.06:1;
     `grid_line` 4.73:1). **The light value is darker than the cells, not lighter**: light `raised` is white, so a
     lighter surround is impossible. The relation "empty area set apart from the cells" holds in both themes; "lighter"
     holds only in dark.
   - B. Light theme: the cells become `panel` #F5F6F8 and the empty area `raised` white (lighter in both themes; dark
     would then be cells `panel` #22252A, area `raised` #2A2E35, which is only 1.13:1, so "distinctly" fails in dark).
   - C. Do not change (round 8's flat field).
   - Recommended: A. The dark upper limit is set by the hint text's 4.5:1 on `text_secondary` (#383E48 is the
     limit).
8. **Keyboard focus ring on a cell.** ADR-0959's single definition puts the 1-point `focus_ring` outline 1 to 2 points
   *outside* the control's rectangle. A cell with no gap would paint over the grid lines and its neighbours. The design
   draws it inside; its colour is the question: `focus_ring` is `accent`, which is 2.39:1 on the dark active row's
   `grid_cross` (3.18:1 light) and the same blue as the row's own bar.
   - A. 1-point `focus_ring` ring inset 2 inside the interior (clears the 2-point bar). 2.39:1 on the dark active row,
     below the 3:1 of a focus indicator there.
   - B. 1-point `text_primary` ring inset 2: 7.7:1 or more on every cell fill; a second focus colour inside grids.
   - C. Draw the ring outside, over the lines (the existing rule): no new rule, but it overpaints lines and
     neighbours, and in the active row coincides with the bar.
   - Recommended: B, with the cell rule recorded in `tokens.md` section 10.
9. **Empty crossing ring (round-9 item 2).** Reverses ADR-1648 item 11a ("an empty crossing is a faint hollow ring"). The
   owner already asked for "much fainter or dropped", so the design must propose a value, not defer. Measurement note:
   the capture has one frame, one layer and an active cel, so it has no empty crossing to measure; the spec's ring is
   `text_disabled` at 2.35:1 dark (2.61:1 light), which is the contrast that was called faint.
   - A. Drop the inactive ring: only cels carry a mark; the cells are visible through the lines. The **active** empty
     cell keeps its `cel_active` fill and its `text_primary` ring (item 12a), so it is not read as unselectable.
     Recommended.
   - B. Keep it fainter: a 1-point edge in `pressed` (dark 1.19:1, light 1.39:1 on `raised`), an existing token, between
     `raised` and `text_disabled`.
   - C. Leave it as round 8 has it (2.35:1). Not recommended: it is what the owner reopened.
10. **Hit area and the line.** The interior is the hit area (R4), 1 point inside each line. A press exactly on a line
    selects the layer instead of toggling. A. Accept (recommended; the alternative of a 24 x 24 hit tile that overlaps
    the line pixels makes neighbouring hit rectangles share pixels). B. Make the hit rectangle the pitch tile, with the
    paint inset 1 on the left and top (a `CellButton` that insets its fill by its own hit rectangle's left and top line is a
    timeline-specific rule and is not recommended).

## Review changes

What was wrong in the first version, and what changed:

1. Finding 4 said every horizontal line starts at `Gx` so none runs through the layer columns. False: `view.timeline_lines`
   also draws the line under the header from `ds.row_inset` to `Gx`, and the capture shows y 979 bright from x 376 to 606.
   The real defects are the doubled line above it and the missing bottom edge of the last row (y 1003 is field from x 376 to
   581). Rewrote finding 4 and the name-column clause of choice 1 (the reversed decision is ADR-1648 item 10b, not 9d).
2. Finding 6 said header glyphs are bright (`text_primary`) and row glyphs dim. False: all six are disabled (WG-7010) and
   the brightest glyph pixel is (119,125,133) in all six. The first mock-up drew the difference. Rewrote finding 6 and R7
   (same state, same slot), and redrew the mock-up without it.
3. Finding 3's border ratio 1.4:1 was 1.31:1 (box fill 1.13:1 added). Finding 1's code citation was wrong for
   `FaceButton`: its arm is in `ui/controls.rs`, only `GlyphButton` is in `ui.rs`.
4. Finding 8 ("a toggled eye looks pressed") named the wrong host look. An enabled selected `FaceButton` paints
   `selected_fill` and `selected_edge` (the accent), not the `open` widget look; it is invisible today only because the
   cells are disabled. Reworded as a latent defect; R5 now forbids `selected` on glyph-state controls and check 7 tests for
   `selected_fill` pixels.
5. Added finding 9: the playback head (2 points, accent) overwrites the current frame's left line and the top line, so the
   designer's check 2 (a `grid_line` run at x 208) failed on the very golden it names. Check 2 and R2 state the exception.
6. AC-UI-2427.1 read "interior x 51 to 74 (23 wide)": x 74 is the line, the interior is x 51 to 73. Fixed. The criteria
   list missed AC-UI-2427.2, .3 and .5 and AC-UI-2697.1 and .2 (control count 16, `row_icon_x == [8, 36, 64]`,
   `name_column_lines == 1`), which the change breaks. Added.
7. The new requirement was numbered REQ-UI-2430, which is the layer list's loading state; renumbered to REQ-UI-2700.
8. The designer's checks could not fail as written: check 1 needs an inactive row but the golden had "one layer,
   active"; check 7 needs both visible states; checks 4 and 5 need an enabled cell, but every cell is disabled
   and a disabled cell has no hover; and a hover cannot be produced by the input script (only `hold`, which presses). The
   golden is now three layers; the enabled-state pixel checks moved to a Noema host test with a new `hover <id>` verb. Added
   checks that were missing: header x equals row x in the view dump, the outline is not doubled (no vertical run
   between x 3 and 25), the bottom edge, the empty area colour, glyph centring, layout check at two sizes, 1024 x 640, focus.
9. R6's bar was "x 3 to 5" in the rule and "x 3 to 4" in the check; now x 3 to 4 (5 is the first fill pixel) and the
   hover fill is specified under the bar.
10. The Noema design added a `Style.cell` field, which changes `Style.Mk` for every program and golden. Dropped: hover,
    pressed and latched already exist in `Style.widgets`. `CellButton` keeps the `FaceButton` fields exactly so it duplicates
    none of its data, and the `hover` script verb was added (it was missing). Alternative B of the Noema choice kept.
11. The focus ring was specified "inside the rectangle" with no check and in conflict with the application's single focus
    definition (ring outside) and with the 2-point bar (same blue, 2.39:1 on `grid_cross` in dark). Now choice 8, with a
    check.
12. R10 said "only existing tokens" and hover 1.1:1 "acceptable because the cell edges are lines". Not acceptable: a
    frameless cell with a 1.09:1 hover shows no hover. Replaced by choice 4 with concrete values, and R5's latched-then-hover
    order (hover would otherwise lower a latched fill in dark).
13. "Lighter empty area" was left open. Added R10 and choice 7 with values for both themes, including the fact that
    light cannot be lighter than white, and the reversal of item 11b. The empty-ring item was deferred ("does not change
    it"); now choice 9 with values, and the active empty cell's ring is kept.
14. REQ-DS-006's 24 x 24 hit minimum: the interior is 23 x 23 (19 x 19 at Compact, where the button was 24 x 20). Added
    the tokens 5.2 row and choice 6's caveat. Hit area versus line: choice 10.
15. R12 claimed the rules reach the layer hierarchy panel and the vector shapes list. Those are lists without lines, so
    R1 would change them beyond a control; reworded as follow-ups. R9 and R11 are marked as the timeline's instance, R1 to
    R8 as general.
16. Choices 1 to 3 now name the owner decision each reverses (10b, 12b, 8b/9c), choices 7 and 9 reverse 11b and 11a.
    A list of decisions kept unchanged was added.
