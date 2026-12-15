# Animation timeline (sprite timeline)

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-400 to REQ-UI-404. Interaction-to-command rules are
PXL's (`editor/pixel/timeline/behaviour.md`); this file defines the panel's geometry, rows, cells, playback
head and onion range, in points (ADR-0965). The clip editor (ANI keys and channels) is in `animation-curves.md`.

## ui:panel.timeline — Animation timeline

The frame grid of the active sprite and the layer list of the pixel editor (ADR-1648): frames as columns, layers as
rows in the display order of `qry:layer.tree`, each row carrying the layer's eye, lock, mode and name as the first cells of the row, beside its cels (ADR-1648 item 13),
image cels at their (layer, frame) crossings, tags as a band above the frames, the onion range as a tinted band, and
the playback head as a vertical line. The timeline is where layers are listed, shown, hidden, locked, created, grouped,
duplicated and deleted in the pixel editor, as in classic editing; opacity and blend are edited in the Layer sheet of
`ui:panel.properties` and in the Layer Properties dialog (Shift+P, `ui:control.layer.properties`, below). The layer
hierarchy panel (`ui:panel.layer_hierarchy`) is a separate registry row that no preset with a timeline docks; the
material-lighting workspace opens it on demand. Playback and onion skin state are session state (ADR-0466).

### Layout (points, Standard density, default zoom step 24 points per frame column)

The body has no title row: the tab names the panel (`Timeline`, a film-strip icon) and the document tab names the sprite.

```
 body y
  0  +-[|<][<|][ > ][|>][>|] | [+fr][+ly][+grp][dup][del] | [Loop: off v][24 px v][gear]  Frame 3 of 8 · 100 ms  +
 32  |                       (tag band, 20, only when the sprite has tags)   |walk ............|                              |
     +----+----+----+------------------+---+---+---+---+---+---+---+---+                                                    |
     |[eye]|[lk]|[md]|[onion][prop][grp]| 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |  <- header row, 24: the same cells as the rows, rows' tone |
 56  +----+----+----+------------------+---+---+---+---+---+---+---+---+                                                    |
     |[eye]|[lk]|[md]| Outline          | o | o |[o]|   | o | o | o | o |  <- layer row, 24; [o] the active cel, a lighter fill     |
     +----+----+----+------------------+---+---+---+---+---+---+---+---+                                                    |
     |[eye]|[lk]|[md]| Shading          |   | o | o | o |   |   |   |   |                                                           |
     +----+----+----+------------------+---+---+---+---+---+---+---+---+                                                    |
     |[eye]|[lk]|    | v Body           |   |   |   |   |   |   |   |   |  <- a group row: disclosure, an empty mode cell           |
     +----+----+----+------------------+---+---+---+---+---+---+---+---+                                                    |
     |  x 2   26   50   74              208                                                                                    |
     +---------------------------------------------------------------------------------------------------------------------+
```

`o` is a cel (a filled dot); an empty crossing shows nothing, and only the active empty cell shows its ring (ADR-1648 item 13h). The eye, lock and mode columns are cells of the grid like the frame cells: one set of 1-point lines through every cell, no box round a control (rule "Cell controls", `design-system/tokens.md` section 4.1; `chrome.md` section 2.2). The grid ends at the last frame, as classic editing's does
(ADR-1648 item 9a): there are no empty frame columns, and the body right of the last frame and below the last row is the `grid_field`, a grey set apart from the cells' `raised` (rule "Cell grid width", `design-system/tokens.md` section 4.1; ADR-1648 item 13g). There is no footer: the frame readout and the selection counts
stand in the toolbar, after its last group.

### Metrics (points, from the body's top-left corner)

The geometry is the spacing system's (`design-system/tokens.md` section 4.1, ADR-1647): every inset and gap below is a
token, and the view definitions of section 7 read the tokens, not these numbers.

| Element | Value |
|---|---|
| Toolbar | y 0 to 32 (`view.toolbar_h` = `ds.control_slot_h + 2 ds.bar_pad_y`), its controls 24 points high at y 4; no fill and no edge line: the toolbar stands on the body's `panel`, told from the tab strip (`sunken`) above and the grid table (`raised`) below by surface colour, not by a line (rule "Bands by surface", `design-system/tokens.md` section 4.1; ADR-1648 item 9d) |
| Toolbar groups | three groups, left-aligned and tight: playback (First, Previous, Play, Next, Last) from x 8; frame and layer editing (New frame, New layer, New group, Duplicate, Delete) from x 160; view options (Loop drop-down 80 wide, Zoom drop-down 72 wide, Configure) from x 312; controls `ds.space.xs` apart (28 per button); groups `ds.group_gap` apart with `view.bar_rule` at the centre of each gap (x 152 and 304); the view group is 184 wide and ends at x 496. Onion skin, Layer properties and Expand or collapse all groups are not toolbar controls: they are cell controls of the header's name cell (row "Header name cell"; ADR-1648 items 9c and 13c) |
| Toolbar readout | the frame readout, left-aligned `ds.group_gap` after the view group (x 512) and clipped at the right content line (`body width − 8`); drawn only while all three groups are drawn and 64 points are free for it. Nothing is aligned to the right edge but the overflow menu |
| Toolbar, narrow | the toolbar overflow rule (`design-system/tokens.md` section 4.1): New frame and New layer are essential and always drawn; the other controls leave one at a time from the end of the toolbar's order (Configure, Zoom, Loop, then Delete, Duplicate, New group, then the playback buttons from Last), the rest close up, and the overflow button (a 24 x 24 button face with the double chevron `ui:glyph.toolbar_more`, ADR-1648 item 11d) stands `ds.space.xs` after the last drawn control; its drop-down lists the controls that left, in order, each with its icon, name and enabled state, and a choice presses that control; it is enabled only while one of those controls is, so it is drawn like the disabled controls it stands for and is never the one bright control of a dim row (ADR-1648 item 12d); the cut is `view.timeline_bar_cut` of the body's width |
| Tag band | `TAG_H` = 20 at y 32 when the sprite has at least one tag; 0 (not drawn) when it has none |
| Header row | `ROW_H` high at `HEADER_Y` = `32 + TAG_H` |
| `GRID_TOP_Y` | `HEADER_Y + ROW_H` (56 with no tags): the top of the first layer row |
| `ROW_H` | `timeline_row_h`: 24 at Standard density, 20 at Compact (`design-system/tokens.md` section 5); the view reads `ds.control_slot_h`, which has those values |
| Row cells | the grid's first three columns, the layer's eye, lock and mode: column lines at `GX0` = `ds.row_inset` (x 2) and then `ROW_H` apart (x 26, 50, 74; Compact 2, 22, 42, 62; `view.timeline_ctl_x(k)`), cells square (`ROW_H` wide), each holding one `CellButton` over the cell's interior: x 3, 27 and 51, width and height `ROW_H − 1` (23 x 23 at Standard, 19 x 19 at Compact), at the row's `y + 1`; no frame, no gap, no inset (`chrome.md` section 2.2). A row with no mode (a group or tilemap row) has an empty cell: lines, no glyph, no hover |
| `NAME_X` | 82 (`ds.row_inset + 3 ds.control_slot_h + ds.content_inset`; Compact 70): the name starts here, `ds.content_inset` after the name cell's left line (x 74), indented `INDENT_W` per level |
| `NAME_COL_W` | 208 (`view.timeline_head_w`): the name column, x 0 to 208, the name cell from x 74 (`GX0 + 3 ROW_H`) to 208 (134 wide); the name ends `ds.space.xs` before it (122 points at depth 0); resizable 160 to 320, the name cell takes the change |
| `GRID_ORIGIN_X` | 0: x of the first frame column, relative to `NAME_COL_W` |
| Frame column width `column_w` | zoom steps 8, 12, 16, 24 (default), 36, 48 |
| Grid columns | `view.timeline_cols`: the frames, as many as end on or before the right content line (`body width − 8`); the grid ends at the last of them, and no empty frame column is drawn after it (ADR-1648 item 9a, reversing item 8a) |
| Layer row | row `r` spans y `GRID_TOP_Y + ROW_H r` to `GRID_TOP_Y + ROW_H (r + 1)`; the row's fill spans x `ds.row_inset` to the grid's right end |
| Cell | column `c` spans x `NAME_COL_W + column_w c` to `NAME_COL_W + column_w (c + 1)`, `column_w` by `ROW_H`; a cel's region is the whole cell, and its fills start 1 point in (inside the grid line), `column_w − 1` by `ROW_H − 1` |
| Grid field | two surfaces under the lines: the cells (the header row and the layer rows, x 2 to the grid's right end, from `HEADER_Y` to the last row's bottom, `view.timeline_cells`) are `raised`, and the rest of the body below the toolbar (x 0 to the body's width, from y 32 to the body's bottom: the space right of the last frame, below the last row and the header row's right part) is the token `grid_field` (dark `#373D47`, 1.25:1 lighter than `raised`; light `#EDEFF3`, darker than the white cells, 1.15:1), so the cells read as a table on a field and the grid is not a dark island; the toolbar stands on `panel` above it (a change of surface, rule "Bands by surface"); the header is in the rows' tone, set apart by the grid line under it and by its frame numbers (ADR-1648 item 13g, reversing item 11b) |
| Grid lines | 1 point of `grid_line` (`color.md` section 2: at least 4.5:1 on `raised`, 3:1 on `hover`, `selection_bg` and `grid_field`), one line per cell edge, shared by the two cells it separates (`view.timeline_lines`): the vertical lines at x 2, 26, 50 and 74 (`view.timeline_ctl_x(0)` to `(3)`) and at each frame column edge from `NAME_COL_W`, from `HEADER_Y` to the bottom of the last row; the horizontal lines at each row edge, the header's top edge and the last row's bottom edge included, from x 2 across every cell, the three icon cells and the name cell included, to the grid's right end. The outline of the grid is these lines (section 7 item 5): its left and top edges are the first column line and the header's top line, not a second line beside them; no control paints a pixel on a line (ADR-1648 item 13a, reversing the clause of item 10b that the name column has none) |
| Cel | a filled dot of 12 points (`view.timeline_dot_d`, `text_primary`, radius 6) centred in the cell: `(column_w − 12) / 2` across, `(ROW_H − 12) / 2` down (6 and 6 in a 24-point cell) |
| Empty crossing | nothing: an inactive crossing without a cel shows the cell and its lines only, so only cels carry a mark; the active empty cell keeps its `cel_active` fill and its `text_primary` ring (`view.timeline_ring_d` 12 points, radius 6, a 1-point edge, 4.23:1 dark and 6.94:1 light), so it is never read as unselectable (ADR-1648 item 13h, reversing item 11a) |
| Active cel | the cell of the active layer at the current frame, or the cel that is the primary selected item: the whole cell inside its grid lines filled `cel_active` (`view.timeline_active_fill`), lighter than the cross-hair it stands in (1.64:1 dark, 1.57:1 light, on `grid_cross`; 2.62:1 and 2.43:1 on `raised`), with its dot over it, or, where it has no cel, its ring in `text_primary` (4.23:1 dark, 6.94:1 light); no outline. The states of a crossing are distinct: empty (bare cell), a cel (a filled dot), the active cell (a lighter fill, with its dot or a bright ring), so the active cell is never read as an empty one (classic editing; ADR-1648 item 12a, replacing the outline of items 9b and 11a) |
| Current frame | its header cell filled `grid_cross` with a 2-point `accent` bar along its top (`view.timeline_bar_w_accent`) and its number `Strong` in `text_primary` (6.94:1 dark, 10.88:1 light; the others `text_secondary`); its column tinted `grid_cross` across the rows (the cross-hair, ADR-1648 item 12b) |
| Header name cell | one cell, x 74 to 208 with no inner line, holding the timeline's option cells left-aligned from its left interior edge (x 75), each a `CellButton` of `ROW_H − 1` square at pitch `ROW_H`: Onion skin (42020, x 75), Layer properties (42043, x 99) and Expand or collapse all groups (42044, x 123), three cells that take 72 of its 134 points (86 at the narrowest `NAME_COL_W` of 160); no label (a label there reads as a layer of that name) (ADR-1648 item 13c) |
| Selection colour | one family, the tab rule's (ADR-1649): surfaces stay neutral and the accent is a bar or an edge. The current frame's header cell and the active layer's row are the muted slate `grid_cross` with a 2-point `accent` bar (along the header cell's top, the row's left edge); the playback head is 2 points of `accent`; the active cell is the lighter neutral `cel_active`. No saturated fill marks selection in the grid (`accent_fill` and `selection_bg` are not used in the timeline; ADR-1648 items 12b and 13b) |
| Timeline icons | drawn in the icon palette (`icons.md` section 7.1): enabled at `text_primary` (11.1:1 dark on `raised`), disabled at `icon_disabled` (at least 3:1 on `raised` and `panel`); a header icon is in the palette state of a row icon in the same enabled state (all are disabled in this version, WG-7010), so the glyphs of header and rows do not differ; a glyph is at most 13 points wide and is centred in its cell's interior (the host floors the offset) |
| Cross-hair | the current frame's whole column and the active layer's whole row, every cell of it (the three icon cells and the name cell) included, tinted `grid_cross`, a muted slate (`#434D5F` dark, `#C8D0DD` light), the crossing of the two filled `cel_active` (`Active cel`); `grid_cross` is told from `raised` (1.60:1 dark, 1.55:1 light) and from `hover` (1.47:1 dark, 1.24:1 light), with `grid_line` 3.09:1 (dark) and 3.51:1 (light) and text 6.94:1 (dark) and 10.88:1 (light) on it (`color.md` section 4.2; ADR-1648 item 12b, strengthening item 11c) |
| Active layer row | the row of `view.active_layer` (and any picked row) is one band: every cell of it, from x 3 across the icon cells, the name cell and the frame cells to the grid's right end, is filled `grid_cross` (so no fill shows between the cells' lines), with a 2-point `accent` bar at the row's left edge (x 3 to 4, the first cell's interior, over the row's full interior height), painted after the cells' hover fill so a hovered first cell shows its fill from x 5; the name is `Strong` `text_primary` in a plain name cell (no fill or bar of its own); a new sprite's Layer 1 and a layer made by New layer are active (ADR-1648 item 13b) |
| Linked cel mark | 2-point stripe at the cel's left edge, in the token `accent` (section 8) |
| Tag handle | the 4 points inside each end of a tag rectangle in the tag band (section 8) |
| Playback head | 2 points of `accent` (3.83:1 dark, 4.94:1 light on `raised`) at the left edge of the current frame's column, from `HEADER_Y` to the bottom of the last row; always drawn while a sprite is active |
| Onion range band | 4-point tint strip at the bottom of the header row, spanning the onion frame range |
| Frame number labels | every frame is numbered while `column_w ≥ 24`; below 24 frame `k` (1-based) is labelled iff `(k − 1) mod step = 0`, `step = ceil(24 / column_w)` |
| Empty-state hint | one row slot below the last row, on the body's content line, while the sprite has one frame (States) |

The panel is fitted (`V[a=*, b=fit]`, `design-system/tokens.md` section 4.1 "Fitted group", ADR-1648): its preferred extent `view.timeline_fit` is the
tab strip, the toolbar, the tag band, the header and `max(layers + 1, 3)` row slots, so the body is the toolbar, the header, every layer row and one spare
row slot (128 points with one or two layers and no tags) at every window size, up to half the centre column; the hint stands in the spare slot. It is drawn
only when its row slot fits.

Hit-testing is integer arithmetic on these metrics, with x and y measured from the body's top-left corner:
frame index = `floor((x − NAME_COL_W − GRID_ORIGIN_X) / column_w)` (negative results are not frames), row index =
`floor((y − GRID_TOP_Y) / ROW_H)`. Zoom changes `column_w` only; it never changes the document. [checks: PC-C3-4, AC-UI-400.4, AC-UI-2423.1]

Zoom (DEF-UI-R1-328): the zoom step is `PanelLocalState::zoom_step` (an index into the six steps above; default 3, that is
24 points). It changes with the toolbar drop-down "Zoom", the wheel with Ctrl held over the grid (one step per notch,
clamped to the first and last step), and the menu entries "Zoom in" and "Zoom out". Zoom is view state: no command. [checks: AC-UI-2423.2, AC-UI-2423.3]

### Data source

