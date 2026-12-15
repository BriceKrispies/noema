# Tool icon style sheet (WG-6784)

Source rules: spec/frontend/design-system/icons.md section 1. Every icon is a single-colour 1-bit mask on a 16 x 16
grid, tinted by the theme. The family follows one visual language.

## Grid and weight (set-level rules, round 2)
- 16 x 16 cell, live area x and y in 1..14. Glyphs sit in 2..13 (move arrows 1..14; odd-sized grids such as the
  tile grid may span 2..14).
- ONE stroke weight: exactly 1 px, everywhere. No 2 px bars, no thick diagonals, no 2 px frames. Square corners, no
  anti-aliasing.
- Solid rule: an icon may carry solid pixels only where the fill IS the tool's meaning (filled_rectangle,
  filled_ellipse, the liquid in paint_bucket, the rubber end of eraser, the painted tile, the eyedropper bulb, blur's
  core, vertex or end marks of at most 2 x 2). Everything else is an outline. At most one solid mass per icon.
- Optical centre: the bounding box of the glyph is at most 12 x 12 and its centre lies within 0.5 px of (7.5, 7.5)
  (tile grid and move excepted as stated above). Tall or wide glyphs are centred on both axes; marks such as
  drops and sparkles count toward the box.
- Straight edges are horizontal, vertical, 45 degrees, or the fixed 2:1 slope. Curves are single-pixel steps.
- Dither (gradient, blur) uses regular patterns only: solid, 3 of 4, checker, 1 of 4, empty.

## Shared visual language
- Selection tools use dashes (2 px on, 2 px off, symmetric on each edge); lasso adds a rope tail.
- Look-alike pairs are separated by silhouette: ellipse is a wide oval, polygon an irregular pentagon with 2 x 2
  vertex marks; line is a plain stroke, curve an S curve; pencil is a hollow tapered body with a ferrule, eyedropper a
  thin tube with a solid bulb.
- Diagonal tools run bottom-left to top-right, tip at the bottom-left.
- Dotted things are distinct: blur is a radial dither disc, jumble is a pair of crossing shuffle arrows, spray is a
  can with a dot cone, marquee and lasso are dash loops.

## Metaphor per tool (ToolId)
| Tool | Metaphor |
|---|---|
| pencil | thick diagonal pencil with a pointed tip |
| eraser | slanted block, solid rubber end, ground line |
| spray | can with nozzle and scattered dots |
| line | plain 45 degree stroke |
| curve | S curve, no handles |
| rectangle / filled_rectangle | outline / solid box |
| ellipse / filled_ellipse | outline / solid oval |
| contour | wobbly freehand loop with a 2 x 2 start mark |
| polygon | irregular pentagon, 2 x 2 vertex marks |
| paint_bucket | tilted bucket, solid liquid, drop |
| gradient | box whose fill goes from empty through dither to solid |
| blur | solid core fading to sparse dots (radial dither disc) |
| jumble | two crossing shuffle arrows |
| eyedropper | pipette with a solid bulb, point at the bottom-left |
| hand | four fingers, palm and thumb |
| zoom | magnifier ring with a plus, handle at the bottom-right |
| move | four-way arrows |
| rectangular_marquee | dashed rectangle |
| lasso | dashed loop with a tail |
| magic_wand | diagonal wand with sparkles |
| slice | crop marks with a cut stroke |
| tile_draw | 3 x 3 tile grid with one tile filled |
| elliptical_marquee | dashed oval (slot reserved: ADR-1181, `ui:icon.tool.select_ellipse`, 16 px, script `icons/elliptical_marquee.script` not yet drawn) |
| polygonal_lasso | dashed polygon with 2 x 2 vertex marks (slot reserved: `ui:icon.tool.select_polygon`, 16 px, script `icons/polygonal_lasso.script` not yet drawn) |
| text | a capital letter on a baseline (slot reserved: `ui:icon.tool.text`, 16 px, script `icons/text.script` not yet drawn) |
| brush (ADR-1552) | diagonal paintbrush, wooden handle, metal ferrule, flared pink bristles, a blue paint stroke under the tip |
| select_by_color (ADR-1552) | wooden painter's palette with a thumb hole and blue and pink paint dabs |

The three last rows are names and slots only; the metaphors are suggestions for the author and no artwork exists. The icon set will have 29 icons, one per `ToolId`, when they are drawn (`brush` and `select_by_color` are drawn, ADR-1552).

