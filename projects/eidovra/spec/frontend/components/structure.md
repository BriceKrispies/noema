# Trees, tables, tabs, splitters and property grid rows

Dimensions are the names of `../design-system/tokens.md` section 5 and the component metrics table
`index.md` section 6.1, and tab and scrollbar appearance is in `chrome.md`. Behaviour here is the
component contract; the commands dispatched belong to their owners and are not defined in this
document. Pointer targets follow `tokens.md` section 5.2 and ADR-0958.

## 1. Common rules

- Row, cell and item selection is session state (`selection.*`, contracts.md section 9.1). It is
  not undoable, and it is not part of content.
- Controls (buttons, fields, toggles, swatches, handles, tabs, splitters) have pointer targets of at
  least 24 pt in both dimensions (`tokens.md` section 5.2). List rows (tree rows, table rows, timeline
  track rows) and timeline cells are the exception classes E1 and E2 of ADR-0958: their pointer target
  is the full row width by the row height of `tokens.md` section 5, or the cell rectangle. Splitters
  and table column boundaries are classes E3 and E4, with their keyboard paths in sections 3.2 and 5.
- A structure (tree, table, tab strip, timeline grid) is a single focus stop. Arrow keys move the
  focus inside it (roving focus), and Tab leaves it.
- Empty states are shown by the owning panel, not by the component, except where section 2.7 or
  3.5 states the text.

## 2. Tree

### ui:control.tree — Tree

### 2.1 Anatomy and dimensions

| Element | Compact | Standard |
|---|---|---|
| Row height | `tree_row_h` (18) | `tree_row_h` (22) |
| Indent per level | `indent` (12) | `indent` (14) |
| Disclosure glyph | 12 px `ui:icon.disclosure_open` (expanded) or `ui:icon.disclosure_closed` (collapsed), in a 12 pt column | same |
| Icon | 16 px icon from the owner (for example `ui:icon.layer.visible`), 4 pt gap after the disclosure column | same |
| Label | `body` | `body` |
| Right-side status | 16 px icons (visibility, lock) at the right edge, 4 pt apart | same |

Row fill: none by default; hover `hover`; selected `selection_bg`. The focused row has the focus
outline of `tokens.md` section 10 drawn outside the row rectangle, the same placement as every other
focused element. Indentation of child rows is `level * indent`; the disclosure column is kept at each
level so labels align per level.

The tree area fill is `sunken` with no border when inside a panel; a 1 pt divider separates it from
the panel title.

### 2.2 Data

The tree receives a flattened list of visible rows, each row: `depth: u16`, `expanded: bool`,
`has_children: bool`, `selected: bool`, `label`, `icon`, and owner-supplied status flags. Flattening is
the owner's job; the component renders the list and reports interaction. Rows with `has_children`
false show no disclosure glyph and reserve its 12 pt column so labels stay aligned.

### 2.3 Selection

