# Iconography

## 1. Grid, stroke and rasterisation rules

- Three grids: **16 px** (default: toolbars, menus, layer and frame rows, dialog status
  glyphs), **12 px** (inline indicators: disclosure arrows, close glyph, menu check, submenu
  arrow, radio dot, and the `_12` status glyphs) and **20 px** (the tool strip's buttons only,
  section 1.2, ADR-1650).
- Every icon is authored on its grid in integer pixel coordinates. Pixel `(x, y)` covers
  `[x, x+1) x [y, y+1)` inside the icon cell, origin top-left (contracts.md section 7.2).
- Live area: pixels with `1 <= x < 15` and `1 <= y < 15` for 16 px, `1 <= x < 11` and
  `1 <= y < 11` for 12 px, and `1 <= x < 19` and `1 <= y < 19` for 20 px. Nothing is drawn outside the live area.
- Stroke width is exactly 1 px. Filled shapes are solid pixels. No anti-aliasing: each pixel is
  fully on or fully off (INV-DS-004).
- Corners of boxes are square.
- A mask icon's colour is one token per draw (a colour icon takes its colours from the icon palette, section 7.1): `text_primary` (enabled), `text_disabled` (disabled),
  `on_accent` (on an accent fill), or the status token of section 3.

### 1.1 Primitive rules

Every icon in section 5 is a list of primitives. The masks are produced only by these rules; no
pixel is chosen by hand. Coordinates are integers. `P` is a pixel set.

| Primitive | Form | Pixel set |
|---|---|---|
| Point | `P(x, y)` | `{(x, y)}` |
| Line | `L(x0, y0, x1, y1)` | For `|x1-x0| >= |y1-y0|`, x-major: for each integer `x` from `x0` to `x1` inclusive, `y = y0 + floor(((x - x0) * (y1 - y0)) / (x1 - x0) + 1/2)` (exact rational arithmetic, half rounds up). Otherwise y-major with the roles of x and y exchanged. A zero-length line is one pixel. |
| Polyline | `A(x0,y0, x1,y1, ..., xn,yn)` | Union of the lines between consecutive vertices. `A*` closes it with one more line from the last vertex to the first. |
| Rectangle outline | `R(x0, y0, x1, y1)` | Pixels on the four edges of the inclusive box. |
| Filled rectangle | `F(x0, y0, x1, y1)` | Every pixel of the inclusive box. |
| Dashed rectangle | `DASH(x0, y0, x1, y1)` | Outline pixels of `R`, numbered `i = 0, 1, 2, ...` clockwise from `(x0, y0)`; pixel `i` is set iff `floor(i / 2)` is even (2 on, 2 off). |
| Disc outline | `D(cx, cy, r)` | Disc `Q = { (x, y) : (x-cx)^2 + (y-cy)^2 <= r^2 }` (integers); the set is the pixels of `Q` that have a 4-neighbour outside `Q`. |
| Ellipse outline | `E(x0, y0, x1, y1)` | With `W = x1-x0+1`, `H = y1-y0+1`, `U = 2x - x0 - x1`, `V = 2y - y0 - y1`: the filled set `Q = { (x, y) : U^2 H^2 + V^2 W^2 <= W^2 H^2 }`; the outline is the pixels of `Q` with a 4-neighbour outside `Q`. |
| Filled ellipse | `FE(x0, y0, x1, y1)` | The filled set `Q` of `E(x0, y0, x1, y1)` (same `W`, `H`, `U`, `V` and inequality), without the outline step. |
| Filled polygon | `FP(v0, v1, ..., vn)` | Pixel `(x, y)` is set iff its centre `(x + 1/2, y + 1/2)` lies inside or on the closed polygon through the vertices (non-zero winding). |
| Drawn glyph mask | `GM(name)` | The 20 x 20 rows named `tool20` in the inventory are not built from the primitives above: the pixel set is `{ (x, y) : cell (x, y) of ds.glyph20.<name> is not 0 }` (section 7.5), the drawing of `tools/eidovra-icon/icons-colour-20/<name>.script`. |

All four outline-based primitives are exact integer tests, so the masks are reproducible bit for bit.

### 1.2 The 20 px grid of the tool strip (ADR-1650)

The tool strip's icons are 25 percent larger than the 16 px set (owner decision of 2026-12-15, WG-7058): each is its own drawing on a 20 x 20 grid, redrawn pixel by pixel through
Eidovra's own interface, never the 16 px drawing scaled (no resampling and no pixel doubling: AC-DS-016.5). Every other icon of the application keeps its 16 px or 12 px grid.

- Grid: 20 x 20 cells, one point per cell, so the strip draws it at 20 x 20 points (section 3.1). Live area `1 <= x < 19`, `1 <= y < 19` (the outer ring is transparent).
- Stroke: the outline is exactly 1 px wide, square corners, no anti-aliasing, as on the 16 px grid; the workshop colour rules of `tools/eidovra-icon/style.md` (one outline slot around the object, light from the top left, flat fills, the six palette slots of
  section 7.1) apply unchanged. Nothing in a 20 px icon is a 2 px line except a solid fill or a highlight pair that the object itself has.
- Art box: the glyph's bounding box is at most 16 x 16 cells and its centre lies within 0.5 cell of (9.5, 9.5), so the 20 px icon keeps the 2 to 3 cell margin the 16 px icon has inside its button (a move arrow cross, a tile grid or a hand may span 1..18).
- Atlas cell: 20 x 20 texels (section 4). Rows: the 24 named `tool20` in the inventory rows of section 5, one per tool of the strip; their mask is the set of the non-zero cells of the colour glyph `ds.glyph20.<serial name>` of section 7.5.

## 2. Types

### type:IconId