- `qry:frame.list` for frames (order, durations), `qry:layer.tree` for rows, `qry:cel.list` for cels,
  `qry:tag.list` for tags, `DocumentView.sprite_playback` for the playback state (the sprite playback record of ADR-0140; `qry:anim.playback` is the
  animation documents' record and is not read here), `qry:onion.get` for the onion range and settings, `qry:frame.playback_at` for the head at a given time.
- Visibility, lock and the layer mode for the row controls from `qry:layer.tree` and the layer's flags.

### Controls

Each control sends the command named in PXL's behaviour table (`behaviour.md` §2). Every toolbar control is an icon
button (or a drop-down) whose accessible name is the action and its key ("New frame (Alt+N)") and whose tooltip is the
action, then a tab and the key (`application-shell/help.md` section 1).

| Control | Id | Icon | Command |
|---|---|---|---|
| First frame (Home) | 42000 | `ui:glyph.first_frame` | Click: `cmd:frame.seek` to the first frame (session) [route: T6] |
| Previous frame (Left) | 42001 | `ui:glyph.prev_frame` | Click: `cmd:frame.seek` to the previous frame (session) [route: T6] |
| Play, Stop (Ctrl+Alt+P) | 42002 | `ui:glyph.play`, `ui:glyph.stop` while playing | Click: `cmd:frame.play`, `cmd:frame.stop` (session; no history) [route: T6] |
| Next frame (Right) | 42003 | `ui:glyph.next_frame` | Click: `cmd:frame.seek` to the next frame (session) [route: T6] |
| Last frame (End) | 42004 | `ui:glyph.last_frame` | Click: `cmd:frame.seek` to the last frame (session) [route: T6] |
| New frame (Alt+N) | 42010 | `ui:glyph.frame_plus` | Click: `cmd:frame.create` after the current frame, one frame of 100 ms [route: T9] |
| New layer (Shift+N) | 42011 | `ui:glyph.layer_plus` | Click: `cmd:layer.create` above the active layer [route: T10] |
| New group | 42012 | `ui:glyph.folder_plus` | Click: `cmd:layer.group` of the selected layers [route: T11] |
| Duplicate layer | 42013 | `ui:glyph.duplicate` | Click: `cmd:layer.duplicate` [route: T11] |
| Delete layer (Delete) | 42014 | `ui:glyph.trash` | Click: `cmd:layer.delete` [route: T11] |
| Onion skin (F3) | 42020 | `ui:glyph.onion`, a `CellButton` in the header's name cell (x 75), latched (`selected`) while onion skin is on | Click: `cmd:onion.set` (session) [route: T12] |
| Loop | 42021 | drop-down `Loop: off`, `Loop: active tag`, `Loop: tag range` | Click: the loop-tag scope of the Configure dialog (`cmd:onion.set`, session) [route: T12] |
| Zoom | 42030 | drop-down of the six steps (`24 px`) | Click: View state: `PanelLocalState::zoom_step` (no command) [route: T12] |
| Configure | 42031 | `ui:glyph.gear` | Click: opens `ui:control.timeline.configure`, below [route: T12] |
| Header eye, lock, mode | 42040, 42041, 42042 | `CellButton`s of the header's first three cells (x 3, 27, 51): `ui:glyph.eye`, `ui:glyph.lock`, `ui:glyph.mode_continuous` in `text_primary` | Click: the column's toggle for all layers: one `cmd:txn.apply` of one `cmd:layer.set_properties` per layer [route: T13] |
| Layer properties (Shift+P) | 42043 | `ui:glyph.layer_options`, a `CellButton` in the header's name cell (x 99) | Click: the Layer Properties dialog of the active layer, as Shift+P [route: T13] |
| Expand or collapse all groups | 42044 | `ui:glyph.groups_toggle`, a `CellButton` in the header's name cell (x 123) | Click: one `cmd:txn.apply` of one `cmd:layer.set_properties` with `collapsed` per group layer [route: T13] |
| Row eye, lock | `40000 + 2 r`, `40001 + 2 r` | `CellButton`s of the row's first two cells (x 3, 27), never `selected` (the state is the glyph): `ui:glyph.eye` or `ui:glyph.eye_closed`; `ui:glyph.lock` or `ui:glyph.unlock` | Click: `cmd:layer.set_properties` with `visible` or `locked` [route: T13] |
| Row layer mode (`ui:control.timeline.layer_mode`) | `41000 + r` | a `CellButton` of the row's third cell (x 51): `ui:glyph.mode_normal`, `mode_continuous`, `mode_linked` | Click: `cmd:layer.set_properties` with `prefer_linked_cels` and `continuous` (section 8) [route: T13] |
| Drag frame header | - | - | `cmd:frame.move`; Ctrl-drag `cmd:frame.duplicate` [route: T4] |
| Drag cell | - | - | `cmd:cel.move`; Ctrl-drag `cmd:cel.move` with `Copy` [route: T5] |
| Duration field (frame properties) | - | - | `cmd:frame.set_duration` |
| Show or hide the timeline (Ctrl+Alt+T) | - | - | View change of the workspace layout in `UiState`; no command |
| New tag from selected frames (Ctrl+Shift+G) | - | - | `cmd:tag.create` (Loop, Forward, repeat 0) |
| Layer properties (Shift+P, double-click on a row's name) | - | - | opens `ui:control.layer.properties`, below [route: T8] |
| Drag a tag end (`ui:control.timeline.tag_handle`) | - | - | `cmd:tag.set_properties` with `frames` only, on release (section 8) [route: T7] |

Enable rules: with no active sprite every control is disabled. The transport buttons are disabled with the reason
"One frame" while the sprite has one frame. New group needs at least two selected layers that are not the background,
Duplicate and Delete one selected layer, and Delete refuses the last layer (`err:layer.last_layer`, REQ-PXL-413).
The eye and lock are enabled for every layer; the layer mode cell holds a button on image layer rows only (a group or
tilemap row's mode cell is empty). A press exactly on a grid line is not on a cell control (its rectangle is the interior) and reaches the row's own select action (T2). A control whose command the specification has not yet formalised is drawn disabled, and the route
table of `architecture/runtime.md` section 2.2a gives the reason (a defect to close, not a design).

### ui:control.timeline.configure — Configure Timeline dialog

A modal of the shell. Fields: onion skin previous frames (0 to 8), next frames (0 to 8), opacity (0 to 100 %),
blend (the RAS blend modes), loop-tag scope (Off, Active tag, Tag range), first frame number (default 1; the
number of the first displayed frame, a view setting), and "Open timeline automatically on new frame or layer"
(preference, `prefs.*`). OK sends `cmd:onion.set` for onion fields and the preference through `prefs.*` (UI);
Cancel sends nothing.

### ui:control.layer.properties — Layer Properties dialog

A modal of the shell, the Layer Properties dialog (ADR-1648). It opens for the active layer by Shift+P (the
keymap row `cmd:layer.set_properties` of `editor/pixel/shortcuts/index.md` section 5, context `Global`), by a
double-click on a row's name in the timeline, by `ui:menu.layer.properties` and by Properties in a layer row's context
menu. It is `cmd:ui.modal_open { kind: ParameterForm(layer.set_properties) }` of the active layer, the action of
`ui:menu.layer.properties`. Fields, in order: Name (text), Mode (the blend drop-down, the 19 modes of `blend-modes.md`
section 1), Opacity (0 to 255, a slider and a number), Visible and Locked (toggles), and the user data colour and text.
OK sends one `cmd:layer.set_properties` whose patch names only the fields that changed (no envelope when none did);
Cancel and Escape send nothing. On the background layer, Mode and Opacity are disabled with the reason "Background layer
has fixed opacity and blend" (REQ-UI-327). With no active layer the dialog does not open.

### ui:panel.timeline.configure — Withdrawn

Withdrawn: a dotted `ui:panel` id is not a registry row (rulings-r1 R10.4); superseded by `ui:control.timeline.configure`.

### Selection

- Frame and cel selection is `selection.items`: the targets are `SelectionTarget::Frame(Id<Frame>)` and
  `SelectionTarget::Cel { layer, frame }` (`frontend/interactions/selection-commands.md` §1). `common.md` §5 rule 4 applies. A click on a frame header sends `cmd:selection.set` with mode `Replace` and [route: T1, T3]
  the `Frame` target; a click on a cell sends `Replace` with the `Cel` target. Ctrl-click sends `Toggle`. Shift+Arrow and [route: T1, T3]
  Shift-click send `Range { to }` (the anchor is the last plain or Ctrl click), and the stored result is one `Replace` of the [route: T1, T3]
  full range (`selection-commands.md` §2, DEF-UI-R1-553; the gesture sends the `Range` envelope and no `Replace` of its own). A set may mix frames and cels, because Ctrl-click (`Toggle`) adds an item of either kind; a Shift range stays within the kind of its anchor, and a Shift-click on an item of the other kind is refused with `err:selection.range_not_in_list` and leaves the selection as it was (ADR-1643 item 15). The toolbar readout counts `selection.items` of the two kinds. [route: T1, T3]
  PXL's behaviour (`behaviour.md` §1) defines the gestures. [route: T1]
- A click on a layer row outside its controls and cels selects that layer: `Replace`, Ctrl-click `Toggle`, Shift-click `Range` in display order; a group row selects the group layer as `Layer`. The selected layer becomes the active layer, so the next stroke lands on it. [route: T2]
- Layer selection is `SelectionTarget::Layer` in `selection.items`; it is the selection the Layer sheet of `ui:panel.properties` shows, and the one `ui:panel.layer_hierarchy` shows where a workspace opens it.
- Tags in the tag band are not selectable here; tag selection belongs to `frame-cel-management.md`.
[checks: PC-C3-5, PC-C3-6, PC-C3-8, PC-C3-9, animation-timeline-panel#replace-cel-selected, AC-UI-2424.1, AC-UI-2424.2, AC-UI-2680.3, AC-UI-2680.4]

### Interaction routes

Every interaction stated above is tied to its node and route, or to the task that tracks it (`tools/interactions.py`, WG-6947):

| Row | Interaction | Ids | Handler | Status |
|---|---|---|---|---|
| T1 | cell click (Replace), Ctrl-click (Toggle), Shift-click (Range) of a `Cel` | `1000000 + 1000 * R + C` | `ws.pixel_edit.cel_click` | routed |
| T2 | click on a layer row selects the layer (Replace, Ctrl Toggle, Shift Range) | `36000 + R` | `ws.pixel_edit.layer_click` | routed |
| T3 | frame header click, Ctrl-click, Shift-click of a `Frame` | - | - | gap WG-6880 |
| T4 | drag a frame header; Ctrl-drag to duplicate | - | - | gap WG-6880 |
| T5 | drag a cell; Ctrl-drag to copy | - | - | gap WG-6880 |
| T6 | the transport buttons, play, stop and a click on a frame number | - | - | gap WG-6880 |
| T7 | drag a tag end | - | - | gap WG-6880 |
| T8 | F2 rename of the focused row; double-click on a row's name or Shift+P opens Layer Properties | - | - | gap WG-7010 |
| T9 | click on New frame | `42000 + K` | `app.frame_new` | routed |
| T10 | click on New layer | `42000 + K` | `app.layer_new` | routed |
| T11 | New group, Duplicate layer, Delete layer | - | - | gap WG-6880 |
| T12 | onion skin, loop, zoom and Configure | - | - | gap WG-6880 |
| T13 | the eye, lock and layer mode of a row and of the header | - | - | gap WG-7010 |

### States

| State | Text |
|---|---|
| No active sprite | The toolbar, every control disabled; in place of the grid the text "No sprite is active. Open or create a sprite." centred in the body |
| Sprite with one frame | Normal grid; the transport buttons are disabled with the reason "One frame"; one hint line below the grid: "One frame. Alt+N adds a frame, Shift+N adds a layer. Each dot is a cel." |
| Sprite with two or more frames | Normal grid, no hint |
| Playback running | Head moves each frame from `qry:frame.playback_at`; Play shows `ui:glyph.stop` and the readout begins "Playing" |
| Loading, error | As `common.md` §2, §8 |

[checks: AC-UI-2683.1, AC-UI-2697.3]

A sprite always has at least one frame and one layer, so the grid is never empty; a new sprite has a cel at (Layer 1,
frame 1) (`editor/pixel/structure/sprite.md` section 1, ADR-1648), so the start-up grid shows one dot.

### Context menu

On a cell: Copy, Paste, Clear (`cel.delete`), Link (`cel.link`), Unlink (`cel.unlink`), Properties (opens the
properties inspector). On a frame header: Insert frame, Duplicate, Delete, Reverse, Frame properties. On a tag:
Properties, Delete. On a layer row: `ui:context.layer` (`application-shell/panel-registry.md`), whose Properties entry
opens the Layer Properties dialog.

### Keyboard

| Key | Behaviour |
|---|---|
| Left, Right | Move frame focus by one column |
| Up, Down | Move layer focus by one row |
| Shift+Arrow | Extend the frame range |
| Space | Sends `cmd:selection.set` with mode `Toggle` for the focused frame or cell (`selection.items`); it does not play |
| Ctrl+Alt+P | Play or stop (`cmd:frame.play`, `cmd:frame.stop`) |
| Ctrl+Alt+T | Show or hide the timeline (view change; no command) |
| Ctrl+Shift+G | New tag from the selected frames (`cmd:tag.create`, Loop, Forward, repeat 0) |
| F2 | Rename the focused row where the file defines a rename (`common.md` §7); a tag label is renamed through `cmd:tag.*` [route: T8] |
| Alt+N | New frame; Shift+N new layer (PXL) |
| Shift+P | Layer Properties dialog of the active layer |
| Delete | Delete the selection by kind (cels, frames or layers) |
| Home, End | First and last frame |
[checks: animation-timeline-panel#new-frame-label, animation-timeline-panel#new-layer-row, animation-timeline-panel#delete-removes-cel]

The moves changed from the earlier draft (DEF-UI-R1-327): Tab is focus movement (`common.md` §7) and F2 is rename [route: T8]
(`keyboard-focus.md`), so the show or hide toggle, tag creation and play or stop use the chords above. The classic Tab
toggle of the timeline is the one classic key Eidovra does not take: Tab stays focus movement everywhere, in the
timeline too, and Ctrl+Alt+T is the toggle (`editor/pixel/timeline/index.md` §3 states the same). Each chord
is a `keymap` entry with the panel scope; a conflict test (TEST-UI-455) sends each chord to the timeline and to the
canvas and asserts the results. The chords are checked against the keymap of `frontend/interactions/`; none of them is
used there. [checks: PC-C3-10, AC-UI-2425.1, AC-UI-2425.2, AC-UI-2425.3]

### Accessibility

The grid is a `grid`; each cell is a `gridcell` named "Frame 3, layer Shading, image cel, linked to frame 1" or
"empty". The eye and lock buttons are toggle buttons named "Hide <name>" or "Show <name>" and "Unlock <name>" or
"Lock <name>". The playback head is announced when it moves to a new frame during playback at most once per second. [checks: AC-UI-2426.1]

### Native and browser

Identical. Tab moves focus on both hosts, in the timeline as everywhere. [checks: AC-UI-2425.4]

### REQ-UI-400 — Grid geometry
- **Statement:** The grid uses the metrics of this file: name column `NAME_COL_W` (208 points), toolbar 32 points, header row and layer rows `timeline_row_h` (24 Standard, 20 Compact), tag band 20 points only when the sprite has tags, cells at the column width with a 1-point grid line on every edge, the three icon columns and the name column included (columns at x 2, 26, 50 and 74), and a cel drawn as a 12-point dot centred in its cell.
- **Priority:** must

#### AC-UI-400.1 — Metric golden
- **Criterion:** At the default zoom step 24 and Standard density, a 3-layer, 4-frame golden render with no tags places the first cell's interior (layer 0, frame 0) at x = 209, y = 57 with size 23 × 23 points and its cel dot at x = 214, y = 62 with size 12 × 12, with zero pixel differences. The second frame's cell interior starts at x = 233. The layer columns are cells of the same grid: the first row's eye, lock and mode cell interiors are 23 × 23 at x = 3, 27 and 51, y = 57, and its name cell's interior starts at x = 75 and ends at x = 207 (its right line is x = 208).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), frames(4), zoom_step_px(24))].
golden := stored_golden_image(criterion("AC-UI-400.1")).
tolerance := exact.
expect := [cell_rect(0, 0) == rect(209, 57, 23, 23), cel_dot_rect(0, 0) == rect(216, 64, 8, 8), cell_x(0, 1) == 233, layer_cell_rects(0) == [rect(3, 57, 23, 23), rect(27, 57, 23, 23), rect(51, 57, 23, 23)], name_cell_x(0) == 75].
```

#### AC-UI-400.2 — Hit-test
- **Criterion:** For column width 24 and `NAME_COL_W = 208`, `GRID_ORIGIN_X = 0`: x in [208, 231] hits frame 0, x = 232 hits frame 1, x = 207 hits no frame; over 10 000 generated x values the frame index equals `floor((x − 208) / 24)` with zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(ui.timeline_frame_at(24, 208, 0, 208) == Some(0) and ui.timeline_frame_at(24, 208, 0, 231) == Some(0) and ui.timeline_frame_at(24, 208, 0, 232) == Some(1) and ui.timeline_frame_at(24, 208, 0, 207) == None())
    & all(X, i64, holds(ui.timeline_frame_at(24, 208, 0, X) == ( X >= 208 -> Some((X - 208) / 24) ; None() ))).
evidence := [concrete, sampled(gen.PanelX, 10000)].
```

#### AC-UI-400.3 — Zoom steps
- **Criterion:** Starting at the default step 24, one Ctrl+wheel notch up gives 36 and 100 notches up leave the step at 48; one notch down from 8 leaves 8; the grid's `column_w` equals the step value after each event, with zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.zoom_after_notches(24, 1) == 36 and ui.zoom_after_notches(24, 100) == 48 and ui.zoom_after_notches(8, -1) == 8
              and ui.column_w(ui.zoom_after_notches(24, 1)) == 36 and ui.column_w(ui.zoom_after_notches(24, 100)) == 48 and ui.column_w(ui.zoom_after_notches(8, -1)) == 8).
evidence := concrete.
```

#### AC-UI-400.4 — Row index of a pointer position
- **Criterion:** For each pointer position `Y` of 10 000 generated values, the row index hit-tested on the timeline equals `floor((Y − GRID_TOP_Y) / ROW_H)` (24 at Standard density) with zero mismatches, negative results included. Fails when any position maps to a row index other than that value.

- **Verification:** property
- **Class:** exact

```formal
statement := all(Y, i64,
        holds(ui.timeline_row_at(Y) == floor_div(Y - ui.grid_top_y(), 24))).
evidence := sampled(gen.PanelY, 10000).
```

### REQ-UI-401 — Frame labels by column width
- **Statement:** Frame number labels appear on every frame when the column is at least 24 points (the default, so every frame is numbered at the default zoom), and otherwise every `ceil(24 / column)` frames.
- **Priority:** must

#### AC-UI-401.1 — Label step
- **Criterion:** At column 8 px, labels appear on frames 1, 4, 7 … (step 3); at 12 px on frames 1, 3, 5 … (step 2); at 16 px on frames 1, 3, 5 … (step `ceil(24/16) = 2`); at 24, 36 and 48 px on frames 1, 2, 3 … (step 1); with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.label_step(8) == 3 and ui.label_step(12) == 2 and ui.label_step(16) == 2 and ui.label_step(24) == 1 and ui.label_step(36) == 1 and ui.label_step(48) == 1).
evidence := concrete.
```

### REQ-UI-402 — Onion and playback are view state
- **Statement:** Onion settings, playback and the playback head create no history entry and change no document value.
- **Priority:** must

#### AC-UI-402.1 — No entries
- **Criterion:** 100 play, stop, seek and onion toggles leave the undo count and revision unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open(), undo_count_recorded(), revision_recorded()].
do := [repeat(100, one_of(play(), stop(), seek(), toggle_onion()))].
expect := [undo_count_after == undo_count_before, revision_after == revision_before].
```

### REQ-UI-403 — Tag band and onion band
- **Statement:** The tag band shows each tag's frame range over its frames, and the onion band shows the onion range.
- **Priority:** must

#### AC-UI-403.1 — Spans
- **Criterion:** A tag over frames 2 to 5 spans exactly the columns of frames 2 to 5 with zero pixel differences in the golden render.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(tag(frames(2, 5)))].
golden := stored_golden_image(criterion("AC-UI-403.1")).
tolerance := exact.
expect := [tag_span_columns == columns_of_frames(2, 5)].
```