| Gesture | Effect |
|---|---|
| Click | select this row only |
| Shift-click | range from anchor row to this row over the visible list |
| Mod-click | toggle this row |
| Click on disclosure glyph | toggle expansion; does not change selection |
| Double-click on label (within `DOUBLE_CLICK_MS`, 400 ms, by `now_ms`) | rename (the owner's rename dispatch, with a text field of `controls.md` section 6) |

Selecting and expanding are session state. A tree whose selection includes a row that becomes hidden
by collapse keeps the selection and shows the hidden count in the owner's status text.

### 2.4 Keyboard

| Key | Effect |
|---|---|
| Up, Down | move focus and selection to previous or next visible row (Shift extends range) |
| Right | expand a collapsed row; on an expanded row, move to its first child |
| Left | collapse an expanded row; on a collapsed or leaf row, move to its parent |
| Home, End | first, last visible row |
| Enter | activate the row (owner's default action, for example select the object in the viewport) |
| F2 | rename |
| Space | toggle selection of the focused row (Mod not required) |
| Letters | type-ahead on labels: next row whose label starts with the typed text, within `TYPEAHEAD_MS` (500 ms) by `now_ms` |
| Escape | clear the range anchor (selection unchanged) |

### 2.5 Drag and drop

- Press and move `REORDER_DRAG_START_PT` (4 pt) starts a drag of the selected rows (or the pressed row
  if not selected).
- A drop indicator is a 1 pt `accent` horizontal line between rows for "before/after", or a 1 pt
  `accent` outline around the target row for "into". The owner decides whether a drop is allowed; a
  disallowed target shows no indicator. Both are accent-role item 7 of `egui-mapping.md` section 4.
- The drag preview is held in `UiState.interaction` (rulings-r1 R11.1; a tree or table row drag is `PanelGesture::RowDrag { table, rows, last, drop }`, view-models.md sections 6 and 6.1). It shows at most
  `DRAG_PREVIEW_MAX_ROWS` (64) row images; further dragged rows show as a count badge (section 12).
- Drop dispatches the owner's move command once on release; Escape cancels with no command.

### 2.6 Accessibility

AccessKit role `Tree` for the container, `TreeItem` per row with `level`, `expanded` (or absent for
leaves), and `selected`. Name of each row is its label.

### 2.7 Empty and error states

No rows: the owner's empty-state text, in `body` `text_secondary`, centred in the tree area. A row
whose owner status is an error shows the 12 px `ui:icon.status.error_12` glyph right of the label.

### 2.8 State table

| State | Row visual |
|---|---|
| Default | no fill |
| Hover | `hover` |
| Pressed | `pressed` (unselected rows only) |
| Selected | `selection_bg` (hover does not change it) |
| Focused | focus outline outside the row |
| Disabled | `text_disabled` label, no fill, no interaction (a tree owner may disable a row; the disclosure still shows) |
| Error | status glyph `ui:icon.status.error_12` after the label, no fill change |
| Mixed | not applicable: a row is one object; selection of several rows is shown by `selection_bg` |

The precedence of fills for rows is the table of `color.md` section 3.1.

## 3. Table

### ui:control.table — Table

### 3.1 Anatomy and dimensions

- Header row: height `table_row_h + 2` (20 Compact, 24 Standard), fill `panel`, label `small`
  `text_secondary`, bottom 1 pt `divider`.
- Body rows: height `table_row_h` (18 or 22), no stripes, 1 pt `divider` between rows.
- Cell padding: `s` (6 pt) left and right (Compact), `m` (8 pt) (Standard).
- Numeric columns: `numeric` or `numeric_small` token, right aligned. Text columns: `body`, left
  aligned.
- Column separators: 1 pt `divider` vertical lines in the header.

### 3.2 Column resizing and sorting

- A resize band is `column_resize_hit_w` (4 pt) wide centred on the column boundary in the header
  (class E4 of ADR-0958). The pointer shows the resize cursor over it.
- Drag changes the width of the **left** column of the boundary. The right neighbour keeps its width.
  The drag holds its preview in `UiState.interaction` (rulings-r1 R11.1; the column resize is `PanelGesture::ColumnResize { table, boundary, start_pt, preview_pt }`, view-models.md sections 6 and 6.1). Release issues no command: it stores the width in `UiTransient.column_widths` (a column width is presentation state).
  The table's total width changes by the same amount; when the total exceeds the container, the table
  scrolls horizontally, and when it is narrower than the container, the space is left empty.
- A column cannot be narrower than `TABLE_MIN_COL_PT` (40 pt). A drag past the minimum stops at 40 pt.
- Keyboard path: with a header focused, Shift+Left and Shift+Right change the left column by
  `COLUMN_KEY_STEP_PT` (8 pt), with the same minimum and neighbour rules as the pointer drag. Each key press writes the stepped width to
  `UiTransient.column_widths` directly; it is not a `PanelGesture` and issues no command (view-models.md section 6.1).
- Clicking a header sorts by that column: first click ascending, second descending, third clears the
  sort (session state). Enter on a focused header performs the same cycle. The sort indicator is
  12 px, placed `xs` (4 pt) after the label: descending is `ui:icon.disclosure_open`; ascending is the
  same mask mirrored about its horizontal axis (`icons.md` section 5.1).
- Sorting in a table of owner data is the owner's sort function; the component does not sort values.

### 3.3 Selection and keyboard

| Gesture or key | Effect |
|---|---|
| Click cell | focus the cell; selects its row |
| Shift-click, Mod-click, Shift+arrows | as the tree row selection of section 2.3 |
| Arrows | move cell focus; Up and Down by row, Left and Right by column |
| Tab | leaves the table (roving rule, section 1); Shift+Tab leaves backwards |
| Enter | edit the cell if editable (text field or numeric field of `controls.md`); on a focused header, cycles the sort |
| Escape | cancel cell edit |
| Ctrl/Mod+A | select all rows |
| Shift+Left, Shift+Right on a focused header | resize the left column (section 3.2) |

### 3.4 Editing

Editable cells use the same control as the property grid of that type (`controls.md` and
`numeric-and-curves.md`). An edit dispatches the owner command for that cell on commit; one command
per commit. Focus loss while editing follows the rule of `controls.md` section 6.

### 3.5 Empty state

No rows: the owner's empty-state text in the body area, with headers still shown.

### 3.6 Accessibility

Role `Table` for the container; `ColumnHeader` per header with the sort state (`sort_direction`);
`Row` per row; `Cell` per cell with the value text as its name.

### 3.7 State table

| State | Visual |
|---|---|
| Default | body row no fill; header `panel` |
| Hover | body row `hover` |
| Pressed | body row `pressed` (unselected) |
| Selected | `selection_bg` for the row |
| Focused | focus outline around the focused cell |
| Disabled | cell text `text_disabled`, no edit, no sort |
| Error | error glyph in the cell, `error` text for that cell's message |
| Mixed | not applicable: a cell is one value; multi-row edits follow `controls.md` section 7 |

## 4. Tabs (component behaviour)

### ui:control.tabs — Tab strip

Visuals are in `chrome.md` section 5. This section covers behaviour.

- Activation: click or Enter or Space on a focused tab makes it active. Left and Right move focus
  between tabs (roving focus) and do not activate; Enter or Space activates. Home and End move focus to
  the first and last tab. In a dock tab group the activation is one `cmd:workspace.select_tab`, and the arrow, Home and End keys move
  only the roving focus (`UiTransient.tab_focus`) and never `TabGroup::active`; `application-shell/docking.md` section 6 states the same rule
  (DEF-UI-R11-543).
- Close: the close glyph closes the tab and dispatches the owner's close command; a middle click on
  the tab does the same. A document with unsaved changes asks for confirmation through the modal
  dialog owned by the shell; the component dispatches only the close request.
- Reorder: press and move `REORDER_DRAG_START_PT` (4 pt) starts a drag of the tab; the tab follows the
  pointer horizontally as a `PanelGesture` value of `UiState.interaction` (`DockDrag` of kind `Tab`, `application-shell/view-models.md` section 6); the drop position is the slot whose centre the tab's
  centre passed. Drop dispatches one reorder command; Escape cancels.
- Overflow: when the tabs exceed the strip width, the overflow button lists the hidden tabs in a
  menu-styled popup (`chrome.md` section 4); choosing one activates it and scrolls it into view.
- Tab labels longer than the maximum width end in an ellipsis; the full name is the tooltip.
- A tab strip with one tab has no overflow button and no reorder drag (section 11).

Accessibility: role `TabList` for the strip, `Tab` per tab with `selected`, and `TabPanel` for the
body. Name is the document or panel name, with " (unsaved)" appended when dirty.

### 4.1 State table

| State | Visual |
|---|---|
| Active | `raised` (document) or `panel` (panel group), accent top edge |
| Inactive | `panel` (document) or `sunken` (panel group), `text_secondary` label |
| Hover (inactive) | `hover`, `text_primary` label |
| Pressed | `pressed` |
| Focused | focus outline around the tab |
| Disabled | `text_disabled` label; the tab can be shown but not activated |
| Error | not applicable: tab state is the document's dirty flag, shown by the unsaved mark |
| Mixed | not applicable: a tab is one document or panel |

## 5. Splitter

### ui:control.splitter — Splitter

- Visual: 1 pt `divider` line at the boundary; on hover and while dragging, a 1 pt `accent` line
  (accent-role item 11).
- Hit band: `splitter_hit_w` (8 pt) wide (vertical split) or high (horizontal split), centred on the
  line. Class E3 of ADR-0958. The keyboard path below is the non-pointer route.
- Drag: moves the boundary with the pointer as `PanelGesture::Splitter` in `UiState.interaction`; one layout command on release
  (rulings-r1 R11.1). The clamp is the one function of `application-shell/docking.md` section 5.2a, written in section 17: for a splitter inside a panel body (a
  split of the panel's own content) both minima `m1` and `m2` are `splitter_min_pane` (96 pt, `tokens.md` section 6) and the gap `sep` is 0, so each side keeps at least 96 pt and a drag that
  would violate the minimum stops at the minimum. A splitter of the dock tree (`DockTree` splits, `PanelGesture::Splitter`) is drawn by the shell with this same control and clamp, but its minima are
  `min_extent` of docking.md section 5.1 (`SIDE_DOCK_MIN_W`, `BOTTOM_DOCK_MIN_H`, summed across same-axis splits) and its gap is `SPLITTER_W`; `splitter_min_pane` does not apply to it (DEF-UI-R11-542).
- Double-click resets the boundary to the default size of the layout's preset.
- Keyboard (focused splitter): Left and Up move the boundary by `SPLITTER_KEY_STEP_PT` (8 pt) towards the
  start; Right and Down move it towards the end; Shift multiplies by 4 (32 pt). Enter resets to default.
  Focus outline per `tokens.md` section 10, outside the hit band.
- Layout changes are `ui` layer state (layout), persisted as preferences by the owner; a drag does
  not dispatch a document command.

Accessibility: role `Splitter` with the current value in pixels and the minimum and maximum.

### 5.1 State table

| State | Visual |
|---|---|
| Default | 1 pt `divider` line |
| Hover | 1 pt `accent` line |
| Pressed or dragging | 1 pt `accent` line; the pane boundary shows the gesture preview |
| Focused | focus outline around the hit band |
| Disabled | not applicable: a locked layout hides its splitters instead of disabling them |
| Error | not applicable: a split has no validation state |
| Mixed | not applicable: a splitter has one boundary |

## 6. Property grid row

### ui:control.property_row — Property row

### 6.1 Anatomy

- Row slot 24 pt high (both densities).
- Label column: width `PROPERTY_LABEL_FRAC` (40 %) of the grid width, minimum `PROPERTY_LABEL_MIN_PT`
  (96 pt). Label text `body`, `text_secondary`, left-aligned with a 6 pt left padding (Compact) or 8 pt
  (Standard), vertically centred.
- Value column: the rest of the width minus a gap of `s` (6 pt); holds one control (`controls.md`,
  `numeric-and-curves.md`) or a read-only text. The gap between the label and the control is `s` (6 pt),
  `tokens.md` section 4.
- A 1 pt `divider` line separates rows when the owner requests separators (groups), per
  `chrome.md` section 7.

### 6.2 Width overflow

When the grid is narrower than the label minimum plus the value control minimum, the label column is
narrowed first, down to `PROPERTY_LABEL_MIN_PT` (96 pt). Below that, the value controls keep their
minimum widths (`TEXT_FIELD_MIN_W_PT` 64, `DROPDOWN_MIN_W_PT` 96) and the grid scrolls horizontally. A
value control is never drawn narrower than its minimum and never clipped without a scroll bar.

### 6.3 Error line

An error is shown below the row. The error line is `ERROR_LINE_H_PT` (16 pt) high, indented to the value
column's left edge, `small` text in `error` with the 12 px `ui:icon.status.error_12` glyph and a 4 pt gap.
The row height grows by 16 pt while the error is shown, and returns to 24 pt when cleared. This is the
property-row rule referenced by `controls.md` section 1.4.

### 6.4 Mixed and disabled

Mixed and disabled rules are those of `controls.md` section 7. A disabled row keeps its label in
`text_disabled` too.

### 6.5 Keyboard

The row is not a focus stop. Tab moves focus to the value control of the next row in order; the label
is not focusable. Shift+Tab moves back. Enter on a focused value control activates its primary action
(for example opens a dropdown); Enter on the label does nothing.

### 6.6 Accessibility

Each row is a `Group` named by the label, containing the value control. The value control's name is
the label text.

### 6.7 State table

| State | Visual |
|---|---|
| Default | label `text_secondary`, value control default |
| Hover | value control hover; the row has no fill |
| Focused | the value control's focus outline |
| Disabled | label and value `text_disabled` |
| Error | error line (6.3), row 40 pt high |
| Mixed | value control shows `—` (`controls.md` section 7); label unchanged |

## 7. Focus and escape rules across structures

- Tab order: the order of appearance of focusable items in the surface; trees, tables and tab strips
  are single stops with internal arrow navigation.
- Escape closes the innermost popup or cancels the innermost active gesture (drag, edit, rename). If
  none is active, Escape does nothing in a structure. It never quits the application or changes
  selection.
- A focus change while editing applies the edit rule of `controls.md` section 6: a valid changed value
  commits, an invalid value is reverted, and the focus change proceeds.

## 8. Requirements

### REQ-UI-210 — Tree behaviour

- **Statement:** Trees follow section 2 for geometry, selection, keyboard and drag.
- **Priority:** must

#### AC-UI-210.1 — Row geometry and indent

- **Criterion:** In Compact, a tree row is 18 pt tall, and at depth 3 the label's left edge is 72 pt from the row content edge (36 indent, 12 disclosure column, 4 gap, 16 icon slot, 4 gap), measured by golden rendering.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [tree("ui:control.tree"), density(Compact()), depth(3)].
do := [render_tree_rows()].
golden := expected_geometry(row_height_pt(18.0), label_left_edge_pt(72.0)).
tolerance := exact.
expect := [row_height_pt == 18.0, label_left_edge_pt_at_depth_3 == 36.0 + 12.0 + 4.0 + 16.0 + 4.0].
```

#### AC-UI-210.2 — Keyboard table

- **Criterion:** For each row of the keyboard table in section 2.4 a ui-interaction test starts from a fixed tree state and asserts the focus and expansion result; zero unexpected changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [keyboard_table("structure.md section 2.4", all_rows), fixed_tree_state()].
do := [for_each_row(key(row_key))].
expect := [focus_and_expansion_after_row == row_focus_and_expansion_effect, row_effect_where_not_focus_or_expansion == row_stated_effect, unexpected_changes == 0].
```

#### AC-UI-210.3 — Range selection over visible rows

- **Criterion:** With a visible list of 12 rows, Shift-click on visible row 2 then on visible row 6 selects exactly visible rows 2, 3, 4, 5 and 6; rows outside the range stay unselected, and rows hidden by a collapsed parent are never selected by a range.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tree("ui:control.tree"), visible_rows(12), collapsed_parent_hides_rows()].
do := [shift_click(visible_row(2)), shift_click(visible_row(6))].
expect := [selected_visible_rows == [2, 3, 4, 5, 6], rows_outside_range_selected == 0, hidden_rows_selected_by_range == 0].
```

#### AC-UI-210.4 — Virtualised rows

- **Criterion:** In a tree of 10 000 visible rows in a viewport of 20 rows, the number of laid-out rows is at most 20 + 2 x `VIRTUAL_OVERSCAN_ROWS` (24) at every scroll position, and the per-frame layout count does not grow with the row count (perf-regression, budget of the PERF frame budget for UI frames, `performance/` REQ owner).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-TREE-10K".
unit := "laid_out_row".
threshold := at_most(24).
expect := [array.all(scroll_positions, P => laid_out_rows(P) =< 24)].
```

#### AC-UI-210.5 — Drag preview cap

- **Criterion:** Dragging 100 selected rows creates at most 64 row images, and the remaining 36 are shown as one count badge reading "100".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tree("ui:control.tree"), selected_rows(100)].
do := [drag_selected_rows()].
expect := [row_images =< 64, rows_in_count_badge == 36, count_badges == 1, count_badge_text == "100"].
```

### REQ-UI-211 — Table behaviour

- **Statement:** Tables follow section 3.
- **Priority:** must

#### AC-UI-211.1 — Minimum column width

- **Criterion:** A drag of a column boundary to the left beyond the minimum stops at 40 pt column width (exact).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [table("ui:control.table"), column_boundary()].
do := [drag_boundary_left(beyond_minimum)].
expect := [column_width == 40].
```

#### AC-UI-211.2 — Sort cycle

- **Criterion:** Three clicks on one header produce ascending, descending, cleared, in that order; a fourth click is ascending again. Enter on the focused header performs the same cycle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [table("ui:control.table"), header(column)].
do := [click(header), click(header), click(header), click(header), focus(header), key("Enter")].
expect := [sort_states_after_clicks == [ascending, descending, cleared, ascending], sort_state_after_enter == descending].
```

#### AC-UI-211.3 — Sort indicator is mirror

- **Criterion:** The ascending indicator pixels equal the descending indicator pixels mirrored about the horizontal axis (`icons.md` section 5.1), verified by golden comparison.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [table("ui:control.table"), sort_indicator(size(12))].
do := [render_indicator(Ascending()), render_indicator(Descending())].
golden := flip_about_horizontal_axis(indicator_pixels(Descending())).
tolerance := exact.
expect := [indicator_pixels(Ascending()) == flip_about_horizontal_axis(indicator_pixels(Descending()))].
```

#### AC-UI-211.4 — Column resize neighbour rule

- **Criterion:** Dragging the boundary between columns A (width 100) and B (width 80) to the right by 30 pt gives A 130 and B 80; the table width grows by 30 pt.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [table("ui:control.table"), column("A", 100), column("B", 80)].
do := [drag_boundary("A", "B", dx(30))].
expect := [column_width("A") == 130, column_width("B") == 80, table_width_change == 30].
```

#### AC-UI-211.5 — Keyboard column resize

- **Criterion:** With a header focused, Shift+Right grows the left column by 8 pt and Shift+Left shrinks it by 8 pt, stopping at `TABLE_MIN_COL_PT` (40 pt), by writing `UiTransient.column_widths` with no `PanelGesture` and no command of any kind.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [table("ui:control.table"), header_focused()].
do := [key("Shift+Right"), key("Shift+Left"), repeat_until_stop(key("Shift+Left"))].
expect := [left_width_after_grow == left_width_start + 8, left_width_after_shrink == left_width_start, left_width_at_stop == 40, writes_to == "UiTransient.column_widths", gestures_created == 0, commands_dispatched == 0].
```

### REQ-UI-212 — Tab strip behaviour

- **Statement:** The tab strip follows section 4.
- **Priority:** must

#### AC-UI-212.1 — Arrows do not activate

- **Criterion:** Right arrow on the first tab moves focus to the second tab and the active tab remains the first until Enter or Space is pressed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tab_strip("ui:control.tabs"), tabs_at_least_two(), first_tab_active()].
do := [key("Right"), observe_active(), key("Enter"), observe_active(), key("Left"), key("Space")].
expect := [focus_after_right == tab(2), active_after_right == tab(1), active_after_enter == tab(2), active_after_space == tab(1)].
```

#### AC-UI-212.2 — Reorder drop position

- **Criterion:** Dragging a tab so that its centre passes the centre of slot 3 of 5 and releasing dispatches exactly one reorder command with target index 3.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tab_strip("ui:control.tabs"), tabs(5)].
do := [drag_tab(any_tab(), until_centre_passes(slot(3))), release()].
expect := [reorder_commands == 1, reorder_target_index == 3].
```

