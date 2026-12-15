# ui:ws.pixel_edit — Pixel editing workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-660..669. Mockup: [../mockups/pixel-edit.svg](../mockups/pixel-edit.svg), callouts in [../mockups/index.md](../mockups/index.md).

## 1. Purpose

Create and edit a classic-editing sprite by hand: frames, layers, cels, selections, palettes and brushes, with onion skin and frame playback, and without any procedural generation. The workspace serves traditional pixel art (brief scenario "Traditional pixel art") and the manual override layers of generated assets (`override.pixel_paint`, EDIT).

## 2. Default panel arrangement

The default tree of this workspace is `preset(pixel_edit)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `V[a=600, b=*]` holding the palettes group (`ui:panel.palettes`, `ui:panel.tilesets`) and the brushes group (`ui:panel.brushes`); the centre column `V[a=*, b=fit]` (the timeline as high as its content, ADR-1648) holding the Document group (DOC, with `ui:panel.viewport`) above the timeline group (`ui:panel.timeline`), which is the workspace's layer list (ADR-1648: each layer's eye, lock, mode and name beside its cels, New layer, New group, Duplicate and Delete in its toolbar; opacity and blend in the Layer sheet of the properties panel and the Layer Properties dialog, Shift+P); and the right dock, one group (`ui:panel.properties`, `ui:panel.selection_properties`), `H[a=*, b=300]`. The left dock is `H[a=260, b=*]`.

Primary panel (receives focus on open): `ui:panel.viewport`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(pixel_edit)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body. The rows are *cells*: each group is drawn in its frame, the cell less `ds.gutter` (4) on every side on the edge of the work area (`application-shell/docking-layout.md` section 5.5 step 5, `design-system/tokens.md` section 4.1, WG-6997), so at 1920×1080 the palettes frame is `52, 60, 316, 596` and the properties frame `1620, 60, 296, 992`.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Palettes and tilesets | 48, 56, 320, 600 | 48, 56, 320, 563 | 72, 56, 200, 560 |
| Brushes | 48, 661, 320, 395 | 48, 624, 320, 120 | rail: 48, 56, 24, 560 |
| DOC group | 373, 56, 1242, 837 | 373, 56, 688, 525 | 277, 56, 542, 397 |
| Viewport | 373, 80, 1242, 813 | 373, 80, 688, 501 | 277, 80, 542, 373 |
| Timeline | 373, 898, 1242, 158 | 373, 586, 688, 158 | 277, 458, 542, 158 |
| Properties and selection properties | 1620, 56, 300, 1000 | 1066, 56, 300, 688 | 824, 56, 200, 560 |

- 1920×1080: centre width `1862 − 320 − 300 = 1242`; the timeline is fitted (`V[a=*, b=fit]`): with the start-up sprite (one layer, no tags) its preferred extent is `4 + 2 + 24 + 32 + 24 × 4 = 158` (`view.timeline_fit`: gutter, border, tab strip, toolbar, the header and three row slots), below the cap `995 / 2`; DOC height `995 − 158 = 837`; the left groups are 600 and `995 − 600 = 395`.
- 1366×768: no collapse step. Centre width `1308 − 620 = 688`; DOC height `683 − 158 = 525` (the fitted timeline, as at 1920×1080). The left dock's first group, the palettes, is `clamp(600, 120, 563) = 563` (`docking.md` section 5.2), so the brushes group is 120 high, not 83.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The brushes group is the second group of the left dock and becomes the 24-point rail outside the 200-point dock; the right dock has one group and no rail. Centre width `976 − 24 − 200 − 5 − 5 − 200 = 542`; the timeline is fitted, so step 3 leaves it at 158 (the viewport stays above 320); DOC height `560 − 158 − 5 = 397`. Splitters: x 272 to 277, x 819 to 824, y 453 to 458. The viewport is 542 × 373, above the 480×320 floor, so no overlay is needed.

**The table as definitions (WG-6729).** `ws.pixel_edit.region_x(W, R)`, `region_y(H, Fit, R)`, `region_w(W, R)` and `region_h(H, Fit, R)` (`Fit` the timeline's preferred extent, `view.layout_fit`) are the columns `x`, `y`, `width` and `height` of the row
`R` of the table above (`R` = 0 Palettes and tilesets, 1 Brushes, 2 DOC group, 3 Viewport, 4 Timeline, 5 Properties and selection properties), computed from the groups
of `preset(pixel_edit)` (`workspaces-presets.md` section 2.0b, the definitions `preset.pixel_edit.*`); the viewport is the DOC group below its `REF_TAB_STRIP_H` strip.

**Worked example, 1920 x 1080 (work area 1872 x 1000 at (48, 56)).** The root split has `avail = 1872 - 5 = 1867` and `FirstFixed(320)` with `M1 = 200`, `M2 = 405`: `left_w = clamp(320, 200, 1462) = 320`.
`rest_w = 1867 - 320 = 1547`; its split has `avail = 1542` and `SecondFixed(300)`: `right_w = clamp(300, 200, 1402) = 300`, `centre_w = 1542 - 300 = 1242`. The centre column starts at
`x = 48 + 320 + 5 = 373` and the right group at `x = 373 + 1242 + 5 = 1620`. The vertical splits have `avail = 1000 - 5 = 995`: `palettes_h = clamp(600, 120, 875) = 600`, `brushes_h = 995 - 600 = 395` at
`y = 56 + 600 + 5 = 661`; `timeline_h = clamp(min(158, 497), 120, 875) = 158` (`dock.second_fit` of the start-up sprite's preferred extent), `doc_h = 995 - 158 = 837`, the timeline at `y = 56 + 837 + 5 = 898`. The rows are `48, 56, 320, 600`; `48, 661, 320, 395`; `373, 56, 1242, 837`;
viewport `373, 80, 1242, 813`; `373, 898, 1242, 158`; `1620, 56, 300, 1000`: the column 1920 x 1080 of the table.

**Worked example, 1366 x 768 (work area 1318 x 688).** `avail = 1313`, `left_w = 320`, `rest_w = 993`, `avail = 988`, `right_w = 300`, `centre_w = 688`; `x = 373` and `1066`. Vertically `avail = 683`:
`palettes_h = clamp(600, 120, 683 - 120 = 563) = 563`, `brushes_h = 683 - 563 = 120` at `y = 56 + 563 + 5 = 624`; `timeline_h = 158` (below the cap `683 / 2 = 341`), `doc_h = 683 - 158 = 525`, the timeline at `y = 56 + 525 + 5 = 586`; the right group is 688 high. The
rows are `48, 56, 320, 563`; `48, 624, 320, 120`; `373, 56, 688, 525`; viewport `373, 80, 688, 501`; `373, 586, 688, 158`; `1066, 56, 300, 688`: the column 1366 x 768. The column 1024 x 640 needs the collapse steps
of `workspaces/index.md` section 10, which these definitions do not apply.

```noema ws.pixel_edit.regions
def ws.pixel_edit.region_x :: int -> int -> int.
ws.pixel_edit.region_x(W, R) :=
    ( R == 0 -> preset.pixel_edit.group_x(W, 0)
    ; R == 1 -> preset.pixel_edit.group_x(W, 1)
    ; R == 2 or R == 3 -> preset.pixel_edit.group_x(W, 2)
    ; R == 4 -> preset.pixel_edit.group_x(W, 3)
    ; preset.pixel_edit.group_x(W, 4) ).

def ws.pixel_edit.region_y :: int -> int -> int -> int.
ws.pixel_edit.region_y(H, Fit, R) :=
    ( R == 0 -> preset.pixel_edit.side_group_y(H, 0)
    ; R == 1 -> preset.pixel_edit.side_group_y(H, 1)
    ; R == 2 -> preset.pixel_edit.group_y(H, Fit, 2)
    ; R == 3 -> preset.pixel_edit.group_y(H, Fit, 2) + shell.ref_tab_strip_h
    ; R == 4 -> preset.pixel_edit.group_y(H, Fit, 3)
    ; preset.pixel_edit.side_group_y(H, 4) ).

def ws.pixel_edit.region_w :: int -> int -> int.
ws.pixel_edit.region_w(W, R) :=
    ( R == 0 -> preset.pixel_edit.group_w(W, 0)
    ; R == 1 -> preset.pixel_edit.group_w(W, 1)
    ; R == 2 or R == 3 -> preset.pixel_edit.group_w(W, 2)
    ; R == 4 -> preset.pixel_edit.group_w(W, 3)
    ; preset.pixel_edit.group_w(W, 4) ).

def ws.pixel_edit.region_h :: int -> int -> int -> int.
ws.pixel_edit.region_h(H, Fit, R) :=
    ( R == 0 -> preset.pixel_edit.side_group_h(H, 0)
    ; R == 1 -> preset.pixel_edit.side_group_h(H, 1)
    ; R == 2 -> preset.pixel_edit.group_h(H, Fit, 2)
    ; R == 3 -> preset.pixel_edit.group_h(H, Fit, 2) - shell.ref_tab_strip_h
    ; R == 4 -> preset.pixel_edit.group_h(H, Fit, 3)
    ; preset.pixel_edit.side_group_h(H, 4) ).
```

## 3. Toolbar contents

- **Tool-options bar (`REF_CONTEXT_BAR_H`, 32 points, top):** tool name, then the active tool's options in this order: brush shape and size, ink (`ToolSettings.ink`), dynamics, symmetry (X and Y toggles, the right-diagonal and left-diagonal toggles of REQ-PXL-870, axis fields, Reset Symmetry to Center), pixel-perfect toggle (enabled only for a 1-pixel Round or Square brush, ADR-0454), corner radius (Rectangle, Filled rectangle and Rectangular marquee), the Fill toggle (Contour and Polygon), the text options (Text: `editor/pixel/tools/text-tool.md` §2.2; the fields of `panels/tool-options.md`), tolerance (magic wand and select by colour), contiguous toggle, and the mask mode (new, add, subtract, intersect).
- **Left tool strip (48 points wide):** one button per tool in this order: Move, Rectangle select, Ellipse select, Lasso, Polygonal lasso, Magic wand, Select by colour, Pencil, Eraser, Brush, Spray, Paint bucket, Gradient, Line, Rectangle shape, Ellipse shape, Blur, Jumble, Eyedropper, Slice, Tile draw, Pan, Zoom, Text. The list above gives the slots in the order of the strip, with Text listed after Zoom only because its slot number is the last; the strip draws `ws.pixel_edit.strip_order`. It has 24 entries, and the strip has exactly 24 buttons, one per entry. Tile draw is one of the 24 and is always present in the slot after Slice. Text is slot 23 and sits before Pan in the strip, as in the owner's reference (WG-6898): the order of the strip is the explicit list `ws.pixel_edit.strip_order`, not the slot number, because an id never encodes a position.
- **Tile draw button:** always present in its slot after Slice. It is enabled only when the active layer is a tilemap; otherwise it is shown disabled (greyed) and a press does nothing, so no slot is removed and the strip never reflows. Both states are tested (AC-UI-661.1).
- **Status bar (`REF_STATUS_BAR_H`, 24 points):** cursor position in canvas pixels, selection size, active frame and layer, colour mode, zoom level.

**The tool strip and the tool-options bar as definitions (WG-6729).** The 24 slots of the strip are numbered `K` = 0..22 in the order of the list above, separators excluded (0 Move, 1 Rectangle select, 2 Ellipse select,
3 Lasso, 4 Polygonal lasso, 5 Magic wand, 6 Select by colour, 7 Pencil, 8 Eraser, 9 Brush, 10 Spray, 11 Paint bucket, 12 Gradient, 13 Line, 14 Rectangle shape, 15 Ellipse shape, 16 Blur, 17 Jumble, 18 Eyedropper, 19 Slice, 20 Tile
draw, 21 Pan, 22 Zoom, 23 Text). `ws.pixel_edit.tool_slot_y(H, P)` is the top of the button at position `P` of the strip (the slot `array.at(strip_order, P)`) in a window `H` high: the first slot is `ds.space.m` below the top of the strip, the buttons are `ws.pixel_edit.tool_button` (32) points wide and `ws.pixel_edit.tool_h(H)` high, centred in the 48-point strip (`x = 8`, on the band content line of `design-system/tokens.md` section 4.1), and the pitch of every two consecutive slots is the same, `ws.pixel_edit.tool_pitch(H)`: `ws.pixel_edit.tool_button + ds.space.m` (40 points, the owner's 40-point tool cell of WG-7058) when all 24 slots and a `ds.space.m` inset at both ends fit the strip, otherwise `ws.pixel_edit.tool_button` plus the largest gap *of the spacing scale* (`ds.space.s`, `xs`, `xxs`, `none`) at which they do, so the gap between two buttons is always a scale value (`design-system/tokens.md` section 4.1, WG-6997). When the 24 buttons do not fit even with no gap (1366 x 768 and below), the gap is `none` and the buttons shrink in height to `(work height - 2 ds.space.m) / 24`, never below `ws.pixel_edit.tool_glyph_px` (20, the tool glyph's size): 28 points at 1366 x 768 and 22 at 1024 x 640, so the whole strip stays inside the work area at every size. The glyph is the 20 x 20 icon of `design-system/icons.md` section 7.5 at one cell per point. Slots are at `y = 64, 104, 144, ..., 984` at 1920 x 1080 (ADR-1552, WG-6861, ADR-1650). The strip has no separator gap: the two separators of the mockup added `ds.space.m` after slot 6 and after slot 18, so the gaps between slots 6 and 7 and between slots 18 and 19 were 16 points where every other gap is 8 (owner report of 2026-12-13); the groups are told apart by their buttons, not by a gap (AC-UI-661.3). `tool_label(K)` is the accessible name of the button, the name of its menu entry (section 15; `ui:tool.*` of
`menus-tools-window-settings-help.md`) or, for the two slots that the strip labels Select by colour (6) and Brush (9), the name written here (their tools are `ToolId::SelectByColor` and `ToolId::Brush`, ADR-1552). `tool_slot(T)` is the slot that stands for tool `T`, and `active_slot(State)` is `tool_slot` of `active(tool(session(State)))`; it is the one table from the tool to the button (WG-6851, ADR-1551). A slot stands for its own tool and for the variants that its key toggles to or that classic editing groups with it: Line (slot 13) for `Line` and `Curve`, Rectangle shape (14) for `Rectangle` and `FilledRectangle`, Ellipse shape (15) for `Ellipse` and `FilledEllipse`; the Pan slot is `ToolId::Hand`; the Ellipse select slot is `ToolId::EllipticalMarquee` and the slot labelled Polygonal lasso is `ToolId::PolygonalLasso` (the slot that held `Polygon` before ADR-1181, which is a selection tool, not the drawing tool). `-1` for `Contour`, `Polygon` and `Text`, which have no slot and are reached from the Tools > Tool menu, their keys and the tool-options overflow menu: while one of them is active no strip button is selected. `slot_enabled(State, K)` says whether a click on slot `K` selects a tool: every slot is enabled but slot 20 (Tile draw), which is disabled while `tile_draw_enabled` is false (a press does nothing, and the button says so by being greyed). Slot 6 (Select by colour) is `ToolId::SelectByColor` and slot 9 (Brush) is `ToolId::Brush` (ADR-1552, `editor/pixel/tools/pencil-eraser-spray.md` section 4A and `selection/shapes-and-wand.md` section 6 rule 5a); their Brush options in the tool-options bar are the brush choice of the library (`qry:brush.list`), the ink, dynamics and symmetry, and no pixel-perfect toggle. `slot_glyph(K)` is the 16 x 16 `ds.glyph` string of the slot's tool (`design-system/icons.md` section 7.2), which the tool-options bar's preset chip draws, and `slot_glyph20(K)` is the 20 x 20 `ds.glyph20` string of the same tool (`design-system/icons.md` section 7.5), which the strip draws on its `FaceButton` (`view-models.md` section 4; ADR-1650). Both are a drawing for every slot (there is no placeholder glyph; slot 23 is the last branch). A button is selected exactly when its slot is the active slot, so one button at most is selected, none while the active tool has no slot, and a click on an enabled slot selects the button it was made on (AC-UI-661.2). `tile_draw_enabled(State)` is the rule of the Tile draw
button above (enabled only when the active layer is a tilemap): no definition of the active layer exists in the specification yet, so it is `false` (ledger of WG-6729). `active_tool_name(State)` is the name of the active
tool (the label of its `ui:tool.*` row). The four option controls of the Pencil in the tool-options bar are `chip_*`: the widths and the texts are those of the mockup, the gap between two is `ds.space.l`
(`mockups/pixel-edit.svg`, `x = 84, 216, 288, 372`).

```noema ws.pixel_edit.tools
def ws.pixel_edit.tool_button :: int.
ws.pixel_edit.tool_button := 32.