### REQ-UI-404 — Cell commands follow PXL rules
- **Statement:** Each cell interaction sends the command of PXL's behaviour table, one envelope per gesture, and no envelope for a refused drop.
- **Priority:** must

#### AC-UI-404.1 — Refused drop
- **Criterion:** Dropping a cell on an occupied crossing sends zero envelopes and shows `err:cel.exists`; a successful drop sends one `cel.move`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [occupied_crossing(), free_crossing()].
do := [drag_cell_to(occupied_crossing()), drop(), drag_cell_to(free_crossing()), drop()].
expect := [envelopes_on_occupied_drop == 0, shown_error == Err("cel.exists"), cel_move_envelopes_on_free_drop == 1].
```



### REQ-UI-2423 — Zoom and the default step are view state
- **Statement:** The default zoom step is 24 points (index 3), so the default cell is square at the Standard row height, and a zoom change alters only the column width and sends no command.
- **Priority:** must

#### AC-UI-2423.1 — Zoom changes the column only
- **Criterion:** After 100 generated zoom changes on an open timeline, `column_w` equals the zoom step in pixels and the document is unchanged (equal by revision and content). Fails when the document changes or `column_w` differs from the step.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "zoom changes through the header drop-down, the Ctrl wheel and the menu entries")].
do := [zoom_change(each)].
expect := [column_w_equals_zoom_step_px == true, document_unchanged == true].
```

#### AC-UI-2423.2 — Default zoom step is 24 points
- **Criterion:** When the timeline is opened with no zoom changed, `zoom_step` is 3 and `column_w` is 24. Fails when the step is not 3 or the column width is not 24.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline")].
do := [open_timeline()].
expect := [zoom_step == 3, zoom_step_px == 24, column_w == 24].
```

#### AC-UI-2423.3 — A zoom step change sends no command
- **Criterion:** In 100 generated sessions, each change of the zoom step sends zero envelopes. Fails when any zoom step change sends an envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "zoom step changes")].
do := [zoom_change(each)].
expect := [envelopes_sent == 0].
```

#### AC-UI-2423.4 — Zoom drop-down changes the step
- **Criterion:** Choosing the step 36 px in the toolbar drop-down "Zoom" of an open timeline sets `zoom_step` to 4 (the index of 36 in the six steps) and `column_w` to 36. Fails when `zoom_step` stays at its previous value or is set to another index.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), zoom_step_is(3)].
do := [choose("Zoom", "36 px")].
expect := [zoom_step == 4, column_w == 36].
```

#### AC-UI-2423.5 — Zoom in and Zoom out menu entries change the step
- **Criterion:** From the default step 24, the timeline menu entry "Zoom in" sets `zoom_step` to 4 (36) and the entry "Zoom out" then sets it back to 3 (24). Fails when either entry leaves the step unchanged or sets another index.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), zoom_step_is(3)].
do := [menu("Zoom in"), menu("Zoom out")].
expect := [zoom_step_after_zoom_in == 4, zoom_step_after_zoom_out == 3].
```

### REQ-UI-2424 — Timeline selection readout and layer selection
- **Statement:** The toolbar readout of the timeline counts the items of `selection.items` by kind, and a layer selected in the timeline is the `SelectionTarget::Layer` that the Layer sheet of the properties panel shows.
- **Priority:** must

#### AC-UI-2424.1 — Readout counts
- **Criterion:** For 100 generated selections of frame and cel items with at least one item, the toolbar readout shows the count of frame targets and the count of cel targets of `selection.items`, with zero mismatches. Fails when a count differs from the number of items of that kind in `selection.items`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "selections of frames and cels with at least one item")].
do := [select_each()].
expect := [readout_frame_count == selection_items_of_kind("Frame"), readout_cel_count == selection_items_of_kind("Cel")].
```

#### AC-UI-2424.2 — Layer selection is the shared layer target
- **Criterion:** After a layer is selected by a click on its timeline row, `selection.items` holds the target `SelectionTarget::Layer` of that layer, its row is drawn selected, and the properties panel shows that layer's Layer sheet. Fails when the stored target is any other variant, the row is not drawn selected or the properties panel shows another sheet.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), panel("ui:panel.properties"), layer("A")].
do := [click("timeline_layer_row", "A")].
expect := [selection_item_variant == "SelectionTarget::Layer", timeline_row_selected("A") == true, properties_sheet == "Layer A"].
```

### REQ-UI-2425 — Timeline chords are panel-scoped keymap entries
- **Statement:** Each chord of the timeline is a keymap entry with the panel scope, the conflict test sends each chord to the timeline and to the canvas, and no chord of the timeline is used in `frontend/interactions/`. Tab is focus movement in the timeline as everywhere; Ctrl+Alt+T toggles the panel.
- **Priority:** must

#### AC-UI-2425.1 — Chords are panel-scoped entries
- **Criterion:** Every chord listed in the timeline's keymap table has a keymap entry whose scope is the panel scope, with zero exceptions. Fails when any listed chord has an entry with another scope or has no entry.

- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, timeline_chord,
        holds(keymap.has_entry(C) and keymap.entry_scope(C) == "panel")).
evidence := exhaustive.
```

#### AC-UI-2425.2 — Conflict test
- **Criterion:** TEST-UI-455 sends each timeline chord to the timeline and to the canvas and asserts the results of both, for every chord of the table. Fails when a chord is not sent to either surface or a result is not asserted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [panel("ui:panel.timeline"), canvas("ui:panel.viewport"), timeline_chords()].
do := [send_each_chord_to("ui:panel.timeline"), send_each_chord_to("ui:panel.viewport")].
expect := [chords_sent_to_timeline == chord_count, chords_sent_to_canvas == chord_count, results_asserted == true].
```

#### AC-UI-2425.3 — No timeline chord is used in interactions
- **Criterion:** None of the timeline's chords appears as a binding in the keymap of `frontend/interactions/`, with zero occurrences. Fails when any timeline chord is bound there.

- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, timeline_chord,
        holds(keymap.bound_in("frontend/interactions/", C) == false)).
evidence := static("keymap scan of frontend/interactions/ against the timeline chord table").
```

#### AC-UI-2425.4 — Tab in the timeline moves focus
- **Criterion:** In 100 generated focus states with the timeline focused, pressing Tab moves focus to the next focusable element (`common.md` §7) and leaves the timeline shown, in every case, on the native and the browser host. Fails when the timeline is hidden or shown by Tab, or focus does not move.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "focus states with the timeline focused")].
do := [key("Tab")].
expect := [panel_toggled == false, focus_moved_to_next == true].
```

### REQ-UI-2426 — Playback head announcements are rate limited
- **Statement:** While playing, the playback head is announced when it moves to a new frame at most once per second.
- **Priority:** must

#### AC-UI-2426.1 — Announcement rate
- **Criterion:** During a playback of 60 seconds in which the playback head moves to a new frame at every tick, the number of announcements is at most 60 and no two announcements are less than 1 second apart. Fails when two announcements are less than one second apart or when more than 60 are made.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), playback_running(seconds(60))].
do := [play_to_end()].
expect := [announcements_at_most_once_per_second == true, announcement_count =< 60].
```

### REQ-UI-2427 — Layer mode indicator
- **Statement:** Each image layer row shows a layer mode indicator as its third row cell, after the eye and the lock (cell interior x 51), a `CellButton` drawn with the mode icon of its code and the `text_primary` token, and the name starts after it, reduced by the indent; a group or tilemap row's mode cell is empty.
- **Priority:** must

#### AC-UI-2427.1 — Indicator at the right end
- **Criterion:** In a golden render of a timeline with 3 image layers, each image layer row has one `CellButton` whose rectangle in the view dump is the third cell's interior: x 51 to 73 inclusive (x 51, width 23, `ROW_H − 1`) by `ROW_H − 1` at the row's `y + 1`, the cell between the column lines at x 50 and 74, with zero pixel differences; group and tilemap rows have an empty cell (the lines, no button). Fails when an image layer row lacks the button, the button is not at that place, or a group or tilemap row has one.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(image_layers(3), group_layer(1), tilemap_layer(1))].
golden := stored_golden_image(criterion("AC-UI-2427.1")).
tolerance := exact.
expect := [indicator_count_image_rows == 3, indicator_count_group_and_tilemap_rows == 0].
```

#### AC-UI-2427.2 — Icon per mode code
- **Criterion:** In a golden render of image layers with the mode codes 0, 1 and 2, the indicator draws a single dot with the line broken on both sides for 0 (Normal), a line running through the dot for 1 (Continuous) and two joined rings for 2 (Linked), with zero pixel differences. Fails when any code draws a different icon.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layer_mode_codes([0, 1, 2]))].
golden := stored_golden_image(criterion("AC-UI-2427.2")).
tolerance := exact.
expect := [icon_for_code(0) == broken_line_dot(), icon_for_code(1) == through_line_dot(), icon_for_code(2) == two_joined_rings()].
```

#### AC-UI-2427.3 — Icon colour token
- **Criterion:** In a golden render of an image layer row, the indicator icon of an enabled mode cell is drawn with the `text_primary` token, with zero pixel differences from the token colour (while the cell is disabled by WG-7010 its glyph is the `icon_disabled` slot, and the golden is taken with the cell enabled by the host test fixture). Fails when any icon pixel uses another colour.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(image_layers(1))].
golden := stored_golden_image(criterion("AC-UI-2427.3")).
tolerance := exact.
expect := [icon_colour_token == "text_primary"].
```

#### AC-UI-2427.4 — Name width
- **Criterion:** For every nesting depth `D` of 0 to 100, the layer name width of a row is `max(0, NAME_COL_W − NAME_X − ds.space.xs − panel.indent_w * D)` points, that is `max(0, 208 − 82 − 4 − panel.indent_w * D)`. Fails when the width differs from that value at any depth.

- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, u64,
        holds(ui.layer_name_width(D) == ((208 - 82 - 4 - panel.indent_w * D) < 0 -> 0 ; 208 - 82 - 4 - panel.indent_w * D))).
evidence := sampled(gen.LayerDepth, 100).
```

#### AC-UI-2427.5 — Tooltip and accessible name of the mode icon
- **Criterion:** For image layers with the mode codes 0, 1 and 2, the layer mode indicator's tooltip and accessible name are "Normal layer, click to change", "Continuous layer, click to change" and "Linked layer, click to change" respectively. Fails when a code shows another text or a text lacks the suffix ", click to change".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), timeline_fixture(layer_mode_codes([0, 1, 2]))].
do := [hover_each("ui:control.timeline.layer_mode", [0, 1, 2])].
expect := [tooltip_for_code(0) == "Normal layer, click to change", tooltip_for_code(1) == "Continuous layer, click to change", tooltip_for_code(2) == "Linked layer, click to change", accessible_name_for_code(0) == "Normal layer, click to change", accessible_name_for_code(1) == "Continuous layer, click to change", accessible_name_for_code(2) == "Linked layer, click to change"].
```

#### AC-UI-2427.6 — A press sends one set_properties with the two mode fields
- **Criterion:** Pressing the layer mode indicator of an image layer in mode code 0 sends one `cmd:layer.set_properties` whose payload names exactly the two fields `prefer_linked_cels` and `continuous`, and no other field, with the values of the next mode (Continuous: `prefer_linked_cels` false, `continuous` true). Fails when zero or more than one envelope is sent, the payload names any other field or either value differs from the next mode.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), timeline_fixture(layer_mode_codes([0]))].
do := [press("ui:control.timeline.layer_mode")].
expect := [envelopes_sent == 1, command_sent == "cmd:layer.set_properties", payload_field_set == ["continuous", "prefer_linked_cels"], payload_prefer_linked_cels == false, payload_continuous == true].
```

#### AC-UI-2427.7 — The mode indicator is enabled on a locked layer
- **Criterion:** On a locked image layer, the layer mode indicator is enabled, and pressing it sends one `cmd:layer.set_properties`. Fails when the indicator is disabled or the press sends no envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), timeline_fixture(locked_image_layer("Shading"))].
do := [press("ui:control.timeline.layer_mode")].
expect := [indicator_enabled == true, envelopes_sent == 1].
```

### REQ-UI-2428 — Linked cel stripe
- **Statement:** A linked cel has a 2-point accent stripe along its left edge, drawn as a `Fill` node after the cel's dot inside the cel's region, and no other cel kind has a stripe.
- **Priority:** must

#### AC-UI-2428.1 — Stripe geometry
- **Criterion:** In a golden render of a linked cel, a 2 px stripe in the `accent` token is drawn along its left edge at x equal to the column left plus 1, width 2 and the height of the cell, with zero pixel differences. Fails when the stripe position, width, height or token differs.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(linked_cel())].
golden := stored_golden_image(criterion("AC-UI-2428.1")).
tolerance := exact.
expect := [stripe_x == column_left + 1, stripe_width == 2, stripe_height == cell_height, stripe_token == "accent"].
```

#### AC-UI-2428.2 — One Fill node per linked cel
- **Criterion:** For 100 generated timeline scenes with 0 to 10 linked cels, the scene holds one stripe `Fill` node per linked cel, each the last child of its cel's region, after the cel's dot. Fails when the count of stripe nodes differs from the count of linked cels or a stripe node precedes its cel's dot.

- **Verification:** property
- **Class:** exact

```formal
statement := all(T, timeline_scene_case,
        holds(scene.fill_nodes_for_stripes(T) == array.count(linked_cels(T)) and scene.stripes_after_cells(T) == true)).
evidence := sampled(gen.TimelineSceneCase, 100).
```

#### AC-UI-2428.3 — Other kinds have no stripe
- **Criterion:** In a golden render of cels of kinds other than `Linked`, no stripe is drawn, with zero pixel differences. Fails when any such cel shows a stripe pixel.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(cels_of_kinds_other_than_linked())].
golden := stored_golden_image(criterion("AC-UI-2428.3")).
tolerance := exact.
expect := [stripe_pixels == 0].
```

### REQ-UI-2429 — Tag handles
- **Statement:** A tag has a left and a right handle, each 4 px wide inside the end of the tag in the tag band, and a handle drag is view state until release.
- **Priority:** must

#### AC-UI-2429.1 — Left handle hit area
- **Criterion:** For each tag starting at column `A` and each pointer point `(x, y)` of 10 000 generated cases, the point hits the left handle exactly when `x` is in `[NAME_COL_W + column_w * A, NAME_COL_W + column_w * A + 4)` and `y` is in `[32, 52)` (the tag band below the 32-point toolbar), with zero mismatches. Fails when a point inside the stated range misses the left handle or a point outside it hits it. (The interval end is written half-open; see the note in the map.)
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, tag_handle_case,
        holds(ui.tag_left_handle_hit(tag_column(C), point_x(C), point_y(C))
              == (point_x(C) >= ui.name_col_w() + ui.column_w() * tag_column(C)
                  and point_x(C) < ui.name_col_w() + ui.column_w() * tag_column(C) + 4
                  and point_y(C) >= 32 and point_y(C) < 52))).
evidence := sampled(gen.TagHandleCase, 10000).
```

#### AC-UI-2429.2 — Right handle hit area
- **Criterion:** For each tag ending at column `B` and each pointer point `(x, y)` of 10 000 generated cases, the point hits the right handle exactly when `x` is in `[NAME_COL_W + column_w * (B + 1) − 4, NAME_COL_W + column_w * (B + 1))` and `y` is in `[32, 52)` (the tag band below the 32-point toolbar), with zero mismatches. Fails when a point inside the stated range misses the right handle or a point outside it hits it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, tag_handle_case,
        holds(ui.tag_right_handle_hit(tag_end_column(C), point_x(C), point_y(C))
              == (point_x(C) >= ui.name_col_w() + ui.column_w() * (tag_end_column(C) + 1) - 4
                  and point_x(C) < ui.name_col_w() + ui.column_w() * (tag_end_column(C) + 1)
                  and point_y(C) >= 32 and point_y(C) < 52))).
evidence := sampled(gen.TagHandleCase, 10000).
```

#### AC-UI-2429.3 — Handle is 4 px inside each end
- **Criterion:** For each tag rectangle in the tag band (y 32 to 52), each handle has a width of 4 px and lies inside the rectangle at its left end and at its right end, for 1000 generated tag rectangles. Fails when a handle has any other width or lies outside the rectangle.

- **Verification:** property
- **Class:** exact

```formal
statement := all(R, tag_rect,
        holds(ui.handle_width(ui.left_handle(R)) == 4 and ui.handle_width(ui.right_handle(R)) == 4
              and ui.handle_inside(R, ui.left_handle(R)) and ui.handle_inside(R, ui.right_handle(R)))).
evidence := sampled(gen.TagRect, 1000).
```

#### AC-UI-2429.4 — Handle drag is view state until release
- **Criterion:** In 100 generated handle drags, the document is unchanged and zero envelopes are sent while the drag has not been released. Fails when an envelope is sent or the document changes before the release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "tag handle drags")].
do := [drag_handle_without_release()].
expect := [envelopes_before_release == 0, document_unchanged_before_release == true].
```

#### AC-UI-2429.5 — Pointer over a handle shows the resize cursor
- **Criterion:** For a tag in the tag band, the pointer over its start handle and over its end handle shows the horizontal resize cursor. Fails when the pointer over either handle shows any other cursor.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5))].
do := [move_pointer_over("ui:control.timeline.tag_handle", "start"), move_pointer_over("ui:control.timeline.tag_handle", "end")].
expect := [cursor_start_handle == "horizontal resize", cursor_end_handle == "horizontal resize"].
```

#### AC-UI-2429.6 — Releasing a handle drag sends one frames-only command
- **Criterion:** Dragging the end of the tag "walk" from frame 5 to frame 4 and releasing sends one `cmd:tag.set_properties` whose payload names only `frames`. Fails when zero or more than one envelope is sent on release, or the payload names another field.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5))].
do := [drag_handle("ui:control.timeline.tag_handle", "end", to_frame(4)), release()].
expect := [envelopes_on_release == 1, command_sent == "cmd:tag.set_properties", payload_field_set == ["frames"]].
```

#### AC-UI-2429.7 — Escape cancels a handle drag
- **Criterion:** When Escape is pressed during a drag that started on a tag handle, the drag ends and the tag keeps its frames 2 to 5. Fails when the drag stays active after Escape or the tag's frames change.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5)), drag_in_progress("ui:control.timeline.tag_handle", "end")].
do := [key("Escape")].
expect := [drag_active_after == false, tag_frames_after == frames(2, 5)].
```