### REQ-UI-213 — Splitter behaviour

- **Statement:** Splitters follow section 5.
- **Priority:** must

#### AC-UI-213.1 — Minimum pane

- **Criterion:** Dragging a splitter inside a panel body (`m1 = m2 = 96`, `sep = 0`) so that one pane would be smaller than 96 pt stops the boundary at exactly 96 pt from that pane's edge. A splitter of the dock tree stops at the `min_extent` of its child (200 pt for a side dock, 120 pt for a bottom dock; docking.md section 5.2a), not at 96 pt.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [splitter("ui:control.splitter", panel_body(m1(96), m2(96), sep(0))), splitter("ui:control.splitter", dock_side()), splitter("ui:control.splitter", dock_bottom())].
do := [drag_splitter(panel_body, past_minimum), drag_splitter(dock_side, past_minimum), drag_splitter(dock_bottom, past_minimum)].
expect := [panel_body_pane_extent == 96, side_dock_stop == 200, bottom_dock_stop == 120].
```

#### AC-UI-213.2 — Keyboard step

- **Criterion:** Right moves the boundary by 8 pt and Shift+Right by 32 pt, each with no document command dispatched.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [splitter("ui:control.splitter")].
do := [key("Right"), key("Shift+Right")].
expect := [boundary_change_on_right == 8, boundary_change_on_shift_right == 32, document_commands == 0].
```