def ws.pixel_edit.tool_glyph_px :: int.
ws.pixel_edit.tool_glyph_px := 20.

def ws.pixel_edit.tool_h :: i32 -> int.
ws.pixel_edit.tool_h(H) :=
    ( ws.pixel_edit.tool_fits(H, ds.space.none) -> ws.pixel_edit.tool_button
    ; max(ws.pixel_edit.tool_glyph_px, (shell.work_h(H) - 2 * ds.space.m) / 24) ).

def ws.pixel_edit.tool_pitch :: i32 -> int.
ws.pixel_edit.tool_pitch(H) := ws.pixel_edit.tool_h(H) + ws.pixel_edit.tool_gap(H).

def ws.pixel_edit.tool_fits :: i32 -> int -> bool.
ws.pixel_edit.tool_fits(H, G) := 2 * ds.space.m + 24 * ws.pixel_edit.tool_button + 23 * G =< shell.work_h(H).

def ws.pixel_edit.tool_gap :: i32 -> int.
ws.pixel_edit.tool_gap(H) :=
    ( ws.pixel_edit.tool_fits(H, ds.space.m) -> ds.space.m
    ; ws.pixel_edit.tool_fits(H, ds.space.s) -> ds.space.s
    ; ws.pixel_edit.tool_fits(H, ds.space.xs) -> ds.space.xs
    ; ws.pixel_edit.tool_fits(H, ds.space.xxs) -> ds.space.xxs
    ; ds.space.none ).

def ws.pixel_edit.strip_order :: array(int).
ws.pixel_edit.strip_order :=
    [ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 23, 21, 22 ].

def ws.pixel_edit.strip_pos_from :: int -> int -> int.
ws.pixel_edit.strip_pos_from(K, P) :=
    ( P >= 23 or array.at(ws.pixel_edit.strip_order, P) == K -> P ; ws.pixel_edit.strip_pos_from(K, P + 1) ).

def ws.pixel_edit.strip_pos :: int -> int.
ws.pixel_edit.strip_pos(K) := ws.pixel_edit.strip_pos_from(K, 0).

def ws.pixel_edit.tool_slot_y :: i32 -> int -> int.
ws.pixel_edit.tool_slot_y(H, P) :=
    shell.work_y + ds.space.m + P * ws.pixel_edit.tool_pitch(H).

def ws.pixel_edit.tool_label :: int -> ui.label.
ws.pixel_edit.tool_label(K) :=
    ( K == 0 -> view.label("Move")
    ; K == 1 -> view.label("Rectangular marquee")
    ; K == 2 -> view.label("Ellipse select")
    ; K == 3 -> view.label("Lasso")
    ; K == 4 -> view.label("Polygonal lasso")
    ; K == 5 -> view.label("Magic wand")
    ; K == 6 -> view.label("Select by colour")
    ; K == 7 -> view.label("Pencil")
    ; K == 8 -> view.label("Eraser")
    ; K == 9 -> view.label("Brush")
    ; K == 10 -> view.label("Spray")
    ; K == 11 -> view.label("Paint bucket")
    ; K == 12 -> view.label("Gradient")
    ; K == 13 -> view.label("Line")
    ; K == 14 -> view.label("Rectangle")
    ; K == 15 -> view.label("Ellipse")
    ; K == 16 -> view.label("Blur")
    ; K == 17 -> view.label("Jumble")
    ; K == 18 -> view.label("Eyedropper")
    ; K == 19 -> view.label("Slice")
    ; K == 20 -> view.label("Draw tiles")
    ; K == 21 -> view.label("Hand")
    ; K == 22 -> view.label("Zoom")
    ; view.label("Text") ).

def ws.pixel_edit.tool_slot :: tool_id -> int.
ws.pixel_edit.tool_slot(T) :=
    case(T,
         [ Move() => 0, RectangularMarquee() => 1, EllipticalMarquee() => 2, Lasso() => 3, PolygonalLasso() => 4, MagicWand() => 5, SelectByColor() => 6,
           Pencil() => 7, Eraser() => 8, Brush() => 9, Spray() => 10, PaintBucket() => 11, Gradient() => 12, Line() => 13, Curve() => 13,
           Rectangle() => 14, FilledRectangle() => 14, Ellipse() => 15, FilledEllipse() => 15, Blur() => 16, Jumble() => 17,
           Eyedropper() => 18, Slice() => 19, TileDraw() => 20, Hand() => 21, Zoom() => 22, Text() => 23, _ => 0 - 1 ]).

def ws.pixel_edit.active_slot :: app_state -> int.
ws.pixel_edit.active_slot(State) := ws.pixel_edit.tool_slot(active(tool(session(State)))).

def ws.pixel_edit.slot_enabled :: app_state -> int -> bool.
ws.pixel_edit.slot_enabled(State, K) :=
    ( K == 20 -> ws.pixel_edit.tile_draw_enabled(State) ; true ).

def ws.pixel_edit.slot_glyph :: int -> str.
ws.pixel_edit.slot_glyph(K) :=
    ( K == 0 -> ds.glyph.move
    ; K == 1 -> ds.glyph.rectangular_marquee
    ; K == 2 -> ds.glyph.elliptical_marquee
    ; K == 3 -> ds.glyph.lasso
    ; K == 4 -> ds.glyph.polygonal_lasso
    ; K == 5 -> ds.glyph.magic_wand
    ; K == 6 -> ds.glyph.select_by_color
    ; K == 7 -> ds.glyph.pencil
    ; K == 8 -> ds.glyph.eraser
    ; K == 9 -> ds.glyph.brush
    ; K == 10 -> ds.glyph.spray
    ; K == 11 -> ds.glyph.paint_bucket
    ; K == 12 -> ds.glyph.gradient
    ; K == 13 -> ds.glyph.line
    ; K == 14 -> ds.glyph.rectangle
    ; K == 15 -> ds.glyph.ellipse
    ; K == 16 -> ds.glyph.blur
    ; K == 17 -> ds.glyph.jumble
    ; K == 18 -> ds.glyph.eyedropper
    ; K == 19 -> ds.glyph.slice
    ; K == 20 -> ds.glyph.tile_draw
    ; K == 21 -> ds.glyph.hand
    ; K == 22 -> ds.glyph.zoom
    ; ds.glyph.text ).

def ws.pixel_edit.slot_glyph20 :: int -> str.
ws.pixel_edit.slot_glyph20(K) :=
    ( K == 0 -> ds.glyph20.move
    ; K == 1 -> ds.glyph20.rectangular_marquee
    ; K == 2 -> ds.glyph20.elliptical_marquee
    ; K == 3 -> ds.glyph20.lasso
    ; K == 4 -> ds.glyph20.polygonal_lasso
    ; K == 5 -> ds.glyph20.magic_wand
    ; K == 6 -> ds.glyph20.select_by_color
    ; K == 7 -> ds.glyph20.pencil
    ; K == 8 -> ds.glyph20.eraser
    ; K == 9 -> ds.glyph20.brush
    ; K == 10 -> ds.glyph20.spray
    ; K == 11 -> ds.glyph20.paint_bucket
    ; K == 12 -> ds.glyph20.gradient
    ; K == 13 -> ds.glyph20.line
    ; K == 14 -> ds.glyph20.rectangle
    ; K == 15 -> ds.glyph20.ellipse
    ; K == 16 -> ds.glyph20.blur
    ; K == 17 -> ds.glyph20.jumble
    ; K == 18 -> ds.glyph20.eyedropper
    ; K == 19 -> ds.glyph20.slice
    ; K == 20 -> ds.glyph20.tile_draw
    ; K == 21 -> ds.glyph20.hand
    ; K == 22 -> ds.glyph20.zoom
    ; ds.glyph20.text ).

def ws.pixel_edit.with_tool :: app_state -> tool_id -> app_state.
ws.pixel_edit.with_tool(State, T) :=
    case(cmd:tool.select(T, false, State), [ Ok(P) => fst(P), Err(_) => State ]).

def ws.pixel_edit.tile_draw_enabled :: app_state -> bool.
ws.pixel_edit.tile_draw_enabled(State) := false.

def ws.pixel_edit.active_tool_name :: app_state -> str.
ws.pixel_edit.active_tool_name(State) :=
    case(active(tool(session(State))),
         [ Pencil() => "Pencil", Eraser() => "Eraser", Spray() => "Spray", Line() => "Line", Curve() => "Curve", Rectangle() => "Rectangle", FilledRectangle() => "Filled rectangle", Ellipse() => "Ellipse", FilledEllipse() => "Filled ellipse", Contour() => "Contour", Polygon() => "Polygon", PaintBucket() => "Paint bucket", Gradient() => "Gradient", Blur() => "Blur", Jumble() => "Jumble", Eyedropper() => "Eyedropper", Hand() => "Hand", Zoom() => "Zoom", Move() => "Move", RectangularMarquee() => "Rectangular marquee", Lasso() => "Lasso", MagicWand() => "Magic wand", Slice() => "Slice", TileDraw() => "Draw tiles", EllipticalMarquee() => "Elliptical marquee", PolygonalLasso() => "Polygonal lasso", Text() => "Text", Brush() => "Brush", SelectByColor() => "Select by colour" ]).

def ws.pixel_edit.symmetry_on :: app_state -> bool.
ws.pixel_edit.symmetry_on(State) := horizontal(symmetry(tool(session(State)))).