#### AC-UI-2429.8 — Handles are named Start of tag walk and End of tag walk
- **Criterion:** For the tag "walk", the start handle has the accessible name "Start of tag walk" and the end handle has the accessible name "End of tag walk". Fails when either name differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5))].
do := [read_accessible_names("ui:control.timeline.tag_handle")].
expect := [start_handle_name == "Start of tag walk", end_handle_name == "End of tag walk"].
```

#### AC-UI-2429.9 — Left and Right move a focused handle end by one column
- **Criterion:** With the end handle of the tag "walk" (frames 2 to 5) focused, pressing Right moves the end to frame 6 and sends one `cmd:tag.set_properties`, and pressing Left moves it back to frame 5 and sends one more. Fails when a press moves the end by another number of columns or sends another number of envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5)), handle_focused("ui:control.timeline.tag_handle", "end")].
do := [key("Right"), key("Left")].
expect := [end_frame_after_right == 6, envelopes_after_right == 1, end_frame_after_left == 5, envelopes_after_left == 1].
```

#### AC-UI-2429.10 — Double-click on the tag body opens the tag properties
- **Criterion:** A double-click on the body of the tag "walk" opens the tag properties. Fails when the tag properties are not open after the double-click.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), tag("walk", frames(2, 5))].
do := [double_click("tag_body", "walk")].
expect := [tag_properties_open == true].
```

### REQ-UI-2680 — Frame and cell selection gestures
- **Statement:** Ctrl-click on a frame or cell sends `cmd:selection.set` with mode `Toggle`, and Shift-click sends `Range` to the clicked target from the last plain or Ctrl click (the anchor).
- **Priority:** must

#### AC-UI-2680.1 — Ctrl-click sends Toggle
- **Criterion:** For 100 generated frame and cell targets, a click with Ctrl held sends one `cmd:selection.set` whose mode is `Toggle` and whose target is the clicked frame or cell. Fails when the mode is any other value or the number of envelopes per click is not one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "frame and cell targets")].
do := [click_with_ctrl_each_target()].
expect := [selection_set_envelopes_per_click == 1, selection_set_mode_each == "Toggle"].
```

#### AC-UI-2680.2 — Shift-click sends Range from the anchor
- **Criterion:** After a plain click on frame 2, a Shift-click on frame 5 sends one `cmd:selection.set` with mode `Range`, `to` frame 5 and the anchor frame 2. Fails when the mode is not `Range`, `to` is not frame 5 or the anchor is not frame 2.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), frames(6)].
do := [click("frame 2"), shift_click("frame 5")].
expect := [last_selection_set_mode == "Range", last_selection_set_to == "frame 5", range_anchor == "frame 2"].
```

#### AC-UI-2680.3 — Shift range as one Replace
- **Criterion:** In a timeline of 6 frames, a click on the header of frame 2 and then a Shift-click on the header of frame 5 leaves frames 2, 3, 4 and 5 highlighted and no other, the toolbar readout reading 4 selected; the gesture sends one `Range` envelope (no `Replace` envelope of its own) and the stored selection is the `Replace` of the full range (ADR-1643 item 15). Fails when another set is highlighted or stored, the readout count differs, or the Shift-click sends a `Replace` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), frames(6), "no selection"].
do := [click("frame header 2"), shift_click("frame header 5")].
expect := [highlighted_frame_headers == ["frame 2", "frame 3", "frame 4", "frame 5"], readout_selected_count == 4, selection_set_envelopes_of_the_shift_click == ["Range to frame 5"], stored_selection == frames_2_to_5].
```

#### AC-UI-2680.4 — Mixed frame and cel selection

- **Criterion:** After a click on the header of frame 2, a Ctrl-click on the cell of layer 1 at frame 4 leaves frame 2 and that cell both highlighted and the toolbar readout reading 2 selected; a following Shift-click on the header of frame 5 is refused, shows an `Error` notification and leaves the highlight as it was (ADR-1643 item 15). Fails when the cell replaces the frame, when the Shift range crosses the kinds, or when the highlight changes after the refused Shift-click.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), frames(6), layers(2), "no selection"].
do := [click("frame header 2"), ctrl_click("cell layer 1 frame 4"), shift_click("frame header 5")].
expect := [highlight_after_ctrl_click == ["frame 2", "cell layer 1 frame 4"], readout_selected_count_after_ctrl_click == 2, shift_click_refused_with == "err:selection.range_not_in_list", highlight_after_shift_click == ["frame 2", "cell layer 1 frame 4"]].
```

### REQ-UI-2681 — Timeline keyboard
- **Statement:** Each key of the timeline's Keyboard table does what its row states and sends only the command that row names.
- **Priority:** must

#### AC-UI-2681.1 — Left and Right move frame focus by one column
- **Criterion:** With the grid focused and frame 3 focused, pressing Right moves frame focus to frame 4 and pressing Left moves it back to frame 3. Fails when a press moves focus by another number of columns.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), grid_focused(), frame_focused(3)].
do := [key("Right"), key("Left")].
expect := [focused_frame_after_right == 4, focused_frame_after_left == 3].
```

#### AC-UI-2681.2 — Up and Down move layer focus by one row
- **Criterion:** With the grid focused and row 2 focused, pressing Down moves layer focus to row 3 and pressing Up moves it back to row 2. Fails when a press moves focus by another number of rows.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), grid_focused(), row_focused(2)].
do := [key("Down"), key("Up")].
expect := [focused_row_after_down == 3, focused_row_after_up == 2].
```

#### AC-UI-2681.3 — Shift+Arrow extends the frame range
- **Criterion:** With the grid focused and frame 3 as the frame range [3, 3], Shift+Right extends the frame range to [3, 4]. Fails when the range is unchanged or is extended by another amount.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), grid_focused(), frame_range([3, 3])].
do := [key("Shift+Right")].
expect := [frame_range_after == [3, 4]].
```

#### AC-UI-2681.4 — Space toggles the focused cell without playing
- **Criterion:** With a cell focused, pressing Space sends one `cmd:selection.set` with mode `Toggle` for that cell, and with a frame focused, pressing Space sends one `cmd:selection.set` with mode `Toggle` for that frame, and playback does not start. Fails when a mode is not `Toggle`, a target is another item, or playback starts.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), grid_focused(), cell_focused("Shading", 2)].
do := [key("Space"), focus_frame(3), key("Space")].
expect := [selection_set_modes == ["Toggle", "Toggle"], selection_set_targets == [cell("Shading", 2), frame(3)], envelopes_sent == 2, playback_running_after == false].
```

#### AC-UI-2681.5 — Ctrl+Alt+P plays and stops
- **Criterion:** With playback stopped, Ctrl+Alt+P sends `cmd:frame.play`, and a second Ctrl+Alt+P sends `cmd:frame.stop`. Fails when the first chord sends another command or the second does not stop playback.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), playback_stopped()].
do := [key("Ctrl+Alt+P"), key("Ctrl+Alt+P")].
expect := [first_command_sent == "cmd:frame.play", second_command_sent == "cmd:frame.stop"].
```

#### AC-UI-2681.6 — Ctrl+Alt+T shows or hides the timeline with no command
- **Criterion:** With the timeline shown, Ctrl+Alt+T hides the timeline and sends no command. Fails when the timeline stays shown or any envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace_with_timeline_shown()].
do := [key("Ctrl+Alt+T")].
expect := [timeline_shown_after == false, envelopes_sent == 0].
```

#### AC-UI-2681.7 — Ctrl+Shift+G creates a loop tag from the selected frames
- **Criterion:** With frames 2 and 3 selected, Ctrl+Shift+G sends one `cmd:tag.create` with kind Loop, direction Forward, repeat 0 and the selected frames. Fails when the command is not `cmd:tag.create`, any of the three settings differs or the frames differ.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), frames_selected([2, 3])].
do := [key("Ctrl+Shift+G")].
expect := [envelopes_sent == 1, command_sent == "cmd:tag.create", tag_kind == "Loop", tag_direction == "Forward", tag_repeat == 0, tag_frames == [2, 3]].
```

#### AC-UI-2681.8 — F2 renames the focused row
- **Criterion:** With the row "Shading" focused in a timeline whose file defines a rename for the row, F2 and the new name "Shading 2" rename the layer to "Shading 2" with one `cmd:layer.set_properties` naming `name`. Fails when the layer keeps its name or the command is not that one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), row_focused("Shading"), rename_defined_for_row()].
do := [key("F2"), type("Shading 2"), key("Enter")].
expect := [layer_name_after == "Shading 2", command_sent == "cmd:layer.set_properties", payload_field_set == ["name"]].
```

#### AC-UI-2681.9 — Home and End move to the first and last frame
- **Criterion:** With the grid focused on frame 4 of 8 frames, Home moves frame focus to frame 1 and End moves it to frame 8. Fails when Home does not give frame 1 or End does not give frame 8.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), grid_focused(), frames(8), frame_focused(4)].
do := [key("Home"), key("End")].
expect := [focused_frame_after_home == 1, focused_frame_after_end == 8].
```

### REQ-UI-2682 — Grid accessible names
- **Statement:** The timeline grid is a `grid`, and each cell is a `gridcell` whose accessible name describes the frame, the layer and the cel, or is "empty".
- **Priority:** must

#### AC-UI-2682.1 — Cell names
- **Criterion:** In a timeline with an image cel on layer "Shading" at frame 3 linked to frame 1, the grid has role `grid`, the cell at that crossing has role `gridcell` and accessible name "Frame 3, layer Shading, image cel, linked to frame 1", and an empty crossing has the accessible name "empty". Fails when a role or a name differs from these.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), timeline_fixture(linked_cel("Shading", frame(3), linked_to(1)))].
do := [read_accessibility_tree("ui:panel.timeline")].
expect := [grid_role == "grid", cell_role_at("Shading", 3) == "gridcell", cell_name_at("Shading", 3) == "Frame 3, layer Shading, image cel, linked to frame 1", empty_crossing_name == "empty"].
```

### REQ-UI-2683 — No sprite state of the timeline
- **Statement:** With no active sprite the timeline's tab reads `Timeline`, its toolbar is drawn with every control disabled, and the text "No sprite is active. Open or create a sprite." stands centred in place of the grid.
- **Priority:** must

#### AC-UI-2683.1 — Tab, toolbar and text without a sprite
- **Criterion:** With no active sprite, the timeline's tab reads "Timeline", the body has no title row, the toolbar's 16 controls are drawn and every one is disabled, the body shows the text "No sprite is active. Open or create a sprite." and no grid cell is drawn. Fails when the tab text differs, a title row is drawn, a toolbar control is missing or enabled, the body text differs or a grid cell is drawn.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), no_active_sprite()].
do := [open_timeline()].
expect := [tab_text == "Timeline", title_row_count == 0, toolbar_control_count == 16, toolbar_enabled_count == 0, body_text == "No sprite is active. Open or create a sprite.", grid_cell_count == 0].
```

### REQ-UI-2697 — The start-up timeline is a visible frames x layers grid
- **Statement:** With a sprite active the timeline draws, below its 32-point toolbar of three left-aligned groups (playback; frame and layer editing; view options), a header row in the rows' tone, set apart by the grid line under it, with the eye, lock and mode column icons as its first three cells, a name cell holding the Onion skin, Layer properties and Expand or collapse all groups option cells, and one numbered cell per drawn frame, then one `raised` row per layer whose eye, lock and mode are frameless cell controls with their glyphs, in cells of the same grid; the grid ends at the last frame and the body beside and below it is the `grid_field`; a 1-point `grid_line` line on every cell edge, the layer columns and the name column included, one line per edge; no line around the toolbar; New frame and New layer drawn at every width, other controls overflowing one at a time from the end into an overflow button with the chevron glyph right after the last drawn control; a 12-point dot for each cel and nothing on an inactive empty crossing; the active layer's row (every cell of it) and the current frame's header cell in the muted slate `grid_cross` with a 2-point `accent` bar (at the row's left edge, along the header cell's top), the current frame's column tinted `grid_cross`, the active cell filled the lighter `cel_active` with its dot or a bright ring, one 1-point `grid_line` outline enclosing the grid and its field, and the playback head drawn at the current frame; while the sprite has one frame one hint line stands below the grid; there is no title row, no footer, and no tag band while the sprite has no tags.
- **Priority:** must

#### AC-UI-2697.1 — A new sprite's timeline
- **Criterion:** In the view of the start-up window at 1920 x 1080 with a new 64 x 64 transparent sprite (one layer, one frame), the timeline body holds: 13 toolbar controls, each with a non-empty accessible name and a picture or a text face, the editing group from x 160 (New frame at x 160, Delete at x 272), the view group from x 312, and no node of the toolbar band other than its controls, its two group rules and the readout (no band fill, no edge line); one `grid_field` fill over the body below y 32 (beside and below the grid included) and one `raised` fill of the cells over the header row and the layer rows; the header row at body y 32 in the rows' tone with the grid line under it across every cell, with the text `1` in `text_primary` in a 24 x 24 cell filled `grid_cross` with a 2-point `accent` bar along its top, and in its name cell exactly the three option `CellButton`s 42020, 42043 and 42044 at x 75, 99 and 123; the row of `Layer 1` at body y 56, filled `grid_cross` in every cell from x 3 with a 2-point `accent` bar at x 3 to 4, its name cell plain with no fill or bar of its own, with three `CellButton`s at x 3, 27 and 51 (23 x 23) whose pictures are `ui:glyph.eye`, `ui:glyph.unlock` and `ui:glyph.mode_normal`; one cel region (id 1000000) with a 12 x 12 dot over the cell's `cel_active` fill, and no outline; grid lines at x 2, 26, 50, 74, 208 and up to body x 232 (one column of 24 from x 208) and no grid line, dot or ring right of x 233; a 2-point `accent` playback head at x 208; one 1-point `grid_line` outline enclosing the field below the toolbar; the hint "One frame. Alt+N adds a frame, Shift+N adds a layer. Each dot is a cel." on the body's content line; and no text "Timeline: " and no node in body y 24 to 32 other than the toolbar's. Fails when any of these is missing or differs, or a title row, tag band or empty frame column is drawn.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), window(1920, 1080), new_sprite(64, 64, transparent)].
do := [read_view_dump()].
expect := [toolbar_control_count == 13, toolbar_controls_unnamed == 0, toolbar_button_x(42010) == 160, toolbar_button_x(42014) == 272, toolbar_button_x(42021) == 312, toolbar_band_fills == 0, toolbar_edge_lines == 0, body_field == "grid_field", body_field_covers_body == true, cells_fill == "raised", header_fill == "raised", header_rule_full_width == true, header_cell_text(0) == "1", header_cell_fill(0) == "grid_cross", header_cell_bar(0) == "accent", header_name_cell_controls == [42020, 42043, 42044], header_name_cell_control_x == [75, 99, 123], row_cells_fill("Layer 1") == "grid_cross", row_bar("Layer 1") == "accent", row_bar_x("Layer 1") == 3, row_name_cell_fills("Layer 1") == 0, row_icon_buttons("Layer 1") == ["ui:glyph.eye", "ui:glyph.unlock", "ui:glyph.mode_normal"], row_icon_x("Layer 1") == [3, 27, 51], row_icon_w("Layer 1") == [23, 23, 23], header_icon_x == [3, 27, 51], cel_region_exists(1000000) == true, cel_dot_size(1000000) == 12, active_cel_fill == "cel_active", active_cel_outlines == 0, grid_right_body_x == 232, marks_right_of_grid == 0, playback_head_x == 208, playback_head_token == "accent", field_outline_token == "grid_line", hint_text == "One frame. Alt+N adds a frame, Shift+N adds a layer. Each dot is a cel.", title_row_count == 0, tag_band_drawn == false].
```

#### AC-UI-2697.2 — Grid lines, cels, rings and the cross-hair
- **Criterion:** For 100 generated sprites of 1 to 8 layers and 1 to 12 frames with random cels, the drawn grid has exactly `cols + 1 + 4` vertical `grid_line` lines (`cols + 1` frame column edges, the first at `NAME_COL_W`, plus the four lines at x 2, 26, 50 and 74) from the header's top to the last row's bottom and `rows + 2` horizontal lines from x 2 to the grid's right end across every cell, the name column included (the header's top and bottom and every row's bottom), each edge drawn once, every crossing with a cel has one 12-point dot and every crossing without one has no dot and no ring except the active empty crossing's `text_primary` ring, the current frame's column and the active layer's row are tinted `grid_cross` (not `hover`) at every other crossing, exactly one crossing (the active layer at the current frame) is filled `cel_active`, with its dot or a `text_primary` ring, and no crossing carries an outline, and no grid line, fill or mark lies right of the last frame's column or below the last drawn row. Fails when any count differs or any mark lies outside the grid.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), generated(100, "sprites of 1 to 8 layers and 1 to 12 frames with random cels")].
do := [read_view_dump_each()].
expect := [vertical_grid_lines == cols + 1 + 4, horizontal_grid_lines == rows + 2, horizontal_line_x0 == 2, doubled_line_pixels == 0, dots == cel_crossings, rings == active_empty_crossings, inactive_rings == 0, active_ring_token == "text_primary", cross_tint_token == "grid_cross", cross_tinted_crossings == rows + cols - 2, active_filled_crossings == 1, outlined_crossings == 0, filled_crossings == 0, marks_outside_grid == 0].
```

#### AC-UI-2697.3 — The hint disappears with the second frame
- **Criterion:** With a sprite of one frame the hint line is drawn; after one New frame (Alt+N or the toolbar button 42010) the sprite has two frames, the header shows `1` and `2` (every frame numbered at the default zoom) and no hint is drawn. Fails when the hint is missing with one frame, present with two, or a frame number is missing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), new_sprite(64, 64, transparent)].
do := [read_view_dump(), click("ui:42010"), read_view_dump()].
expect := [hint_drawn_before == true, frame_count_after == 2, header_texts_after == ["1", "2"], hint_drawn_after == false].
```

#### AC-UI-2697.4 — The tag band exists only with tags
- **Criterion:** With no tag the header row starts at body y 32 and no node is drawn in the tag band; with the tag "walk" over frames 1 to 3 the tag band is drawn at body y 32 to 52, the header row starts at y 52 and the first layer row at y 76. Fails when a tag band is drawn without tags or the rows do not move by the band's 20 points with one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(2), frames(3))].
do := [read_view_dump(), add_tag("walk", frames(1, 3)), read_view_dump()].
expect := [header_y_without_tags == 32, tag_band_nodes_without_tags == 0, tag_band_y_with_tag == [32, 52], header_y_with_tag == 52, first_row_y_with_tag == 76].
```