#### AC-UI-213.3 — Container smaller than two minimum panes

- **Criterion:** For a panel-body container of extent 150 pt with `splitter_min_pane` 96 pt and `sep` 0, the boundary is placed at 96 pt from the start (the first pane takes its minimum, `min(m1, avail)` of docking.md section 5.2a) for any requested position, and no panic occurs (unit test over requested values 0, 75, 150 and -10).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, i64, holds(ui.splitter_first_extent(150, P, 96, 96, 0) == 96 and (\+ ui.panics(ui.splitter_first_extent(150, P, 96, 96, 0))))).
evidence := universal.
```

### REQ-UI-214 — Property row

- **Statement:** Property rows follow section 6.
- **Priority:** must

#### AC-UI-214.1 — Label column

- **Criterion:** In a grid 400 pt wide, the label column is 160 pt (40 %), and in a grid 200 pt wide it is 96 pt (minimum).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [property_grid("ui:control.property_row"), widths_pt([400, 200])].
do := [render_property_grid()].
golden := expected_geometry(label_column_pt(width(400), 160.0), label_column_pt(width(200), 96.0)).
tolerance := exact.
expect := [label_column_pt(400) == 160.0, label_column_pt(200) == 96.0].
```

#### AC-UI-214.2 — Error line height

- **Criterion:** A row with an error is 40 pt high (24 + 16), and returns to 24 pt when the error is cleared.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [property_row("ui:control.property_row"), states([with_error, error_cleared])].
do := [render_row()].
golden := expected_geometry(row_height_pt(with_error, 24.0 + 16.0), row_height_pt(error_cleared, 24.0)).
tolerance := exact.
expect := [row_height_pt(with_error) == 40.0, row_height_pt(error_cleared) == 24.0].
```

#### AC-UI-214.3 — Width overflow

- **Criterion:** In a grid 150 pt wide with a text field value control, the label column is 96 pt, the value control is 64 pt wide, and the grid has a horizontal scroll bar (golden-image).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [property_grid("ui:control.property_row"), width_pt(150), value_control(text_field)].
do := [render_property_grid()].
golden := expected_geometry(label_column_pt(96.0), value_control_pt(64.0), horizontal_scroll_bar(true)).
tolerance := exact.
expect := [label_column_pt == 96.0, value_control_pt == 64.0, horizontal_scroll_bar_present == true].
```