def ws.pixel_edit.pixel_perfect_on :: app_state -> bool.
ws.pixel_edit.pixel_perfect_on(State) := case(map.find(tool_settings(session(State)), active(tool(session(State)))), [ None() => false, Some(Cs) => pixel_perfect(Cs) ]).
```

**Clicks on the strip and on the option controls (WG-6739).** `ws.pixel_edit.click(State, Id, Mods)` is the command that a primary-button `Click(Id, Info)` event submits, `Mods` being the click's `std.app.Mods` (`architecture/runtime.md` section 2.2). A click on slot `K` (`Id` `100 + K`) is `cmd:tool.select { tool, temporary: false }` with the `ToolId` of the slot, the inverse of `active_slot`: the Tile draw slot while it is disabled submits no command ("a press does nothing"). The four option controls of the Pencil are `ws.pixel_edit.chip_label(C)`: `C` 2, Symmetry X, submits `cmd:tool.set_symmetry` with `horizontal` toggled and the other three fields unchanged (the payload `toggle` of `application-shell/menus-predicates.md` section 1, rule 7), and `C` 3, Pixel-perfect, submits `cmd:tool.set_settings` with the project of the active document (`ws.pixel_edit.active_project`: the project named by the `BranchDef` of the branch of the active `OpenDocument`, the chain of `application-shell/view-models.md` section 1, `view.branch_document`; ADR-1160 rule 2) and the settings of the active tool with `pixel_perfect` negated, and submits no command when no document is active or its branch has no definition (there is no project to name; ledger WG-6739, row 29); the brush-size control (`C` 0) and the ink control (`C` 1) open a value choice that the specification does not state as a command, and submit none (ledger WG-6739, row 6). A left click on the palette swatch of index `n` (`Id` `21000 + n`, `frontend/panels/palettes.md` section 7) selects it, `cmd:selection.set` of the active document with `Replace` and the one target `PaletteEntry(n)` from the interactive actor (`palettes.md`, Selection: "one swatch is selected by click"), and then, on the state that command returns, submits `cmd:color.set_foreground` with that entry of the active sprite's palette and the sprite's id (step 4 of the walkthrough in section 12; the surface of `cmd:color.set_foreground`, the swatch handler of the colour bar): the colour is `Indexed(n)` for an Indexed sprite and the entry's `Rgba8` otherwise, which the boundary converts for a Grayscale sprite (ADR-0453); with no active sprite, or an index past the palette, the click submits no command (ledger WG-6784). A left click on a layer row (`Id` `36000 + R`, the `Region` of row `R` of the timeline, which is the workspace's layer list since ADR-1648; its eye, lock and mode buttons and its cels are nested regions with their own ids) selects that layer as `panels/layer-hierarchy.md` § Selection states, by the modifiers the `Click` carries (`ws.pixel_edit.layer_click`, `ws.pixel_edit.pick_mode`): a plain click is `cmd:selection.set` of the active document with `Replace` and the one target `Layer(L)` from the interactive actor; the primary modifier held (`mods.primary`: Ctrl on Windows and Linux, Command on macOS) is `Toggle` of `Layer(L)`; Shift held (`mods.shift`) is `Range { to: Layer(L) }` from the anchor of the selection, in the list order of layers, and a plain `Replace` when there is no anchor yet. A group row is a row like any other, so its click selects the group layer as `Layer`. Each makes `L` the active layer (`active.after_set`: `Replace` and `Toggle` from the target, `Range` from `to`), so the row is highlighted, the inspector shows the layer and the next stroke lands on it. WG-6947: the rows had no click target, so a second layer could not be chosen. A committed text of the palette's hex field (`FieldCommitted(20101, Text)`, `frontend/panels/palettes.md` section 7) that `panel.hex_parse` reads as a colour submits `cmd:palette.edit` of the active sprite's palette (`PaletteTarget::Sprite` of the active document) at the index of the selected entry, with `rgba: Some(colour)` and `name: None` (`palettes.md` Controls, "Colour editor fields"); text that does not parse, no selected entry or no active sprite submits nothing (`ws.pixel_edit.field_commit`).

```noema ws.pixel_edit.click
def tool_settings.with_pixel_perfect :: tool_settings -> bool -> tool_settings.
tool_settings.with_pixel_perfect(S, Value) :=
    ToolSettings(tool(S), brush(S), ink(S), Value, shade_ramp(S), spray_density(S), fill_tolerance(S), fill_contiguous(S), fill_sample(S), gradient_kind(S), shape_rotation(S), dynamics(S), shape_filled(S), corner_radius(S), text(S), pick_mode(S), pick_source(S), move_auto_select(S), fill_connectivity(S), fill_stop_at_grid(S), gradient_dither(S), ink_opacity(S)).

def ws.pixel_edit.slot_tool :: app_state -> int -> option(tool_id).
ws.pixel_edit.slot_tool(State, K) :=
    ( K == 0 -> Some(Move()) ; K == 1 -> Some(RectangularMarquee()) ; K == 2 -> Some(EllipticalMarquee()) ; K == 3 -> Some(Lasso()) ; K == 4 -> Some(PolygonalLasso())
    ; K == 5 -> Some(MagicWand()) ; K == 6 -> Some(SelectByColor()) ; K == 7 -> Some(Pencil()) ; K == 8 -> Some(Eraser()) ; K == 9 -> Some(Brush()) ; K == 10 -> Some(Spray())
    ; K == 11 -> Some(PaintBucket()) ; K == 12 -> Some(Gradient()) ; K == 13 -> Some(Line()) ; K == 14 -> Some(Rectangle())
    ; K == 15 -> Some(Ellipse()) ; K == 16 -> Some(Blur()) ; K == 17 -> Some(Jumble()) ; K == 18 -> Some(Eyedropper())
    ; K == 19 -> Some(Slice()) ; K == 20 -> ( ws.pixel_edit.tile_draw_enabled(State) -> Some(TileDraw()) ; None() )
    ; K == 21 -> Some(Hand()) ; K == 22 -> Some(Zoom()) ; K == 23 -> Some(Text())
    ; None() ).

def ws.pixel_edit.active_project :: app_state -> option(id(project)).
ws.pixel_edit.active_project(State) :=
    case(active_document(session(State)),
         [ None() => None()
         , Some(D) => case(open_document.lookup(State, D),
                           [ None() => None()
                           , Some(Od) => case(map.find(defs(branches(project(State))), branch(Od)),
                                              [ None() => None(), Some(Def) => Some(project(Def)) ]) ]) ]).

def ws.pixel_edit.choice :: app_state -> u32 -> u32 -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.choice(State, Id, I) :=
    Sym is symmetry(tool(session(State))),
    ( Id == 202 -> Some(cmd:tool.set_symmetry(SymmetrySettings(I == 1, vertical(Sym), axis_x2(Sym), axis_y2(Sym), right_diagonal(Sym), left_diagonal(Sym)), State))
    ; None() ).

def ws.pixel_edit.toggled :: app_state -> u32 -> bool -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.toggled(State, Id, On) :=
    Cur is map.find(tool_settings(session(State)), active(tool(session(State)))),
    ( Id == 203 -> case(Cur, [ None() => None(), Some(Cs) => case(ws.pixel_edit.active_project(State), [ Some(P) => Some(cmd:tool.set_settings(P, tool_settings.with_pixel_perfect(Cs, On), State)), None() => None() ]) ])
    ; None() ).

def ws.pixel_edit.tab_click :: app_state -> int -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.tab_click(State, N) :=
    ( N / 10 < 5 and N rem 10 < preset.pixel_edit.tab_count(N / 10)
      -> Some(cmd:workspace.select_tab(NodeId(preset.pixel_edit.group_id(N / 10)), N rem 10, State))
      ; None() ).

def ws.pixel_edit.cel_click :: app_state -> int -> app.mods -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.cel_click(State, N, Mods) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(S) => ( N / 1000 < view.layer_list_size(S, root_layers(S), 0) and N rem 1000 < array.len(frame_order(S))
                        -> case(active_document(session(State)),
                                [ None() => None()
                                , Some(D) => ws.pixel_edit.pick(State, D, Mods, Cel(layer(view.layer_at(S, root_layers(S), 0, N / 1000, 0, None())), array.at(frame_order(S), N rem 1000))) ])
                        ; None() ) ]).

def ws.pixel_edit.pick_mode :: app_state -> id(document) -> app.mods -> selection_target -> selection_mode.
ws.pixel_edit.pick_mode(State, D, Mods, T) :=
    ( app.mods_shift(Mods) -> case(selection.anchor(State, ActorId("user"), D), [ None() => Replace(), Some(_) => Range(T) ])
    ; ( app.mods_primary(Mods) -> Toggle() ; Replace() ) ).

def ws.pixel_edit.pick_targets :: selection_mode -> selection_target -> array(selection_target).
ws.pixel_edit.pick_targets(M, T) := case(M, [ Range(_) => selection.no_targets, _ => [T] ]).

def ws.pixel_edit.pick :: app_state -> id(document) -> app.mods -> selection_target -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.pick(State, D, Mods, T) :=
    M is ws.pixel_edit.pick_mode(State, D, Mods, T),
    Some(cmd:selection.set(D, M, ws.pixel_edit.pick_targets(M, T), None(), ActorId("user"), State)).

def ws.pixel_edit.layer_click :: app_state -> int -> app.mods -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.layer_click(State, R, Mods) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(S) => ( R < view.layer_list_size(S, root_layers(S), 0)
                        -> case(active_document(session(State)),
                                [ None() => None()
                                , Some(D) => ws.pixel_edit.pick(State, D, Mods, Layer(layer(view.layer_at(S, root_layers(S), 0, R, 0, None())))) ])
                        ; None() ) ]).

def ws.pixel_edit.click :: app_state -> u32 -> app.mods -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.click(State, Id, Mods) :=
    ( Id >= 100 and Id < 124 -> case(ws.pixel_edit.slot_tool(State, Id - 100), [ Some(T) => Some(cmd:tool.select(T, false, State)), None() => None() ])
    ; Id >= 300 and Id < 350 -> ws.pixel_edit.tab_click(State, Id - 300)
    ; Id >= 1000000 -> ws.pixel_edit.cel_click(State, Id - 1000000, Mods)
    ; Id >= 21000 and Id < 21256 -> ws.pixel_edit.swatch_click(State, Id - 21000)
    ; Id >= 36000 and Id < 37000 -> ws.pixel_edit.layer_click(State, Id - 36000, Mods)
    ; None() ).

def ws.pixel_edit.swatch_colour :: sprite -> int -> pixel_value.
ws.pixel_edit.swatch_colour(S, N) :=
    case(colour_mode(S), [ Indexed(_) => Indexed(PaletteIndex(N)), _ => Rgba(rgba(array.at(entries(palette(S)), N))) ]).

def ws.pixel_edit.then_foreground :: result(pair(app_state, array(effect)), str) -> pixel_value -> id(sprite) -> result(pair(app_state, array(effect)), str).
ws.pixel_edit.then_foreground(R, Colour, Sp) :=
    case(R, [ Err(C) => Err(C)
            , Ok(P) => case(cmd:color.set_foreground(Colour, Some(Sp), fst(P)),
                            [ Err(C) => Err(C), Ok(Q) => Ok((fst(Q), array.concat(snd(P), snd(Q)))) ]) ]).

def ws.pixel_edit.sprite_palette :: id(document) -> id(sprite) -> palette_target.
ws.pixel_edit.sprite_palette(D, Sp) := Sprite(D, Sp).

def ws.pixel_edit.hex_commit :: app_state -> str -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.hex_commit(State, Text) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(S) => ( view.palette_selected(State, S) < 0 -> None()
                      ; case(panel.hex_parse(Text),
                             [ None() => None()
                             , Some(C) => case(active_document(session(State)),
                                               [ None() => None()
                                               , Some(D) => Some(cmd:palette.edit(ws.pixel_edit.sprite_palette(D, id(S)), PaletteIndex(view.palette_selected(State, S)),
                                                                                  Some(C), None(), State)) ]) ]) ) ]).

def ws.pixel_edit.field_commit :: app_state -> u32 -> str -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.field_commit(State, Id, Text) := ( Id == 20101 -> ws.pixel_edit.hex_commit(State, Text) ; None() ).

def ws.pixel_edit.swatch_target :: int -> selection_target.
ws.pixel_edit.swatch_target(N) := PaletteEntry(N).

def ws.pixel_edit.swatch_click :: app_state -> int -> option(result(pair(app_state, array(effect)), str)).
ws.pixel_edit.swatch_click(State, N) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(S) => ( N < array.len(entries(palette(S)))
                        -> case(active_document(session(State)),
                                [ None() => None()
                                , Some(D) => Some(ws.pixel_edit.then_foreground(
                                                 cmd:selection.set(D, Replace(), [ws.pixel_edit.swatch_target(N)], None(), ActorId("user"), State),
                                                 ws.pixel_edit.swatch_colour(S, N), id(S))) ])
                        ; None() ) ]).