#### AC-UI-2697.5 — The timeline is as high as its content
- **Criterion:** At 1920 x 1080 and 1024 x 640 with a new sprite (one layer, no tags) the timeline body is 128 points high (toolbar 32, header 24, three row slots), after New layer twice (three layers) it is 152, and no node of the timeline lies below the body's bottom edge; with 40 layers at 1024 x 640 the timeline group is half of the centre column's split (277 points). Fails when a height differs or a node crosses the body's bottom.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), window(1920, 1080), window(1024, 640), new_sprite(64, 64, transparent)].
do := [read_view_dump()].
expect := [timeline_body_h == 128, timeline_body_h_after(new_layer(2)) == 152, timeline_nodes_below_body == 0, timeline_group_h_with_layers(40) == 277].
```

### REQ-UI-2698 — Layers are listed in the timeline
- **Statement:** In the pixel_edit workspace the timeline is the one list of layers: each row carries the layer's eye, lock, mode and name as the first cells of the row, beside its cels, the toolbar holds New layer, New group, Duplicate and Delete, and no panel of `preset(pixel_edit)` lists the layers a second time (ADR-1648).
- **Priority:** must

#### AC-UI-2698.1 — One layer list in the pixel editor
- **Criterion:** In the start-up view of the pixel_edit workspace at 1920 x 1080 and 1366 x 768, after New layer, exactly one panel draws a row per layer (the timeline, rows `36000 + R`), the left dock's tabs are `Palettes`, `Tilesets` and `Brushes`, and no node with an id of 30000 to 35999 (the layer hierarchy panel's rows and buttons) is drawn. Fails when a second layer list is drawn or the left dock holds `Layer hierarchy`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), window_sizes([size(1920, 1080), size(1366, 768)])].
do := [click("ui:42011"), read_view_dump()].
expect := [panels_with_layer_rows == ["ui:panel.timeline"], timeline_layer_rows == 2, left_dock_tabs == ["Palettes", "Tilesets", "Brushes"], nodes_in_id_range(30000, 35999) == 0].
```

#### AC-UI-2698.2 — New layer from the timeline toolbar
- **Criterion:** A click on the toolbar button New layer (42011) sends one `cmd:layer.create` of an image layer named `Layer 2` above the active layer, and the timeline then has two rows with `Layer 2` first (row 0). Fails when no command or more than one is sent, or the row order differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), new_sprite(64, 64, transparent)].
do := [click("ui:42011")].
expect := [envelopes_sent == 1, command_sent == "cmd:layer.create", row_names == ["Layer 2", "Layer 1"]].
```

### REQ-UI-2699 — Layer Properties dialog
- **Statement:** Shift+P, a double-click on a timeline row's name and `ui:menu.layer.properties` open the Layer Properties dialog of the active layer, whose OK sends one `cmd:layer.set_properties` naming only the changed fields and whose Cancel sends nothing.
- **Priority:** must

#### AC-UI-2699.1 — Shift+P opens the dialog and OK sends the changed fields
- **Criterion:** With the layer "Shading" active, Shift+P opens the Layer Properties dialog with Name "Shading"; setting Opacity to 128 and Mode to Multiply and pressing OK sends one `cmd:layer.set_properties` whose patch names exactly `opacity` and `blend`; opening it again and pressing Cancel sends no envelope. Fails when the dialog does not open, the patch names another field, or Cancel sends an envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), active_layer("Shading")].
do := [key("Shift+P"), set_field("Opacity", 128), choose("Mode", "Multiply"), press("OK"), key("Shift+P"), press("Cancel")].
expect := [dialog_opened == true, dialog_name_field == "Shading", envelopes_after_ok == 1, payload_field_set == ["blend", "opacity"], envelopes_after_cancel == 0].
```

### REQ-UI-2700 — Row icon cells
- **Statement:** The eye, lock and layer mode of every layer row, and the header's column and option icons, are frameless cell controls (`CellButton`) in cells of the grid: nothing is drawn round a control at rest, every cell edge is one shared 1-point `grid_line` line through the layer columns and the name column, a header cell has the x and width of the row cell below it, the active row is one `grid_cross` band with the 2-point `accent` bar at its left edge, the field beside and below the cells is the `grid_field`, and an enabled cell control fills the whole cell interior on hover, held and latched, to its edges (ADR-1648 item 13).
- **Priority:** must

All checks of REQ-UI-2700 but the last run on one golden render of **three layers**, at 1920 x 1080, Standard density, dark and light: one active, visible and unlocked; one inactive, hidden and locked; one group row (its mode cell empty). In the golden render the cells are drawn disabled (WG-7010).

#### AC-UI-2700.1 — No box round a control at rest
- **Criterion:** No pixel inside the interiors of the eye, lock and mode cells of the inactive layer's row differs from `raised` except glyph pixels, and the same holds for the six header cells' interiors; no pixel of `selected_fill` or `selected_edge` appears in the eye or lock cell of any row in either visible or locked state. Fails when a frame, fill or accent pixel is found in an interior.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), active_layer(0), hidden_layer(1), locked_layer(1), group_layer(2)), themes([Dark(), Light()])].
golden := stored_golden_image(criterion("AC-UI-2700.1")).
tolerance := exact.
expect := [non_glyph_pixels_differing_from("raised", inactive_row_icon_cells) == 0, non_glyph_pixels_differing_from("raised", header_icon_cells) == 0, selected_fill_pixels_in_eye_and_lock_cells == 0].
```

#### AC-UI-2700.2 — One shared line per edge
- **Criterion:** Vertical `grid_line` runs exist at exactly x 2, 26, 50, 74 and 208 from `HEADER_Y` to the last row's bottom, each exactly 1 point wide, and horizontal runs at the header's top and at each row edge from x 2 across every cell, each 1 point high, except the playback head's 2 points at the current frame's column (x 208 and 209, and the top line there); no `grid_line` pixel has a `grid_line` neighbour across the line's width; no vertical `grid_line` run exists between x 3 and x 25 (the doubled outline) and none between x 27 and 49 other than glyph pixels; the pixel row at the outline's top above each header icon cell is `grid_line`, and the row below the last row is `grid_line` across x 2 to 74. Fails when a line is missing, doubled, wider than 1 point, interrupted by a control or absent under the last row.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), frames(4), group_layer(2)), themes([Dark(), Light()])].
golden := stored_golden_image(criterion("AC-UI-2700.2")).
tolerance := exact.
expect := [vertical_line_x == [2, 26, 50, 74, 208], vertical_line_width == 1, horizontal_lines_from_x == 2, horizontal_line_height == 1, adjacent_grid_line_pixels == 0, outline_top_above_header_icons == "grid_line", bottom_line_x_range == [2, 74]].
```

#### AC-UI-2700.3 — Header x equals row x
- **Criterion:** In the view dump the three header icon cell controls (42040, 42041, 42042) have the same x and width as the first row's eye, lock and mode (x 3, 27 and 51, width 23), the height `ROW_H − 1` at their own `y + 1`, the option cell controls 42020, 42043 and 42044 are at x 75, 99 and 123 with width 23, and no rectangle of an icon cell overlaps another; `expect layout` reports no finding at 1920 x 1080, at 1024 x 640 and at Compact density. Fails when an x differs or two rectangles overlap.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), window(1920, 1080), window(1024, 640), new_sprite(64, 64, transparent), density(Compact())].
do := [read_view_dump(), expect_layout()].
expect := [header_icon_x == row_icon_x("Layer 1"), header_icon_w == [23, 23, 23], header_option_x == [75, 99, 123], icon_cell_overlaps == 0, layout_findings == 0].
```

#### AC-UI-2700.4 — Glyphs are centred
- **Criterion:** The bounding box centre of each glyph in the header and the rows is within 1 point of its cell interior's centre, and the header and the row glyph of the same icon have the same offset from their cell's interior origin. Fails when a glyph is off centre or header and row differ.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), group_layer(2))].
golden := stored_golden_image(criterion("AC-UI-2700.4")).
tolerance := exact.
expect := [glyph_centre_within_1pt == true, header_row_glyph_offset_difference_pt == 0].
```

#### AC-UI-2700.5 — The active row is one band
- **Criterion:** In the active row, every interior pixel of every cell (the three icon cells, the name cell, the frame cells) that is not a glyph, name text, dot, ring, bar or the active cel is `grid_cross`; a 2-point `accent` bar spans x 3 to 4 over the row's interior height; the name cell has no pixel of `accent` and no fill of its own. Fails when a cell shows another fill, the bar is elsewhere or the name cell carries a bar.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), active_layer(0), frames(4))].
golden := stored_golden_image(criterion("AC-UI-2700.5")).
tolerance := exact.
expect := [active_row_other_pixels == "grid_cross", accent_bar_x == [3, 4], accent_bar_h == "row_interior", name_cell_accent_pixels == 0].
```

#### AC-UI-2700.6 — The state of eye and lock is the glyph only
- **Criterion:** The eye cells of a visible and a hidden layer, and the lock cells of an unlocked and a locked layer, have the same pixels at rest apart from the glyph. Fails when any non-glyph pixel differs.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(2), hidden_layer(1), locked_layer(1))].
golden := stored_golden_image(criterion("AC-UI-2700.6")).
tolerance := exact.
expect := [eye_cells_differ_outside_glyph == 0, lock_cells_differ_outside_glyph == 0].
```

#### AC-UI-2700.7 — The field beside and below the cells
- **Criterion:** Inside the outline, right of the grid (x 607 and right, at 1920 x 1080) and below the last row, every pixel that is not text or a line is `grid_field`, the cells are `raised`, and `grid_field` differs from `raised` by 1.25:1 in the dark theme and 1.15:1 in the light theme. Fails when the area is `raised` or any other colour.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), frames(4)), themes([Dark(), Light()])].
golden := stored_golden_image(criterion("AC-UI-2700.7")).
tolerance := exact.
expect := [field_pixels == "grid_field", cell_pixels == "raised", field_to_cell_contrast_dark == 1.25, field_to_cell_contrast_light == 1.15].
```

#### AC-UI-2700.8 — Compact, light and the narrow window
- **Criterion:** At Compact density (`ROW_H` 20) the icon cells are 20 wide and 20 high and the checks AC-UI-2700.1 to AC-UI-2700.7 hold with 20 for 24 and the Compact column lines (x 2, 22, 42, 62); the same checks hold with the light theme tokens; at 1024 x 640 the header's name cell holds its three option cells, none clipped, and the toolbar holds no node with the id of a moved option (42020, 42043, 42044). Fails when any check fails at one of these settings.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.timeline"), timeline_fixture(layers(3), frames(4), group_layer(2)), density(Compact()), themes([Dark(), Light()]), window(1024, 640)].
golden := stored_golden_image(criterion("AC-UI-2700.8")).
tolerance := exact.
expect := [icon_cell_size_compact == [20, 20], compact_column_lines == [2, 22, 42, 62], header_option_cells_clipped == 0, toolbar_nodes_with_moved_ids == 0].
```

#### AC-UI-2700.9 — An enabled cell control fills its whole interior
- **Criterion:** In the Noema host test of one `CellButton` in a 24 x 24 tile (`hover <id>` and `hold <id>` verbs): hovering fills exactly x 1 to 23, y 1 to 23 of the tile, every pixel of the rectangle to its edges, with the hover fill and changes no pixel outside it or inside the glyph; holding fills the same rectangle with the pressed fill and the glyph is at the same pixel position as at rest; `selected` fills it with the pressed fill at rest, and a hovered selected cell keeps the pressed fill; disabled: no fill on hover or hold and the glyph in the disabled palette, and at rest no pixel inside the rectangle differs from the surface behind it except glyph pixels; keyboard focus draws a 1-point ring inset 2 inside the rectangle on all four sides and nothing outside it. Fails when a state fills less than the whole interior, paints outside it, moves the glyph, or the focus ring lands on a line or a neighbour.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [noema_host_test("cell_button_fills_its_whole_rectangle_and_paints_nothing_at_rest")].
do := [hover(), hold(), select(), disable(), focus()].
expect := [hover_fill_rect == rect(1, 1, 23, 23), hold_fill_rect == rect(1, 1, 23, 23), glyph_moves_when_held == false, selected_hover_fill == "pressed", disabled_fill_pixels == 0, rest_non_glyph_pixels == 0, focus_ring_inset == 2, focus_pixels_outside_rect == 0].
```

### TEST-UI-2423 — Zoom is view state
- **Verifies:** AC-UI-2423.1, AC-UI-2423.2, AC-UI-2423.3, AC-UI-2423.4, AC-UI-2423.5
- **Method:** ui-interaction

### TEST-UI-2424 — Footer and layer selection
- **Verifies:** AC-UI-2424.1, AC-UI-2424.2
- **Method:** ui-interaction

### TEST-UI-2425 — Timeline chords
- **Verifies:** AC-UI-2425.1, AC-UI-2425.2, AC-UI-2425.3, AC-UI-2425.4
- **Method:** unit, integration, static-analysis and ui-interaction

### TEST-UI-2426 — Announcement rate
- **Verifies:** AC-UI-2426.1
- **Method:** ui-interaction

### TEST-UI-2427 — Layer mode indicator
- **Verifies:** AC-UI-2427.1, AC-UI-2427.2, AC-UI-2427.3, AC-UI-2427.4, AC-UI-2427.5, AC-UI-2427.6, AC-UI-2427.7
- **Method:** golden-image and unit

### TEST-UI-2428 — Linked cel stripe
- **Verifies:** AC-UI-2428.1, AC-UI-2428.2, AC-UI-2428.3
- **Method:** golden-image and property

### TEST-UI-2429 — Tag handles
- **Verifies:** AC-UI-2429.1, AC-UI-2429.2, AC-UI-2429.3, AC-UI-2429.4, AC-UI-2429.5, AC-UI-2429.6, AC-UI-2429.7, AC-UI-2429.8, AC-UI-2429.9, AC-UI-2429.10
- **Method:** property and ui-interaction

### TEST-UI-400 — Grid metrics
- **Verifies:** AC-UI-400.1, AC-UI-400.2, AC-UI-400.3, AC-UI-400.4
- **Method:** golden-image

### TEST-UI-401 — Label step
- **Verifies:** AC-UI-401.1
- **Method:** unit

### TEST-UI-402 — View state
- **Verifies:** AC-UI-402.1
- **Method:** integration

### TEST-UI-403 — Tag and onion bands
- **Verifies:** AC-UI-403.1
- **Method:** golden-image

### TEST-UI-404 — Cell commands
- **Verifies:** AC-UI-404.1
- **Method:** ui-interaction

### TEST-UI-2680 — Selection gestures
- **Verifies:** AC-UI-2680.1, AC-UI-2680.2, AC-UI-2680.3, AC-UI-2680.4
- **Method:** ui-interaction

### TEST-UI-2681 — Timeline keyboard
- **Verifies:** AC-UI-2681.1, AC-UI-2681.2, AC-UI-2681.3, AC-UI-2681.4, AC-UI-2681.5, AC-UI-2681.6, AC-UI-2681.7, AC-UI-2681.8, AC-UI-2681.9
- **Method:** ui-interaction

### TEST-UI-2682 — Grid accessible names
- **Verifies:** AC-UI-2682.1
- **Method:** ui-interaction

### TEST-UI-2683 — No sprite state
- **Verifies:** AC-UI-2683.1
- **Method:** ui-interaction

### TEST-UI-2697 — Start-up grid
- **Verifies:** AC-UI-2697.1, AC-UI-2697.2, AC-UI-2697.3, AC-UI-2697.4, AC-UI-2697.5
- **Method:** ui-interaction and property, by the e2e scenario `tools/eidovra-e2e/scenarios/ui/animation-timeline-panel.yaml` and the view dump of the build check

### TEST-UI-2698 — One layer list
- **Verifies:** AC-UI-2698.1, AC-UI-2698.2
- **Method:** ui-interaction, by the e2e scenarios `layer-row-select.yaml` and `layer-row-toggle.yaml`

### TEST-UI-2699 — Layer Properties dialog
- **Verifies:** AC-UI-2699.1
- **Method:** ui-interaction

### TEST-UI-2700 — Row icon cells
- **Verifies:** AC-UI-2700.1, AC-UI-2700.2, AC-UI-2700.3, AC-UI-2700.4, AC-UI-2700.5, AC-UI-2700.6, AC-UI-2700.7, AC-UI-2700.8, AC-UI-2700.9
- **Method:** golden-image, ui-interaction and integration (the host test of the `CellButton` in Noema's `ui.rs`)

## 7. The body as definitions (WG-6736, WG-7007)

`view.timeline(State, W, H)` is the body of `ui:panel.timeline` (group 3 of `preset(pixel_edit)`), at the body rectangle `view.body_x(W, 3)`, `view.body_y(H, view.timeline_fit(S), 3)`, `view.body_w(W, 3)`, `view.body_h(H, view.timeline_fit(S), 3)`,
with the geometry of the Metrics table and the spacing of `design-system/tokens.md` section 4.1 (ADR-1647): every inset, gap and height below is a token or derived from one, and section 7 is
the rule where the prose of this file is shorter. `column_w` is 24, the default zoom step (`PanelLocalState::zoom_step` is not part of the state `view` reads: `UiState.panel_states`
holds `PanelUiState`, ledger of WG-6736). The body draws, in this order:

1. **The toolbar** (`view.timeline_toolbar`), with no band fill and no edge line (it stands on the body's `panel`; rule "Bands by surface" of `design-system/tokens.md` section 4.1), and a `Group` named
   "Timeline toolbar" holding the 13 toolbar controls of the Controls table in three tight left-aligned groups: playback from `ds.content_inset`; frame and layer editing (New frame, New layer, New group,
   Duplicate, Delete) and view options (Loop, Zoom, Configure) each `ds.group_gap` after the previous group with `view.bar_rule` at the
   centre of the gap; then the readout (`Frame <n> of <count> · <duration> ms`, with "· <k> frames, <j> cels selected" while `selection.items` holds frames or cels), left-aligned `ds.group_gap`
   after the view group and clipped at the right content line (`view.timeline_readout_node`). The toolbar's order is `view.timeline_bar_codes`; its essential controls are New frame
   and New layer (`view.timeline_bar_essential`), always drawn. When the controls do not fit, the other controls leave one at a time from the end of that order (`view.timeline_bar_cut`,
   the largest prefix that fits with the menu; positions are closed forms over the order, `view.timeline_bar_x`, since a group is never emptied before the groups after it), the controls left close up in order, and the overflow button (`view.toolbar_more`, a `Dropdown` with the face of `ui:glyph.toolbar_more`, id `42100 + K` for the cut `K`) stands `ds.space.xs` after the last control drawn,
   its options the controls that left, in order, each with its icon, name and enabled state (`view.timeline_more_items`); a choice presses the control it names (`view.timeline_more_code`, `app.choice_step`); a group rule is drawn only between two drawn controls of different groups (`view.timeline_rule_acc`), and the
   readout only while every control is drawn (metrics row "Toolbar, narrow"). Each
   button is a `FaceButton` with its icon (`view.timeline_tool_icon`), the accessible name "<action> (<key>)" and the tooltip "<action>\t<key>" (`view.timeline_tool_tip`); the transport
   buttons carry the reason "One frame" in their tooltip while the sprite has one frame. New layer (42011) and New frame (42010) are enabled with an active sprite; every other control
   is drawn disabled, because its command is not formalised or its rule reads the set of selected layers (route table of `architecture/runtime.md` section 2.2a). With no active sprite
   every control is disabled and the readout is empty.
2. **The tag band** (`view.timeline_tag_node`), only when the sprite has tags: for each tag in id order, a rectangle in the tag's `colour` over the columns from its `from` frame to its
   `to` frame (clipped to the drawn columns) and its name, `TAG_H` high at `By + view.toolbar_h`.
3. **The grid field** (one `grid_field` fill over the body below the toolbar, then the `raised` fill of the cells, `view.timeline_cells`, over the header row and the layer rows, `view.timeline_body`), **the current frame's column tint** (`grid_cross`, across the rows) and **the header row** (`view.timeline_header`) at `view.timeline_head_y`, in the rows' tone, set apart by the grid line under it and its frame numbers:
   the eye, lock and mode column icons as the first three cells of the header, at the same x and width as the rows' cells (disabled `CellButton`s 42040 to 42042 in `text_primary` over each cell's interior, the mode column's glyph `mode_continuous`), the name cell
   holding the three option cells Onion skin (42020), Layer properties (42043) and Expand or collapse all groups (42044) (disabled `CellButton`s from x 75, `ROW_H` apart; no label, a header label reads as a layer of that name), and for each drawn frame column `c` its number `c + 1` centred in the cell, the current frame's cell filled `grid_cross` with a 2-point `accent` bar along its top
   and its number `Strong` in `text_primary`, the others in `text_secondary`.
4. **The layer rows** (`view.timeline_row`), one `Region` per layer row `r` (id `36000 + r`, the row's rectangle from `ds.row_inset` to the grid's right end, named "Select layer
   <name>", selected when the layer is the active layer or picked) holding the row's cells and cels: the active row's band (one `grid_cross` fill over every cell of the row from x 3, the icon cells, the name cell and the grid; the 2-point `accent` bar at x 3 to 4 is a node after the cells' controls, so a hovered first cell's fill shows from x 5; the name `Strong` in `text_primary`), the eye
   (`40000 + 2 r`, a `CellButton`, `ui:glyph.eye` or `ui:glyph.eye_closed`, never `selected`: the state is the glyph), the lock (`40001 + 2 r`, `ui:glyph.lock` or `ui:glyph.unlock`, never `selected`), the layer
   mode on an image layer row (`41000 + r`, a `CellButton`, section 8; the mode cell of a group or tilemap row holds no node), the name at `NAME_X` indented `INDENT_W` per level with the group's disclosure mark (`v` expanded, `>` collapsed), `Strong`
   when picked, and then for each drawn frame column the crossing (`view.timeline_crossing`): where a cel exists, a `Region` over the cell (id `1000000 + 1000 r + c`,
   named "Cel <layer>, frame <n>", selected when the cel is the primary selected item) holding the cel's 12-point dot and, for a linked cel, the 2-point
   `accent` stripe of section 8; where none exists, nothing; and at the crossing of the active cel, or of the primary selected cel, the
   lighter `cel_active` fill inside the grid lines (`view.timeline_active_fill`), drawn under its dot, or under its ring drawn in `text_primary` where it has no cel. The eye, lock and mode cell controls are drawn disabled in this version
   (WG-7010: `cmd:layer.set_properties` is not formalised; route table of `architecture/runtime.md` section 2.2a).
5. **The grid lines** (`view.timeline_lines`): one 1-point `grid_line` line per cell edge, shared by the two cells it separates: the vertical lines at x 2, 26, 50 and 74 (`view.timeline_ctl_x(0)` to `(3)`) and at every frame column edge from `NAME_COL_W`, from the header's top to the last row's bottom, and the horizontal lines at every row edge, the header's top and the last row's bottom included, from x 2 (`ds.row_inset`) across every cell, the name cell included, to the last frame's right edge, over the cells, so the header is set apart from the rows by a line, as in classic editing; and the field's outer outline (1 point of `grid_line`, `ds.row_inset` inside the body's left, right and bottom edges and along the toolbar's bottom), whose left edge is the first column line and, with no tags, whose top edge is the header's top line, so it encloses the grid and its field as one widget with no second line beside the first (ADR-1648 items 12c and 13a).
6. **The playback head**: 2 points of `accent` at the left edge of the current frame's column, from the header's top to the last row's bottom. The current frame is `view.active_frame`
   (`view-models.md` section 1), or the first frame while it is `None`, so the head is always drawn while a sprite is active.
7. **The hint**, while the sprite has one frame and its row slot fits in the body: the States text in `text_secondary` at `ds.size.small`, on the body's content line, one row slot below
   the last row; where the body is narrower than 480 points of text, the short form "Alt+N adds a frame, Shift+N a layer.". The readout is drawn only where 64 points are free for it.

The columns drawn are the frames that end before the right content line, and nothing is drawn right of the last of them; the rows those that end above the body's bottom. With no active sprite the body is the toolbar, every control
disabled, and the States text centred in the rest of the body (REQ-UI-2683). The moving playback head that follows `qry:frame.playback_at`, the onion band and the group rows' cel
marks are not drawn (ledger of WG-6736).

**Names for semantic addressing (WG-7001).** Every interactive node has a stable name in the lowercase kebab-case of the addressing rule, so the view ports to the
addressed form `At(std.ui.name(...), ...)` mechanically: the toolbar is the scope `timeline/toolbar` with `first-frame`, `prev-frame`, `play`, `next-frame`, `last-frame`,
`new-frame`, `new-layer`, `new-group`, `duplicate-layer`, `delete-layer`, `loop`, `zoom`, `configure` and its overflow button `more`; the header is the scope
`timeline/header` with `eye-all`, `lock-all`, `mode-all`, `onion`, `layer-properties` and `groups-toggle`; each layer row is the region `timeline/layer#<id>` keyed by the layer's id, holding `eye`, `lock`, `mode` and, per
frame, `cel#<frame id>` (`timeline/layer#<id>/cel#<frame id>`). The numeric ids of this section are the current form of those names (`view.timeline_bar_ad` gives each toolbar button its literal name and id, since an addressed name is a string literal).

