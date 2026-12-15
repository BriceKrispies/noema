# Visual reference: pixel-edit workspace, top-left region (owner, 2026-12-13)

`pixel-edit-top-left.png` is the owner's target for the look of this region of the pixel-edit
workspace (WG-6898). It is a look reference, not a content or branding reference: the product
name, document name and sprite art in it are sample content. Eidovra keeps its own name, its full
menu set (classic-editing parity) and every control the spec defines; where the reference omits a
control the spec has (for example the layer lock), the control keeps the reference's visual
language. Everything below is the semantic inventory of the image. Each entry must exist in the
running app's view tree with the role, label, icon and grouping given, and the region must look
like the image.

## 1. Title bar (window chrome)
- App icon at the left, then the app name (Eidovra), then a vertical divider.
- Document indicator: a dot (blue = unsaved changes), the document name, then `•` separators,
  the sprite size (`32 × 32`) and the frame count (`12 frames`), in secondary text.

## 2. Menu bar
- Top-level menus as plain text items, evenly spaced, primary text colour, no boxes.

## 3. Context bar (tool options), grouped with vertical dividers between groups
1. Tool preset: an icon button showing the active tool's icon (brush) joined to a dropdown chevron.
2. `Brush Size` label, then a numeric spinner field (value `1`, up/down arrows inside the field).
3. `Ink` label, then a dropdown showing an icon (drop) and the current ink (`Ink`) with a chevron.
4. Symmetry: a dropdown with a symmetry icon (`<|>`), label `Symmetry X`, chevron; drawn in the
   accent outline when symmetry is on.
5. `Pixel-Perfect`: a checkbox (accent fill with a check mark when on) with its label, in a framed box.
- All controls share one height, rounded corners, a 1-px border, and text that fits on one line.

## 4. Tool strip (left edge, vertical)
- One square icon button per tool, single column, even spacing: brush/pencil, eraser, eyedropper,
  rectangular marquee, rectangle, line, ellipse, paint bucket, text, hand. The active tool has an
  accent fill and accent outline. (Eidovra's full tool set keeps this style.)

## 5. Left dock group: tabs `Palettes` and `Tilesets`; the layer list is the timeline
- The reference shows a layers panel here. The owner moved the layer list into the timeline, as in
  Classic editing (ADR-1648, 2026-12-14): the left dock's first group holds `Palettes` (drop icon) and
  `Tilesets` (grid icon), its second `Brushes`. The look of this section applies to that group: the
  active tab is the panel's surface with an accent bar on its top, 1 pt edges on top and sides, and
  stands 2 pt above the others (ADR-1649 replaced the reference's blue fill and underline); inactive tabs
  are muted; tabs share one baseline.
- The reference's layer elements keep their visual language in the timeline
  (`panels/animation-timeline.md` section 7): New layer, New group (folder with `+`), Duplicate (two
  overlapping squares) and Delete (trash can) are icon buttons of the timeline toolbar, each with a
  tooltip and no text abbreviations; each layer row holds visibility (eye icon), lock, layer mode and
  the name (left-aligned, bold when selected), and the selected row has an accent-tinted fill. Opacity
  and blend mode are drop-downs of the Layer sheet of the properties panel. Layer thumbnails are not
  drawn: a cel is a dot in the timeline's grid.

## 6. Document dock group: tab `Viewport`
- Tab with a monitor icon and the label `Viewport`, active style as above.
- Viewport toolbar: home/fit button (house icon), zoom dropdown (`800%`, chevron), zoom-out button
  (`−`), zoom slider (accent fill to the current value, round thumb), zoom-in button (`+`).
- Canvas area: the sprite drawn at the zoom level with crisp pixels on a two-tone checkerboard
  (transparency), framed inside the darker viewport background.

## 7. Global look
- Dark theme: near-black background, slightly lighter panels, 1-px subtle borders, rounded corners
  on controls and panels, one blue accent for active/selected/on states, white primary text and grey
  secondary text, a clean sans-serif at one size per role, generous even padding, every label on one
  line inside its box, every icon from one consistent line-icon set.