```

## 4. Task-specific tools

Tools are `ToolId` values of PXL. Each tool's stroke or operation is one command (ADR-0450); the workspace only chooses and configures tools: choosing a tool (a key or a tool-strip button) and changing a tool option send only session commands (`cmd:tool.select`, `cmd:tool.set_settings`, `cmd:brush.set_active`) and leave the document and its history unchanged, and only a gesture on the canvas draws (ADR-1643 item 21). Keys are the verified keys of `editor/pixel/shortcuts/index.md` §5.1, with Pencil on `B` (ADR-0455). [checks: PC-C3-32, AC-UI-668.3, AC-UI-662.1, AC-UI-668.5]

### 4.1 Where the expansion capabilities live (WG-6849)

The tree of `preset(pixel_edit)` and its 23-tool strip are unchanged (REQ-UI-2203, REQ-UI-900). Every capability of the expanded product enters this workspace only through one of the five entries of the table; none adds a docked group, a tool-strip button or a permanent tool-options item. [checks: AC-UI-900.2, AC-UI-900.3, AC-UI-900.4]

| Capability | Entry in the drawing workspace | Defined in |
|---|---|---|
| Effects, masks, clipping, source link of the active layer | Section 6 of `ui:panel.properties` (compact), with "Open Effects" opening `ui:panel.fx_stack` as a tab beside the properties group | `panels/edit-fx-stack.md`, `application-shell/arch-workspace-system.md` section 4 |
| Dither pattern, auto-advance, pressure curve | Items of the tool-options bar shown only for the tools whose settings use them; the dither tiles panel `ui:panel.dither_tiles` opens from the item's "Tiles" button | `panels/edit-dither-tiles.md`, `panels/edit-input-settings.md` |
| Reference board | `ui:panel.reference_board`, floating, opened from Window > Reference board; in no default tree | `panels/edit-reference-board.md` |
| Palette tools, vector and text inspector, hardware profile, pen and touch | Window > Panels rows; the vector inspector also opens from the properties section of a vector or text layer | `panels/edit-palette-tools.md`, `panels/edit-vector.md`, `panels/edit-hardware-profile.md`, `panels/edit-input-settings.md` |
| Timelapse, generation and rig tasks | Not in this workspace; their workspaces carry them (`animation`, `procedural_synthesis`, `skeletal_rigging`, `three_d`) | their workspace files |

## 5. Screen layout

Geometry is in section 2. Viewport: canvas centred at 100% zoom or at the last zoom of the document; zoom buttons and the zoom field sit in the viewport's status row (the zoom controls and status row of `ui:panel.viewport`). Zoom changes use `cmd:viewport.set_zoom`.

## 6. Component hierarchy

```
PixelEditWorkspace
├─ MenuBar (ui:menu.*)
├─ ToolOptionsBar (context_bar_h)
├─ ToolStrip (40 pt) → ToolButton × 24, Tile draw enabled only when the active layer is a tilemap (order of section 3)
├─ DockArea
│  ├─ TabGroup[palette, tilesets] → PaletteGrid, TilesetList
│  ├─ TabGroup[brushes] → BrushList
│  ├─ DocumentGroup (DOC) → Viewport (canvas, rulers, grid, guides, selection outline)
│  ├─ TabGroup[timeline] → TimelineToolbar (PlaybackControls, LayerAndFrameButtons, OnionControls, Readout), FrameHeader, LayerRows (eye, lock, mode, name, cels)
│  └─ TabGroup[properties, selection_properties] → CelProperties, LayerProperties, MaskProperties
└─ StatusBar (status_bar_h)
```

## 7. Interaction state diagram (main task: paint a stroke)

The state of the stroke is the gesture state machine held in `UiState.interaction` (rulings-r1 R11.1; default `Idle`, never persisted); the boundary keeps only raw platform handles. States: `Idle` → `Hover` (pointer over canvas, tool armed) → `Pressing` (button down, points buffered in `UiState.interaction`) → `Stroking` (pointer moved with button held; `UiState.interaction` buffers `StrokeInput.points`) → `Committing` (button released; one `cmd:draw.stroke` is applied) → `Idle`. [checks: pixel-edit-stroke#undo-removes-last-stroke-only, AC-UI-662.4, AC-UI-662.5]

- `Pressing` → `Committing` on release with no pointer movement: the buffer holds one point, and `cmd:draw.stroke` is applied with that single point (a dot). This is the single-point transition; no second state is needed.
- `Pressing` → `Idle` on Escape: the buffer is discarded, no command.
- `Stroking` → `Idle` on Escape: discarded, no command.
- Right button press during `Stroking`: ignored (the first button decides the stroke's button, ADR-0450).
- Pointer leaves the canvas during `Stroking`: the stroke continues with points clamped to the canvas edge pixel until release.
- `Space` pressed during `Pressing` or `Stroking`: ignored. Pan starts only from `Hover` or `Idle` (section 9).
- `Ctrl+Z` pressed during `Pressing` or `Stroking`: ignored. Undo runs from `Idle` only, so that undo never interleaves with a stroke.
[checks: AC-UI-662.3]

Selection marquee follows the same states with `cmd:mask.select_rect` (or the chosen mask tool) on `Committing`. [checks: AC-UI-663.2]

## 8. Event → command mapping

| Event (workspace context) | Command | Undo |
|---|---|---|
| Release after Pencil, Eraser, Brush, Spray, Blur or Jumble stroke | `cmd:draw.stroke` (payload is the full point list) | one history entry |
| Click with Paint bucket | `cmd:draw.fill` | one entry |
| Release after Gradient drag | `cmd:draw.gradient` | one entry |
| Release after Rectangle/Ellipse select or Lasso/Polygon close | `cmd:mask.select_rect`, `cmd:mask.select_ellipse`, `cmd:mask.select_lasso`, `cmd:mask.select_polygon` | as mask.* (this workspace does not create its own entries) |
| Magic wand click | `cmd:mask.magic_wand` | as mask.* |
| Select by colour click | `cmd:mask.select_by_color` | as mask.* |
| `ui:menu.select.none` (native chord Ctrl+D; no chord in the `browser` profile, index.md section 18) | `cmd:mask.deselect` | as mask.* |
| Move tool drag on selection | `cmd:mask.move` on release | one entry |
| Arrow key burst with a selection | `cmd:mask.move` once per burst (section 9) | one entry per burst |
| Layer row drag to a new position | `cmd:layer.move` on release | one entry |
| Layer visibility toggle | `cmd:layer.set_properties` | one entry |
| Layer lock toggle | `cmd:layer.set_properties` | one entry |
| New layer button | `cmd:layer.create` | one entry |
| Frame cell click | `cmd:frame.seek` | none (session) |
| Frame duration field commit | `cmd:frame.set_duration` | one entry |
| Frame add button | `cmd:frame.create` | one entry |
| Onion skin toggle or opacity change (also `F3` for the toggle) | `cmd:onion.set` | none (session) |
| Play button | `cmd:frame.play` | none (session) |
| Stop button | `cmd:frame.stop` | none (session) |
| Palette swatch click | `cmd:color.set_foreground` (or background with secondary button) | none (session) |
| Palette swatch edit commit | `cmd:palette.edit` | one entry |
| Brush shape or size change | `cmd:brush.set_active` | none (session tool settings) |
| Ctrl+C / Ctrl+X / Ctrl+V | `cmd:clipboard.copy`, `cmd:clipboard.cut`, `cmd:clipboard.paste` | cut and paste one entry each |
| Zoom In / Zoom Out / zoom field | `cmd:viewport.set_zoom` | none (session) |

## 9. Focus and keyboard

- Opening the workspace focuses `ui:panel.viewport`; the tool strip and tool-options bar are reachable with F6.
- Tool keys act only when the viewport or the tool strip has focus; inside a text field they type text.
- **Arrow keys with a selection** move the selection by one pixel. A **burst** is a run of consecutive arrow presses with no other input between them. The burst is committed as one `cmd:mask.move` (one history entry, index section 18, decision D-5): the first press starts the burst and its `Effect::Timer` request is 500 ms; a non-arrow input or the 500 ms `Command::Tick` with no further arrow press ends it.
- **Arrow keys with no selection** do nothing: no command is built and no entry is made. Arrow keys with a paint tool armed and no selection are treated the same way (no nudge; the paint tool is unchanged).
- `[` and `]` change the brush diameter by one pixel (the increment and decrement of the brush size are one pixel); `Shift+[` and `Shift+]` change it by ten pixels; the result stays within `limit.brush_dim_min` to `limit.brush_dim_max` (1 to 256) and a press at a bound changes nothing (ADR-1643 item 20).
- **Space** held with a paint tool pans from `Hover` or `Idle` (hold key, modal, ADR-0497); releasing restores the tool with no command. Space during `Pressing` or `Stroking` is ignored (section 7).
- **Escape** during `Pressing` or `Stroking` cancels the stroke with no command (section 7).
- `Ctrl+Z` and `Ctrl+Shift+Z` run `cmd:history.undo` and `cmd:history.redo` on the current document from `Idle`.
- `F3` toggles onion skin (`cmd:onion.set`, session). `Space`, `F3` and the other keys above are the keymap entries of ADR-0497 for this workspace.
[checks: PC-C3-34, pixel-edit-stroke#arrow-without-selection-changes-nothing, AC-UI-2672.1]

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. The left dock is 200 wide with the palette and brushes group as a 24-point rail outside it; the right dock is 200 wide; tool labels hide.
- `H` minimal (640 to 719): step 3. The timeline (bottom dock) is 120 high.
- `1366×768` (standard width, short height): no step. Rectangles are in section 2.
- `1024×640`: all four steps. Rectangles are in section 2.

## 11. Native and browser

- Native: stroke input uses the platform pen binding of PLAT `PointerSample` (`pressure`, `tilt`, `eraser`; acceptance is device-independent: recorded `PointerSample` traces covering pressure, tilt, the stylus buttons and the eraser end are replayed by AC-UI-2438.5, and one manual check with any Windows Ink pen is item 1 of the owner manual checklist in `docs/owner-checks.md`, ADR-1643 item 22; rulings-r1 R5.4 and R5.5; `platforms/capability-matrix.md` CAP-PLAT-PEN, CAP-PLAT-PEN-TILT, CAP-PLAT-PEN-ERASER); the viewport uses the GPU backend order of ADR-0906.
- Browser: pen pressure, tilt and eraser come from `PointerEvent.pressure`, `tiltX`/`tiltY` and `button == 5` when `pointerType == "pen"` (`platforms/browser-host.md` section on pointer events; rulings-r1 R5.4); Open and Save use the File System Access API or upload and download (ADR-0904); the GPU path is WebGPU only (ADR-1640), and the canvas output is identical.
- Shortcuts: the browser keymap replaces the browser-reserved chords (ADR-0903) with their alternatives; the workspace's shortcut hints show the chord of the running platform.
- Below 1024×640 in the browser the page scrolls (index section 14); the layout is unchanged.
[checks: AC-UI-2438.1, AC-UI-2438.2, AC-UI-2438.3, AC-UI-2438.4, AC-UI-2438.5]

## 12. End-to-end walkthrough

1. The user chooses Window > Workspace > Pixel editing. `cmd:workspace.activate` (`ui:ws.pixel_edit`) applies the saved layout, or the default tree of section 2. No document changes.
2. The user opens a sprite with File > Open (`ui:menu.file.open`); the sprite becomes the current document (`cmd:document.open` owned by PER).
3. The user selects the Pencil (`B`) and sets the brush size with `]`. Brush changes are session settings: no command for the size beyond `cmd:brush.set_active` when a library brush is chosen.
4. The user clicks a palette swatch: `cmd:color.set_foreground` (session).
5. The user drags on the viewport: `Hover` → `Pressing` → `Stroking` → `Committing`; one `cmd:draw.stroke` is applied with the full point list and the tool settings snapshot.
6. The user adds a layer with the timeline toolbar's New layer button: `cmd:layer.create`; then adds a frame with New frame: `cmd:frame.create`.
7. The user toggles onion skin with `F3` (session, `cmd:onion.set`), plays the animation (`cmd:frame.play`), and stops it (`cmd:frame.stop`, the Stop button).
8. The user chooses File > Export as: the shell entry switches to `ui:ws.export_compilation` (`cmd:workspace.activate`) with its export settings panel focused. No document changes here.
9. Ctrl+Z reverts the stroke: `cmd:history.undo` removes exactly one stroke entry.

## 13. Requirements and acceptance criteria

### REQ-UI-660 — Default arrangement at both reference sizes

- **Statement:** The workspace opens with the tree of section 2 and the rectangles of its tables at 1920×1080 and 1366×768, and the rectangles of the 1024×640 table at the minimum window.
- **Priority:** must

#### AC-UI-660.1 — Rectangles

- **Criterion:** Each region's rectangle equals the table of section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("pixel_edit")].
do := [open_workspace("ws.pixel_edit")].
expect := [region_rect("layers_and_tilesets", 1920, 1080) == rect(48, 56, 320, 600), region_rect("layers_and_tilesets", 1366, 768) == rect(48, 56, 320, 563), region_rect("layers_and_tilesets", 1024, 640) == rect(72, 56, 200, 560), region_rect("palette_and_brushes", 1920, 1080) == rect(48, 661, 320, 395), region_rect("palette_and_brushes", 1366, 768) == rect(48, 624, 320, 120), region_rect("palette_and_brushes", 1024, 640) == rect(48, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(373, 56, 1242, 837), region_rect("doc_group", 1366, 768) == rect(373, 56, 688, 525), region_rect("doc_group", 1024, 640) == rect(277, 56, 542, 397), region_rect("viewport", 1920, 1080) == rect(373, 80, 1242, 813), region_rect("viewport", 1366, 768) == rect(373, 80, 688, 501), region_rect("viewport", 1024, 640) == rect(277, 80, 542, 373), region_rect("timeline", 1920, 1080) == rect(373, 898, 1242, 158), region_rect("timeline", 1366, 768) == rect(373, 586, 688, 158), region_rect("timeline", 1024, 640) == rect(277, 458, 542, 158), region_rect("properties_and_selection_properties", 1920, 1080) == rect(1620, 56, 300, 1000), region_rect("properties_and_selection_properties", 1366, 768) == rect(1066, 56, 300, 688), region_rect("properties_and_selection_properties", 1024, 640) == rect(824, 56, 200, 560)].
```