```noema view.timeline
def view.frame_index :: array(id(frame)) -> id(frame) -> int -> int.
view.frame_index(Order, F, I) :=
    ( I >= array.len(Order) -> 0 - 1 ; ( array.at(Order, I) == F -> I ; view.frame_index(Order, F, I + 1) ) ).

def view.cel_find :: array(cel) -> id(layer) -> id(frame) -> int -> int.
view.cel_find(Cs, L, F, I) :=
    ( I >= array.len(Cs) -> 0 - 1
    ; ( layer(array.at(Cs, I)) == L and frame(array.at(Cs, I)) == F -> I ; view.cel_find(Cs, L, F, I + 1) ) ).

def view.primary_is_cel :: option(selection_target) -> id(layer) -> id(frame) -> bool.
view.primary_is_cel(Primary, L, F) :=
    case(Primary,
         [ None() => false
         , Some(Target) => case(Target, [ Cel(La, Fr) => La == L and Fr == F, _ => false ]) ]).

def view.timeline_name :: int -> str.
view.timeline_name(Id) :=
    ( Id == 42000 -> "timeline/toolbar/first-frame" ; Id == 42001 -> "timeline/toolbar/prev-frame" ; Id == 42002 -> "timeline/toolbar/play"
    ; Id == 42003 -> "timeline/toolbar/next-frame" ; Id == 42004 -> "timeline/toolbar/last-frame" ; Id == 42010 -> "timeline/toolbar/new-frame"
    ; Id == 42011 -> "timeline/toolbar/new-layer" ; Id == 42012 -> "timeline/toolbar/new-group" ; Id == 42013 -> "timeline/toolbar/duplicate-layer"
    ; Id == 42014 -> "timeline/toolbar/delete-layer" ; Id == 42020 -> "timeline/header/onion" ; Id == 42021 -> "timeline/toolbar/loop"
    ; Id == 42030 -> "timeline/toolbar/zoom" ; Id == 42031 -> "timeline/toolbar/configure" ; Id == 42040 -> "timeline/header/eye-all"
    ; Id == 42041 -> "timeline/header/lock-all" ; Id == 42042 -> "timeline/header/mode-all"
    ; Id == 42043 -> "timeline/header/layer-properties" ; Id == 42044 -> "timeline/header/groups-toggle"
    ; Id >= 1000000 -> "timeline/layer#<id>/cel#<frame id>" ; Id >= 41000 and Id < 42000 -> "timeline/layer#<id>/mode"
    ; Id >= 40000 and Id < 41000 -> ( Id rem 2 == 0 -> "timeline/layer#<id>/eye" ; "timeline/layer#<id>/lock" )
    ; Id >= 36000 and Id < 37000 -> "timeline/layer#<id>" ; "" ).

def view.timeline_head_w :: int.
view.timeline_head_w := 208.

def view.timeline_name_x :: int.
view.timeline_name_x := ds.row_inset + 3 * ds.control_slot_h + ds.content_inset.

def view.timeline_ctl_x :: int -> int.
view.timeline_ctl_x(K) := ds.row_inset + K * ds.control_slot_h.

def view.timeline_col_w :: int.
view.timeline_col_w := 24.

def view.timeline_row_h :: int.
view.timeline_row_h := ds.control_slot_h.

def view.timeline_tag_h :: sprite -> int.
view.timeline_tag_h(S) := ( map.size(tags(S)) == 0 -> 0 ; 20 ).

def view.timeline_fit_rows :: sprite -> int.
view.timeline_fit_rows(S) := 1 + max(view.layer_list_size(S, root_layers(S), 0) + 1, 3).

def view.timeline_fit :: sprite -> int.
view.timeline_fit(S) :=
    ds.gutter + 2 + shell.ref_tab_strip_h + view.toolbar_h + view.timeline_tag_h(S) + view.timeline_row_h * view.timeline_fit_rows(S).

def view.timeline_fit_none :: int.
view.timeline_fit_none := ds.gutter + 2 + shell.ref_tab_strip_h + view.toolbar_h + 3 * view.timeline_row_h.

def view.timeline_head_y :: i32 -> sprite -> int.
view.timeline_head_y(H, S) := view.body_y(H, view.timeline_fit(S), 3) + view.toolbar_h + view.timeline_tag_h(S).

def view.timeline_grid_y :: i32 -> sprite -> int.
view.timeline_grid_y(H, S) := view.timeline_head_y(H, S) + view.timeline_row_h.

def view.timeline_cols :: i32 -> sprite -> int.
view.timeline_cols(W, S) :=
    max(0, min(array.len(frame_order(S)), (view.body_w(W, 3) - view.timeline_head_w - ds.content_inset) / view.timeline_col_w)).

def view.timeline_rows :: i32 -> sprite -> int.
view.timeline_rows(H, S) :=
    max(0, min(view.layer_list_size(S, root_layers(S), 0),
               (view.body_y(H, view.timeline_fit(S), 3) + view.body_h(H, view.timeline_fit(S), 3) - view.timeline_grid_y(H, S)) / view.timeline_row_h)).

def view.timeline_cur :: app_state -> sprite -> int.
view.timeline_cur(State, S) :=
    case(view.active_frame(State), [ None() => 0, Some(F) => max(0, view.frame_index(frame_order(S), F, 0)) ]).

def view.timeline_step :: int.
view.timeline_step := ( view.timeline_col_w >= 24 -> 1 ; (24 + view.timeline_col_w - 1) / view.timeline_col_w ).

def view.timeline_tool_icon :: int -> ui.pic.
view.timeline_tool_icon(K) :=
    ( K == 0 -> view.pic("ui:glyph.first_frame", ds.ui_glyph.first_frame)
    ; K == 1 -> view.pic("ui:glyph.prev_frame", ds.ui_glyph.prev_frame)
    ; K == 2 -> view.pic("ui:glyph.play", ds.ui_glyph.play)
    ; K == 3 -> view.pic("ui:glyph.next_frame", ds.ui_glyph.next_frame)
    ; K == 4 -> view.pic("ui:glyph.last_frame", ds.ui_glyph.last_frame)
    ; K == 10 -> view.pic("ui:glyph.frame_plus", ds.ui_glyph.frame_plus)
    ; K == 11 -> view.pic("ui:glyph.layer_plus", ds.ui_glyph.layer_plus)
    ; K == 12 -> view.pic("ui:glyph.folder_plus", ds.ui_glyph.folder_plus)
    ; K == 13 -> view.pic("ui:glyph.duplicate", ds.ui_glyph.duplicate)
    ; K == 14 -> view.pic("ui:glyph.trash", ds.ui_glyph.trash)
    ; K == 20 -> view.pic("ui:glyph.onion", ds.ui_glyph.onion)
    ; K == 40 -> view.pic("ui:glyph.eye", ds.ui_glyph.eye)
    ; K == 41 -> view.pic("ui:glyph.lock", ds.ui_glyph.lock)
    ; K == 42 -> view.pic("ui:glyph.mode_continuous", ds.ui_glyph.mode_continuous)
    ; K == 43 -> view.pic("ui:glyph.layer_options", ds.ui_glyph.layer_options)
    ; K == 44 -> view.pic("ui:glyph.groups_toggle", ds.ui_glyph.groups_toggle)
    ; view.pic("ui:glyph.gear", ds.ui_glyph.gear) ).

def view.timeline_tool_action :: int -> str.
view.timeline_tool_action(K) :=
    ( K == 0 -> "First frame" ; K == 1 -> "Previous frame" ; K == 2 -> "Play" ; K == 3 -> "Next frame" ; K == 4 -> "Last frame"
    ; K == 10 -> "New frame" ; K == 11 -> "New layer" ; K == 12 -> "New group" ; K == 13 -> "Duplicate layer" ; K == 14 -> "Delete layer"
    ; K == 20 -> "Onion skin" ; K == 21 -> "Loop" ; K == 30 -> "Zoom" ; K == 31 -> "Configure timeline"
    ; K == 40 -> "Show or hide all layers" ; K == 41 -> "Lock or unlock all layers" ; K == 43 -> "Layer properties"
    ; K == 44 -> "Expand or collapse all groups" ; "Layer mode of all layers" ).

def view.timeline_tool_key :: int -> str.
view.timeline_tool_key(K) :=
    ( K == 0 -> "Home" ; K == 1 -> "Left" ; K == 2 -> "Ctrl+Alt+P" ; K == 3 -> "Right" ; K == 4 -> "End"
    ; K == 10 -> "Alt+N" ; K == 11 -> "Shift+N" ; K == 12 -> "Ctrl+G" ; K == 14 -> "Delete" ; K == 20 -> "F3" ; K == 43 -> "Shift+P" ; "" ).

def view.timeline_tool_label :: int -> ui.label.
view.timeline_tool_label(K) :=
    ( view.timeline_tool_key(K) == "" -> view.label(view.timeline_tool_action(K))
    ; view.label(str.concat(str.concat(str.concat(view.timeline_tool_action(K), " ("), view.timeline_tool_key(K)), ")")) ).

def view.timeline_tool_tip :: int -> str -> str.
view.timeline_tool_tip(K, Reason) :=
    Base is ( Reason == "" -> view.timeline_tool_action(K) ; str.concat(str.concat(view.timeline_tool_action(K), ": "), Reason) ),
    ( view.timeline_tool_key(K) == "" -> Base ; str.concat(str.concat(Base, "\t"), view.timeline_tool_key(K)) ).

def view.timeline_bar_ad :: int -> ui.at.
view.timeline_bar_ad(Code) :=
    ( Code == 0 -> At(Name("first-frame"), NoKey(), Auto(), 42000)
    ; Code == 1 -> At(Name("prev-frame"), NoKey(), Auto(), 42001)
    ; Code == 2 -> At(Name("play"), NoKey(), Auto(), 42002)
    ; Code == 3 -> At(Name("next-frame"), NoKey(), Auto(), 42003)
    ; Code == 4 -> At(Name("last-frame"), NoKey(), Auto(), 42004)
    ; Code == 10 -> At(Name("new-frame"), NoKey(), Auto(), 42010)
    ; Code == 11 -> At(Name("new-layer"), NoKey(), Auto(), 42011)
    ; Code == 12 -> At(Name("new-group"), NoKey(), Auto(), 42012)
    ; Code == 13 -> At(Name("duplicate-layer"), NoKey(), Auto(), 42013)
    ; Code == 14 -> At(Name("delete-layer"), NoKey(), Auto(), 42014)
    ; At(Name("configure"), NoKey(), Auto(), 42031) ).

def view.timeline_button :: int -> ui.at -> int -> int -> ui.color -> bool -> str -> ui.node.
view.timeline_button(K, Ad, X, Y, C, Enabled, Reason) :=
    FaceButton(Ad, Rect(X, Y, ds.control_slot_h, ds.control_slot_h), view.timeline_tool_label(K),
               view.face_icon(view.timeline_tool_icon(K), C, NoTrail()), Enabled, false,
               view.timeline_tool_tip(K, Reason), help.text(42000 + K)).

def view.timeline_cell_rect :: int -> int -> int -> ui.rect.
view.timeline_cell_rect(Bx, Col, Y) := Rect(Bx + view.timeline_ctl_x(Col) + 1, Y + 1, ds.control_slot_h - 1, ds.control_slot_h - 1).

def view.timeline_cell_button :: int -> ui.at -> int -> int -> int -> ui.color -> bool -> bool -> str -> ui.node.
view.timeline_cell_button(K, Ad, Col, Bx, Y, C, Enabled, Latched, Reason) :=
    CellButton(Ad, view.timeline_cell_rect(Bx, Col, Y), view.timeline_tool_label(K),
               view.face_icon(view.timeline_tool_icon(K), C, NoTrail()), Enabled, Latched,
               view.timeline_tool_tip(K, Reason), help.text(42000 + K)).

def view.timeline_loop_options :: ui.color -> array(ui.choice_item).
view.timeline_loop_options(C) :=
    [ view.choice("Loop: off", view.face(NoPic(), "Loop: off", C, NoTrail()), true)
    , view.choice("Loop: active tag", view.face(NoPic(), "Loop: active tag", C, NoTrail()), true)
    , view.choice("Loop: tag range", view.face(NoPic(), "Loop: tag range", C, NoTrail()), true) ].

def view.timeline_zoom_text :: int -> str.
view.timeline_zoom_text(I) :=
    str.concat(view.int_text(( I == 0 -> 8 ; I == 1 -> 12 ; I == 2 -> 16 ; I == 3 -> 24 ; I == 4 -> 36 ; 48 )), " px").

def view.timeline_zoom_options :: ui.color -> array(ui.choice_item).
view.timeline_zoom_options(C) :=
    array.tabulate(6, I, view.choice(view.timeline_zoom_text(I), view.face(NoPic(), view.timeline_zoom_text(I), C, NoTrail()), true)).

def view.timeline_selected_count :: app_state -> bool -> int.
view.timeline_selected_count(State, Frames) :=
    case(active_document(session(State)),
         [ None() => 0
         , Some(D) => array.count(X => case(X, [ Frame(_) => Frames, Cel(_, _) => \+ Frames, _ => false ]),
                                  set.elements(items(selection_of(session(State), ActorId("user"), D)))) ]).

def view.timeline_readout :: app_state -> sprite -> str.
view.timeline_readout(State, S) :=
    Cur is view.timeline_cur(State, S),
    Dur is case(map.find(frames(S), array.at(frame_order(S), Cur)), [ None() => 0, Some(Fr) => duration_ms(Fr) ]),
    Nf is view.timeline_selected_count(State, true),
    Nc is view.timeline_selected_count(State, false),
    Base is str.concat(str.concat(str.concat(str.concat(str.concat("Frame ", view.int_text(Cur + 1)), " of "), view.int_text(array.len(frame_order(S)))), " · "),
                       str.concat(view.int_text(Dur), " ms")),
    ( Nf + Nc == 0 -> Base
    ; str.concat(Base, str.concat(str.concat(str.concat(str.concat(" · ", view.int_text(Nf)), " frames, "), view.int_text(Nc)), " cels selected")) ).

def view.timeline_not_yet :: str.
view.timeline_not_yet := "not available in this version".

def view.timeline_bar_rect :: int -> int -> int -> ui.rect.
view.timeline_bar_rect(Bx, By, Bw) := Rect(Bx, By, Bw, view.toolbar_h).

def view.timeline_bar_codes :: array(int).
view.timeline_bar_codes := [ 0, 1, 2, 3, 4, 10, 11, 12, 13, 14, 21, 30, 31 ].

def view.timeline_bar_n :: int.
view.timeline_bar_n := array.len(view.timeline_bar_codes).

def view.timeline_bar_code :: int -> int.
view.timeline_bar_code(I) := array.at(view.timeline_bar_codes, I).

def view.timeline_bar_essential :: int -> bool.
view.timeline_bar_essential(I) := ( view.timeline_bar_code(I) == 10 or view.timeline_bar_code(I) == 11 -> true ; false ).

def view.timeline_bar_group :: int -> int.
view.timeline_bar_group(I) := ( view.timeline_bar_code(I) < 10 -> 0 ; ( view.timeline_bar_code(I) < 20 or view.timeline_bar_code(I) > 40 -> 1 ; 2 ) ).

def view.timeline_bar_w :: int -> int.
view.timeline_bar_w(I) := ( view.timeline_bar_code(I) == 21 -> 80 ; ( view.timeline_bar_code(I) == 30 -> 72 ; ds.control_slot_h ) ).

def view.timeline_bar_shown :: int -> int -> bool.
view.timeline_bar_shown(K, I) := ( I < K or view.timeline_bar_essential(I) -> true ; false ).

def view.timeline_bar_wacc :: int -> int -> int -> int.
view.timeline_bar_wacc(K, Acc, J) := ( view.timeline_bar_shown(K, J) -> Acc + view.timeline_bar_w(J) + ds.space.xs ; Acc ).

def view.timeline_bar_g0 :: int -> int.
view.timeline_bar_g0(K) := ( K > 0 -> 0 ; 1 ).

def view.timeline_bar_x :: int -> int -> int.
view.timeline_bar_x(K, I) :=
    ds.content_inset + array.fold(view.timeline_bar_wacc(K), 0, array.range(0, I))
    + (ds.group_gap - ds.space.xs) * (view.timeline_bar_group(I) - view.timeline_bar_g0(K)).

def view.timeline_bar_lacc :: int -> int -> int -> int.
view.timeline_bar_lacc(K, Acc, I) := ( view.timeline_bar_shown(K, I) -> I ; Acc ).

def view.timeline_bar_last :: int -> int.
view.timeline_bar_last(K) := array.fold(view.timeline_bar_lacc(K), 0, array.range(0, view.timeline_bar_n)).

def view.timeline_bar_end :: int -> int.
view.timeline_bar_end(K) := view.timeline_bar_x(K, view.timeline_bar_last(K)) + view.timeline_bar_w(view.timeline_bar_last(K)).

def view.timeline_bar_fits :: int -> int -> bool.
view.timeline_bar_fits(Bw, K) :=
    ( K >= view.timeline_bar_n -> view.timeline_bar_end(K) =< Bw - ds.content_inset
    ; view.timeline_bar_end(K) + ds.space.xs + view.toolbar_more_w =< Bw - ds.content_inset ).

def view.timeline_bar_cacc :: int -> int -> int -> int.
view.timeline_bar_cacc(Bw, Acc, K) := ( view.timeline_bar_fits(Bw, K) -> K ; Acc ).

def view.timeline_bar_cut :: int -> int.
view.timeline_bar_cut(Bw) := array.fold(view.timeline_bar_cacc(Bw), 0, array.range(0, view.timeline_bar_n + 1)).

def view.timeline_bar_opens :: int -> int -> bool.
view.timeline_bar_opens(K, I) :=
    ( view.timeline_bar_shown(K, I) and I > 0 and view.timeline_bar_group(I - 1) \== view.timeline_bar_group(I)
      and view.timeline_bar_group(I) > view.timeline_bar_g0(K) -> true ; false ).

def view.timeline_loop_node :: int -> int -> ui.color -> ui.node.
view.timeline_loop_node(X, Y, C) :=
    Dropdown(At(Name("loop"), NoKey(), Auto(), 42021), Rect(X, Y, 80, ds.control_slot_h), view.label("Loop"),
             view.face(NoPic(), "Loop: off", C, Chevron()), view.timeline_loop_options(C), 0, false,
             view.timeline_tool_tip(21, view.timeline_not_yet), help.text(42021)).

def view.timeline_zoom_node :: int -> int -> ui.color -> ui.node.
view.timeline_zoom_node(X, Y, C) :=
    Dropdown(At(Name("zoom"), NoKey(), Auto(), 42030), Rect(X, Y, 72, ds.control_slot_h), view.label("Zoom"),
             view.face(NoPic(), view.timeline_zoom_text(3), C, Chevron()), view.timeline_zoom_options(C), 3, false,
             view.timeline_tool_tip(30, view.timeline_not_yet), help.text(42030)).

def view.timeline_bar_node :: int -> int -> int -> ui.color -> bool -> str -> ui.node.
view.timeline_bar_node(Code, X, Y, C, Has, One) :=
    ( Code == 21 -> view.timeline_loop_node(X, Y, C)
    ; Code == 30 -> view.timeline_zoom_node(X, Y, C)
    ; Code < 10 -> view.timeline_button(Code, view.timeline_bar_ad(Code), X, Y, C, false, One)
    ; Code == 10 or Code == 11 -> view.timeline_button(Code, view.timeline_bar_ad(Code), X, Y, C, Has, "")
    ; view.timeline_button(Code, view.timeline_bar_ad(Code), X, Y, C, false, view.timeline_not_yet) ).

def view.timeline_bar_acc :: int -> int -> int -> ui.color -> bool -> str -> array(ui.node) -> int -> array(ui.node).
view.timeline_bar_acc(K, Bx, Y, C, Has, One, Acc, I) :=
    ( view.timeline_bar_shown(K, I)
      -> array.concat(Acc, [ view.timeline_bar_node(view.timeline_bar_code(I), Bx + view.timeline_bar_x(K, I), Y, C, Has, One) ])
    ; Acc ).

def view.timeline_rule_acc :: int -> int -> ui.rect -> int -> array(ui.node) -> int -> array(ui.node).
view.timeline_rule_acc(T, K, Bar, Bx, Acc, I) :=
    ( view.timeline_bar_opens(K, I)
      -> array.concat(Acc, [ view.bar_rule(T, Bar, Bx + view.timeline_bar_x(K, I) - ds.group_gap / 2) ])
    ; Acc ).

def view.no_ints :: array(int).
view.no_ints := array.empty().

def view.timeline_hidden_acc :: int -> array(int) -> int -> array(int).
view.timeline_hidden_acc(K, Acc, I) := ( view.timeline_bar_shown(K, I) -> Acc ; array.concat(Acc, [ view.timeline_bar_code(I) ]) ).

def view.timeline_hidden :: int -> array(int).
view.timeline_hidden(K) := array.fold(view.timeline_hidden_acc(K), view.no_ints, array.range(0, view.timeline_bar_n)).

def view.timeline_more_base :: int.
view.timeline_more_base := 42100.

def view.timeline_more_code :: int -> int -> int.
view.timeline_more_code(Id, I) :=
    Hs is view.timeline_hidden(Id - view.timeline_more_base),
    ( I >= 0 and I < array.len(Hs) -> 42000 + array.at(Hs, I) ; 0 ).

def view.timeline_no_pic :: ui.pic.
view.timeline_no_pic := NoPic().

def view.timeline_more_pic :: int -> ui.pic.
view.timeline_more_pic(Code) := ( Code == 21 or Code == 30 -> view.timeline_no_pic ; view.timeline_tool_icon(Code) ).

def view.timeline_more_choice :: ui.color -> bool -> int -> ui.choice_item.
view.timeline_more_choice(C, Has, Code) :=
    view.choice(view.timeline_tool_action(Code), view.face(view.timeline_more_pic(Code), view.timeline_tool_action(Code), C, NoTrail()),
                ( (Code == 10 or Code == 11) and Has -> true ; false )).

def view.no_choices :: array(ui.choice_item).
view.no_choices := array.empty().

def view.timeline_more_acc :: ui.color -> bool -> array(ui.choice_item) -> int -> array(ui.choice_item).
view.timeline_more_acc(C, Has, Acc, Code) := array.concat(Acc, [ view.timeline_more_choice(C, Has, Code) ]).

def view.timeline_more_on :: bool -> bool -> int -> bool.
view.timeline_more_on(Has, Acc, Code) := ( Acc -> true ; ( (Code == 10 or Code == 11) and Has -> true ; false ) ).

def view.timeline_more_items :: ui.color -> bool -> int -> array(ui.choice_item).
view.timeline_more_items(C, Has, K) := array.fold(view.timeline_more_acc(C, Has), view.no_choices, view.timeline_hidden(K)).

def view.timeline_readout_node :: int -> int -> int -> int -> int -> str -> ui.node.
view.timeline_readout_node(T, Bx, Y, Rx, Bw, Readout) :=
    Rw is max(0, Bw - ds.content_inset - Rx),
    view.text(Bx + Rx, Y, Rw, ds.control_slot_h, ( Rw >= 64 -> view.clip_text(Readout, Rw / 6) ; "" ),
              ds.size.small, Proportional(), theme.text_secondary(T), Start()).

def view.timeline_toolbar :: int -> int -> int -> int -> bool -> int -> str -> array(ui.node).
view.timeline_toolbar(T, Bx, By, Bw, Has, Frames, Readout) :=
    Y is By + ds.bar_pad_y,
    C is theme.text_primary(T),
    Bar is view.timeline_bar_rect(Bx, By, Bw),
    One is ( Has and Frames == 1 -> "One frame" ; view.timeline_not_yet ),
    K is view.timeline_bar_cut(Bw),
    End is view.timeline_bar_end(K),
    Is is array.range(0, view.timeline_bar_n),
    More is view.timeline_more_items(C, Has, K),
    MoreOn is array.fold(view.timeline_more_on(Has), false, view.timeline_hidden(K)),
    Ctls is array.fold(view.timeline_bar_acc(K, Bx, Y, C, Has, One), view.no_nodes, Is),
    Tail is ( K >= view.timeline_bar_n -> [ view.timeline_readout_node(T, Bx, Y, End + ds.group_gap, Bw, Readout) ]
            ; view.toolbar_more(At(Name("more"), NoKey(), Auto(), 42100 + K), Bx + End + ds.space.xs, Y, "More timeline controls", C, MoreOn, More) ),
    array.concat(array.fold(view.timeline_rule_acc(T, K, Bar, Bx), view.no_nodes, Is),
        [ Scoped(Rect(Bx + ds.content_inset, Y, Bw - 2 * ds.content_inset, ds.control_slot_h), At(Name("toolbar"), NoKey(), Auto(), 0), Toolbar(), view.label("Timeline toolbar"),
                array.concat(Ctls, Tail)) ]).

def view.timeline_tag_node :: app_state -> sprite -> i32 -> i32 -> int -> ui.node.
view.timeline_tag_node(State, S, W, H, J) :=
    T is ds.theme_id(State),
    Tag is array.at(map.values(tags(S)), J / 2),
    Fi is view.frame_index(frame_order(S), from(Tag), 0),
    Ti is view.frame_index(frame_order(S), to(Tag), 0),
    X is view.body_x(W, 3) + view.timeline_head_w + view.timeline_col_w * Fi,
    Wd is view.timeline_col_w * max(0, min(Ti + 1, view.timeline_cols(W, S)) - Fi),
    ( J rem 2 == 0 -> view.fill(X, view.body_y(H, view.timeline_fit(S), 3) + view.toolbar_h, Wd, view.timeline_tag_h(S),
                                Color(r(colour(Tag)), g(colour(Tag)), b(colour(Tag)), a(colour(Tag))))
    ; view.text(X + ds.space.xs, view.body_y(H, view.timeline_fit(S), 3) + view.toolbar_h, max(0, Wd - ds.space.xs), view.timeline_tag_h(S), case(name(Tag), [ TagName(N) => N ]),
                ds.size.small, Proportional(), theme.text_primary(T), Start()) ).

def view.timeline_header_cell :: int -> int -> int -> int -> ui.node.
view.timeline_header_cell(T, X, Y, I) :=
    view.text(X, Y, view.timeline_col_w, view.timeline_row_h,
              ( I rem view.timeline_step == 0 -> view.int_text(I + 1) ; "" ),
              ds.size.small, Proportional(), theme.text_secondary(T), Center()).

def view.timeline_header :: app_state -> sprite -> i32 -> i32 -> array(ui.node).
view.timeline_header(State, S, W, H) :=
    T is ds.theme_id(State),
    Bx is view.body_x(W, 3),
    Hy is view.timeline_head_y(H, S),
    Cols is view.timeline_cols(W, S),
    Cur is view.timeline_cur(State, S),
    Gx is Bx + view.timeline_head_w,
    Ic is theme.text_primary(T),
    array.concat(
        [ view.fill(Gx + view.timeline_col_w * Cur + 1, Hy + 1, view.timeline_col_w - 1, view.timeline_row_h - 1, theme.grid_cross(T))
        , view.fill(Gx + view.timeline_col_w * Cur + 1, Hy + 1, view.timeline_col_w - 1, view.timeline_bar_w_accent, theme.accent(T))
        , view.fill(Gx + view.timeline_col_w * Cur + 1, view.timeline_grid_y(H, S), view.timeline_col_w - 1,
                    view.timeline_row_h * view.timeline_rows(H, S), theme.grid_cross(T))
        , Scoped(Rect(Bx + view.timeline_ctl_x(0), Hy, view.timeline_head_w - view.timeline_ctl_x(0), view.timeline_row_h), At(Name("header"), NoKey(), Auto(), 0), GroupScope(), view.label("Timeline header"),
               [ view.timeline_cell_button(40, At(Name("eye-all"), NoKey(), Auto(), 42040), 0, Bx, Hy, Ic, false, false, "")
               , view.timeline_cell_button(41, At(Name("lock-all"), NoKey(), Auto(), 42041), 1, Bx, Hy, Ic, false, false, "")
               , view.timeline_cell_button(42, At(Name("mode-all"), NoKey(), Auto(), 42042), 2, Bx, Hy, Ic, false, false, "")
               , view.timeline_cell_button(20, At(Name("onion"), NoKey(), Auto(), 42020), 3, Bx, Hy, Ic, false, false, view.timeline_not_yet)
               , view.timeline_cell_button(43, At(Name("layer-properties"), NoKey(), Auto(), 42043), 4, Bx, Hy, Ic, false, false, view.timeline_not_yet)
               , view.timeline_cell_button(44, At(Name("groups-toggle"), NoKey(), Auto(), 42044), 5, Bx, Hy, Ic, false, false, view.timeline_not_yet) ]) ],
        array.tabulate(Cols, I,
                       ( I == Cur -> view.text(Gx + view.timeline_col_w * I, Hy, view.timeline_col_w, view.timeline_row_h, view.int_text(I + 1),
                                               ds.size.small, Strong(), theme.text_primary(T), Center())
                       ; view.timeline_header_cell(T, Gx + view.timeline_col_w * I, Hy, I) ))).

def view.timeline_lines :: int -> int -> int -> int -> int -> array(ui.node).
view.timeline_lines(T, Bx, Hy, Cols, Rows) :=
    Gx is Bx + view.timeline_head_w,
    array.concat(
        array.concat(array.tabulate(4, K, view.fill(Bx + view.timeline_ctl_x(K), Hy, 1, view.timeline_row_h * (Rows + 1), theme.grid_line(T))),
                     array.tabulate(Cols + 1, I, view.fill(Gx + view.timeline_col_w * I, Hy, 1, view.timeline_row_h * (Rows + 1), theme.grid_line(T)))),
        array.tabulate(Rows + 2, J, view.fill(Bx + ds.row_inset, Hy + view.timeline_row_h * J,
                                              view.timeline_head_w - ds.row_inset + view.timeline_col_w * Cols + 1, 1, theme.grid_line(T)))).

def view.timeline_cells :: int -> int -> int -> int -> int -> ui.node.
view.timeline_cells(T, Bx, Hy, Cols, Rows) :=
    view.fill(Bx + ds.row_inset, Hy, view.timeline_head_w - ds.row_inset + view.timeline_col_w * Cols + 1, view.timeline_row_h * (Rows + 1) + 1, theme.raised(T)).

def view.timeline_mode_icon :: int -> ui.pic.
view.timeline_mode_icon(Code) :=
    ( Code == 2 -> view.pic("ui:glyph.mode_linked", ds.ui_glyph.mode_linked)
    ; Code == 1 -> view.pic("ui:glyph.mode_continuous", ds.ui_glyph.mode_continuous)
    ; view.pic("ui:glyph.mode_normal", ds.ui_glyph.mode_normal) ).

def view.timeline_mode_text :: int -> str.
view.timeline_mode_text(Code) :=
    ( Code == 2 -> "Linked layer, click to change" ; Code == 1 -> "Continuous layer, click to change" ; "Normal layer, click to change" ).

def view.layer_is_image :: layer -> bool.
view.layer_is_image(Ly) := case(kind(Ly), [ Image() => true, _ => false ]).

def view.cel_is_linked :: cel -> bool.
view.cel_is_linked(Ce) := case(content(Ce), [ Linked(_) => true, _ => false ]).

def view.frame_key :: id(frame) -> ui.key.
view.frame_key(F) := case(F, [ Id(Hi, Lo) => KeyText(str.concat(str.concat(u64.to_text(Hi), "."), u64.to_text(Lo))) ]).

def view.timeline_cel :: int -> layer -> int -> int -> int -> int -> int -> int -> bool -> bool -> ui.key -> ui.node.
view.timeline_cel(T, Ly, R, C, Cx, Ry, In, Dot, Picked, Linked, Fk) :=
    Region(At(Name("cel"), Fk, Auto(), 1000000 + 1000 * R + C), Rect(Cx, Ry, view.timeline_col_w, view.timeline_row_h),
           view.label(str.concat(str.concat(str.concat("Cel ", view.layer_name(Ly)), ", frame "), view.int_text(C + 1))),
           Picked, true, help.tip(1000000 + 1000 * R + C), help.text(1000000 + 1000 * R + C),
           array.concat([ view.timeline_dot(T, Cx + Dot, Ry + (view.timeline_row_h - view.timeline_dot_d) / 2) ],
                        ( Linked -> [ view.fill(Cx + 1, Ry + 1, 2, In, theme.accent(T)) ] ; array.empty() ))).

def view.timeline_dot_d :: int.
view.timeline_dot_d := 12.

def view.timeline_dot :: int -> int -> int -> ui.node.
view.timeline_dot(T, X, Y) :=
    Panel(Rect(X, Y, view.timeline_dot_d, view.timeline_dot_d), theme.text_primary(T), theme.text_primary(T), 1.0, view.timeline_dot_d / 2).

def view.timeline_ring_d :: int.
view.timeline_ring_d := 12.

def view.timeline_clear :: ui.color.
view.timeline_clear := Color(0, 0, 0, 0).

def view.timeline_ring :: int -> int -> int -> ui.color -> ui.node.
view.timeline_ring(T, Cx, Ry, Col) :=
    Panel(Rect(Cx + (view.timeline_col_w - view.timeline_ring_d) / 2, Ry + (view.timeline_row_h - view.timeline_ring_d) / 2, view.timeline_ring_d, view.timeline_ring_d),
          view.timeline_clear, Col, 1.0, view.timeline_ring_d / 2).

def view.timeline_bar_w_accent :: int.
view.timeline_bar_w_accent := 2.

def view.timeline_active_fill :: int -> int -> int -> array(ui.node).
view.timeline_active_fill(T, Cx, Ry) := [ view.fill(Cx + 1, Ry + 1, view.timeline_col_w - 1, view.timeline_row_h - 1, theme.cel_active(T)) ].

def view.timeline_crossing :: app_state -> sprite -> layer_row -> int -> int -> int -> int -> int -> array(ui.node).
view.timeline_crossing(State, S, Row, R, C, Gx, Ry, Cur) :=
    T is ds.theme_id(State),
    Ly is view.layer_record(S, layer(Row)),
    Fr is array.at(frame_order(S), C),
    Cs is map.values(cels(S)),
    Ci is view.cel_find(Cs, layer(Row), Fr, 0),
    Cx is Gx + view.timeline_col_w * C,
    In is view.timeline_col_w - 1,
    Dot is (view.timeline_col_w - view.timeline_dot_d) / 2,
    Picked is view.primary_is_cel(view.primary_target(State), layer(Row), Fr),
    Active is ( view.active_layer(State) == Some(layer(Row)) and C == Cur -> true ; false ),
    Mark is ( Ci >= 0
              -> [ view.timeline_cel(T, Ly, R, C, Cx, Ry, In, Dot, Picked, view.cel_is_linked(array.at(Cs, Ci)), view.frame_key(Fr)) ]
              ; ( Active or Picked -> [ view.timeline_ring(T, Cx, Ry, theme.text_primary(T)) ] ; array.empty() ) ),
    array.concat(( Active or Picked -> view.timeline_active_fill(T, Cx, Ry) ; view.no_nodes ), Mark).

def view.timeline_eye :: int -> layer -> int -> int -> int -> ui.node.
view.timeline_eye(T, Ly, R, Bx, Ry) :=
    Vis is visible(flags(Ly)),
    CellButton(At(Name("eye"), NoKey(), Toggle(), 40000 + 2 * R), view.timeline_cell_rect(Bx, 0, Ry),
               ( Vis -> view.label(str.concat("H", str.concat("ide ", view.layer_name(Ly)))) ; view.label(str.concat("S", str.concat("how ", view.layer_name(Ly)))) ),
               view.face_icon(( Vis -> view.pic("ui:glyph.eye", ds.ui_glyph.eye) ; view.pic("ui:glyph.eye_closed", ds.ui_glyph.eye_closed) ), theme.text_primary(T), NoTrail()),
               false, false, help.tip(40000 + 2 * R), help.text(40000 + 2 * R)).

def view.timeline_lock :: int -> layer -> int -> int -> int -> ui.node.
view.timeline_lock(T, Ly, R, Bx, Ry) :=
    Lock is locked(flags(Ly)),
    CellButton(At(Name("lock"), NoKey(), Toggle(), 40001 + 2 * R), view.timeline_cell_rect(Bx, 1, Ry),
               ( Lock -> view.label(str.concat("U", str.concat("nlock ", view.layer_name(Ly)))) ; view.label(str.concat("L", str.concat("ock ", view.layer_name(Ly)))) ),
               view.face_icon(( Lock -> view.pic("ui:glyph.lock", ds.ui_glyph.lock) ; view.pic("ui:glyph.unlock", ds.ui_glyph.unlock) ), theme.text_primary(T), NoTrail()),
               false, false, help.tip(40001 + 2 * R), help.text(40001 + 2 * R)).

def view.timeline_mode :: int -> int -> int -> int -> int -> ui.node.
view.timeline_mode(T, Code, R, Bx, Ry) :=
    CellButton(At(Name("mode"), NoKey(), Auto(), 41000 + R), view.timeline_cell_rect(Bx, 2, Ry), view.label(view.timeline_mode_text(Code)),
               view.face_icon(view.timeline_mode_icon(Code), theme.text_primary(T), NoTrail()), false, false,
               view.timeline_mode_text(Code), help.text(41000 + R)).

def view.timeline_cels_acc :: app_state -> sprite -> layer_row -> int -> int -> int -> int -> array(ui.node) -> int -> array(ui.node).
view.timeline_cels_acc(State, S, Row, R, Gx, Ry, Cur, Acc, C) := array.concat(Acc, view.timeline_crossing(State, S, Row, R, C, Gx, Ry, Cur)).

def view.timeline_row :: app_state -> sprite -> i32 -> i32 -> int -> ui.node.
view.timeline_row(State, S, W, H, R) :=
    T is ds.theme_id(State),
    Row is view.layer_at(S, root_layers(S), 0, R, 0, view.primary_target(State)),
    Ly is view.layer_record(S, layer(Row)),
    Bx is view.body_x(W, 3),
    Gx is Bx + view.timeline_head_w,
    Cols is view.timeline_cols(W, S),
    Cur is view.timeline_cur(State, S),
    Ry is view.timeline_grid_y(H, S) + R * view.timeline_row_h,
    Rh is view.timeline_row_h,
    Picked is ( view.active_layer(State) == Some(layer(Row)) -> true ; view.row_picked(State, Row) ),
    Code is ui.layer_mode_code(prefer_linked_cels(flags(Ly)), continuous(flags(Ly))),
    Ind is panel.indent_w * depth(Row),
    Nw is max(0, view.timeline_head_w - view.timeline_name_x - ds.space.xs - Ind),
    Name is str.concat(( view.layer_is_group(Ly) -> ( collapsed(flags(Ly)) -> "> " ; "v " ) ; "" ), view.layer_name(Ly)),
    Fills is ( Picked -> [ view.fill(Bx + view.timeline_ctl_x(0) + 1, Ry + 1, view.timeline_head_w - ds.row_inset - 1 + view.timeline_col_w * Cols, Rh - 1, theme.grid_cross(T)) ]
             ; array.empty() ),
    Bar is ( Picked -> [ view.fill(Bx + view.timeline_ctl_x(0) + 1, Ry + 1, view.timeline_bar_w_accent, Rh - 1, theme.accent(T)) ] ; array.empty() ),
    Controls is [ view.timeline_eye(T, Ly, R, Bx, Ry), view.timeline_lock(T, Ly, R, Bx, Ry) ],
    Mode is ( view.layer_is_image(Ly) -> [ view.timeline_mode(T, Code, R, Bx, Ry) ] ; array.empty() ),
    Label is [ view.text(Bx + view.timeline_name_x + Ind, Ry, Nw, Rh, view.clip_text(Name, max(3, Nw / 7)), ds.size.body,
                         ( Picked -> Strong() ; Proportional() ), theme.text_primary(T), Start()) ],
    Cels is array.fold(view.timeline_cels_acc(State, S, Row, R, Gx, Ry, Cur), array.empty(), array.range(0, Cols)),
    Region(At(Name("layer"), view.id_key(layer(Row)), Auto(), 36000 + R), Rect(Bx + ds.row_inset, Ry, view.timeline_head_w - ds.row_inset + view.timeline_col_w * Cols, Rh),
           view.label(str.concat("Select layer ", view.layer_name(Ly))), Picked, true, help.tip(36000 + R), help.text(36000 + R),
           array.concat(array.concat(array.concat(array.concat(array.concat(Fills, Controls), Mode), Bar), Label), Cels)).

def view.timeline_hint_text :: str.
view.timeline_hint_text := "One frame. Alt+N adds a frame, Shift+N adds a layer. Each dot is a cel.".

def view.timeline_hint_short :: str.
view.timeline_hint_short := "Alt+N adds a frame, Shift+N a layer.".

def view.timeline_body :: app_state -> sprite -> i32 -> i32 -> array(ui.node).
view.timeline_body(State, S, W, H) :=
    T is ds.theme_id(State),
    Bx is view.body_x(W, 3),
    By is view.body_y(H, view.timeline_fit(S), 3),
    Bw is view.body_w(W, 3),
    Bh is view.body_h(H, view.timeline_fit(S), 3),
    Hy is view.timeline_head_y(H, S),
    Cols is view.timeline_cols(W, S),
    Rows is view.timeline_rows(H, S),
    Cur is view.timeline_cur(State, S),
    Hint is view.timeline_grid_y(H, S) + Rows * view.timeline_row_h,
    Bar is view.timeline_toolbar(T, Bx, By, Bw, true, array.len(frame_order(S)), view.timeline_readout(State, S)),
    Tags is array.tabulate(2 * map.size(tags(S)), J, view.timeline_tag_node(State, S, W, H, J)),
    Rws is array.tabulate(Rows, R, view.timeline_row(State, S, W, H, R)),
    Tail is array.concat([ view.fill(Bx + view.timeline_head_w + view.timeline_col_w * Cur, Hy, 2, view.timeline_row_h * (Rows + 1), theme.accent(T)) ],
                         ( array.len(frame_order(S)) == 1 and Hint + view.timeline_row_h =< By + Bh
                           -> [ view.text(Bx + ds.content_inset, Hint, Bw - 2 * ds.content_inset, view.timeline_row_h,
                                          ( Bw - 2 * ds.content_inset >= 480 -> view.timeline_hint_text ; view.timeline_hint_short ),
                                          ds.size.small, Proportional(), theme.text_secondary(T), Start()) ]
                           ; array.empty() )),
    Table is [ view.fill(Bx, By + view.toolbar_h, Bw, max(0, Bh - view.toolbar_h), theme.grid_field(T))
             , view.timeline_cells(T, Bx, Hy, Cols, Rows)
             , Panel(Rect(Bx + ds.row_inset, By + view.toolbar_h, max(0, Bw - 2 * ds.row_inset), max(0, Bh - view.toolbar_h - ds.row_inset)),
                     view.timeline_clear, theme.grid_line(T), 1.0, 0) ],
    array.concat(array.concat(array.concat(array.concat(array.concat(array.concat(Bar, Tags), Table), view.timeline_header(State, S, W, H)), Rws),
                              view.timeline_lines(T, Bx, Hy, Cols, Rows)), Tail).

def view.timeline_empty :: app_state -> i32 -> i32 -> array(ui.node).
view.timeline_empty(State, W, H) :=
    T is ds.theme_id(State),
    array.concat(view.timeline_toolbar(T, view.body_x(W, 3), view.body_y(H, view.layout_fit(State), 3), view.body_w(W, 3), false, 0, ""),
                 [ view.empty_node(T, view.body_x(W, 3), view.body_y(H, view.layout_fit(State), 3) + view.toolbar_h, view.body_w(W, 3),
                                   view.body_h(H, view.layout_fit(State), 3) - view.toolbar_h, "No sprite is active. Open or create a sprite.") ]).

def view.timeline :: app_state -> i32 -> i32 -> array(ui.node).
view.timeline(State, W, H) :=
    case(view.active_sprite(State),
         [ None() => view.timeline_empty(State, W, H)
         , Some(S) => view.timeline_body(State, S, W, H) ]).
```