- **Owner:** DS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct IconId {
    pub key: &'static str,       // the part after "ui:icon.", for example "tool.pencil"
    pub size: IconSize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum IconSize { Px12, Px16, Px20 }
```

`IconId` values are the constant table of section 5. An icon key that is not in the table is a
programming error caught by TEST-DS-024; at runtime `icon_texture` returns the `ui:icon.missing`
glyph, and no panic occurs.

### type:IconRasterRef

- **Owner:** DS

```rust
pub struct IconRasterRef {
    pub atlas_rect_px: [u16; 4],   // x, y, w, h of the 1x mask in atlas texels
    pub mask_px: u8,               // 12, 16 or 20, the mask grid size
    pub k: u8,                     // device pixels per mask pixel, section 3.1
}
```

The atlas stores one 1x mask per key (section 4). Colour is applied at draw time by a tint.

## 3. Drawing at display scales

### 3.1 Integer device multiple

Let `s = clamp(pixels_per_point, 1.0, 4.0)`. The device multiple is

`k = round_half_even(s)`, so `k` is 1, 2, 3 or 4.

Each mask pixel is drawn as a `k x k` block of device pixels with nearest sampling; the mask is
never resampled. The icon's device origin is the slot origin in device pixels rounded to an integer
(round half to even). The icon is `mask_px * k` device pixels square.

The on-screen size in points is `mask_px * k / s`. For a 16 px icon this is 16.0 pt at `s` = 1.0,
2.0, 3.0 and 4.0, 12.8 pt at 1.25 and 21.3 pt at 1.5; for a 20 px icon it is 20.0 pt at `s` = 1.0,
2.0, 3.0 and 4.0, 16.0 pt at 1.25 and 26.7 pt at 1.5. This is the stated size rule (ADR-0959);
AC-DS-016.3 measures it.

### 3.2 UI scale

The UI scale of `application-shell/types.md` section 2 does not multiply icon masks (ADR-0958).
The icon is centred in its slot, and the slot scales.

## 4. Atlas

- One atlas texture for all icons, RGBA8 with alpha only used.
- Cells: 20 x 20 texels for each `Px20` mask, 16 x 16 texels for each `Px16` mask and 12 x 12 texels for each `Px12` mask. Cells are
  packed row by row in table order with no padding.
- The atlas holds 1x masks only. It is generated by a pure function of the table in section 5 and
  the rules of section 1.1. Generation runs at build time, so the atlas is static data and has no
  cache key and no scale class.
- Sampling: nearest.

## 5. Icon inventory

Each row defines one `ui:icon` identifier. Geometry is a primitive list (section 1.1) in grid
coordinates. Mask grid: 16 or 12 pixels as in the Size column. The tool rows of this table map to the 29
serial names of `ToolId` (`editor/pixel/tools/stroke-model.md` section 2); the key after `tool.` is not
always the serial name, and the Maps-to column is the authority for the mapping (AC-DS-017.3).

**The tool strip's 20 px rows (ADR-1650).** The 24 rows `tool20.<serial name>` after the 16 px tool rows are the icons of the tool strip's 24 buttons, one per slot of `workspaces/pixel-edit.md` section 3 in strip order, on the 20 px grid of section 1.2. Each is a 20 x 20 cell of the atlas whose mask is the drawn glyph mask `GM(<serial name>)` of section 1.1 (the colour glyph `ds.glyph20.<serial name>` of section 7.5, which the strip draws in its palette); the rows of 16 px above stay the icons of every other place (the tool-options bar's preset chip, menus, panels). The tools with no strip slot (`curve`, `filled_rectangle`, `filled_ellipse`, `contour`, `polygon`) have a 16 px row only.

**Reserved slots (ADR-1181, ADR-1552).** The two rows `ui:icon.tool.brush` and `ui:icon.tool.select_by_color` are reserved in the same way as the three rows that follow. The three rows `ui:icon.tool.select_ellipse`, `ui:icon.tool.select_polygon` and `ui:icon.tool.text` are slots for tools added after the first drawing of the icons. Each is a 16 px row in table order of the atlas (section 4), so each takes one 16 x 16 cell, and each row's mask is that of `ui:icon.missing` (the square with a centre point) until its artwork is drawn through `tools/eidovra-icon/draw_icon.py` as `icons/<serial name>.script`, when the Geometry cell is replaced by the primitive list of the drawn mask. No other change follows: the key, the size and the Maps-to cell stay. A reserved row still satisfies AC-DS-017.1 (the key resolves) and AC-DS-017.3 (one row per ToolId variant).

| Identifier | Size | Geometry | Maps to |
|---|---|---|---|
| `ui:icon.tool.select_rect` | 16 | `DASH(2,3,13,12)` | ToolId `rectangular_marquee` |
| `ui:icon.tool.select_lasso` | 16 | `A*(3,11, 2,7, 5,3, 10,3, 13,6, 10,10, 6,12)`; `L(6,12,9,14)` | ToolId `lasso` |
| `ui:icon.tool.select_wand` | 16 | `L(3,13,10,6)`; `P(12,1) P(12,2) P(12,4) P(12,6) P(12,7) P(10,4) P(11,4) P(13,4) P(14,4)` | ToolId `magic_wand` |
| `ui:icon.tool.move` | 16 | `L(8,1,8,14)`; `L(1,8,14,8)`; arrowheads `L(6,3,8,1) L(10,3,8,1) L(6,12,8,14) L(10,12,8,14) L(3,6,1,8) L(3,10,1,8) L(12,6,14,8) L(12,10,14,8)` | ToolId `move` |
| `ui:icon.tool.pencil` | 16 | `L(4,12,12,4)`; `L(5,12,12,5)`; tip `P(3,13) P(4,13) P(3,14)` | ToolId `pencil` |
| `ui:icon.tool.eraser` | 16 | `A*(3,9, 8,4, 13,9, 8,14)`; `L(5,8,10,13)` | ToolId `eraser` |
| `ui:icon.tool.fill` | 16 | `A*(4,5, 10,5, 11,11, 3,11)`; `F(13,12,14,13)` | ToolId `paint_bucket` |
| `ui:icon.tool.eyedropper` | 16 | shaft `L(10,3,13,6)`, `L(9,4,12,7)`; bulb `F(12,2,13,3)`; `P(3,13)`; `L(4,12,9,7)` | ToolId `eyedropper` |
| `ui:icon.tool.line` | 16 | `L(2,13,13,2)` | ToolId `line` |
| `ui:icon.tool.rect` | 16 | `R(2,3,13,12)` | ToolId `rectangle` |
| `ui:icon.tool.ellipse` | 16 | `E(2,3,13,12)` | ToolId `ellipse` |
| `ui:icon.tool.zoom` | 16 | `D(6,6,4)`; `L(9,9,13,13)`; plus `P(5,6) P(6,6) P(7,6) P(6,5) P(6,7)` | ToolId `zoom` |
| `ui:icon.tool.hand` | 16 | fingers `L(4,3,4,8) L(6,3,6,8) L(8,3,8,8) L(10,3,10,8)`; thumb `L(3,8,2,10)`; wrist `R(4,9,11,13)` | ToolId `hand` |
| `ui:icon.tool.spray` | 16 | `P(4,3) P(7,2) P(11,4) P(6,6) P(12,7) P(3,9) P(9,10) P(13,12) P(6,13)` | ToolId `spray` |
| `ui:icon.tool.curve` | 16 | `A(2,12, 5,4, 10,11, 13,3)` | ToolId `curve` |
| `ui:icon.tool.filled_rectangle` | 16 | `F(2,4,13,11)` | ToolId `filled_rectangle` |
| `ui:icon.tool.filled_ellipse` | 16 | `FE(2,3,13,12)` | ToolId `filled_ellipse` |
| `ui:icon.tool.contour` | 16 | dashes `L(2,8,4,4)`, `L(6,3,9,3)`, `L(11,4,13,8)`, `L(12,11,9,13)`, `L(6,13,3,11)` | ToolId `contour` |
| `ui:icon.tool.polygon` | 16 | `A*(8,2, 13,6, 11,13, 4,12, 2,6)` | ToolId `polygon` |
| `ui:icon.tool.gradient` | 16 | `R(2,3,13,12)`; dither `P(4,5) P(7,5) P(10,5) P(5,7) P(8,7) P(11,7) P(4,9) P(7,9) P(10,9) P(5,11) P(8,11) P(11,11)` | ToolId `gradient` |
| `ui:icon.tool.blur` | 16 | `A*(8,2, 12,8, 8,13, 4,8)` | ToolId `blur` |
| `ui:icon.tool.jumble` | 16 | `F(2,2,4,3) F(8,2,9,4) F(12,6,13,7) F(3,8,5,9) F(9,9,11,11) F(2,12,4,13) F(7,13,9,13)` | ToolId `jumble` |
| `ui:icon.tool.slice` | 16 | `R(2,2,13,13)`; ticks `L(8,2,8,4) L(8,11,8,13) L(2,8,4,8) L(11,8,13,8)` | ToolId `slice` |
| `ui:icon.tool.tile_draw` | 16 | `R(2,2,13,13)`; `L(8,2,8,13)`; `L(2,8,13,8)`; `F(3,3,7,7)` | ToolId `tile_draw` |
| `ui:icon.tool.select_ellipse` | 16 | reserved slot: the geometry of `ui:icon.missing` until the artwork `tools/eidovra-icon/icons/elliptical_marquee.script` is drawn (ADR-1181) | ToolId `elliptical_marquee` |
| `ui:icon.tool.select_polygon` | 16 | reserved slot: the geometry of `ui:icon.missing` until the artwork `tools/eidovra-icon/icons/polygonal_lasso.script` is drawn (ADR-1181) | ToolId `polygonal_lasso` |
| `ui:icon.tool.text` | 16 | reserved slot: the geometry of `ui:icon.missing` until the artwork `tools/eidovra-icon/icons/text.script` is drawn (ADR-1181) | ToolId `text` |
| `ui:icon.tool.brush` | 16 | reserved slot: the geometry of `ui:icon.missing` (ADR-1552); the strip draws the colour glyph `ds.glyph.brush` of section 7.2 | ToolId `brush` |
| `ui:icon.tool.select_by_color` | 16 | reserved slot: the geometry of `ui:icon.missing` (ADR-1552); the strip draws the colour glyph `ds.glyph.select_by_color` of section 7.2 | ToolId `select_by_color` |
| `ui:icon.tool20.move` | 20 | `GM(move)` | ToolId `move` |
| `ui:icon.tool20.rectangular_marquee` | 20 | `GM(rectangular_marquee)` | ToolId `rectangular_marquee` |
| `ui:icon.tool20.elliptical_marquee` | 20 | `GM(elliptical_marquee)` | ToolId `elliptical_marquee` |
| `ui:icon.tool20.lasso` | 20 | `GM(lasso)` | ToolId `lasso` |
| `ui:icon.tool20.polygonal_lasso` | 20 | `GM(polygonal_lasso)` | ToolId `polygonal_lasso` |
| `ui:icon.tool20.magic_wand` | 20 | `GM(magic_wand)` | ToolId `magic_wand` |
| `ui:icon.tool20.select_by_color` | 20 | `GM(select_by_color)` | ToolId `select_by_color` |
| `ui:icon.tool20.pencil` | 20 | `GM(pencil)` | ToolId `pencil` |
| `ui:icon.tool20.eraser` | 20 | `GM(eraser)` | ToolId `eraser` |
| `ui:icon.tool20.brush` | 20 | `GM(brush)` | ToolId `brush` |
| `ui:icon.tool20.spray` | 20 | `GM(spray)` | ToolId `spray` |
| `ui:icon.tool20.paint_bucket` | 20 | `GM(paint_bucket)` | ToolId `paint_bucket` |
| `ui:icon.tool20.gradient` | 20 | `GM(gradient)` | ToolId `gradient` |
| `ui:icon.tool20.line` | 20 | `GM(line)` | ToolId `line` |
| `ui:icon.tool20.rectangle` | 20 | `GM(rectangle)` | ToolId `rectangle` |
| `ui:icon.tool20.ellipse` | 20 | `GM(ellipse)` | ToolId `ellipse` |
| `ui:icon.tool20.blur` | 20 | `GM(blur)` | ToolId `blur` |
| `ui:icon.tool20.jumble` | 20 | `GM(jumble)` | ToolId `jumble` |
| `ui:icon.tool20.eyedropper` | 20 | `GM(eyedropper)` | ToolId `eyedropper` |
| `ui:icon.tool20.slice` | 20 | `GM(slice)` | ToolId `slice` |
| `ui:icon.tool20.tile_draw` | 20 | `GM(tile_draw)` | ToolId `tile_draw` |
| `ui:icon.tool20.hand` | 20 | `GM(hand)` | ToolId `hand` |
| `ui:icon.tool20.zoom` | 20 | `GM(zoom)` | ToolId `zoom` |
| `ui:icon.tool20.text` | 20 | `GM(text)` | ToolId `text` |
| `ui:icon.cmd.file_new` | 16 | `R(3,1,12,14)`; fold `L(9,1,9,4) L(9,4,12,4)` | `document.create` |
| `ui:icon.cmd.file_open` | 16 | `A*(2,4, 6,4, 7,6, 13,6, 13,13, 2,13)` | `project.open` |
| `ui:icon.cmd.file_save` | 16 | `R(2,2,13,13)`; `R(5,2,10,6)`; `F(5,10,10,13)` | `project.save` |
| `ui:icon.cmd.file_export` | 16 | `L(8,2,8,10)`; `L(5,5,8,2)`; `L(11,5,8,2)`; `L(2,13,13,13)` | `export.run` |
| `ui:icon.cmd.edit_undo` | 16 | `A(13,11, 11,7, 8,5, 5,6, 3,8)`; head `L(3,8,5,6) L(3,8,5,10)` | `history.undo` |
| `ui:icon.cmd.edit_redo` | 16 | `A(3,11, 5,7, 8,5, 11,6, 13,8)`; head `L(13,8,11,6) L(13,8,11,10)` | `history.redo` |
| `ui:icon.cmd.edit_cut` | 16 | `D(4,12,2)`; `D(11,12,2)`; `L(5,11,11,3)`; `L(10,11,4,3)` | `clipboard.cut` |
| `ui:icon.cmd.edit_copy` | 16 | `R(2,2,9,10)`; `R(6,5,13,13)` | `clipboard.copy` |
| `ui:icon.cmd.edit_paste` | 16 | `R(3,3,12,14)`; clip `F(6,1,9,2)` | `clipboard.paste` |
| `ui:icon.cmd.edit_delete` | 16 | lid `L(2,4,13,4)`; handle `L(6,2,9,2)`; body `R(4,5,11,14)`; `L(6,6,6,13)`; `L(9,6,9,13)` | `cel.clear` |
| `ui:icon.cmd.view_grid` | 16 | `R(2,2,13,13)`; `L(5,2,5,13) L(10,2,10,13) L(2,5,13,5) L(2,10,13,10)` | `viewport.set_grid` |
| `ui:icon.cmd.view_guides` | 16 | `L(2,8,13,8)`; `L(8,2,8,13)`; `DASH(2,2,13,13)` | `guide.set_visible` |
| `ui:icon.cmd.view_onion` | 16 | `DASH(2,6,9,13)`; `R(6,2,13,9)` | `onion.set_enabled` |
| `ui:icon.cmd.view_fit` | 16 | corners `L(2,2,4,2) L(2,2,2,4) L(11,2,13,2) L(13,2,13,4) L(2,11,2,13) L(2,13,4,13) L(11,13,13,13) L(13,11,13,13)` | `viewport.fit` |
| `ui:icon.cmd.play` | 16 | `FP((5,3), (5,12), (12,8))` | `anim.play` |
| `ui:icon.cmd.pause` | 16 | `F(4,3,6,12)`; `F(9,3,11,12)` | `anim.pause` |
| `ui:icon.cmd.stop` | 16 | `F(4,4,11,11)` | `anim.stop` |
| `ui:icon.layer.add` | 16 | `R(2,8,10,13)`; plus `L(8,4,14,4) L(11,1,11,7)` | `layer.create` |
| `ui:icon.layer.delete` | 16 | `R(2,8,10,13)`; cross `L(9,3,13,7) L(13,3,9,7)` | `layer.delete` |
| `ui:icon.layer.duplicate` | 16 | `R(2,2,9,9)`; `R(6,6,13,13)` | `layer.duplicate` |
| `ui:icon.layer.visible` | 16 | `A*(1,8, 4,4, 12,4, 14,8, 12,12, 4,12)`; `F(7,7,9,9)` | `layer.set_visible` |
| `ui:icon.layer.hidden` | 16 | `A*(1,8, 4,4, 12,4, 14,8, 12,12, 4,12)`; `L(2,13,14,3)` | `layer.set_visible` |
| `ui:icon.layer.locked` | 16 | shackle `L(5,7,5,4) L(5,4,10,4) L(10,4,10,7)`; body `R(3,7,12,13)`; key `L(7,10,8,11)` | `layer.set_locked` |
| `ui:icon.frame.add` | 16 | `R(2,4,10,12)`; plus `L(10,3,14,3) L(12,1,12,5)` | `frame.create` |
| `ui:icon.frame.delete` | 16 | `R(2,4,10,12)`; cross `L(10,1,14,5) L(14,1,10,5)` | `frame.remove` |
| `ui:icon.frame.duplicate` | 16 | `R(2,4,9,11)`; `R(6,6,13,13)` | `frame.duplicate` |
| `ui:icon.frame.key` | 16 | `FP((8,4), (12,8), (8,12), (4,8))` | `key.set` |
| `ui:icon.frame.link` | 16 | `R(2,6,8,10)`; `R(7,6,13,10)`; `F(7,7,8,9)` | `cel.link` |
| `ui:icon.reset` | 16 | `A(13,8, 12,5, 9,3, 5,4, 3,7)`; head `L(3,6,3,3) L(3,6,6,6)` | the bound property's reset command (section 6) |
| `ui:icon.settings` | 16 | ring `D(8,8,5)`; teeth `F(7,1,8,2) F(13,7,14,8) F(7,13,8,14) F(1,7,2,8)`; inner `D(8,8,2)` | `prefs.open` |
| `ui:icon.help` | 16 | ring `D(8,8,6)`; glyph `P(7,5) P(8,5) P(9,5) P(9,6) P(8,7) P(8,8) P(8,10)` | `ui.open_help` |
| `ui:icon.search` | 16 | `D(6,6,4)`; `L(9,9,13,13)` | `ui.search` |
| `ui:icon.pin` | 16 | head `F(7,2,9,4)`; shaft `L(8,5,8,10)`; base `L(6,11,10,11)`; needle `L(8,12,8,14)` | `panel.pin` |
| `ui:icon.float` | 16 | `R(2,5,10,13)`; `R(5,2,13,10)` | `panel.float` |
| `ui:icon.maximize` | 16 | `R(2,2,13,13)`; top edge `F(2,2,13,3)` | `panel.maximize` |
| `ui:icon.overflow` | 16 | squares `F(2,7,3,8) F(6,7,7,8) F(10,7,11,8)` | `ui.overflow` |
| `ui:icon.drag_grip` | 16 | `P(6,4) P(6,7) P(6,10) P(10,4) P(10,7) P(10,10)` | drag handle of toolbars and tabs |
| `ui:icon.close` | 12 | `L(3,3,8,8)`; `L(8,3,3,8)` | close of tabs, panels, dialogs |
| `ui:icon.disclosure_open` | 12 | `F(2,4,9,4) F(3,5,8,5) F(4,6,7,6) F(5,7,6,7)` | tree and property group expanded; sort descending |
| `ui:icon.disclosure_closed` | 12 | `L(4,2,4,9) L(5,3,5,8) L(6,4,6,7) L(7,5,7,6)` | tree and property group collapsed |
| `ui:icon.menu_check` | 12 | `P(2,6) P(3,7) P(4,8) P(5,7) P(6,6) P(7,5) P(8,4) P(9,3)` | checked menu item |
| `ui:icon.menu_submenu` | 12 | identical to `ui:icon.disclosure_closed` (same mask, section 5.1) | submenu indicator |
| `ui:icon.radio_dot` | 12 | `F(4,4,7,7)` | selected radio item |
| `ui:icon.status.error` | 16 | `D(8,8,6)`; X `L(6,6,10,10) L(10,6,6,10)` | error messages |
| `ui:icon.status.warning` | 16 | triangle `A*(8,2, 14,13, 2,13)`; mark `L(8,6,8,10)`; `P(8,12)` | warning messages |
| `ui:icon.status.success` | 16 | `D(8,8,6)`; check `A(5,8, 7,10, 11,6)` | success messages |
| `ui:icon.status.info` | 16 | `D(8,8,6)`; dot `P(8,5)`; stem `L(8,7,8,11)` | info messages |
| `ui:icon.status.error_12` | 12 | `D(6,6,4)`; X `L(5,5,7,7) L(7,5,5,7)` | inline error |
| `ui:icon.status.warning_12` | 12 | triangle `A*(6,2, 10,9, 2,9)`; mark `L(6,5,6,7)`; `P(6,8)` | inline warning |
| `ui:icon.status.success_12` | 12 | `D(6,6,4)`; check `A(4,6, 5,7, 8,4)` | inline success |
| `ui:icon.status.info_12` | 12 | `D(6,6,4)`; dot `P(6,3)`; stem `L(6,5,6,8)` | inline info |
| `ui:icon.missing` | 16 | `R(2,2,13,13)`; `P(8,8)` | fallback, section 2 |

### 5.1 Mirror and rotation rules

- **Mirror.** The mirror of a mask about its horizontal axis is `{(x, 11 - y)}` for a 12 px mask and
  `{(x, 15 - y)}` for a 16 px mask. The mirror of a mask about its vertical axis is `{(15 - x, y)}`
  for 16 px and `{(11 - x, y)}` for 12 px. A mirror is a pixel permutation, never a resample.
- **Sort indicator.** The ascending sort indicator of a table is the descending indicator
  `ui:icon.disclosure_open` mirrored about its horizontal axis (section 5.1 mirror rule).
- **Rotation.** No mask is rotated at draw time. `ui:icon.disclosure_closed` is the open triangle
  `ui:icon.disclosure_open` rotated 90 degrees counter-clockwise; its pixels are listed in their own
  row, so no rotation is applied at draw time. `ui:icon.menu_submenu` reuses the pixels of
  `ui:icon.disclosure_closed`.

## 6. Status glyph references

Status glyphs are the only icons whose meaning is tied to colour. They always appear with a text label
(`color.md` section 1). Their geometry is in the rows of section 5.

Message components use the 16 px status keys (`ui:icon.status.error`, `ui:icon.status.warning`,
`ui:icon.status.success`, `ui:icon.status.info`) in dialogs, and the `_12` keys inline. These are
referenced by `color.md` REQ-DS-014.

The command names in the right column are names of owners' namespaces (contracts.md section 9.1):

- `document`, `project`, `export`: PER and EXP. `history`: PER. `clipboard`, `cel`, `guide`, `onion`,
  `layer`, `frame`, `key`, `tool`, `sprite`: PXL, except `key` and `anim`, which are ANI.
- `anim`: ANI. `viewport`, `ui`, `prefs`, `panel`, `selection`: UI.
- A glyph whose command is "the bound property's reset command" takes the owner of that property,
  so it names no fixed identifier here.

The `ToolId` values are PXL's. Where an owner renames a command, the column changes in the same
change and the glyph identifier does not change.

## 7. States of icons

| Context | Colour token | Notes |
|---|---|---|
| Enabled, in a button or menu | `text_primary` | |
| Disabled | `text_disabled` | the same geometry |
| Checked or active toggle | `on_accent` on an `accent` fill | the fill is the button's fill, per `color.md` section 3 |
| Error glyph | `error` | status only |
| Hover | unchanged | the control's fill shows hover |

### 7.1 Colour icons and the icon palette (WG-6830, ADR-1180)

A colour icon is a grid of **slot indices**, not of colours: each cell is `0` (transparent) or a slot `1..6`, and the colour of a
slot comes from the **icon palette** of the theme and of the state the icon is drawn in. The icon never holds a colour. This is
Noema's `std.ui.Glyph` (a `w x h` array of cells; cell `k` is slot `k`) and `std.ui.IconPalette` (four arrays of slot colours:
`rest`, `hover`, `pressed`, `disabled`); the slot count is the length of those arrays, here 6, and the Noema type fixes none.
The theme set of a `Style` is its palette: `ds.style` gives the palette of the theme in use (`egui-mapping.md` section 6).

| Slot | Name | Used for |
|---|---|---|
| 0 | transparent | no pixel |
| 1 | `outline` | the 1 px stroke of the drawing; equal to `text_primary` at rest, hover and pressed, `icon_disabled` when disabled |
| 2 | `metal` | blades, ferrules, nibs, tins, hinges (neutral grey) |
| 3 | `wood` | handles, easels, pencil bodies, frames (warm brown) |
| 4 | `paint` | paint, ink, erasers and warm marks (red-orange) |
| 5 | `accent` | the one cool colour of an icon; equals the `accent` token at rest and `accent_hover` on hover |
| 6 | `highlight` | the lit pixel of a surface; white |

| Slot | Name | Dark rest | Dark hover | Dark pressed | Dark disabled | Light rest | Light hover | Light pressed | Light disabled |
|---|---|---|---|---|---|---|---|---|---|
| 1 | `outline` | `#E6E8EB` | `#E8EAEC` | `#E6E8EB` | `#7C828C` | `#1A1D22` | `#191C20` | `#1A1D22` | `#868C96` |
| 2 | `metal` | `#A3A9B3` | `#B0B5BE` | `#868B93` | `#69707A` | `#7A808B` | `#6E737D` | `#666C75` | `#959CA6` |
| 3 | `wood` | `#B07A45` | `#BB8D5F` | `#906439` | `#6B696A` | `#8A5A2B` | `#7C5127` | `#744C24` | `#989698` |
| 4 | `paint` | `#D9604B` | `#DE7664` | `#B24F3E` | `#71656A` | `#C0392B` | `#AD3327` | `#A13024` | `#A09198` |
| 5 | `accent` | `#3D8BD9` | `#448FDB` | `#3272B2` | `#5A6C80` | `#1F6FD1` | `#195FB5` | `#1A5DB0` | `#889AB1` |
| 6 | `highlight` | `#FFFFFF` | `#FFFFFF` | `#D1D1D1` | `#777D85` | `#FFFFFF` | `#FFFFFF` | `#D6D6D6` | `#A9AFB8` |

Rules by which the values are derived, so a theme change is a change of the base column only:

- Rest is the base colour. Slot 1 is `text_primary` and slot 5 is `accent` of the theme (`color.md` section 2.1); slot 2 is
  `text_secondary` (dark) or `control_border` (light); slots 3, 4 and 6 are their own tones.
- Hover mixes each of slots 2, 3 and 4 toward white (dark, 14 %) or black (light, 10 %), slot 1 half as much, slot 5 is `accent_hover`,
  slot 6 is unchanged.
- Pressed mixes slots 2 to 6 toward black (dark 18 %, light 16 %); slot 1 is unchanged. It is the colour set drawn on the
  `pressed` fill of `chrome.md` section 2.1, and also the set of a selected (checked) button.
- Disabled mixes slots 2 to 6 85 % toward `text_disabled`; slot 1 is `icon_disabled` (`color.md` section 2), so a disabled icon keeps at least 3:1 against `raised` and `panel`: it is told from an enabled one by its colour (11:1 at rest), never by vanishing (ADR-1648).
- A mixed channel is `round(base + (target - base) * t)` per 8-bit channel, alpha 255.

The existing masks of section 5 are the one-slot case: a mask drawn in `outline` is the glyph whose cells are 0 and 1 (the status
glyphs keep the status token of section 7 instead of slot 1). Colour assignment of the section 5 geometry (which primitives take
slots 2 to 6) is part of the icon artwork, not of this table; the host draws a glyph with each cell as one solid block scaled to the
rectangle, no anti-aliasing (INV-DS-004 holds per cell: alpha is 0 or 255).

```noema ds.icon_palette
def theme.dark.icons_rest :: array(ui.color).
theme.dark.icons_rest := [Color(230, 232, 235, 255), Color(163, 169, 179, 255), Color(176, 122, 69, 255), Color(217, 96, 75, 255), Color(61, 139, 217, 255), Color(255, 255, 255, 255)].

def theme.dark.icons_hover :: array(ui.color).
theme.dark.icons_hover := [Color(232, 234, 236, 255), Color(176, 181, 190, 255), Color(187, 141, 95, 255), Color(222, 118, 100, 255), Color(68, 143, 219, 255), Color(255, 255, 255, 255)].

def theme.dark.icons_pressed :: array(ui.color).
theme.dark.icons_pressed := [Color(230, 232, 235, 255), Color(134, 139, 147, 255), Color(144, 100, 57, 255), Color(178, 79, 62, 255), Color(50, 114, 178, 255), Color(209, 209, 209, 255)].

def theme.dark.icons_disabled :: array(ui.color).
theme.dark.icons_disabled := [Color(124, 130, 140, 255), Color(105, 112, 122, 255), Color(107, 105, 106, 255), Color(113, 101, 106, 255), Color(90, 108, 128, 255), Color(119, 125, 133, 255)].

def theme.light.icons_rest :: array(ui.color).
theme.light.icons_rest := [Color(26, 29, 34, 255), Color(122, 128, 139, 255), Color(138, 90, 43, 255), Color(192, 57, 43, 255), Color(31, 111, 209, 255), Color(255, 255, 255, 255)].

def theme.light.icons_hover :: array(ui.color).
theme.light.icons_hover := [Color(25, 28, 32, 255), Color(110, 115, 125, 255), Color(124, 81, 39, 255), Color(173, 51, 39, 255), Color(25, 95, 181, 255), Color(255, 255, 255, 255)].

def theme.light.icons_pressed :: array(ui.color).
theme.light.icons_pressed := [Color(26, 29, 34, 255), Color(102, 108, 117, 255), Color(116, 76, 36, 255), Color(161, 48, 36, 255), Color(26, 93, 176, 255), Color(214, 214, 214, 255)].

def theme.light.icons_disabled :: array(ui.color).
theme.light.icons_disabled := [Color(134, 140, 150, 255), Color(149, 156, 166, 255), Color(152, 150, 152, 255), Color(160, 145, 152, 255), Color(136, 154, 177, 255), Color(169, 175, 184, 255)].

def theme.icon_palette :: int -> ui.icon_palette.
theme.icon_palette(T) := ( T == 0
    -> IconPalette(theme.dark.icons_rest, theme.dark.icons_hover, theme.dark.icons_pressed, theme.dark.icons_disabled)
    ;  IconPalette(theme.light.icons_rest, theme.light.icons_hover, theme.light.icons_pressed, theme.light.icons_disabled) ).
```

### 7.2 Tool glyphs (WG-6851)

The 29 tool icons of the colour set are the glyphs `ds.glyph.<serial name>`, one per `ToolId` (`stroke-model.md` section 2), each a 16 x 16 grid of slot indices of section 7.1, written as a string of 256 characters in row-major order from the top left (`.` is cell 0, a digit is that slot). `ds.glyph.of` turns the string into the `std.ui.Glyph` of 16 x 16 cells; `ds.glyph.padded(S, Side)` centres it in a transparent square of `Side` cells (the tool strip's button is 24 points, so its glyph is the 16 x 16 icon at one cell per point with 4 transparent cells on each side, an exact scale).

- **Where they come from.** Each is drawn through Eidovra's own interface by `tools/eidovra-icon/draw_icon.py` from the script `tools/eidovra-icon/icons-colour/<serial name>.script` (WG-6784; `tools/eidovra-icon/style.md` is the style sheet). The drawing palette of every script is the same six colours, and each colour is one slot: `#0F1115` is slot 1 `outline`, `#9AA5B1` slot 2 `metal`, `#B9824A` slot 3 `wood`, `#E57B9A` slot 4 `paint`, `#3C8DDE` slot 5 `accent` and `#F4F1E8` slot 6 `highlight`. `tools/eidovra-icon/glyph_table.py write --drawn DIR` reads the drawn `icon.png` of each tool (a pixel with alpha 0 is cell 0, any other pixel is the slot of its colour; a pixel of another colour or a partial alpha is refused) and writes the block below. No cell is chosen by hand, and `glyph_table.py check --drawn DIR` fails when the block and the drawn icons differ.
- **No placeholder glyph (WG-6874).** Every tool and interface glyph of the block below is a drawing of its script in `icons-colour/`, `elliptical_marquee`, `polygonal_lasso` and `text` included (drawn 2026-12-13; until then they and the interface glyphs were a placeholder square, which the owner's screenshot review found drawn on the controls). `glyph_table.py write` refuses an icon with no drawing, naming it (`refused:icon.undrawn`), and `glyph_table.py check`, a step of `tools/landing.py`, refuses a block that is not the drawings' block or that names a placeholder; so an icon that is not drawn fails the build instead of being shown.
- **Select by colour and Brush (ADR-1552).** The tool strip's slots Select by colour and Brush are the tools `select_by_color` and `brush`; each has its own drawn colour icon `icons-colour/<serial name>.script` and its glyph `ds.glyph.select_by_color` and `ds.glyph.brush`.
- **Theme and state.** A glyph holds no colour: the `GlyphButton` of the tool strip draws it with the palette of the theme in use (`ds.style`) in the state of the button (rest, hover, pressed, selected as pressed, disabled).

<!-- glyph-table:begin (generated by tools/eidovra-icon/glyph_table.py; do not edit) -->

```noema ds.tool_glyphs
def ds.glyph.cell :: str -> int -> u8.
ds.glyph.cell(S, I) := ( str.byte_at(S, I) == 46 -> 0 ; str.byte_at(S, I) - 48 ).

def ds.glyph.of :: str -> ui.glyph.
ds.glyph.of(S) := Glyph(16, 16, array.tabulate(256, I, ds.glyph.cell(S, I))).

def ds.glyph.padded_cell :: str -> int -> int -> int -> u8.
ds.glyph.padded_cell(S, Side, X, Y) :=
    Dx is X - (Side - 16) / 2,
    Dy is Y - (Side - 16) / 2,
    ( Dx < 0 or Dx >= 16 or Dy < 0 or Dy >= 16 -> 0 ; ds.glyph.cell(S, Dy * 16 + Dx) ).

def ds.glyph.padded :: str -> int -> ui.glyph.
ds.glyph.padded(S, Side) := Glyph(Side, Side, array.tabulate(Side * Side, I, ds.glyph.padded_cell(S, Side, I rem Side, I / Side))).

def ds.glyph.pencil :: str.
ds.glyph.pencil := "..........................................111............16641..........16441..........16221..........16221..........16331..........16331..........16331..........16331...........1631............111..............1............................................".

def ds.glyph.eraser :: str.
ds.glyph.eraser := ".........................................11111..........1666641........1644441........1644441........1633331........1633331........1633331..........11111..........................44...44......................................................................".

def ds.glyph.spray :: str.
ds.glyph.spray := ".....................................11.............1661....5......162261..5......165555615.5.....16555551.5.5....162222215.5.....16222221........16222221........16222221........16222221........16222221.........111111.......................................".

def ds.glyph.line :: str.
ds.glyph.line := "...........................................11.............1661............1641...........1511...........151............151............151............151...........1151...........1661............1641.............11...........................................".

def ds.glyph.curve :: str.
ds.glyph.curve := "...........................................11...........111661.........1666441........1651111.........161.............151..............161.............161.........1111651........1666651.........164111...........11...........................................".

def ds.glyph.rectangle :: str.
ds.glyph.rectangle := "...................................................1111111111.....166666666661....161111111161....161......161....161......161....161......161....161......161....161111111161....166666666631.....1111111111...................................................".

def ds.glyph.filled_rectangle :: str.
ds.glyph.filled_rectangle := "...................................................1111111111.....166666666661....165555555551....165555555551....165555555551....165555555551....165555555551....165555555551....165555555551.....1111111111...................................................".

def ds.glyph.ellipse :: str.
ds.glyph.ellipse := "......................................................1111..........11666311.......1631111661.....1631....1661....161......161....161......161....1661....1631.....1631111631.......11666311..........1111......................................................".

def ds.glyph.filled_ellipse :: str.
ds.glyph.filled_ellipse := "......................................................1111..........11666611.......1665555661.....165555555561....165555555551....165555555551....165555555551.....1655555551.......11655511..........1111......................................................".

def ds.glyph.contour :: str.
ds.glyph.contour := "............................................11.............1661............1641.......111.1621......1166511331.....1651116511......151...151......161...151.......151....161.......1611111651......166666511........111111......................................".

def ds.glyph.polygon :: str.
ds.glyph.polygon := ".......................................11.............1661..........11566511.......1651111651.....1661....1661....1661....1661....151.....161......161....161......151...1151......166111661.......166665661........1111111.....................................".

def ds.glyph.paint_bucket :: str.
ds.glyph.paint_bucket := ".....................1111...........166621.........12111121.......161....161......1611111161......16666666561.....16222222251.....16222222251.....162222222561....162222222551....16222222211......16222221.........111111......................................".

def ds.glyph.gradient :: str.
ds.glyph.gradient := "..................................................111111111111...16666565656661..16555656666661..16555566656661..16556656566661..16565565656661..16555656666661..16555566656661..16556656566661...111111111111..................................................".

def ds.glyph.blur :: str.
ds.glyph.blur := ".......................................................11.............1661..2........1655615.........165551.5.......16555561........165555515.......16555551.........165551.5.........1651.5........5..11.5.2........5.5.5..........2.2.2.2.....................".

def ds.glyph.jumble :: str.
ds.glyph.jumble := ".......................55..............55..6................6.....666.....6666.......6...6..6.....44..6.6..6......44...6....22........6.6..622.......6...6..6.....666.....6666..............6..........33..6...........33.......................................".

def ds.glyph.eyedropper :: str.
ds.glyph.eyedropper := "..........................11.............1661...........164461..........164441..........11641..........166221.........166111.........1651...........1651...........1211............11.............1661............1651.............11...........................".

def ds.glyph.hand :: str.
ds.glyph.hand := "......................................1..............1611...........1161611........161616161.......161616161.......161616161.......166464641......1644444441......1644444441.......16444441.........164441...........1111.......................................".

def ds.glyph.zoom :: str.
ds.glyph.zoom := ".....................................111............16621..........1211121........161.6.161.......161666161.......121.6.121........12111211.........16621661.........111.1661.............1661.............131..............1...................................".

def ds.glyph.move :: str.
ds.glyph.move := ".......................................11.............1661...........162221.........1.1621.1.......1611621161.....162662266261....162222222221.....1211621121.......1.1621.1.........162221...........1621.............11.......................................".

def ds.glyph.rectangular_marquee :: str.
ds.glyph.rectangular_marquee := "...................................111....111.....16631..16661....1611....1161....131......131.....1........1......................................1........1.....161......161....1611....1161....16631..16631.....111....111...................................".

def ds.glyph.lasso :: str.
ds.glyph.lasso := ".....................................11111..........1666631........131111131......161.....161.....161.....161.....131.....131......131111131........1666661.1........111641161..........116131...........1631.............11....................................".

def ds.glyph.magic_wand :: str.
ds.glyph.magic_wand := "...........................................1..............161............16461...........1161...........1621...........1631...........1631...........1631...........1631...........1631...........1631.............11...........................................".

def ds.glyph.slice :: str.
ds.glyph.slice := "...................111............16661............16361............163611...........162661...........162261...........162261...........16221............1621.............1211....1111111111661..16666666661661..1666666666111....111111111.....................".

def ds.glyph.tile_draw :: str.
ds.glyph.tile_draw := "............................................11.....111111111641...166666666621....16555444331.....1655544331......1655544141......1644455551......1644455551......1644455551......1644455551.......11111111.....................................................".

def ds.glyph.elliptical_marquee :: str.
ds.glyph.elliptical_marquee := ".....................................................116611.........6......6.......6........6.....1..........1....1..........1....6..........6....6..........6.....1........1.......1......1.........661166.....................................................".

def ds.glyph.polygonal_lasso :: str.
ds.glyph.polygonal_lasso := "......................................................116611.........6......6.......6........6.....1.........1....1..........1.....611.......6........6......6.........6116611..........3................3................3.....................................".

def ds.glyph.text :: str.
ds.glyph.text := "...................................................1111111111......1666666661......1116666111.........1661............1661............1661............1661............1661............1661............1111......................................................".

def ds.glyph.brush :: str.
ds.glyph.brush := "............................11.............1331...........16331..........16331..........16331..........162221.........162221.........164441.........1444441........1444441.........144441..........1551..........1555555555551...1111111111111..................".

def ds.glyph.select_by_color :: str.
ds.glyph.select_by_color := ".......................11...........11133111.......1333644331.....165534443331...13555333365531..13555333355531..13333333355531..13333336443331..13311334443331..13311333333331...133333333331.....1333333331.......11133111...........11.......................".

def ds.glyph.ui_app :: str.
ds.glyph.ui_app := "..................................555555555555....555555555555....555555555555....555555655555....555556565555....555556565555....555566666555....555565556555....555655555655....555555555555....555555555555....555555555555..................................".

def ds.glyph.ui_layers :: str.
ds.glyph.ui_layers := ".......................................66............66..66........66......66.....6..........66....66......66........66..66.......2....66....22....22......22........22..22.......2....22....22....22......22........22..22............22.......................".

def ds.glyph.ui_grid :: str.
ds.glyph.ui_grid := "..................................666666666666....6.....6....6....6.....6....6....6.....6....6....6.....6....6....6.....6....6....666666666666....6.....6....6....6.....6....6....6.....6....6....6.....6....6....666666666666..................................".

def ds.glyph.ui_image :: str.
ds.glyph.ui_image := "..................................................666666666666....6..........6....6..........6....6.......55.6....6.......55.6....6...2...2..6....6..2.2.2.2.6....6.2...2..2.6....62........26....666666666666..................................................".

def ds.glyph.ui_folder_plus :: str.
ds.glyph.ui_folder_plus := "..................................................................66666...........666666666666....6..........6....6.....5....6....6.....5....6....6...55555..6....6.....5....6....6.....5....6....6..........6....666666666666..................................".

def ds.glyph.ui_duplicate :: str.
ds.glyph.ui_duplicate := "......................................66666666........6......6........6......6....22226222...6....2...6..2...6....2...6..2...6....2...6..2...6....2...66666666....2......2........2......2........22222222......................................................".

def ds.glyph.ui_trash :: str.
ds.glyph.ui_trash := "......................................6666............6..6.........6666666666.......66666666........6......6........6.2..2.6........6.2..2.6........6.2..2.6........6.2..2.6........6.2..2.6........6......6........66666666....................................".

def ds.glyph.ui_eye :: str.
ds.glyph.ui_eye := ".....................................................................................666666.........6......6.......6..5555..6.....6...5..5...6.....6..5555..6.......6......6.........666666.....................................................................".

def ds.glyph.ui_lock :: str.
ds.glyph.ui_lock := "......................................................6666...........6....6..........6....6..........6....6........6666666666......6........6......6........6......6...55...6......6...55...6......6........6......6666666666...................................".

def ds.glyph.ui_monitor :: str.
ds.glyph.ui_monitor := "..................................................666666666666....6..........6....6..........6....6..........6....6..........6....6..........6....6..........6....666666666666..........6...............6............666666.....................................".

def ds.glyph.ui_house :: str.
ds.glyph.ui_house := ".......................................................6..............6.6............6...6..........6.....6........6.......6......6.6......66.......6......6........6..55..6........6..55..6........6..55..6........66655666....................................".

def ds.glyph.ui_drop :: str.
ds.glyph.ui_drop := "........................................5..............5.5.............5.5............5...5..........5.....5.........5.....5........5.......5.......5.......5.......5.......5........5.....5.........5.....5..........55555.....................................".

def ds.glyph.ui_symmetry :: str.
ds.glyph.ui_symmetry := "........................................6...............6.............6.6.6..........66.6.66........6.6.6.6.6......6..6.6.6..6....6...6.6.6...6....6..6.6.6..6......6.6.6.6.6........66.6.66..........6.6.6.............6.......................................".

def ds.glyph.ui_plus :: str.
ds.glyph.ui_plus := "........................................................6...............6...............6...............6...............6..........6666666666...........6...............6...............6...............6.......................................................".

def ds.glyph.ui_minus :: str.
ds.glyph.ui_minus := "...................................................................................................................................6666666666...................................................................................................................".

def ds.glyph.ui_list :: str.
ds.glyph.ui_list := "...................................................................5..66666666.....................................................5..66666666.....................................................5..66666666..................................................".

def ds.glyph.ui_film_strip :: str.
ds.glyph.ui_film_strip := "..................................................666666666666....6.5..5..5..6....666666666666....6...6..6...6....6...6..6...6....6...6..6...6....6...6..6...6....666666666666....6.5..5..5..6....666666666666..................................................".

def ds.glyph.ui_first_frame :: str.
ds.glyph.ui_first_frame := "..................................................6.........6.....6.......666.....6.....66666.....6...6666666.....6.666666666.....6...6666666.....6.....66666.....6.......666.....6.........6...................................................................".

def ds.glyph.ui_prev_frame :: str.
ds.glyph.ui_prev_frame := "..........................................................6..............66.............666............6666...........66666............6666.............666..............66...............6.....................................................................".

def ds.glyph.ui_play :: str.
ds.glyph.ui_play := "...................................................6...............666.............66666...........6666666.........666666666.......6666666.........66666...........666.............6............................................................................".

def ds.glyph.ui_stop :: str.
ds.glyph.ui_stop := "...................................................................666666666.......666666666.......666666666.......666666666.......666666666.......666666666.......666666666.......666666666....................................................................".

def ds.glyph.ui_next_frame :: str.
ds.glyph.ui_next_frame := ".....................................................6...............66..............666.............6666............66666...........6666............666.............66..............6..........................................................................".

def ds.glyph.ui_last_frame :: str.
ds.glyph.ui_last_frame := "...................................................6.........6.....666.......6.....66666.....6.....6666666...6.....666666666.6.....6666666...6.....66666.....6.....666.......6.....6.........6..................................................................".

def ds.glyph.ui_frame_plus :: str.
ds.glyph.ui_frame_plus := "..................................................666666..........6....6..........6.6..6..........6....6..........6.6..6..........6....6...5......6.6..6...5......6....6.55555....6....6...5......666666...5....................................................".

def ds.glyph.ui_layer_plus :: str.
ds.glyph.ui_layer_plus := ".....................................................66............66..66.........6......66........66..66............66....................5...............5.............55555.............5...............5....................................................".

def ds.glyph.ui_onion :: str.
ds.glyph.ui_onion := "..................................55555555........5......5........5......5........5......5........5...66666666....5...6......6....5...6......6....55556......6........6......6........6......6........6......6........66666666..................................".

def ds.glyph.ui_loop :: str.
ds.glyph.ui_loop := ".........................................5................5.........66666665.......6......5........6.....5.........6........6......6........6......6........6......6........6......6........6.......66666666....................................................".

def ds.glyph.ui_gear :: str.
ds.glyph.ui_gear := ".......................................66..............66.............6666...........6....6.........6.6666.6......666.6..6.666....666.6..6.666......6.6666.6.........6....6...........6666.............66..............66.......................................".

def ds.glyph.ui_unlock :: str.
ds.glyph.ui_unlock := "......................................................66666..........6....6..........6...............6.............6666666666......6........6......6........6......6...55...6......6...55...6......6........6......6666666666...................................".

def ds.glyph.ui_eye_closed :: str.
ds.glyph.ui_eye_closed := "..................................................................6..........6.....6........6.......6.....66.........66666...........5..5..5........5...5...5...........5.......................................................................................".

def ds.glyph.ui_mode_normal :: str.
ds.glyph.ui_mode_normal := ".......................................................................................66.............6..6...........6....6..........6....6...........6..6.............66.......................................................................................".

def ds.glyph.ui_mode_continuous :: str.
ds.glyph.ui_mode_continuous := ".......................................................................................66.............6666........555566665555....555566665555........6666.............66.......................................................................................".

def ds.glyph.ui_mode_linked :: str.
ds.glyph.ui_mode_linked := "...................................................................................66665555.......6...56...5......6...56...5......6...56...5......6...56...5.......66665555.....................................................................................".

def ds.glyph.ui_layer_options :: str.
ds.glyph.ui_layer_options := ".........................................................66.......222222266222...........66.........................66............226622222222......66....................................66......222222226622............66....................................".

def ds.glyph.ui_groups_toggle :: str.
ds.glyph.ui_groups_toggle := "..................................................33333...........3...33..........3....3333333....3..........3....3..6....6..3....3...6..6...3....3....66....3....3..........3....3..........3....333333333333..................................................".

def ds.glyph.ui_toolbar_more :: str.
ds.glyph.ui_toolbar_more := "....................................................................6....6...........6....6...........6....6...........6....6..........6....6.........6....6.........6....6.........6....6......................................................................".

```

<!-- glyph-table:end -->

### 7.3 Interface glyphs (WG-6898)

The icons of the reference look (`mockups/reference/pixel-edit-top-left.png`) that are not tools are the glyphs `ds.ui_glyph.<name>`, each a 16 x 16 `ui.glyph` of the string `ds.glyph.ui_<name>` of the generated block
above. Each is drawn through Eidovra's own interface by `tools/eidovra-icon/draw_icon.py` from `tools/eidovra-icon/icons-colour/ui_<name>.script`, in the style sheet and the workshop palette, like the tool icons.
Until its artwork is drawn (it needs a built application) its string is `ds.glyph.placeholder`, so that an undrawn icon reads as unfinished; `glyph_table.py write --drawn DIR` replaces the placeholder of every icon that `DIR` holds.
The names are the icon names the view dump reports (`ui:glyph.<name>`), which the semantic check reads (`tools/semantic_check.py`).

| Glyph id | Script | Depicts |
|---|---|---|
| `ui:glyph.app` | `tools/eidovra-icon/icons-colour/ui_app.script` | the application mark of the info row |
| `ui:glyph.layers` | `tools/eidovra-icon/icons-colour/ui_layers.script` | layers tab; the stacked diamonds |
| `ui:glyph.grid` | `tools/eidovra-icon/icons-colour/ui_grid.script` | a 2 x 2 grid (the Tilesets tab draws `ui:icon.tab.grid`, section 7.4) |
| `ui:glyph.image` | `tools/eidovra-icon/icons-colour/ui_image.script` | sprite selector; a picture frame with a hill and a sun |
| `ui:glyph.folder_plus` | `tools/eidovra-icon/icons-colour/ui_folder_plus.script` | New group; a folder with a plus |
| `ui:glyph.duplicate` | `tools/eidovra-icon/icons-colour/ui_duplicate.script` | Duplicate layer; two overlapping squares |
| `ui:glyph.trash` | `tools/eidovra-icon/icons-colour/ui_trash.script` | Delete layer; a bin |
| `ui:glyph.eye` | `tools/eidovra-icon/icons-colour/ui_eye.script` | layer visibility; an eye |
| `ui:glyph.lock` | `tools/eidovra-icon/icons-colour/ui_lock.script` | layer lock; a closed lock |
| `ui:glyph.monitor` | `tools/eidovra-icon/icons-colour/ui_monitor.script` | a screen on a stand (the Viewport tab draws `ui:icon.tab.monitor`, section 7.4) |
| `ui:glyph.house` | `tools/eidovra-icon/icons-colour/ui_house.script` | centre the view; a house |
| `ui:glyph.drop` | `tools/eidovra-icon/icons-colour/ui_drop.script` | Ink dropdown; a drop (the Palettes tab draws `ui:icon.tab.drop`, section 7.4) |
| `ui:glyph.symmetry` | `tools/eidovra-icon/icons-colour/ui_symmetry.script` | Symmetry dropdown; two triangles around an axis |
| `ui:glyph.plus` | `tools/eidovra-icon/icons-colour/ui_plus.script` | New layer, zoom in; a plus |
| `ui:glyph.minus` | `tools/eidovra-icon/icons-colour/ui_minus.script` | zoom out; a minus |
| `ui:glyph.list` | `tools/eidovra-icon/icons-colour/ui_list.script` | three lines with bullets (the Properties tab draws `ui:icon.tab.list`, section 7.4) |
| `ui:glyph.film_strip` | `tools/eidovra-icon/icons-colour/ui_film_strip.script` | a film strip with sprocket holes (WG-7007; the Timeline tab draws `ui:icon.tab.film_strip`, section 7.4) |
| `ui:glyph.first_frame` | `tools/eidovra-icon/icons-colour/ui_first_frame.script` | First frame; a bar and a left-pointing triangle (WG-7007) |
| `ui:glyph.prev_frame` | `tools/eidovra-icon/icons-colour/ui_prev_frame.script` | Previous frame; a left-pointing triangle and a bar (WG-7007) |
| `ui:glyph.play` | `tools/eidovra-icon/icons-colour/ui_play.script` | Play; a right-pointing triangle (WG-7007) |
| `ui:glyph.stop` | `tools/eidovra-icon/icons-colour/ui_stop.script` | Stop, shown on Play while playing; a square (WG-7007) |
| `ui:glyph.next_frame` | `tools/eidovra-icon/icons-colour/ui_next_frame.script` | Next frame; a bar and a right-pointing triangle (WG-7007) |
| `ui:glyph.last_frame` | `tools/eidovra-icon/icons-colour/ui_last_frame.script` | Last frame; a right-pointing triangle and a bar (WG-7007) |
| `ui:glyph.frame_plus` | `tools/eidovra-icon/icons-colour/ui_frame_plus.script` | New frame; a film cell with a plus (WG-7007) |
| `ui:glyph.layer_plus` | `tools/eidovra-icon/icons-colour/ui_layer_plus.script` | New layer; a layer sheet with a plus (WG-7007) |
| `ui:glyph.onion` | `tools/eidovra-icon/icons-colour/ui_onion.script` | Onion skin; overlapping frames, the back ones faint (WG-7007) |
| `ui:glyph.loop` | `tools/eidovra-icon/icons-colour/ui_loop.script` | Loop; a closed loop arrow (WG-7007) |
| `ui:glyph.gear` | `tools/eidovra-icon/icons-colour/ui_gear.script` | Configure timeline; a gear (WG-7007) |
| `ui:glyph.unlock` | `tools/eidovra-icon/icons-colour/ui_unlock.script` | an unlocked layer; a lock with an open shackle (WG-7007) |
| `ui:glyph.eye_closed` | `tools/eidovra-icon/icons-colour/ui_eye_closed.script` | a hidden layer; a closed eye (WG-7007) |
| `ui:glyph.mode_normal` | `tools/eidovra-icon/icons-colour/ui_mode_normal.script` | Normal (discontinuous) layer mode; one thin 1-pixel ring of 6 points, alone, as classic editing's discontinuous mark (WG-7007, ADR-1648 item 12d) |
| `ui:glyph.mode_continuous` | `tools/eidovra-icon/icons-colour/ui_mode_continuous.script` | Continuous layer mode; the dot with a line running through it to both sides, the cels joined (WG-7007, ADR-1648) |
| `ui:glyph.mode_linked` | `tools/eidovra-icon/icons-colour/ui_mode_linked.script` | Linked layer mode; two joined rings, a chain link (WG-7007) |
| `ui:glyph.layer_options` | `tools/eidovra-icon/icons-colour/ui_layer_options.script` | Layer properties of the timeline toolbar's editing group; three sliders (WG-7007, ADR-1648) |
| `ui:glyph.groups_toggle` | `tools/eidovra-icon/icons-colour/ui_groups_toggle.script` | Expand or collapse every group, in the timeline toolbar's editing group; a folder with a chevron (WG-7007, ADR-1648) |
| `ui:glyph.toolbar_more` | `tools/eidovra-icon/icons-colour/ui_toolbar_more.script` | The overflow button of every toolbar (rule "Toolbar overflow", `tokens.md` section 4.1); a double chevron pointing right, 1-pixel strokes (WG-7007, ADR-1648 items 11d and 12d) |

```noema ds.ui_glyphs
def ds.ui_glyph.app :: ui.glyph.
ds.ui_glyph.app := ds.glyph.of(ds.glyph.ui_app).

def ds.ui_glyph.layers :: ui.glyph.
ds.ui_glyph.layers := ds.glyph.of(ds.glyph.ui_layers).

def ds.ui_glyph.grid :: ui.glyph.
ds.ui_glyph.grid := ds.glyph.of(ds.glyph.ui_grid).

def ds.ui_glyph.image :: ui.glyph.
ds.ui_glyph.image := ds.glyph.of(ds.glyph.ui_image).

def ds.ui_glyph.folder_plus :: ui.glyph.
ds.ui_glyph.folder_plus := ds.glyph.of(ds.glyph.ui_folder_plus).

def ds.ui_glyph.duplicate :: ui.glyph.
ds.ui_glyph.duplicate := ds.glyph.of(ds.glyph.ui_duplicate).

def ds.ui_glyph.trash :: ui.glyph.
ds.ui_glyph.trash := ds.glyph.of(ds.glyph.ui_trash).

def ds.ui_glyph.eye :: ui.glyph.
ds.ui_glyph.eye := ds.glyph.of(ds.glyph.ui_eye).

def ds.ui_glyph.lock :: ui.glyph.
ds.ui_glyph.lock := ds.glyph.of(ds.glyph.ui_lock).

def ds.ui_glyph.monitor :: ui.glyph.
ds.ui_glyph.monitor := ds.glyph.of(ds.glyph.ui_monitor).

def ds.ui_glyph.house :: ui.glyph.
ds.ui_glyph.house := ds.glyph.of(ds.glyph.ui_house).

def ds.ui_glyph.drop :: ui.glyph.
ds.ui_glyph.drop := ds.glyph.of(ds.glyph.ui_drop).

def ds.ui_glyph.symmetry :: ui.glyph.
ds.ui_glyph.symmetry := ds.glyph.of(ds.glyph.ui_symmetry).

def ds.ui_glyph.plus :: ui.glyph.
ds.ui_glyph.plus := ds.glyph.of(ds.glyph.ui_plus).

def ds.ui_glyph.minus :: ui.glyph.
ds.ui_glyph.minus := ds.glyph.of(ds.glyph.ui_minus).

def ds.ui_glyph.list :: ui.glyph.
ds.ui_glyph.list := ds.glyph.of(ds.glyph.ui_list).

def ds.ui_glyph.film_strip :: ui.glyph.
ds.ui_glyph.film_strip := ds.glyph.of(ds.glyph.ui_film_strip).

def ds.ui_glyph.first_frame :: ui.glyph.
ds.ui_glyph.first_frame := ds.glyph.of(ds.glyph.ui_first_frame).

def ds.ui_glyph.prev_frame :: ui.glyph.
ds.ui_glyph.prev_frame := ds.glyph.of(ds.glyph.ui_prev_frame).

def ds.ui_glyph.play :: ui.glyph.
ds.ui_glyph.play := ds.glyph.of(ds.glyph.ui_play).

def ds.ui_glyph.stop :: ui.glyph.
ds.ui_glyph.stop := ds.glyph.of(ds.glyph.ui_stop).

def ds.ui_glyph.next_frame :: ui.glyph.
ds.ui_glyph.next_frame := ds.glyph.of(ds.glyph.ui_next_frame).

def ds.ui_glyph.last_frame :: ui.glyph.
ds.ui_glyph.last_frame := ds.glyph.of(ds.glyph.ui_last_frame).

def ds.ui_glyph.frame_plus :: ui.glyph.
ds.ui_glyph.frame_plus := ds.glyph.of(ds.glyph.ui_frame_plus).

def ds.ui_glyph.layer_plus :: ui.glyph.
ds.ui_glyph.layer_plus := ds.glyph.of(ds.glyph.ui_layer_plus).

def ds.ui_glyph.onion :: ui.glyph.
ds.ui_glyph.onion := ds.glyph.of(ds.glyph.ui_onion).

def ds.ui_glyph.loop :: ui.glyph.
ds.ui_glyph.loop := ds.glyph.of(ds.glyph.ui_loop).

def ds.ui_glyph.gear :: ui.glyph.
ds.ui_glyph.gear := ds.glyph.of(ds.glyph.ui_gear).

def ds.ui_glyph.unlock :: ui.glyph.
ds.ui_glyph.unlock := ds.glyph.of(ds.glyph.ui_unlock).

def ds.ui_glyph.eye_closed :: ui.glyph.
ds.ui_glyph.eye_closed := ds.glyph.of(ds.glyph.ui_eye_closed).

def ds.ui_glyph.mode_normal :: ui.glyph.
ds.ui_glyph.mode_normal := ds.glyph.of(ds.glyph.ui_mode_normal).

def ds.ui_glyph.mode_continuous :: ui.glyph.
ds.ui_glyph.mode_continuous := ds.glyph.of(ds.glyph.ui_mode_continuous).

def ds.ui_glyph.mode_linked :: ui.glyph.
ds.ui_glyph.mode_linked := ds.glyph.of(ds.glyph.ui_mode_linked).

def ds.ui_glyph.layer_options :: ui.glyph.
ds.ui_glyph.layer_options := ds.glyph.of(ds.glyph.ui_layer_options).

def ds.ui_glyph.groups_toggle :: ui.glyph.
ds.ui_glyph.groups_toggle := ds.glyph.of(ds.glyph.ui_groups_toggle).

def ds.ui_glyph.toolbar_more :: ui.glyph.
ds.ui_glyph.toolbar_more := ds.glyph.of(ds.glyph.ui_toolbar_more).
```

### 7.4 Tab icons (ADR-1649)

Every tab of every strip shows a one-colour mask, never a colour glyph (`chrome.md` section 5.1): the host tints a `PicMask` with the label's state
colour, so a tab icon is never brighter than its label and never lost on its tab's surface (ADR-1180 coloured the tab glyphs from the icon palette, which left the
unselected Tilesets icon white over a grey label and the selected Palettes icon 1.98:1 on its fill). Each is a 16 x 16 `ui.mask` drawn through Eidovra's own interface by
`tools/eidovra-icon/draw_icon.py` from `tools/eidovra-icon/icons/tab_<name>.script` in the style sheet of `tools/eidovra-icon/style.md` (1 pt stroke, art at most 12 x 12, centred within half a pixel of the
centre of the grid, live area 1..14); `glyph_table.py write --drawn DIR` takes the masks of `DIR/tab_<name>/icon.mask.txt` and `glyph_table.py check` refuses a mask that breaks those rules.
The names are the icon names the view dump reports (the icon ids of the table).

| Icon id | Script | Tab |
|---|---|---|
| `ui:icon.tab.drop` | `tools/eidovra-icon/icons/tab_drop.script` | Palettes; a drop |
| `ui:icon.tab.grid` | `tools/eidovra-icon/icons/tab_grid.script` | Tilesets; a 2 x 2 grid |
| `ui:icon.tab.brush` | `tools/eidovra-icon/icons/tab_brush.script` | Brushes; a brush with its tip at the bottom left |
| `ui:icon.tab.monitor` | `tools/eidovra-icon/icons/tab_monitor.script` | Viewport; a screen on a stand |
| `ui:icon.tab.film_strip` | `tools/eidovra-icon/icons/tab_film_strip.script` | Timeline; a film strip |
| `ui:icon.tab.list` | `tools/eidovra-icon/icons/tab_list.script` | Properties; four lines with bullets |
| `ui:icon.tab.marquee` | `tools/eidovra-icon/icons/tab_marquee.script` | Selection properties; a dashed rectangle |

<!-- tab-masks:begin (generated by tools/eidovra-icon/glyph_table.py; do not edit) -->

```noema ds.tab_masks
def ds.tab_mask.of :: str -> ui.mask.
ds.tab_mask.of(S) := ds.mask.of(S, 16, 16).

def ds.tab_mask.drop :: str.
ds.tab_mask.drop := ".......................................##.............#..#............#..#...........#....#..........#....#.........#......#........#......#........#......#........#......#........#......#.........#....#...........####......................................".

def ds.tab_mask.grid :: str.
ds.tab_mask.grid := "..................................###########.....#....#....#.....#....#....#.....#....#....#.....#....#....#.....###########.....#....#....#.....#....#....#.....#....#....#.....#....#....#.....###########...................................................".

def ds.tab_mask.brush :: str.
ds.tab_mask.brush := ".............................................#..............#..............#..............#............#.#..............#..............#.#............###............##.............##.............##..............#............................................".

def ds.tab_mask.monitor :: str.
ds.tab_mask.monitor := "..................................................############....#..........#....#..........#....#..........#....#..........#....#..........#....#..........#....############.........##............######.....................................................".

def ds.tab_mask.film_strip :: str.
ds.tab_mask.film_strip := "..................................................############....#..........#....############....#..#....#..#....#..#....#..#....#..#....#..#....#..#....#..#....############....#..........#....############..................................................".

def ds.tab_mask.list :: str.
ds.tab_mask.list := "..................................................##.#########....................................##.#########....................................##.#########....................................##.#########..................................................".

def ds.tab_mask.marquee :: str.
ds.tab_mask.marquee := "..................................###..##..###....#..........#....#..........#....................................#..........#....#..........#....................................#..........#....#..........#....###..##..###..................................".

```

<!-- tab-masks:end -->

### 7.5 Tool-strip glyphs at 20 px (WG-7058, ADR-1650)

The tool strip's 24 buttons draw 20 x 20 colour glyphs, one per slot of `workspaces/pixel-edit.md` section 3 (`ws.pixel_edit.slot_glyph20`): the glyph `ds.glyph20.<serial name>` is a 20 x 20 grid of the
slot indices of section 7.1, written as a string of 400 characters in row-major order from the top left (`.` is cell 0, a digit is that slot); `ds.glyph.of20` turns the string into the `std.ui.Glyph` of 20 x 20 cells, which the strip's `FaceButton` draws
at one cell per point (a 20 x 20 point icon in a 32 point wide button; the button is 32 high when the strip fits, `ws.pixel_edit.tool_h`). The 16 x 16 glyphs of section 7.2 stay for every other place. The 20 px glyphs are new drawings on the 20 px grid of section 1.2, not the
16 px drawings scaled (AC-DS-016.5).

- **Where they come from.** Each is drawn through Eidovra's own interface by `tools/eidovra-icon/draw_icon.py` from the script `tools/eidovra-icon/icons-colour-20/<serial name>.script` (first line `size 20 20`), in the six slot colours of section 7.2 and the style sheet `tools/eidovra-icon/style.md`,
  one blind-critic round over the set (ADR-1650). `tools/eidovra-icon/glyph_table.py write --drawn20 DIR` reads the drawn `icon.png` of each tool (20 x 20, one of the six workshop colours or alpha 0) and writes the block below; `glyph_table.py check` fails when the block is not the drawings' block,
  names a placeholder, has a glyph that is not 400 cells, or draws in the outer ring of the grid.
- **Theme and state.** As section 7.2: a glyph holds no colour; the host draws it with the palette of the theme in the state of the button.

<!-- glyph20-table:begin (generated by tools/eidovra-icon/glyph_table.py; do not edit) -->

```noema ds.tool_glyphs20
def ds.glyph.of20 :: str -> ui.glyph.
ds.glyph.of20(S) := Glyph(20, 20, array.tabulate(400, I, ds.glyph.cell(S, I))).

def ds.glyph20.move :: str.
ds.glyph20.move := ".............................11.................1661...............162261.............16222261.............116211...........1...1621...1.......161..1621..161.....1621111621111661...162266662266662261..162222222222222221...1621111621111621.....161..1621..161.......1...1621...1...........116211.............16622661.............162221...............1621.................11.............................".

def ds.glyph20.rectangular_marquee :: str.
ds.glyph20.rectangular_marquee := "...............................................................1111..1111..11.....1666311666311631....1333311333311631.....1111..1111.1331....1631.........11.....1631.........11.....1631........1631....1331........1631.....11.........1631.....11.........1331....1631.1111..1111.....163116663116311.....1331133331133331.....11..1111..1111...............................................................".

def ds.glyph20.elliptical_marquee :: str.
ds.glyph20.elliptical_marquee := "......................................................................................11..111............1631166311..........13311331131.......11.11..1113331.....1631.......111......1331.........11......11.........1631......111.......1331.....1363111..11.11.......13116311631..........1133311331............111..11......................................................................................".

def ds.glyph20.lasso :: str.
ds.glyph20.lasso := "................................................1................1116111............166636661..........16333163361........163111.111661......16331.....16361.....1631......11631.....16361....166331......163111.163331........166661633331.........16336333331..........11161163361............1..116441................14461................161..................1............................................".

def ds.glyph20.polygonal_lasso :: str.
ds.glyph20.polygonal_lasso := "............................11.................1111...............116611..............116511...........11.1111661.11......111166111161111....1166111....116611...116511.....116511....1111.......1111......1161......161........161......161........161.....1161........1111...11161.......1166111116611.......1165166616511........11111111111..........11.....11..............................................".

def ds.glyph20.magic_wand :: str.
ds.glyph20.magic_wand := ".................................................1....1.............151..151...........1555115551...........151..151.............1....1.....................1............1.....151.........1161...15551.......161661...151.......163621.....1.......163331.............163331.............163331...............1631.................11..........................................................................".

def ds.glyph20.select_by_color :: str.
ds.glyph20.select_by_color := "..................................................................11111111..........116666666611.......16633355553661.....1633443555533361....1634444555666631...163344443336666361..163334433336666331..163333333333333331..163355533333333331...1635553333333331....1633333331116331.....16333331..1631.......11633361..11..........11111.....................................................................".

def ds.glyph20.pencil :: str.
ds.glyph20.pencil := ".......................................................1..................161................16461..............164441.............164441.............162441.............162221.............163321.............163331.............163331............1163331............1663331.............163331..............16331..............15331................111......................................................".

def ds.glyph20.eraser :: str.
ds.glyph20.eraser := "...................................................1..................161................16461..............1644461............164444461..........16644444461........16666444441........16666664441........16666666641.........1666666621...........16666621.............166621...............1621.............11..11..11.........1441....1441.........11......11...............................................".

def ds.glyph20.brush :: str.
ds.glyph20.brush := ".......................................................1..................161................16361..............163331...........1.163331.........1116163331.........1666263331.........1644422231..........164444221...........14444441............144444461............1444441............11141611111........1666565666661.......1655555555551........11111111111.............................................".

def ds.glyph20.spray :: str.
ds.glyph20.spray := "..........................1..................1411......1........162661..1.151.......162221.151.1........162221..1.1........16222261.1151.......1622222115111......162222226111151.....16222222211511......1655555551.1........1655555551..........1655555551..........1655555551..........1622222221..........1622222221..........1622222221...........11111111.................................................".

def ds.glyph20.paint_bucket :: str.
ds.glyph20.paint_bucket := "...............................................11111..............1222221............121111121..........121.....121........12111111111111.....1626666666666661....1622222222222221....165555555555551......15555555555551......16222222225551......162222222255551.....162222222255551......162222222555551.....16222222251111.......1111111151..................1..............................................".

def ds.glyph20.gradient :: str.
ds.glyph20.gradient := "...............................................................11111111111111.....1666666666666661....1655555565666661....1655556556566661....1655555565666661....1655556556566661....1655555565666661....1655556556566661....1655555565666661....1655556556566661....1655555565666661....1655556556566661....1666666666666661.....11111111111111...............................................................".

def ds.glyph20.line :: str.
ds.glyph20.line := "......................................................111................16661...............16441..............154441.............155511.............15551..............15551..............15551..............15551..............15551..............15551.............115551.............166451..............16441...............16441................111......................................................".

def ds.glyph20.rectangle :: str.
ds.glyph20.rectangle := "...............................................................11111111111111.....1666666666666661....1633333333333331....1633333333333331....1633111111116331....16331......16331....16331......16331....16331......16331....16331......16331....1633111111116331....1633666666663331....1633333333333331....1633333333333331.....11111111111111...............................................................".

def ds.glyph20.ellipse :: str.
ds.glyph20.ellipse := ".....................................................................11...............11166111..........116663366611.......16633333333661......16331111116331.....16331......16361....1631........1631....1631........1631....16361......16331.....16361111116331......16336666663331.......116333333311..........11163111...............11.....................................................................".

def ds.glyph20.blur :: str.
ds.glyph20.blur := "..............................1..................121..............1.1.1.1.1..........12121212121........1.1515151.1.1......121515151512121......15155656151.1......121555555615121....1.15165555551.1....12121555555515121....1.15165555551.1......121516555515121......1.151515151.1......1212151515121........1.1.1.1.1.1..........121212121............1.1.1.1...............................................".

def ds.glyph20.jumble :: str.
ds.glyph20.jumble := "........................1..................111......11111.....11611....1666661...1164611....165551....1164611...165551.....1164611.1655551......11646116551161.......116461651..1.........1164611...1..........1164611.111........1661646111611......16551164616411.....16551.116464411....16551...11644411...16551...116444411....161.....1111111......1.......11111...........................................".

def ds.glyph20.eyedropper :: str.
ds.glyph20.eyedropper := ".................................111................16661..............1644461.............1644441.............1644441..........1...16441..........161...111..........16661..............156621.............1555621............1555551............1655551..............16551..............15521...............1551.................11.................151..................1....................................".

def ds.glyph20.slice :: str.
ds.glyph20.slice := ".......................1..................161................162611...............1626611..............1622661.............162222611............162222661...........1622222261...........16222221.............16222361............162233361............161633361............1.1633361..............1633361..............163331...............1631.................11............................................".

def ds.glyph20.tile_draw :: str.
ds.glyph20.tile_draw := "............................1111...............166661..............163331..............163331..............163331...............1331................1331............111113311111.......16666644666661......16444444444441......16444444444441.......111111111111.......111111111111.......15555666655551......15555666655551......15555666655551.......111111111111.............................................".

def ds.glyph20.hand :: str.
ds.glyph20.hand := ".............................11.11..............1111111............116616611..........1116416411.........111164164111.......11661641641611......11641641641611.....111641641641611....1161641641641611...11646161641641611....116461611611611.....116441666466461......11646164444441.......1161644444441........116444444441........164444444441.........1111111111............................................".

def ds.glyph20.zoom :: str.
ds.glyph20.zoom := "..............................................11111.............116666611..........16622222661.........16211111621........16211551.1661.......1621155111621.......1625555551621.......1625555551621.......1621155111621........166155116211........1626226623661........1162222163361.........111111633361..............1633361..............163331...............16331................111......................".

def ds.glyph20.text :: str.
ds.glyph20.text := "............................................111111111111.......16666666666621......16666666666621......12222666622221.......111166621111...........166621..............166621..............166621..............166621..............166621..............166621..............166621.............11666211...........1666666621..........1222222221...........11111111..............................................".

```

<!-- glyph20-table:end -->

## 8. Requirements

### REQ-DS-016 — Pixel-aligned icon grid

- **Statement:** Every icon is drawn from a 16 px or 12 px binary mask with 1 px strokes, no anti-aliasing, and an integer device origin.
- **Priority:** must

#### AC-DS-016.1 — No antialiasing

- **Criterion:** Every icon texel of the atlas has alpha exactly 0 or exactly 255. A test iterates the atlas texels of all keys and asserts this for every texel.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(X, ds.atlas_texel, holds(ds.texel_alpha(X) == 0 or ds.texel_alpha(X) == 255)).
evidence := exhaustive.
```

#### AC-DS-016.2 — Integer origin and device size

- **Criterion:** At scale factors 1.0, 1.25, 1.5, 2.0, 3.0 and 4.0, the device size of a drawn 16 px icon is `16 k` device pixels square and of a 12 px icon is `12 k`, with `k = round_half_even(s)` (section 3.1); the device top-left corner is an integer.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [icon(16), icon(12), scale_factors(1.0, 1.25, 1.5, 2.0, 3.0, 4.0)].
golden := icon_render_at_each_scale.
tolerance := exact.
expect := [device_square_px(16, 1.0) == 16.0 * f64.round_half_even(1.0) and device_square_px(12, 1.0) == 12.0 * f64.round_half_even(1.0) and device_top_left_is_integer(1.0), device_square_px(16, 1.25) == 16.0 * f64.round_half_even(1.25) and device_square_px(12, 1.25) == 12.0 * f64.round_half_even(1.25) and device_top_left_is_integer(1.25), device_square_px(16, 1.5) == 16.0 * f64.round_half_even(1.5) and device_square_px(12, 1.5) == 12.0 * f64.round_half_even(1.5) and device_top_left_is_integer(1.5), device_square_px(16, 2.0) == 16.0 * f64.round_half_even(2.0) and device_square_px(12, 2.0) == 12.0 * f64.round_half_even(2.0) and device_top_left_is_integer(2.0), device_square_px(16, 3.0) == 16.0 * f64.round_half_even(3.0) and device_square_px(12, 3.0) == 12.0 * f64.round_half_even(3.0) and device_top_left_is_integer(3.0), device_square_px(16, 4.0) == 16.0 * f64.round_half_even(4.0) and device_square_px(12, 4.0) == 12.0 * f64.round_half_even(4.0) and device_top_left_is_integer(4.0)].
```

#### AC-DS-016.3 — Point size rule

- **Criterion:** The on-screen size in points of a 16 px icon equals `16 k / s` within 0.05 pt, at the scales of AC-DS-016.2 (16.0 at 1.0, 2.0, 3.0, 4.0; 12.8 at 1.25; 21.33 at 1.5), and that of a 20 px icon equals `20 k / s` within 0.05 pt (20.0 at 1.0, 2.0, 3.0, 4.0; 16.0 at 1.25; 26.67 at 1.5).
- **Verification:** golden-image
- **Class:** approximate
- **Tolerance:** 0.05 pt.

```test
kind := golden_image.
given := [icon(16), icon(20), scale_factors(1.0, 1.25, 1.5, 2.0, 3.0, 4.0)].
golden := on_screen_point_rule_16k_over_s.
tolerance := abs(0.05).
expect := [f64.abs(on_screen_pt(16, 1.0) - 16.0) =< 0.05, f64.abs(on_screen_pt(16, 1.25) - 12.8) =< 0.05, f64.abs(on_screen_pt(16, 1.5) - 21.33) =< 0.05, f64.abs(on_screen_pt(16, 2.0) - 16.0) =< 0.05, f64.abs(on_screen_pt(16, 3.0) - 16.0) =< 0.05, f64.abs(on_screen_pt(16, 4.0) - 16.0) =< 0.05, f64.abs(on_screen_pt(20, 1.0) - 20.0) =< 0.05, f64.abs(on_screen_pt(20, 1.25) - 16.0) =< 0.05, f64.abs(on_screen_pt(20, 1.5) - 26.67) =< 0.05, f64.abs(on_screen_pt(20, 2.0) - 20.0) =< 0.05, f64.abs(on_screen_pt(20, 3.0) - 20.0) =< 0.05, f64.abs(on_screen_pt(20, 4.0) - 20.0) =< 0.05].
```

#### AC-DS-016.5 — A 20 px tool icon is drawn, not scaled (ADR-1650)

- **Criterion:** For each of the 24 tools of the strip, the 20 x 20 grid of `ds.glyph20.<serial name>` has exactly 400 cells, a transparent outer ring (no non-zero cell with `x` or `y` in 0 or 19), and is not the nearest-neighbour image of the 16 x 16 grid of `ds.glyph.<serial name>` under `(x, y) -> (x * 16 / 20, y * 16 / 20)` (integer division), and its set pixels are not the 16 px mask with every row and column in 4 of 16 duplicated: 0 of the 24 glyphs are such a scaling.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, ds.strip_tool_serial_name, holds(ds.glyph20_cells(N) == 400 and ds.glyph20_outer_ring_clear(N) and ds.glyph20_grid(N) \== ds.nearest_resample(ds.glyph16_grid(N), 20))).
evidence := exhaustive.
```

### REQ-DS-017 — Icon inventory complete

- **Statement:** Every icon key used by any component or toolbar resolves to a row of section 5, and every row is generated from its primitive list.
- **Priority:** must

#### AC-DS-017.1 — Keys resolve

- **Criterion:** A static search of `eidovra-ui` for `ui:icon.` keys finds only keys in section 5, and `icon_texture` returns a non-missing glyph for every key of section 5.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(K, ds.ui_icon_key_in_source, holds(ds.icon_key_in_section_5(K)))
    & all(K, ds.icon_key_section_5, holds(ds.icon_texture(K) \== ds.missing_glyph())).
evidence := [static("static search of eidovra-ui for icon keys"), static("icon_texture of icons.md section 5 keys")].
```

#### AC-DS-017.2 — Strokes and live area

- **Criterion:** For every mask of section 5, the generator of section 1.1 produces the mask (for a `Px20` row, `GM(name)` of the drawn glyph); the mask has zero set pixels outside the live area of section 1; and every orthogonal stroke is 1 px wide (zero pixels violate a run length of 1 measured perpendicular to the stroke). The generator output is compared with the golden set of TEST-DS-023 with zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [each_mask_of_section_5].
do := [generate_mask(section_1_1)].
golden := "TEST-DS-023".
tolerance := exact.
expect := [generated_mask == section_5_mask, pixels_outside_live_area == 0, orthogonal_stroke_run_length_violations == 0].
```

#### AC-DS-017.3 — Every ToolId variant has one icon

- **Criterion:** For each of the 29 serial names of `ToolId` in `editor/pixel/tools/stroke-model.md` section 2 (`pencil`, `eraser`, `spray`, `line`, `curve`, `rectangle`, `filled_rectangle`, `ellipse`, `filled_ellipse`, `contour`, `polygon`, `paint_bucket`, `gradient`, `blur`, `jumble`, `eyedropper`, `hand`, `zoom`, `move`, `rectangular_marquee`, `lasso`, `magic_wand`, `slice`, `tile_draw`, `elliptical_marquee`, `polygonal_lasso`, `text`, `brush`, `select_by_color`), exactly one non-withdrawn row of section 5 of size 16 has that name in its Maps-to column, and for each of the 24 tools of the strip (the names of the 29 but `curve`, `filled_rectangle`, `filled_ellipse`, `contour` and `polygon`, ADR-1650) exactly one non-withdrawn row of size 20 has that name. No non-withdrawn tool row maps to any other name. The name list is the one of `stroke-model.md` section 2.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, ds.tool_serial_name, holds(ds.non_withdrawn_rows_named_px(N, 16) == 1))
    & all(N, ds.strip_tool_serial_name, holds(ds.non_withdrawn_rows_named_px(N, 20) == 1))
    & all(R, ds.tool_icon_row, holds(ds.row_withdrawn(R) or ds.is_serial_tool_name(ds.maps_to(R)))).
evidence := [exhaustive, exhaustive, exhaustive].
```

### REQ-DS-018 — Icons carry status with text

- **Statement:** Status glyphs have fixed shapes and always appear with text.
- **Priority:** must

#### AC-DS-018.1 — Status shapes

- **Criterion:** The four 16 px status masks and four 12 px status masks are the generator output of their section 5 rows, and the golden comparison of TEST-DS-023 finds zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [status_masks_16px_section_5, status_masks_12px_section_5].
do := [generate_status_masks].
golden := "TEST-DS-023".
tolerance := exact.
expect := [generated_status_masks == section_5_rows_output, differing_pixels == 0].
```

## 9. Invariants

### INV-DS-004 — Masks are binary

- **Statement:** Every icon mask texel is either fully opaque or fully transparent.
- **Verification:** unit

```formal
statement := all(X, ds.atlas_texel, holds(ds.texel_alpha(X) == 0 or ds.texel_alpha(X) == 255)).
evidence := universal.
```

## 10. Testing requirements

- TEST-DS-021 verifies AC-DS-016.1, INV-DS-004 (unit over the atlas).
- TEST-DS-022 verifies AC-DS-016.2, AC-DS-016.3 (golden-image at six scale factors).
- TEST-DS-023 verifies AC-DS-017.2, AC-DS-018.1, AC-DS-016.5 (golden-image over all masks). The golden set is the generator output. Its digest file `eidovra-ui/assets/icons/golden/SHA256SUMS` is written when the set is generated, and the test fails when any file differs from its digest.
- TEST-DS-024 verifies AC-DS-017.1, AC-DS-017.3 (static-analysis, and unit: `icon_texture` on every key; the ToolId coverage check).

### TEST-DS-021 — Binary masks

- **Verifies:** AC-DS-016.1, INV-DS-004
- **Method:** unit.

### TEST-DS-022 — Device size at scales

- **Verifies:** AC-DS-016.2, AC-DS-016.3
- **Method:** golden-image at 1.0, 1.25, 1.5, 2.0, 3.0 and 4.0.

### TEST-DS-023 — Stroke and status golden

- **Verifies:** AC-DS-017.2, AC-DS-018.1, AC-DS-016.5
- **Method:** golden-image of every mask against the generator output; for the 20 px rows, the unit check of AC-DS-016.5 on the drawn glyphs.

### TEST-DS-024 — Inventory resolves

- **Verifies:** AC-DS-017.1, AC-DS-017.3
- **Method:** static-analysis plus unit over `icon_texture`; the unit test also checks the ToolId coverage of AC-DS-017.3.

## 11. Edge cases

- At scale 1.5 the icon is drawn at `k = 2` device pixels per mask pixel (32 device pixels, 21.3 pt).
  At 1.25 it is drawn at `k = 1` (16 device pixels, 12.8 pt). Both are the stated rule of section 3.1.
- Icons are never resampled in software and never drawn with a linear filter.
- A mask is never drawn at a non-integer device size.

## 12. Resource constraints

Atlas: 1x masks only, one 20 x 20 cell per 20 px key, one 16 x 16 cell per 16 px key and one 12 x 12 cell per 12 px key, RGBA8.
At most 2048 x 2048 texels. The atlas is smaller than 1 MiB for the inventory of section 5.

## 13. Platform considerations

Identical masks on native and browser. Every backend samples the same texture.

## 14. Security considerations

Icon masks are compile-time data. No icon is loaded from a file at runtime.