#### AC-UI-660.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing in colour by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/pixel-edit.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("pixel_edit", Size)].
golden := stored_golden_image(workspace("pixel_edit"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.pixel_edit", Size)].
```

### REQ-UI-661 — Tool strip lists the classic tool set in fixed order

- **Statement:** The left tool strip shows the 24 buttons of section 3 in that order, Tile draw included, and every PXL tool that the editor owner defines appears exactly once in the strip or in the tool-options overflow menu.
- **Priority:** must

#### AC-UI-661.1 — Strip content

- **Criterion:** With a non-tilemap active layer the strip has 24 buttons and Tile draw is disabled in the slot after Slice; with a tilemap active layer the same 24 buttons are present and Tile draw is enabled. The button order equals section 3 (separators excluded). The set of tool ids in the strip union the overflow menu equals `qry:tool.list` with zero duplicates, in both states.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, bool,
        holds(array.len(ws.pixel_edit.strip_buttons(T)) == 23
              and array.map(ws.pixel_edit.strip_buttons(T), B => ws.pixel_edit.button_label(B)) == array.tabulate(23, ws.pixel_edit.tool_label)
              and ws.pixel_edit.button_enabled(array.at(ws.pixel_edit.strip_buttons(T), 20)) == T
              and (\+ array.has_repeat(ws.pixel_edit.strip_and_overflow_tool_ids(T)))
              and array.sort(ws.pixel_edit.strip_and_overflow_tool_ids(T)) == array.sort(qry:tool.list()))).
evidence := exhaustive.
```

#### AC-UI-661.2 — A tool button is selected exactly when its tool is active (WG-6851)

- **Criterion:** In every state, the strip shows slot `K` selected if and only if `K` is `ws.pixel_edit.tool_slot` of the active tool, so that after `cmd:tool.select` of any of the 29 `ToolId` variants the selected buttons are exactly the slot of that tool (none for `Contour`, `Polygon` and `Text`, which have no slot). A click on an enabled slot selects the tool of that slot and then shows that slot selected and no other. Every slot but Tile draw has its own tool (Select by colour is `SelectByColor`, Brush is `Brush`); a slot with no tool to select (Tile draw while it is disabled) is shown disabled, so no button accepts a click that selects nothing. The tool table (`tool_slot`), the click table (`slot_tool`) and the drawn node (`GlyphButton` `selected`) are three readings of one fact, and the criterion fails when any two disagree.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, tool_id,
        holds(array.all(array.range(0, 24),
                        K => view.tool_button_selected(ws.pixel_edit.with_tool(app_state.initial(runtime_startup.desktop), T), 1080, K)
                             == (ws.pixel_edit.tool_slot(T) == K)))
        & holds(array.all(array.range(0, 24),
                          J => case(ws.pixel_edit.slot_tool(app_state.initial(runtime_startup.desktop), J),
                                    [ Some(U) => ( ws.pixel_edit.tool_slot(U) == J and ws.pixel_edit.slot_enabled(app_state.initial(runtime_startup.desktop), J) )
                                    , None() => \+ ws.pixel_edit.slot_enabled(app_state.initial(runtime_startup.desktop), J) ])))).
evidence := exhaustive.
```

#### AC-UI-661.3 — Every button of the strip has the same pitch (WG-6856)

- **Criterion:** The tops of the 24 positions of the strip are `ws.pixel_edit.tool_slot_y(H, P)` and the distance between the tops of every two consecutive slots is `ws.pixel_edit.tool_pitch(H)` (`ws.pixel_edit.tool_button + ds.space.m`, 40 points, whenever the 24 slots fit the strip, as at 1920 x 1080; the largest pitch that fits otherwise, `ws.pixel_edit.tool_h(H)` with no gap), with no exception for a group, a separator or a disabled slot; so the gap between two buttons is the same everywhere, and the strip never reaches the status bar or the window edge at 1920 x 1080, 1366 x 768 and 1024 x 640 (REQ-UI-112). The strip node list holds the 24 `FaceButton` rectangles of the same size at those tops (`view.tool_strip`).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(H, range(int, 640, 2160), all(K, range(int, 0, 22),
        holds(ws.pixel_edit.tool_slot_y(H, K + 1) - ws.pixel_edit.tool_slot_y(H, K) == ws.pixel_edit.tool_pitch(H))))
    & holds(ws.pixel_edit.tool_pitch(1080) == 40
            and ws.pixel_edit.tool_slot_y(1080, 23) + ws.pixel_edit.tool_h(1080) =< shell.work_y + shell.work_h(1080)
            and ws.pixel_edit.tool_slot_y(768, 23) + ws.pixel_edit.tool_h(768) =< shell.work_y + shell.work_h(768)
            and ws.pixel_edit.tool_slot_y(640, 23) + ws.pixel_edit.tool_h(640) =< shell.work_y + shell.work_h(640)).
evidence := [exhaustive, concrete].
```

The click-by-click check of the same criterion is TEST-UI-662A (`tools/eidovra-app/tool_strip_check.py`): a script clicks every one of the 24 strip buttons in the app and reads the `selected` and `enabled` state of all 24 after each click (`expect selected` of the host script, Noema `script.rs`).

### REQ-UI-662 — One stroke, one command

- **Statement:** A press, any number of moves and a release of one paint tool produce exactly one `cmd:draw.stroke` (or one `cmd:draw.fill` or `cmd:draw.gradient`) and no intermediate command.
- **Priority:** must

#### AC-UI-662.1 — Command count

- **Criterion:** For a scripted stroke of 500 moves, the number of commands emitted between press and release is 0 and the number after release is exactly 1.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool()].
do := [press(), moves(500), release()].
expect := [commands_before_release == 0, commands_on_release == 1].
```

#### AC-UI-662.2 — Escape cancels

- **Criterion:** Pressing Escape between press and release emits no command and leaves the document revision unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool()].
do := [press(), key("Escape"), release()].
expect := [commands_emitted == 0, document_revision_after == document_revision_before].
```

#### AC-UI-662.3 — Single point

- **Criterion:** A press and release at one pixel with no movement emits exactly one `cmd:draw.stroke` whose point list has one point.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), pixel(1)].
do := [press_at(pixel(1)), release_at(pixel(1))].
expect := [commands_on_release == 1, emitted_command_name == "draw.stroke", stroke_point_count == 1].
```

#### AC-UI-662.4 — The gesture state is held in UiState.interaction and never persisted
- **Criterion:** In 100 generated stroke gestures, the gesture state machine is held in `UiState.interaction`, its default value is `Idle`, and the value is absent from the saved workspace layout. Fails when the state lives elsewhere, its default is not `Idle`, or it is written to the saved layout.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.pixel_edit"), generated(100, "stroke gestures")].
do := [run_gesture_each()].
expect := [gesture_state_location == "UiState.interaction", default_gesture_state == Idle(), saved_layout_contains_gesture_state == false].
```

#### AC-UI-662.5 — The boundary keeps only raw platform handles
- **Criterion:** For 100 generated platform input events reaching the boundary during a stroke, the boundary keeps only raw platform handles and no gesture state. Fails when the boundary holds any value derived from the gesture state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.pixel_edit"), generated(100, "platform input events during a stroke")].
do := [deliver_each_event_to_boundary()].
expect := [boundary_state_fields == raw_platform_handles_only, gesture_values_held_by_boundary == 0].
```

#### AC-UI-662.6 — Escape discards the stroke in Pressing and in Stroking

- **Criterion:** During a stroke, Escape pressed in the Pressing state and Escape pressed in the Stroking state each discards the buffered points, emits no command and leaves the document revision unchanged. Fails when either Escape emits a command, keeps the buffered points, or changes the document revision.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool()].
do := [press(), key("Escape"), release(), press(), move_with_button_held(), key("Escape"), release()].
expect := [commands_emitted_after_each_escape == 0, buffered_points_after_each_escape == [], document_revision_unchanged == true].
```

### REQ-UI-663 — Selection tools produce mask commands only

- **Statement:** Every selection action of this workspace is a `cmd:mask.*` command, and the workspace never writes pixels to select.
- **Priority:** must

#### AC-UI-663.1 — Mask only

- **Criterion:** For each of the mask tools in section 8, the emitted command's namespace is `mask`, and the cel buffers of the document are byte-equal before and after the selection.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, ws.pixel_edit.mask_action,
        holds(command.namespace(ws.pixel_edit.emitted_command(A)) == "mask"
              and bytes_equal(ws.pixel_edit.cel_buffers_after(A), ws.pixel_edit.cel_buffers_before(A)))).
evidence := exhaustive.
```

#### AC-UI-663.2 — The Rectangular marquee commits cmd:mask.select_rect through the stroke states

- **Criterion:** A selection marquee drawn with the Rectangular marquee tool passes through Hover, Pressing, Stroking and Committing, and on Committing emits `cmd:mask.select_rect`. Fails when a state is skipped or the command emitted on Committing is not `cmd:mask.select_rect`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), mask_tool("Rectangular marquee")].
do := [pointer_move_over_canvas(), press(), move_with_button_held(), release()].
expect := [states_visited == ["Hover", "Pressing", "Stroking", "Committing"], command_on_committing == "cmd:mask.select_rect"].
```

### REQ-UI-664 — Layer and frame edits commit once per gesture

- **Statement:** A layer or frame drag commits one command on release; a drag in progress shows a preview with no command.
- **Priority:** must

#### AC-UI-664.1 — One move

- **Criterion:** Dragging a layer through 10 rows emits zero commands before release and exactly one `cmd:layer.move` on release, with the index equal to the release row.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), layer_list("ui:panel.timeline")].
do := [drag_layer(row(0), 10), release()].
expect := [commands_before_release == 0, commands_on_release == 1, layer_move_index == release_row()].
```

### REQ-UI-665 — Session-only controls leave history unchanged

- **Statement:** Onion skin, playback, frame seek, colour selection, brush selection and zoom change session state only and create no history entry.
- **Priority:** must

#### AC-UI-665.1 — No history

- **Criterion:** After 20 of these controls are used in sequence, `qry:history.*` (PER) reports the same entry count and head as before.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.pixel_edit"), generated(20, one_of(["onion_skin", "playback", "frame_seek", "colour_selection", "brush_selection", "zoom"]))].
do := [use_controls_in_sequence(20)].
expect := [history_entry_count_after == history_entry_count_before, history_head_after == history_head_before].
```

### REQ-UI-666 — Undo granularity

- **Statement:** Ctrl+Z reverts exactly the last history entry of this workspace's document commands.
- **Priority:** must

#### AC-UI-666.1 — Undo one stroke

- **Criterion:** After 3 strokes and one undo, the cel buffer equals the buffer after stroke 2 by canonical encoding.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.pixel_edit"), strokes(3)].
do := [undo()].
expect := [canonical_encoding(cel_buffer_after_undo()) == canonical_encoding(cel_buffer_after_stroke(2))].
```

#### AC-UI-666.2 — Undo during a stroke

- **Criterion:** Ctrl+Z pressed between press and release emits no command, and the stroke is committed unchanged on release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_stroke_in_progress()].
do := [press(), key("Ctrl+Z"), release()].
expect := [commands_on_undo_key == 0, commands_on_release == [stroke_command_of_same_stroke_without_undo_key]].
```

#### AC-UI-666.3 — Ctrl+Z and Ctrl+Shift+Z from Idle run undo and redo on the current document

- **Criterion:** From Idle, Ctrl+Z runs `cmd:history.undo` and Ctrl+Shift+Z runs `cmd:history.redo`, both on the current document. Fails when either chord runs another command or runs on another document.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), document_with_stroke_entry(), gesture_state(Idle())].
do := [key("Ctrl+Z"), key("Ctrl+Shift+Z")].
expect := [command_for_ctrl_z == "history.undo", command_for_ctrl_shift_z == "history.redo", commands_document == current_document].
```

### REQ-UI-667 — Zoom is integer for pixel-perfect output

- **Statement:** The display zoom is any value in `[0.0625, 64.0]` (6.25% to 6400%, rulings-r1 R5.3). The pixel-perfect integer levels are `1..=64`: at an integer level every canvas pixel is drawn as a whole number of screen pixels. Zoom In is `cmd:viewport.set_zoom` with `ZoomStep::In` and moves to `next_step(z)`, the smallest `DISPLAY_ZOOM_STEPS` entry strictly above the current zoom; Zoom Out is `ZoomStep::Out` and moves to `prev_step(z)`, the largest entry strictly below it (`frontend/viewport/state.md` §3.2). Each press therefore moves one table entry, in the direction of its name at every zoom: below 1 Zoom In doubles (0.0625 to 0.125 to 0.25 to 0.5 to 1) and Zoom Out halves, and from 1 upward Zoom In adds one integer level and Zoom Out subtracts one. Each stops at its end of the table (Zoom In at 64, Zoom Out at 0.0625) with no wrap and no refusal. A zoom that is a multiple of 0.25 outside the table, such as 2.25, steps to the neighbouring entry (Zoom In to 3, Zoom Out to 2). The zoom field commits exactly the values that `cmd:viewport.set_zoom` (`Set(f64)`, `frontend/viewport/commands.md`, and `frontend/viewport/state.md` §3.2) commits: an entry of `DISPLAY_ZOOM_STEPS` (0.0625, 0.125, 0.25, 0.5, then every integer from 1 to 64) or an exact multiple of 0.25 in `[0.25, 64.0]`. Any other value, including a finite value inside `[0.0625, 64.0]` such as 0.3 or 2.1, is refused inline with `ZoomRefusal::NotCommittable` (out of range values with `ZoomRefusal::OutOfRange`, as `frontend/viewport/commands.md` defines them), and the zoom does not change. The export zoom `ZoomLevel` of ADR-0414 (1 to 8) is an export setting of REN and is not the display zoom.
- **Priority:** must

#### AC-UI-667.1 — Zoom steps

- **Criterion:** Repeated Zoom In from 1 reaches 2, 3, 4, 5, 6, 7, 8 and continues to 64, then stops at 64; repeated Zoom Out from 1 reaches 0.5, 0.25, 0.125 and 0.0625 and stops at 0.0625; repeated Zoom In from 0.0625 reaches 0.125, 0.25, 0.5 and 1, and Zoom In at 64 stays at 64 with no refusal; from 2.25, Zoom In gives 3 and Zoom Out gives 2; the zoom field commits 3.0 and 2.25, refuses 0.03, 0.3, 2.1 and 65 inline with no change of zoom, and accepts 0.0625 and 64.0. The document's canonical buffers are unchanged by zoom.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), zoom(1.0), zoom(0.0625), zoom(2.25), canonical_buffers(workspace_document)].
do := [repeat_zoom_in(63), repeat_zoom_out(5), repeat_zoom_in_from(0.0625, 4), zoom_in_at(64.0), zoom_in_from(2.25), zoom_out_from(2.25), zoom_field_commit(3.0), zoom_field_commit(2.25), zoom_field_commit(0.03), zoom_field_commit(0.3), zoom_field_commit(2.1), zoom_field_commit(65.0), zoom_field_commit(0.0625), zoom_field_commit(64.0)].
expect := [zoom_after_presses(zoom_in, 1.0, 1) == 2.0, zoom_after_presses(zoom_in, 1.0, 2) == 3.0, zoom_after_presses(zoom_in, 1.0, 3) == 4.0, zoom_after_presses(zoom_in, 1.0, 4) == 5.0, zoom_after_presses(zoom_in, 1.0, 5) == 6.0, zoom_after_presses(zoom_in, 1.0, 6) == 7.0, zoom_after_presses(zoom_in, 1.0, 7) == 8.0, zoom_after_presses(zoom_in, 1.0, 63) == 64.0, zoom_after_presses(zoom_in, 1.0, 64) == 64.0, zoom_after_presses(zoom_out, 1.0, 1) == 0.5, zoom_after_presses(zoom_out, 1.0, 2) == 0.25, zoom_after_presses(zoom_out, 1.0, 3) == 0.125, zoom_after_presses(zoom_out, 1.0, 4) == 0.0625, zoom_after_presses(zoom_out, 1.0, 5) == 0.0625, zoom_after_presses(zoom_in, 0.0625, 1) == 0.125, zoom_after_presses(zoom_in, 0.0625, 2) == 0.25, zoom_after_presses(zoom_in, 0.0625, 3) == 0.5, zoom_after_presses(zoom_in, 0.0625, 4) == 1.0, zoom_refusal(zoom_in, 64.0) == None(), zoom_after_presses(zoom_in, 64.0, 1) == 64.0, zoom_in_from(2.25) == 3.0, zoom_out_from(2.25) == 2.0, zoom_field_result(3.0) == Committed(3.0), zoom_field_result(2.25) == Committed(2.25), zoom_field_result(0.03) == Refused(OutOfRange()), zoom_field_result(0.3) == Refused(NotCommittable()), zoom_field_result(2.1) == Refused(NotCommittable()), zoom_field_result(65.0) == Refused(OutOfRange()), zoom_field_result(0.0625) == Committed(0.0625), zoom_field_result(64.0) == Committed(64.0), canonical_buffers_after_zoom == canonical_buffers_before_zoom].
```