## Scripts
`icons/<tool>.script` uses draw_icon.py's format (pencil, line, rect, fill only). The tool name is the ToolId serial
name. The eraser is drawn as pixels from other tools: the icon shows an eraser, it does not need the Eraser tool.

## Colour set (round C1: artist's workshop theme)

Every icon is a studio object, lit from the top left, drawn with one outline colour around the whole object. Colours
are six palette slots (index 0 is transparent); the real colours come from theme tokens (WG-6830), the RGB below is
the dark-theme set the icons are drawn with and checked against.

| Slot | Name | RGB | Use |
|---|---|---|---|
| 0 | transparent | none (alpha 0) | background |
| 1 | outline | #0F1115 | the 1 px outline around every object |
| 2 | metal | #9AA5B1 | steel, glass, ferrule, blade, ring |
| 3 | wood | #B9824A | handles, pencil body, knife handle, T-square |
| 4 | paint | #3C8DDE | paint, liquid, spray mist, brush bristles |
| 5 | accent | #E57B9A | rubber: eraser, dropper bulb, tile stamp pad |
| 6 | highlight | #F4F1E8 | the lit pixels on top-left edges, sparkles |

Rules:
- Light comes from the top left. Highlight pixels (slot 6) sit on the top-left edges of an object, one pixel wide, never
  inside a flat area.
- One outline colour (slot 1) surrounds every object; the 1 px stroke rule of the mono set applies to the outline.
  Where two parts of one object meet, no outline is drawn between them (the lit and shaded fills meet directly).
- Fills are flat: one slot per material, no mixing, no dither except gradient and blur.
- The live area, centring and look-alike rules of the mono set still hold. Solid masses are now allowed where the
  material is solid, because the outline and the material colour carry the shape.
- Dark theme: the outline is darker than the #22252A panel, so the object reads by its fills; a light theme remaps the
  six slots through tokens and keeps the same indices.

Object per tool (workshop theme): pencil: wooden pencil with a pink rubber end and a metal ferrule; eraser: pink rubber
block with a paper sleeve; spray: can of spray paint with a blue mist; line: wooden ruler or T-square edge with a
drawn stroke; curve: wooden French curve; rectangle and filled_rectangle: picture frame (outline) and a painted board
(filled); ellipse and filled_ellipse: embroidery hoop (outline) and a painted oval palette (filled); contour: a loop of
chalk line with a wooden pencil; polygon: cut paper shape with pins at the corners; paint_bucket: steel pail spilling
blue paint; gradient: board primed from blue to bare in dither steps; blur: soft round brush or smudge stick; jumble:
shuffling tiles; eyedropper: glass pipette with a pink rubber bulb; hand: open hand; zoom: magnifying glass with a
wooden handle and a metal rim; move: four-way arrow cross cut from steel; rectangular_marquee: dashed masking tape
rectangle; lasso: rope lasso with a knot; magic_wand: wooden wand with a blue spark; slice: wooden-handled knife with
a steel blade; tile_draw: wooden stamp with a pink pad over a tile.

Status of the harness (round C1): `draw_icon.py` can only draw in the session default colour (black). Eidovra has
`cmd:color.set_foreground` but no surface that submits it in the built app: `ws.pixel_edit.click` handles only the tool
strip (ids 100 to 122) and the pencil option chips (200 to 203), `app.click` handles the modal forms and the layer
button, and no event carries a colour. Colour icons cannot be drawn through Eidovra until a colour surface exists
(a colour-bar swatch or hex field route, or a host script verb that submits the command).

## The 20 x 20 tool-strip set (WG-7058, ADR-1650)

The 24 icons of the tool strip are redrawn on a 20 x 20 grid (`icons-colour-20/<serial name>.script`, first line `size 20 20`), 25 percent larger than the
16 x 16 set. They are new drawings, never the 16 px art scaled. The 16 px set above stays for every other place.

- Live area x and y in 1..18 (the outer ring is transparent); art box at most 16 x 16, centred within half a pixel of (9.5, 9.5); the move cross may span 1..18.
- The same six workshop slots, one 1 px outline colour around the whole object, light from the top left, flat fills, highlights one pixel wide on top-left
  edges, dither only in gradient and blur. Parts of one object meet without an outline; two objects that cross keep their own outline (jumble).
- Because the grid is larger, a tool may carry one more detail than at 16 px (a second tooth of the hand, the ferrule band of the brush), but keeps the same subject and silhouette.
- `glyph_table.py write --drawn DIR --drawn20 DIR20` turns the drawn `icon.png` of each into `ds.glyph20.<serial name>` of `icons.md` section 7.5.