## 8. Layer mode indicator, linked-cel mark and tag handles (WG-6836)

The rules, criteria and tests are `editor/pixel/classic-gaps/timeline-marks.md` (REQ-PXL-974, REQ-PXL-975, ADR-1225); this section is the panel's definition of the two controls and the mark. The body definition of section 7 draws the mode button and the linked-cel stripe inside each layer row's region (`view.timeline_row`, `view.timeline_crossing`).

### ui:control.timeline.layer_mode — Layer mode indicator

A `CellButton` in each image layer row (not group and not tilemap rows, whose mode cell is empty), the third row cell: the interior between the column lines at x 50 and 74, x 51 to 73, `ROW_H − 1` square (`view.timeline_ctl_x(2) + 1`), after the eye and the lock, id `41000 + r` for row `r`. Its state is `ui.layer_mode_code(prefer_linked_cels, continuous)` of the layer: 0 Normal (`ui:glyph.mode_normal`, an empty ring), 1 Continuous (`ui:glyph.mode_continuous`, a ring with a right arrow), 2 Linked (`ui:glyph.mode_linked`, two joined rings), glyphs of the icon inventory (`design-system/icons.md` section 7.3) in the token `text_primary`, and the state is also its tooltip and accessible name: "Normal layer", "Continuous layer", "Linked layer", each with ", click to change". A press sends one `cmd:layer.set_properties` with the two fields of the next mode and no other field; it is enabled on a locked layer once that command is formalised (drawn disabled until then, WG-6872). The name starts at `NAME_X` (82) after it, `ds.content_inset` after the name cell's left line; its width is `max(0, NAME_COL_W − NAME_X − ds.space.xs − panel.indent_w * depth)` points. [checks: AC-UI-2427.1, AC-UI-2427.2, AC-UI-2427.3, AC-UI-2427.4]