### REQ-UI-668 — Keyboard reach

- **Statement:** Every tool, mask action and frame action of this workspace is reachable by keyboard without a pointer.
- **Priority:** must

#### AC-UI-668.1 — Keyboard reach

- **Criterion:** An automated pass with keyboard only selects each of the 22 tool buttons other than Tile draw, and Tile draw with a tilemap layer and runs each command of section 8 that has a button, with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), keyboard_only(true), fixture("tilemap active layer"), fixture("non-tilemap active layer")].
do := [for_each(slot, slots_except(20), [select_tool_by_keyboard(slot)]), select_tool_by_keyboard(20), for_each(command, ["cmd:layer.create", "cmd:layer.set_properties", "cmd:frame.create", "cmd:frame.play", "cmd:frame.stop", "cmd:onion.set", "cmd:viewport.set_zoom"], [run_by_keyboard(command)])].
expect := [pointer_events == 0, selected_slots_after_each_press == array.tabulate(22, slot_except_20), tile_draw_selected_with_tilemap_layer == true, emitted_command_ids == ["cmd:layer.create", "cmd:layer.set_properties", "cmd:frame.create", "cmd:frame.play", "cmd:frame.stop", "cmd:onion.set", "cmd:viewport.set_zoom"]].
```

#### AC-UI-668.2 — Arrow burst

- **Criterion:** Ten arrow presses in a burst with a selection emit exactly one `cmd:mask.move` after the burst ends; an arrow burst with no selection emits none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), selection_present(), selection_absent()].
do := [press_arrow_burst(10, with_selection()), end_burst_by_timer(), press_arrow_burst(10, without_selection()), end_burst_by_timer()].
expect := [mask_move_count_after_burst(with_selection()) == 1, mask_move_count_after_burst(without_selection()) == 0].
```

#### AC-UI-668.3 — The B key selects Pencil
- **Criterion:** With the viewport or the tool strip focused, pressing `B` selects the Pencil tool, and no other tool key of the strip is bound to `B`. Fails when `B` selects another tool or a second key binding of `B` exists in the strip.

- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.pixel_edit.tool_for_key("B") == Pencil()
                   and array.len(ws.pixel_edit.keys_bound_to("B")) == 1).
evidence := concrete.
```

#### AC-UI-668.4 — Mask actions and frame actions run by keyboard

- **Criterion:** With keyboard only and zero pointer events, every mask action of section 8 (`cmd:mask.select_rect`, `cmd:mask.select_ellipse`, `cmd:mask.select_lasso`, `cmd:mask.select_polygon`, `cmd:mask.magic_wand`, `cmd:mask.select_by_color`, `cmd:mask.deselect` and `cmd:mask.move`) and every frame action of section 8 (`cmd:frame.seek`, `cmd:frame.set_duration`, `cmd:frame.create`, `cmd:frame.play` and `cmd:frame.stop`) runs. Fails when any listed command cannot be run by keyboard or any pointer event occurs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), keyboard_only(true), selection_present(), frame_present()].
do := [for_each(C, ["cmd:mask.select_rect", "cmd:mask.select_ellipse", "cmd:mask.select_lasso", "cmd:mask.select_polygon", "cmd:mask.magic_wand", "cmd:mask.select_by_color", "cmd:mask.deselect", "cmd:mask.move", "cmd:frame.seek", "cmd:frame.set_duration", "cmd:frame.create", "cmd:frame.play", "cmd:frame.stop"], [run_by_keyboard(C)])].
expect := [pointer_events == 0, commands_run == ["cmd:mask.select_rect", "cmd:mask.select_ellipse", "cmd:mask.select_lasso", "cmd:mask.select_polygon", "cmd:mask.magic_wand", "cmd:mask.select_by_color", "cmd:mask.deselect", "cmd:mask.move", "cmd:frame.seek", "cmd:frame.set_duration", "cmd:frame.create", "cmd:frame.play", "cmd:frame.stop"]].
```

#### AC-UI-668.5 — Choosing and configuring a tool changes nothing in the document

- **Criterion:** In a sprite with a drawn pixel at (3, 3), pressing `B`, clicking the Eraser button in the tool strip, and changing the brush size field, with no pointer press on the canvas, leave the pixel at (3, 3) drawn, add no history entry and leave Undo disabled; the first drag on the canvas afterwards adds one history entry (ADR-1643 item 21). Fails when choosing or configuring a tool changes a pixel or adds a history entry, or the drag adds none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), sprite_with_pixel(3, 3, "#6B4F3A"), history_length(0)].
do := [key("B"), click("tool strip Eraser"), set_size(5), read_history_length(), read_pixel(3, 3), drag_on_canvas(cell(10, 10), cell(14, 10)), read_history_length()].
expect := [history_length_after_choosing == 0, pixel_3_3_after_choosing == "#6B4F3A", undo_enabled_after_choosing == false, history_length_after_drag == 1].
```

### REQ-UI-669 — Pixel-edit layout survives every breakpoint

- **Statement:** At each breakpoint of section 10, the viewport keeps at least 480×320 and the tool strip stays fully visible.
- **Priority:** must

#### AC-UI-669.1 — Viewport floor at breakpoints

- **Criterion:** At 1024×640, 1280×720, 1366×768, 1600×900 and 1920×1080 the viewport is at least 480×320 and the tool strip is 48 points wide and shows all its 23 buttons in every state (Tile draw is disabled, not removed, on a layer that is not a tilemap).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1280, 720), window(1366, 768), window(1600, 900), window(1920, 1080)].
do := [open_workspace("ws.pixel_edit")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1280, 720)) >= 480, height(region_rect("viewport", 1280, 720)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1600, 900)) >= 480, height(region_rect("viewport", 1600, 900)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320, width(region_rect("tool_strip", Size)) == 48, array.len(strip_buttons(false)) == 23, array.len(strip_buttons(true)) == 23, enabled(array.at(strip_buttons(false), 20)) == false, enabled(array.at(strip_buttons(true), 20)) == true].
```

### REQ-UI-900 — Opening an expansion panel never moves the drawing layout

- **Statement:** Opening `ui:panel.fx_stack`, `ui:panel.dither_tiles`, `ui:panel.reference_board`, `ui:panel.palette_tools`, `ui:panel.vector_inspector`, `ui:panel.hardware_profile` or `ui:panel.input_settings` adds a tab to an existing group or a floating panel; it changes no fixed size of `preset(pixel_edit)`, and the rectangles of section 2 hold afterwards.
- **Priority:** must

#### AC-UI-900.1 — Rectangles after opening

- **Criterion:** After opening each of the 7 panels in turn at 1920×1080, 1366×768 and 1024×640, the 7 regions of section 2 equal the table with tolerance 0 points, and the viewport is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("pixel_edit")].
do := [open_workspace("ws.pixel_edit"), open_panel("ui:panel.fx_stack"), open_panel("ui:panel.dither_tiles"), open_panel("ui:panel.reference_board"), open_panel("ui:panel.palette_tools"), open_panel("ui:panel.vector_inspector"), open_panel("ui:panel.hardware_profile"), open_panel("ui:panel.input_settings")].
expect := [region_rects_after_each_open == section_2_rects("ws.pixel_edit", Size), width(region_rect("viewport", Size)) >= 480, height(region_rect("viewport", Size)) >= 320].
```

#### AC-UI-900.2 — The drawing preset tree and the 23-tool strip are unchanged
- **Criterion:** The tree of `preset(pixel_edit)` and its tool strip hold their fixed values of REQ-UI-2203 and REQ-UI-900, which are the tree of section 2 and 23 strip buttons. Fails when the tree differs from section 2 or the strip holds a count other than 23.

- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.pixel_edit.preset_tree() == ws.pixel_edit.section_2_tree()
                   and array.len(ws.pixel_edit.strip_buttons(app_state.initial(runtime_startup.desktop))) == 23).
evidence := concrete.
```

#### AC-UI-900.3 — Every expansion capability enters through one of five entries
- **Criterion:** Each capability of the expanded product has exactly one entry in the five-row table of section 4.1, and none is listed twice. Fails when a capability has zero or more than one entry in that table.

- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, expansion_capability,
        holds(array.count(ws.pixel_edit.entry_rows_for(E)) == 1)).
evidence := exhaustive.
```

#### AC-UI-900.4 — Expansion capabilities add no docked group, strip button or tool-options item
- **Criterion:** After each expansion capability of section 4.1 is opened in the pixel-edit workspace, the number of docked groups is unchanged, the strip still has 23 buttons, and the tool-options bar shows no permanent item for it. Fails when any of the three counts changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), expansion_capabilities_of_section_4_1()].
do := [open_each_expansion_capability()].
expect := [docked_group_count_after == docked_group_count_before, strip_button_count_after == 23, permanent_tool_options_items_added == 0].
```

### REQ-UI-901 — Tool-options items for expansion settings appear only when the tool uses them

- **Statement:** The dither pattern, auto-advance and pressure curve items are shown in the tool-options bar only while the active tool's settings include them; for a tool that does not use them the bar is identical to the bar of the classic-editing layout.
- **Priority:** must

#### AC-UI-901.1 — Bar contents