### REQ-UI-215 — Focus and escape

- **Statement:** Focus order and Escape behaviour follow section 7.
- **Priority:** must

#### AC-UI-215.1 — Escape with nothing active

- **Criterion:** Escape pressed in a tree with no popup, drag, edit or rename active changes neither selection nor expansion and dispatches no command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tree("ui:control.tree"), no_popup_drag_edit_or_rename_active()].
do := [key("Escape")].
expect := [selection_changed == false, expansion_changed == false, dispatched_commands == 0].
```

#### AC-UI-215.2 — Focus change commits

- **Criterion:** Moving focus with Tab out of a text field that has a changed valid value dispatches one commit command before the focus moves; with an invalid value it dispatches none and reverts the value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_field("ui:control.text_field", changed_valid_value()), text_field("ui:control.text_field", invalid_value())].
do := [edit(first, valid_changed_value), key("Tab"), edit(second, invalid_value), key("Tab")].
expect := [commands_before_focus_move_valid == 1, commands_for_invalid == 0, value_reverted_after_invalid == true].
```

## 9. Invariants

### INV-UI-202 — Selection is not content

- **Statement:** No component in this document writes document content; selection, expansion, sort, column widths and split positions are session or layout state.
- **Verification:** static-analysis

```formal
statement := all(C, ui.structure_component, holds(array.len(ui.document_content_writes(C)) == 0))
    & all(K, ui.structure_state_kind, holds(ui.state_class(K) == Session() or ui.state_class(K) == Layout())).
evidence := [static("components of structure.md sections 2 to 6 for writes to document content"), exhaustive].
```