**Text table: ui:control.timeline.layer_mode.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.layer_row_mode(State, Row) == 2` | `"Linked layer: new cels link to the previous cel. Click to change."` | `-` | `REQ-PXL-974` |
| 2 | `ui.layer_row_mode(State, Row) == 1` | `"Continuous layer: new cels copy the previous cel. Click to change."` | `-` | `REQ-PXL-974` |
| 3 | `true` | `"Normal layer: new cels are not created. Click to change."` | `-` | `REQ-PXL-974` |

### Linked-cel mark

A cel cell of a cel of kind `Linked` has a 2-point stripe in the token `accent` along its left edge (x = column left + 1, width 2, the cell interior's height). The cel's region of section 7 keeps its rectangle and id; the stripe is a `Fill` node after the cel's dot, inside the cel's region, one per linked cel. Cels of other kinds have no stripe. [checks: AC-UI-2428.1, AC-UI-2428.2, AC-UI-2428.3]

### ui:control.timeline.tag_handle — Tag end handle

A handle is the 4 points inside each end of a tag rectangle of the tag band (body y 32 to 52), hit-tested by integer arithmetic on the tag's columns: the left handle spans x `NAME_COL_W + column_w * A` to that plus 4, the right handle spans `NAME_COL_W + column_w * (B + 1) − 4` to `NAME_COL_W + column_w * (B + 1)`, for a tag over frame indices `A` to `B`. The pointer is a horizontal resize cursor over a handle. A press starts the drag of the rule of `timeline-marks.md` §3 (pointer capture, preview, one `cmd:tag.set_properties` with `frames` only on release, Escape cancels). The drag is view state until the release. The handle has the accessible names "Start of tag walk" and "End of tag walk" (the tag's name), and when focused the keys Left and Right move that end by one column and send one `cmd:tag.set_properties` per key press, by the same clamping rule. The tag band still opens the tag properties by a double-click on the tag body. [checks: AC-UI-2429.1, AC-UI-2429.2, AC-UI-2429.3, AC-UI-2429.4]

**Text table: ui:control.timeline.tag_handle.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.tag_drag_refused(State)` | `"The tag cannot end there."` | `-` | `REQ-PXL-975` |
| 2 | `true` | `"Tag {name}: frames {first} to {last}"` | `-` | `REQ-PXL-975` |