- **Criterion:** For the Move tool and the Eyedropper tool the tool-options bar holds none of the 3 expansion items; for the Pencil tool it holds the dither item.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pixel_edit workspace")].
do := [select_tool("Move"), snapshot_tool_options(A), select_tool("Eyedropper"), snapshot_tool_options(B), select_tool("Pencil"), snapshot_tool_options(C)].
expect := [count_expansion_items(A) == 0, count_expansion_items(B) == 0, has_item(C, "dither")].
```

## 14. Errors

Command errors surface from `cmd:draw.*`, `cmd:mask.*`, `cmd:layer.*`, `cmd:frame.*` and `cmd:palette.*` as their owners define them (for example `err:draw.color_mode_mismatch`, ADR-0453). Workspace errors: none specific to this workspace; see [errors.md](errors.md). [checks: PC-C3-35, PC-C3-36]

## 15. Accessibility

- Names and roles follow index section 18. Every tool button has the name of its menu entry. The tool strip is a group named "Tools" (role `RadioGroup`) of tool buttons with role `RadioButton`: tools are mutually exclusive, so exactly one button is selected (the active tool), and Up/Down or Left/Right move the selection and focus within the group, the group having one focus stop (`components/controls.md` §4, ADR-1643 item 23).
- Stylus pressure is used only when the active tool's dynamics setting enables pressure; with a mouse or touch, pressure is 1.0 and the setting has no effect.
- **Pen eraser end (REQ-UI-662 stroke rules).** While the eraser end of a pen is in contact, the stroke uses the Eraser tool (`ToolId` Eraser, the Eraser button of section 3); the active tool is restored when the stroke ends. The eraser end produces one `cmd:draw.stroke`, the same as the Eraser tool with the mouse. The eraser end never changes the active tool setting.
- **Pen tilt.** Tilt (`tiltX`, `tiltY`) is passed to the stroke points unchanged and is used only where the active tool's dynamics setting enables tilt (for example a brush angle). Where the setting does not enable tilt, tilt has no effect on the output.
- **Degraded pen (CAP-PLAT-PEN, CAP-PLAT-PEN-TILT, CAP-PLAT-PEN-ERASER).** A host without the pen binding reports the capability `Degraded` with the defined fallbacks of `platforms/capability-matrix.md`: pressure 1.0, tilt `(0.0, 0.0)` and `eraser` `false`, so the eraser end paints as the pen tip. The workspace shows the capability message of each Degraded pen row in the status bar when the active host reports `Degraded`.
- Keyboard-only use is complete (REQ-UI-668). Reduced motion removes the onion-skin fade and the playback transitions; the frame strip does not animate.
[checks: AC-UI-2439.1, AC-UI-2439.2, AC-UI-2439.3, AC-UI-2439.4, AC-UI-2439.5, AC-UI-2439.6, AC-UI-2439.7, AC-UI-2439.8, AC-UI-2439.9, AC-UI-2675.2, AC-UI-2676.1]

## 16. Test identifiers

### REQ-UI-2438 — Pixel edit input and rendering on native and browser hosts
- **Statement:** On the native host the viewport uses the GPU backend order of ADR-0906, and in the browser the pen fields come from `PointerEvent` and the GPU path is WebGPU only, with the canvas output the same on the GPU and the CPU path.
- **Priority:** must

#### AC-UI-2438.1 — Native GPU backend order
- **Criterion:** On the native host the viewport tries the GPU backends in the order of ADR-0906, for each of the backend availability states generated in 100 runs. Fails when the order tried differs from ADR-0906.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_host(), generated(100, "GPU backend availability states")].
do := [start_viewport()].
expect := [backend_try_order == adr_0906_backend_order(), backend_order_differences == 0].
```

#### AC-UI-2438.5 — A recorded pen trace draws the pen's pressure, tilt and eraser end

- **Criterion:** Replaying the recorded `PointerSample` trace `pen-trace-A` (a stroke whose pressure rises from 0.1 to 1.0, whose tilt is (30, -15) degrees, with the barrel button held in its second half, followed by a stroke made with the eraser end) onto a sprite that has a filled 40 x 40 area with the Pencil tool and a pressure-sized brush draws a first stroke that is thinner at its start than at its end, and the eraser-end stroke removes pixels of the filled area; the result is the same for the native host and the browser host (ADR-1643 item 22). Fails when the stroke has constant width, the eraser-end stroke draws instead of erasing, or the two hosts differ.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.pixel_edit"), sprite_with_filled_area(40, 40), active_tool("Pencil"), brush_size_from_pressure(true), recorded_trace("pen-trace-A")].
do := [replay_trace_on_native_host("pen-trace-A"), read_canvas_native(), replay_trace_on_browser_host("pen-trace-A"), read_canvas_browser()].
expect := [stroke_width_at_start < stroke_width_at_end, eraser_end_stroke_removed_pixels == true, canvas_native == canvas_browser].
```

#### AC-UI-2438.2 — Browser pen fields come from PointerEvent
- **Criterion:** In the browser host, for a pointer event with `pointerType == "pen"`, pressure, tilt and eraser of the stroke point are `PointerEvent.pressure`, `tiltX` and `tiltY`, and `button == 5` for eraser, in 100 generated pen events. Fails when any of the four values comes from another field.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_host(), generated(100, "pen pointer events")].
do := [deliver_each_pen_event()].
expect := [pressure_source == "PointerEvent.pressure", tilt_source == "tiltX_tiltY", eraser_source == "button_5", differences == 0].
```

#### AC-UI-2438.3 — Browser GPU path is WebGPU only
- **Criterion:** In the browser host the viewport uses WebGPU as its only GPU path, and never another GPU backend, in every start of the viewport. Fails when the browser host selects any GPU path other than WebGPU.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_host()].
do := [start_viewport()].
expect := [gpu_paths_used == ["WebGPU"]].
```

#### AC-UI-2438.4 — GPU and CPU paths give the same canvas output
- **Criterion:** For the fixture scene rendered by the GPU path and by the CPU path, the canvas output is identical, pixel for pixel. Fails when any pixel differs between the two paths.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("pixel_edit_scene")].
do := [render_on_gpu_path(), render_on_cpu_path()].
golden := cpu_path_canvas_output().
tolerance := exact.
expect := [gpu_path_canvas_output == golden].
```

### REQ-UI-2439 — Pen pressure, tilt and eraser end
- **Statement:** Stroke input uses the stylus pressure only when the active tool's dynamics setting enables it, uses tilt only where that setting enables tilt, paints with the Eraser tool while the eraser end is in contact, and falls back to pressure 1.0, tilt `(0.0, 0.0)` and no eraser on a host without the pen binding.
- **Priority:** must

#### AC-UI-2439.1 — Pressure only when the dynamics setting enables it
- **Criterion:** For each stylus stroke in 100 generated sessions, the stroke points use the stylus pressure only when the active tool's dynamics setting enables pressure; with a mouse or touch, pressure is 1.0 whatever the setting. Fails when a stylus stroke ignores an enabling setting or a mouse or touch stroke uses a pressure other than 1.0.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "stylus, mouse and touch strokes with the pressure setting on and off")].
do := [make_each_stroke()].
expect := [stylus_pressure_used_only_when_enabled == true, mouse_or_touch_pressure == 1.0].
```

#### AC-UI-2439.2 — Mouse and touch ignore the pressure setting
- **Criterion:** With a mouse or a touch, in 100 generated sessions with the pressure setting on and off, the stroke pressure is 1.0 and the setting has no effect on the stroke. Fails when the stroke pressure is not 1.0 or differs between the two settings.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "mouse and touch strokes with the pressure setting on and off")].
do := [make_each_stroke()].
expect := [stroke_pressure == 1.0, stroke_output_same_for_both_settings == true].
```

#### AC-UI-2439.3 — Eraser end uses the Eraser tool while in contact
- **Criterion:** While the eraser end of a pen is in contact during a stroke, in 100 generated strokes, the stroke uses the Eraser tool. Fails when a stroke with the eraser end in contact uses any other tool.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "pen strokes with the eraser end in contact")].
do := [make_each_stroke()].
expect := [every_stroke_tool_is_eraser == true].
```

#### AC-UI-2439.4 — Active tool is restored when the eraser stroke ends
- **Criterion:** When the eraser end of a pen stroke ends, in 100 generated strokes, the active tool is the tool that was active before the stroke. Fails when the active tool after the stroke differs from the tool before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "pen strokes with the eraser end")].
do := [make_each_stroke()].
expect := [active_tool_after == active_tool_before_stroke].
```

#### AC-UI-2439.5 — Eraser end makes one stroke like the mouse Eraser
- **Criterion:** For 100 generated strokes, the eraser end produces exactly one `cmd:draw.stroke`, and the command equals the one that the Eraser tool with the mouse produces for the same points. Fails when the eraser end produces another number of commands or a different command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "strokes with the eraser end, and the same strokes with the mouse and the Eraser tool")].
do := [make_each_stroke()].
expect := [eraser_end_stroke_command_count == 1, eraser_end_command == mouse_eraser_command].
```

#### AC-UI-2439.6 — Eraser end never changes the tool setting
- **Criterion:** In 100 generated strokes with the eraser end, the active tool setting after each stroke equals the setting before it. Fails when the eraser end changes the active tool setting.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "strokes with the eraser end")].
do := [make_each_stroke()].
expect := [active_tool_setting_after == active_tool_setting_before].
```

#### AC-UI-2439.7 — Tilt is passed unchanged and used only where enabled
- **Criterion:** For each stroke point of 100 generated pen strokes, `tiltX` and `tiltY` equal the values of the platform sample, and the stroke uses them only where the active tool's dynamics setting enables tilt. Fails when a stroke point tilt differs from the sample or tilt is used without the setting.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "pen strokes with tilt, with the tilt setting on and off")].
do := [make_each_stroke()].
expect := [stroke_point_tilt_equals_sample == true, tilt_used_only_when_enabled == true].
```

#### AC-UI-2439.8 — Tilt has no effect where the setting is off
- **Criterion:** For 100 generated pen strokes with the tilt setting off, the output canvas is identical whatever the tilt values of the strokes, pixel for pixel. Fails when two such strokes that differ only in tilt produce different pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(100, "pen strokes with the tilt setting off, differing only in tilt")].
do := [render_each_stroke()].
golden := output_without_tilt_reference().
tolerance := exact.
expect := [output_equals_golden_for_every_tilt == true].
```

#### AC-UI-2439.9 — Degraded pen paints as the pen tip
- **Criterion:** On a host without the pen binding, the capability is `Degraded` with pressure 1.0, tilt `(0.0, 0.0)` and `eraser` `false`, and the eraser end of the pen paints as the pen tip, in 100 generated strokes. Fails when a value differs or the eraser end paints with the Eraser tool.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_without_pen_binding(), generated(100, "pen strokes with the eraser end")].
do := [make_each_stroke()].
expect := [capability == Degraded(), pressure == 1.0, tilt == (0.0, 0.0), eraser == false, eraser_end_paints_as_pen_tip == true].
```

### REQ-UI-2668 — The stroke gesture moves Idle, Hover, Pressing and Stroking

- **Statement:** With the tool armed, the gesture state moves from Idle to Hover when the pointer moves over the canvas, to Pressing when the button goes down, and to Stroking when the pointer moves with the button held, and the points are buffered in `UiState.interaction` (`StrokeInput.points` for the stroke).
- **Priority:** must

#### AC-UI-2668.1 — Idle to Hover

- **Criterion:** With the tool armed and the gesture state `Idle`, moving the pointer over the canvas changes the gesture state to `Hover`. Fails when the gesture state after the move is any other state.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), gesture_state(Idle())].
do := [pointer_move_over_canvas()].
expect := [gesture_state == Hover()].
```

#### AC-UI-2668.2 — Hover to Pressing

- **Criterion:** In `Hover`, pressing the button down over the canvas changes the gesture state to `Pressing` and buffers the press point in `UiState.interaction`. Fails when the state after the press is not `Pressing` or no point is buffered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), gesture_state(Hover())].
do := [press_over_canvas()].
expect := [gesture_state == Pressing(), buffered_points_in_interaction >= 1].
```

#### AC-UI-2668.3 — Pressing to Stroking

- **Criterion:** In `Pressing`, moving the pointer with the button held changes the gesture state to `Stroking` and buffers the points in `StrokeInput.points`. Fails when the state after the move is not `Stroking` or the points are not buffered in `StrokeInput.points`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), gesture_state(Pressing())].
do := [move_with_button_held()].
expect := [gesture_state == Stroking(), stroke_input_points_buffered == true].
```

### REQ-UI-2669 — Stroke input during a stroke: first button decides, leaving the canvas clamps

- **Statement:** While a stroke is in progress the first button decides the stroke's button, and when the pointer leaves the canvas with the button held the stroke continues with its points clamped to the canvas edge pixel until release.
- **Priority:** must

#### AC-UI-2669.1 — A right button press during Stroking is ignored

- **Criterion:** During a stroke begun with the left button, a right button press is ignored: the gesture state stays `Stroking` and the stroke keeps the left button. Fails when the right button press changes the gesture state or the stroke's button.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), gesture_state(Idle())].
do := [press("left"), move_with_button_held(), press("right")].
expect := [gesture_state_after_right_press == Stroking(), stroke_button == "left"].
```

#### AC-UI-2669.2 — Points after the pointer leaves the canvas are clamped to the edge pixel

- **Criterion:** During `Stroking` with the button held, when the pointer leaves the canvas the stroke continues, and its points are clamped to the canvas edge pixel until release. Fails when the gesture state leaves `Stroking` before release, a point after the leave lies outside the canvas, or a point after the leave is not the canvas edge pixel.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool(), gesture_state(Stroking())].
do := [move_out_of_canvas_with_button_held(), release()].
expect := [gesture_state_after_leave == Stroking(), points_after_leave_outside_canvas == 0, points_after_leave_equal_edge_pixel == true].
```

### REQ-UI-2670 — Focus on open, F6 reach and tool keys

- **Statement:** Opening the workspace focuses `ui:panel.viewport`, F6 reaches the tool strip and the tool options panel, and tool keys act only while the viewport or the tool strip has focus.
- **Priority:** must

#### AC-UI-2670.1 — Open focuses the viewport and F6 reaches the strip and the options panel

- **Criterion:** After the pixel-edit workspace is opened, `ui:panel.viewport` has focus, and a full cycle of F6 presses passes focus through the tool strip and through `ui:panel.tool_options`. Fails when another region has focus after the open or a full cycle of F6 presses does not reach either region.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), preset("pixel_edit")].
do := [open_workspace("ws.pixel_edit"), press_f6_full_cycle()].
expect := [focus_after_open == "ui:panel.viewport", focus_trace_contains("tool strip") == true, focus_trace_contains("ui:panel.tool_options") == true].
```

#### AC-UI-2670.2 — B selects Pencil with the viewport or strip focused and types inside a text field

- **Criterion:** With the viewport or the tool strip focused, pressing `B` selects the Pencil tool. With a text field focused, pressing `B` types `B` into the field and selects no tool. Fails when `B` selects no tool with the viewport or the tool strip focused, or with a text field focused selects a tool or types no text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), active_tool("Eraser"), focus("ui:panel.viewport")].
do := [key("B"), focus_text_field("a text field of the workspace"), key("B")].
expect := [tool_after_first_key == "Pencil", text_typed_in_field == "B", tool_after_text_key == "Pencil"].
```