## 10. Testing requirements

- TEST-UI-021 verifies AC-UI-210.1, AC-UI-211.3, AC-UI-214.1, AC-UI-214.2, AC-UI-214.3 (golden-image).
- TEST-UI-022 verifies AC-UI-210.2, AC-UI-210.3, AC-UI-210.5, AC-UI-211.1, AC-UI-211.2, AC-UI-211.4, AC-UI-211.5, AC-UI-212.1, AC-UI-212.2, AC-UI-213.1, AC-UI-213.2, AC-UI-215.1, AC-UI-215.2 (ui-interaction).
- TEST-UI-023 verifies INV-UI-202 (static-analysis).
- TEST-UI-025 verifies AC-UI-210.4 (perf-regression), AC-UI-213.3 (unit).

### TEST-UI-021 — Structure golden set

- **Verifies:** AC-UI-210.1, AC-UI-211.3, AC-UI-214.1, AC-UI-214.2, AC-UI-214.3
- **Method:** golden-image, both densities.

### TEST-UI-022 — Structure interaction

- **Verifies:** AC-UI-210.2, AC-UI-210.3, AC-UI-210.5, AC-UI-211.1, AC-UI-211.2, AC-UI-211.4, AC-UI-211.5, AC-UI-212.1, AC-UI-212.2, AC-UI-213.1, AC-UI-213.2, AC-UI-215.1, AC-UI-215.2
- **Method:** ui-interaction with scripted pointer and key sequences.