### REQ-UI-2671 — Arrow nudges move the selection by one pixel and commit one move per burst

- **Statement:** With a selection, each arrow press moves the selection by one pixel in the arrow's direction, and a burst of arrow presses is committed as one `cmd:mask.move` when a non-arrow input or the 500 ms tick ends it.
- **Priority:** must

#### AC-UI-2671.1 — One arrow press moves the selection one pixel

- **Criterion:** With a selection, one press of each arrow key moves the selection by one pixel in that arrow's direction. Fails when a press moves the selection by any other amount or in another direction.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), selection_present()].
do := [key("ArrowRight"), key("ArrowLeft"), key("ArrowDown"), key("ArrowUp")].
expect := [selection_delta_per_press == [[1, 0], [-1, 0], [0, 1], [0, -1]]].
```

#### AC-UI-2671.2 — A burst ended by a non-arrow input or by the tick commits one move

- **Criterion:** An arrow burst with a selection is committed as exactly one `cmd:mask.move` when a non-arrow input ends it, and likewise when the 500 ms tick ends it. Fails when the burst commits zero or more than one `cmd:mask.move`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), selection_present()].
do := [for_each(E, ["non_arrow_input", "tick_500_ms"], [press_arrow_burst(with_selection()), end_burst_by(E)])].
expect := [mask_move_count_per_burst == [1, 1]].
```

### REQ-UI-2672 — Bracket keys change the brush size and F3 toggles onion skin

- **Statement:** The bracket keys change the brush diameter of a brush tool by one pixel, Shift with them by ten pixels, and F3 toggles onion skin for the session with no history entry.
- **Priority:** must

#### AC-UI-2672.1 — Bracket keys change the brush size

- **Criterion:** With the Pencil active and the round brush at diameter 8, pressing `]` makes the size field of the tool-options bar read 9, `Shift+]` then 19, `[` then 18 and `Shift+[` then 8; at diameter 256 `]` and `Shift+]` leave it at 256, and at diameter 3 `Shift+[` makes it 1 (one pixel per plain press, ten pixels with Shift, clamped to 1 to 256; ADR-1643 item 20). Fails when a size field reading differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), active_tool("Pencil"), brush("round", 8), focus("ui:panel.viewport")].
do := [key("]"), read_size_field(), key("Shift+]"), read_size_field(), key("["), read_size_field(), key("Shift+["), read_size_field(), set_size(256), key("]"), key("Shift+]"), read_size_field(), set_size(3), key("Shift+["), read_size_field()].
expect := [size_readings == [9, 19, 18, 8, 256, 1]].
```

#### AC-UI-2672.2 — F3 toggles onion skin for the session

- **Criterion:** Pressing `F3` toggles onion skin through `cmd:onion.set` for the session and adds no history entry. Fails when `F3` sends another command, the onion skin state does not toggle, or a history entry is added.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), onion_skin_state_before()].
do := [key("F3")].
expect := [command_sent == "cmd:onion.set", onion_skin_state_after == toggled(onion_skin_state_before), history_entries_added == 0].
```

### REQ-UI-2673 — Space pans from Hover or Idle and is ignored during a stroke

- **Statement:** Space held with a paint tool pans the view from Hover or Idle, releasing it restores the paint tool with no command, and Space pressed during Pressing or Stroking is ignored.
- **Priority:** must

#### AC-UI-2673.1 — Space held from Hover or Idle pans and restores the tool

- **Criterion:** With a paint tool armed and the gesture state `Hover` or `Idle`, holding Space pans the view, and releasing Space restores the paint tool with no command. Fails when the view does not pan, the tool after the release differs from the paint tool, or any command is emitted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool("Pencil")].
do := [for_each(S, [Hover(), Idle()], [set_gesture_state(S), hold_key("Space"), release_key("Space")])].
expect := [view_panned == true, tool_after_release == "Pencil", commands_emitted == 0].
```

#### AC-UI-2673.2 — Space during Pressing or Stroking is ignored

- **Criterion:** Space pressed during `Pressing` or `Stroking` is ignored: the view does not pan and the gesture state is unchanged. Fails when the view pans or the gesture state changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), paint_tool("Pencil")].
do := [for_each(S, [Pressing(), Stroking()], [set_gesture_state(S), key("Space")])].
expect := [view_panned == false, gesture_state_after_space == gesture_state_before_space].
```

### REQ-UI-2674 — Browser host: file access, browser chords and window size

- **Statement:** In the browser host, Open and Save use the File System Access API or upload and download, a browser alternative chord runs its row's command, and a browser window smaller than 1024×640 scrolls the page with the layout unchanged.
- **Priority:** must

#### AC-UI-2674.1 — Open and Save use the browser file APIs

- **Criterion:** In the browser host, `ui:menu.file.open` and `ui:menu.file.save` each use the File System Access API or upload and download. Fails when either uses another file mechanism.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host()].
do := [click("ui:menu.file.open"), click("ui:menu.file.save")].
expect := [open_mechanism_is_fsa_or_upload_download == true, save_mechanism_is_fsa_or_upload_download == true].
```

#### AC-UI-2674.2 — A browser alternative chord runs its row's command

- **Criterion:** In the browser host, pressing the browser alternative of each menu row that names one (for example `Mod+Alt+N`, the alternative of `Mod+N` for `ui:menu.file.new_sprite`) runs that row's command, and the workspace's shortcut hints show the chord of the running platform. Fails when a browser alternative runs another command or nothing, or a hint shows another platform's chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host(), browser_alternative_rows("rows of the menus file that name a browser chord")].
do := [for_each(R, browser_alternative_rows, [key(browser_chord(R))])].
expect := [command_run_equals_row_command == true, hint_chords_running_platform == true].
```

#### AC-UI-2674.3 — A browser window smaller than 1024×640 scrolls with the layout unchanged

- **Criterion:** In the browser host, when the browser window is smaller than 1024×640 (in width or in height), the page scrolls and every region rectangle of section 2 equals its rectangle before the resize. Fails when the page does not scroll or any region rectangle changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host(), window(1024, 640)].
do := [resize_window(1000, 640), resize_window(1024, 600)].
expect := [page_scrolls_after_each_resize == true, region_rects_after_resize == region_rects_before_resize].
```

### REQ-UI-2675 — Tool buttons carry their menu entry names

- **Statement:** Every tool button of the left tool strip has the accessible name of its menu entry, and the name and role follow the accessibility rules of the workspaces.
- **Priority:** must

#### AC-UI-2675.1 — Tool button names are the menu entry names

- **Criterion:** Each of the 23 tool buttons of the left tool strip has as its accessible name the name of its menu entry, the label of its tool in section 3, in both states of the Tile draw button. Fails when any button's accessible name differs from that label.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit")].
do := [for_each(L, ["non-tilemap layer", "tilemap layer"], [set_active_layer(L), for_each(K, slots(23), [read_accessible_name(button(K))])])].
expect := [accessible_name_equals_menu_entry_name == true].
```

#### AC-UI-2675.2 — Tool strip is a radio group of named buttons

- **Criterion:** With the Pencil active, the accessibility tree lists the tool strip as a group named "Tools" of role `RadioGroup` whose buttons have role `RadioButton` and the menu entry names; exactly one is selected, the Pencil. Pressing Down with focus on the Pencil selects the next tool in the strip and moves focus to it, and the Pencil is no longer selected (ADR-1643 item 23). Fails when the group or a role differs, more than one button is selected, or the arrow key does not move the selection.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), active_tool("Pencil")].
do := [read_accessibility_node("tool strip"), read_selected_tool_buttons(), focus("tool strip Pencil"), press("Down"), read_selected_tool_buttons()].
expect := [group_name == "Tools", group_role == "RadioGroup", button_roles == "RadioButton", selected_before == ["Pencil"], selected_after == ["next tool in the strip"], focus_after == "next tool in the strip"].
```

### REQ-UI-2676 — The Degraded pen capability shows its message in the status bar

- **Statement:** When the active host reports the pen capability as Degraded, the workspace shows that capability's message from `platforms/capability-matrix.md` in the status bar.
- **Priority:** must

#### AC-UI-2676.1 — The status bar shows the capability message of the workspace row

- **Criterion:** When the active host reports some of CAP-PLAT-PEN, CAP-PLAT-PEN-TILT and CAP-PLAT-PEN-ERASER as `Degraded`, the status bar of the workspace shows the message of each Degraded pen row of `platforms/capability-matrix.md`, one line each, in matrix order (pressure, tilt, eraser end), and no message for a row that is `Available` (ADR-1643 item 24). Fails when a Degraded row's message is missing, an Available row's message is shown, or the order differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), host_capabilities([("CAP-PLAT-PEN", "Degraded"), ("CAP-PLAT-PEN-TILT", "Available"), ("CAP-PLAT-PEN-ERASER", "Degraded")])].
do := [read_status_bar_lines()].
expect := [status_lines == ["Pen pressure is not available on this device; strokes use full pressure.", "The pen eraser end is not reported on this device; the eraser end acts as the pen tip."]].
```

### REQ-UI-2677 — Reduced motion removes the onion fade and playback transitions

- **Statement:** With reduced motion enabled, the onion-skin fade and the playback transitions are removed and the frame strip does not animate.
- **Priority:** must

#### AC-UI-2677.1 — Reduced motion removes the fade, the transitions and the strip animation

- **Criterion:** With reduced motion enabled, toggling onion skin with `F3` and playing and then stopping the animation show no onion-skin fade and no playback transition, and the frame strip does not animate. Fails when a fade or a playback transition is shown, or the frame strip animates.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), reduced_motion(true)].
do := [key("F3"), click("Play"), click("Stop")].
expect := [onion_fade_frames == 0, playback_transition_frames == 0, frame_strip_animating == false].
```

### TEST-UI-2438 — Native and browser pixel edit
- **Verifies:** AC-UI-2438.1, AC-UI-2438.2, AC-UI-2438.3, AC-UI-2438.4, AC-UI-2438.5
- **Method:** integration and golden-image

### TEST-UI-2439 — Pen pressure, tilt and eraser
- **Verifies:** AC-UI-2439.1, AC-UI-2439.2, AC-UI-2439.3, AC-UI-2439.4, AC-UI-2439.5, AC-UI-2439.6, AC-UI-2439.7, AC-UI-2439.8, AC-UI-2439.9
- **Method:** integration and golden-image

### TEST-UI-900 — Expansion panels keep the layout
- **Verifies:** AC-UI-900.1, AC-UI-900.2, AC-UI-900.3, AC-UI-900.4
- **Method:** ui-interaction

### TEST-UI-901 — Expansion tool options are contextual
- **Verifies:** AC-UI-901.1
- **Method:** ui-interaction

### TEST-UI-660 — Pixel edit layout, tool strip and breakpoints

- **Verifies:** AC-UI-660.1, AC-UI-661.1, AC-UI-661.2, AC-UI-661.3, AC-UI-669.1
- **Method:** ui-interaction

### TEST-UI-661 — Stroke, drag and commit granularity

- **Verifies:** AC-UI-662.1, AC-UI-662.2, AC-UI-662.3, AC-UI-664.1, AC-UI-666.2, AC-UI-662.4, AC-UI-662.5, AC-UI-662.6
- **Method:** ui-interaction

### TEST-UI-662 — Mask, session and undo behaviour

- **Verifies:** AC-UI-663.1, AC-UI-663.2, AC-UI-665.1, AC-UI-666.1, AC-UI-666.3
- **Method:** integration

### TEST-UI-663 — Zoom and keyboard reach

- **Verifies:** AC-UI-667.1, AC-UI-668.1, AC-UI-668.2, AC-UI-668.3, AC-UI-668.4, AC-UI-668.5
- **Method:** ui-interaction

### TEST-UI-735 — Golden screenshots at three sizes

- **Verifies:** AC-UI-660.2
- **Method:** golden-image

### TEST-UI-2668 — Stroke gesture states

- **Verifies:** AC-UI-2668.1, AC-UI-2668.2, AC-UI-2668.3
- **Method:** ui-interaction

### TEST-UI-2669 — Stroke input during a stroke

- **Verifies:** AC-UI-2669.1, AC-UI-2669.2
- **Method:** ui-interaction

### TEST-UI-2670 — Focus on open, F6 reach and tool keys

- **Verifies:** AC-UI-2670.1, AC-UI-2670.2
- **Method:** ui-interaction

### TEST-UI-2671 — Arrow nudges

- **Verifies:** AC-UI-2671.1, AC-UI-2671.2
- **Method:** ui-interaction

### TEST-UI-2672 — Bracket keys and F3

- **Verifies:** AC-UI-2672.1, AC-UI-2672.2
- **Method:** ui-interaction

### TEST-UI-2673 — Space pan and Space during a stroke

- **Verifies:** AC-UI-2673.1, AC-UI-2673.2
- **Method:** ui-interaction

### TEST-UI-2674 — Browser host file access, chords and window size

- **Verifies:** AC-UI-2674.1, AC-UI-2674.2, AC-UI-2674.3
- **Method:** ui-interaction

### TEST-UI-2675 — Tool button names

- **Verifies:** AC-UI-2675.1, AC-UI-2675.2
- **Method:** ui-interaction

### TEST-UI-2676 — Degraded pen status message

- **Verifies:** AC-UI-2676.1
- **Method:** ui-interaction

### TEST-UI-2677 — Reduced motion

- **Verifies:** AC-UI-2677.1
- **Method:** ui-interaction