### TEST-UI-023 — Session-only state

- **Verifies:** INV-UI-202
- **Method:** static-analysis.

### TEST-UI-025 — Virtualisation and splitter clamp

- **Verifies:** AC-UI-210.4, AC-UI-213.3
- **Method:** perf-regression for AC-UI-210.4 at the frame budget of the performance owner; unit for AC-UI-213.3.

## 11. Edge cases

- A tree with 10 000 visible rows: rows are virtualised; only rows in view plus the overscan are laid
  out (the list is the owner's flattened array, indexed by visible position).
- A table column width set to less than 40 pt by a preference: clamped to 40 pt on load.
- Dropping a tree row onto itself or a descendant: the owner rejects; no indicator is shown.
- A tab strip with one tab: no overflow button and no reorder drag.
- A splitter in a container narrower than two minimum panes: the first pane takes its minimum, `min(m1, avail)` (section 17; `docking.md` section 5.2a states there is no midpoint rule).

## 12. Resource constraints

Tree and table rows are virtualised; per-frame work is proportional to rows in view plus
`VIRTUAL_OVERSCAN_ROWS`. Drag previews hold at most one row image per dragged row, capped at
`DRAG_PREVIEW_MAX_ROWS` (64) rows (the rest show as a count badge).

## 13. Platform considerations

Pointer, keyboard and resize cursors are the platform's; browser and native behave the same. Context
menu key (Menu or Shift+F10) opens the context menu of the focused row or tab, as in the menu rules
of `chrome.md` section 4.

## 14. Security considerations

Labels are displayed text only. Drag payloads carry object references by id, never serialized
content.

## 15. Interaction behaviour

Sections 2 to 7.

## 16. Error behaviour

Owner-reported errors on a row or cell use the error glyph and error colour (section 2.7); command
errors are shown by the shell's notification surface, not by the structure.

## 17. Mathematical semantics

Tree indent: `x_label = disclosure_col + level * indent`.

Splitter clamp: the one function of `application-shell/docking.md` section 5.2a (DEF-UI-R11-542), total over `start < end` extents, with minima `m1`, `m2` and gap `sep`
(`m1 = m2 = splitter_min_pane` and `sep = 0` inside a panel body; the `min_extent` values and `SPLITTER_W` for the dock tree):

```
avail = max(0, (end - start) - sep)
first = if avail >= m1 + m2:  min(max(b - start, m1), avail - m2)   // clamp, never panics
        else:                 min(m1, avail)                        // container too small: the first pane takes its minimum
boundary = start + first
```

The second case is reached only when the container is smaller than the two minima, which the
shell's window minimum prevents in the normal layout (`tokens.md` section 6); it is the rule of docking.md section 5.2, not a second one.

## 18. Testing requirements

Section 10.

## 19. Edge cases

Section 11.

## 20. Acceptance criteria

The `AC-UI-21x` headings of section 8.
