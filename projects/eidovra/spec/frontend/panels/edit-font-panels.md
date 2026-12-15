# Bitmap font editor panels

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2117 to REQ-UI-2120. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/pt-fonts.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Font editor panel set

The four panels are shown together as the font editor: Bitmap fonts at the left, the glyph editor in the centre, metrics and kerning at the right. The set is opened by `cmd:panel.open` for each panel; a workspace preset that stores this tree is requested from the shell (request row 17), with the tree `H[a=280, b=*]( ui:panel.font_library, H[a=*, b=300]( ui:panel.font_glyph_editor, V[a=*, b=*]( ui:panel.font_metrics, ui:panel.font_kerning )))`.

**Rectangles (points; x, y, width, height) of the set inside the work area 1880 by 1000 at (40, 56).**

| Region | 1920 by 1080 | 1366 by 768 |
|---|---|---|
| Bitmap fonts | 40, 56, 280, 1000 | 40, 56, 280, 688 |
| Glyph editor | 325, 56, 1290, 1000 | 325, 56, 736, 688 |
| Font metrics | 1620, 56, 300, 497 | 1066, 56, 300, 341 |
| Kerning | 1620, 558, 300, 498 | 1066, 402, 300, 342 |

Arithmetic (splitters are 5 points wide): the left split gives the Bitmap fonts panel `a` = 280 at x 40 and leaves x 325 to 1920 (1595 wide; 1041 wide at 1366 because the work area is 1326 wide, `types.md` section 9.1a). The right split gives the group `b` = 300 at x 1620 (1066), and the glyph editor the rest: 1620 - 5 - 325 = 1290 (1066 - 5 - 325 = 736). The right group splits vertically into two parts of (1000 - 5) / 2 = 497.5 (688: (688 - 5) / 2 = 341.5); the first part takes the floor and the second the remainder, so the metrics panel is 497 high (341) and the kerning panel starts at 56 + 497 + 5 = 558 (402) and is 498 (342) high. The viewport is not part of this set, so the 480 by 320 floor does not apply; every panel is above `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120. At 1024 by 640 the set collapses by the steps of `workspaces/index.md` section 10: the Bitmap fonts panel becomes a rail and the right group a tab group.

## Bitmap fonts (`ui:panel.font_library`)

Lists the project's bitmap fonts and creates, copies, deletes and imports them (from a glyph sheet or an outline font), and exports the atlas. The other font panels edit the font focused here.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.font_library` | Bitmap fonts | left | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Bitmap fonts ----------------------------- [+ new] [import v] [export...] +24
| Pixel Sans      Mono    96 glyphs   used by 3                              | 20
| Title Caps      Colour  40 glyphs   used by 0                              | 20
+----------------------------------------------------------------------------+
| Preview text: [ The quick brown fox ]  Scale [ 2 ]                         | 24
| [ rendered preview, nearest-neighbour, 1:1 pixels ]                        | 48
+----------------------------------------------------------------------------+
```

List rows `ROW_H` 20 px. The preview is the output of `qry:font.render` at the chosen integer scale, drawn with nearest-neighbour. The export dialog is inline (below the list): atlas side, padding, spacing, power of two, scale and descriptor format.

**Text table: ui:panel.font_library.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_fonts(Project)` | `"No bitmap fonts. Use + new or Import."` | `-` | `REQ-UI-2117` |
| 2 | `true` | `"{count} {count, plural, one {font} other {fonts}}"` | `count (en-1)` | `REQ-UI-2117` |

### Data source

- `qry:font.list` for the rows.
- `qry:font.render` and `qry:font.measure` for the preview.
- `qry:font.atlas` for the export preview (page count and size).

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + new (kind and metrics inline) | `cmd:font.create` `{ name, kind, metrics, from }` | Below the font limit |
| Import > Glyph sheet | `cmd:font.import_sheet` `{ document, sprite, layer, frame, cell_w, cell_h, first, baseline_row, skip_empty, kind }` | A sprite is active |
| Import > Outline font | `cmd:font.from_outline` `{ name, outline, size_px, hinting, charset }` | Always |
| Delete | `cmd:font.delete` `{ font, replace_with }` after the inline replacement choice when the font is in use | A font is focused |
| Copy | `cmd:font.create` `{ from }` | A font is focused |
| Export | Runs `qry:font.atlas` and the host saves the returned files; sends no document command | A font is focused |
| Preview text and scale | Local; refreshes the preview query | Always |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

The focused font is panel-local session state read by the other font panels; no document selection is read or written.

### States

| State | Text |
|---|---|
| No fonts | "No bitmap fonts. Use + new or Import." |
| Font in use | Delete shows the replacement choice and `err:font.in_use` if none is chosen |
| Atlas too large | The refusal line of `err:font.atlas_too_large` inline under the export options |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Rename | `cmd:font.set_metrics` (name) | Always |
| Copy | `cmd:font.create` | Always |
| Export atlas | `qry:font.atlas` then host save | Always |
| Delete | `cmd:font.delete` | Always |

### Keyboard

Keymap context: `Panel:font_library`, `Panel:font_glyph_editor`, `Panel:font_metrics`, `Panel:font_kerning` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between fonts |
| Enter | Open the font in the glyph editor |
| F2 | Rename |
| Delete | Delete the focused font |

### Accessibility

The list is a `listbox` named "Bitmap fonts"; the preview has the text alternative of the preview string. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2117 — Library actions are single commands; export writes no document
- **Statement:** Each library action sends one command of the controls table; Export runs a query and sends no document command.
- **Priority:** must

#### AC-UI-2117.1 — Create and export
- **Criterion:** Creating a font sends one `cmd:font.create`; Export sends 0 document commands and the saved descriptor equals the bytes of `qry:font.atlas`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("one-font"), panel("ui:panel.font_library")].
do := [click("+ new"), fill("name", "Mini"), click("Create"), click("Export"), click("Save")].
expect := [commands_sent == ["cmd:font.create"], document_commands_for_export == 0, saved_descriptor_equals_query == true].
```


## Glyph editor (`ui:panel.font_glyph_editor`)

Edits one glyph pixel by pixel on an enlarged grid with the baseline, ascent, descent and neighbour guides, and sets the glyph's bearings and advance. The grid is painted with the ordinary pencil and eraser behaviour of the pixel tools; a stroke is one history entry.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.font_glyph_editor` | Glyph editor | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Glyph editor: U+0041 'A' ------------------------------------------------+ 24
| Glyphs: [ A ][ B ][ C ] ...  (grid of the charset, 32x32 cells)            | 96
+----------------------------------------------------------------------------+
| [ pixel grid, zoom 16, guides: baseline, ascent, descent, x-height ]        | 256
+----------------------------------------------------------------------------+
| Bearing X [ 0 ]  Bearing Y [ 6 ]  Advance [ 5 ]  [From selection] [Delete]  | 24
| Neighbour preview: [ A | V ]  pen guide on                                   | 24
+----------------------------------------------------------------------------+
```

Glyph cells in the charset grid are 32 by 32 px; the pixel grid draws each glyph pixel as a 16 by 16 px cell (zoom 16, 1 to 32 in integer steps) with a 1 px grid line at zoom 8 and above. Guides are 1 px lines in the `guide` token colour with a text label. The field rows are `PROP_ROW_H` 24 px.

**Text table: ui:panel.font_glyph_editor.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_font(Focus)` | `"Choose a font in the Bitmap fonts panel."` | `-` | `REQ-UI-2118` |
| 2 | `glyph_missing(Font, Scalar)` | `"No glyph for U+{code}. Paint to create it."` | `-` | `REQ-UI-2118` |
| 3 | `true` | `"U+{code} {name}"` | `-` | `REQ-UI-2118` |

### Data source

- `qry:font.get` with the focused scalar range for the glyph, metrics and kerning.
- `qry:font.measure` for the neighbour preview.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Paint, erase on the grid | `cmd:font.glyph_paint` `{ scalar, pixels, trim }` on release (one stroke, one envelope) | A glyph cell is open |
| Bearing X, Bearing Y, Advance | `cmd:font.glyph_set` `{ scalar, glyph }` with the values | A glyph exists |
| From selection | `cmd:font.glyph_from_region` `{ scalar, document, sprite, layer, frame, rect, baseline_row, origin_x, advance }` | A selection exists in an active sprite |
| Delete | `cmd:font.glyph_remove` `{ scalar }` | The glyph exists and is not the fallback |
| Charset cell click | Opens that scalar; sends no command | A font is focused |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active selection rectangle for From selection through `qry:selection.get`; the open glyph is panel-local.

### States

| State | Text |
|---|---|
| No font | "Choose a font in the Bitmap fonts panel." |
| Glyph missing | "No glyph for U+0042. Paint to create it." |
| Fallback glyph | Delete disabled with the reason of `err:font.fallback_in_use` |
| Glyph too large | The refusal line of `err:font.invalid_glyph` inline; the glyph is unchanged |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Clear glyph | `cmd:font.glyph_remove` | Glyph exists |
| Set as fallback | `cmd:font.set_metrics` (fallback) | Glyph exists |
| Copy from selection | `cmd:font.glyph_from_region` | A selection exists |

### Keyboard

Keymap context: `Panel:font_library`, `Panel:font_glyph_editor`, `Panel:font_metrics`, `Panel:font_kerning` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Arrow keys | Move the grid cursor |
| Space | Paint the cell under the cursor (X erases) |
| Mod+Left, Mod+Right | Previous and next glyph |
| Escape | Cancel a stroke and send nothing |

### Accessibility

The charset is a `grid`; the pixel grid is a `grid` of cells that announce their position and state (ink or empty); guides are announced as their names in the status line. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2118 — One stroke is one glyph command
- **Statement:** A stroke on the glyph grid sends one `cmd:font.glyph_paint` on release with every pixel of the stroke; Escape sends none.
- **Priority:** must

#### AC-UI-2118.1 — Stroke
- **Criterion:** A stroke over 7 cells sends one `cmd:font.glyph_paint` with 7 pixels on release and none while dragging; after it the glyph's ink pixel count rose by 7; Escape during a stroke leaves the glyph unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("one-font"), glyph_open("A"), panel("ui:panel.font_glyph_editor")].
do := [stroke_cells(7), begin_stroke(), press("Escape")].
expect := [commands_sent == ["cmd:font.glyph_paint"], pixels_in_command == 7, ink_pixels_added == 7, envelopes_during_stroke == 0].
```


## Font metrics (`ui:panel.font_metrics`)

Edits the font's line height, ascent, descent, x-height, cap height, space advance, tracking, fallback glyph and name. Changes never move glyph images; the live preview shows the effect on a sample text.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.font_metrics` | Font metrics | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Font metrics: Pixel Sans ------------------------------------------------+ 24
| Name           [ Pixel Sans ]                                              | 24
| Line height    [ 8 ]    Ascent [ 6 ]    Descent [ 2 ]                       | 24
| x-height [ 4 ]  Cap height [ 6 ]  Space advance [ 3 ]  Tracking [ 0 ]       | 24
| Fallback glyph [ ? ]                                                       | 24
| [ sample text preview, scale 2 ]                                           | 48
+----------------------------------------------------------------------------+
```

Rows are `PROP_ROW_H` 24 px; the preview is 48 px high and uses nearest-neighbour at the chosen integer scale.

**Text table: ui:panel.font_metrics.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_font(Focus)` | `"Choose a font in the Bitmap fonts panel."` | `-` | `REQ-UI-2119` |
| 2 | `true` | `"Metrics of {name}"` | `-` | `REQ-UI-2119` |

### Data source

- `qry:font.get` for the metrics.
- `qry:font.render` for the preview.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| All metric fields, name, fallback | `cmd:font.set_metrics` `{ name, metrics, fallback }`, one envelope on release or Enter | A font is focused |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

No selection is read or written.

### States

| State | Text |
|---|---|
| No font | "Choose a font in the Bitmap fonts panel." |
| Out of range | The refusal line of `err:font.invalid_metrics` inline; the old value stays |
| Name taken | The refusal line of `err:font.name_taken` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Reset field | `cmd:font.set_metrics` with the previous value | The field was edited in this session |

### Keyboard

Keymap context: `Panel:font_library`, `Panel:font_glyph_editor`, `Panel:font_metrics`, `Panel:font_kerning` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Tab | Next field |
| Enter | Send the typed value |
| Escape | Restore the value and send nothing |

### Accessibility

Each field is a `spinbutton` named by its label in pixels. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2119 — Metric edits are single commands
- **Statement:** Each metric edit sends one `cmd:font.set_metrics` with the changed field only; out-of-range values are refused inline and send no change.
- **Priority:** must

#### AC-UI-2119.1 — Edit and refuse
- **Criterion:** Setting Line height to 10 sends one `cmd:font.set_metrics` with only the line height changed; typing 300 sends one command that returns `err:font.invalid_metrics` and leaves the stored value 10.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("one-font"), panel("ui:panel.font_metrics")].
do := [type_in("Line height", "10"), type_in("Line height", "300")].
expect := [commands_sent == ["cmd:font.set_metrics", "cmd:font.set_metrics"], first_changed_fields == ["line_height"], second_error == "font.invalid_metrics", stored_line_height == 10].
```


## Kerning (`ui:panel.font_kerning`)

Lists and edits the kerning pairs of the focused font and previews a pair at scale. Pairs are extra advance in pixels between two glyphs.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.font_kerning` | Kerning | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Kerning: Pixel Sans ------------------------------------ [+ pair] -------+ 24
| Left  Right  Value                                                         | 20
| A     V      -2                                                            | 20
| T     o      -1                                                            | 20
+----------------------------------------------------------------------------+
| Pair preview: [ AV ]  scale [ 4 ]                                          | 48
+----------------------------------------------------------------------------+
```

Rows are `ROW_H` 20 px and virtualised above 200 pairs with `OVERSCAN_ROWS` 8; the value column is a 56 px numeric field; the preview is 48 px high.

**Text table: ui:panel.font_kerning.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_font(Focus)` | `"Choose a font in the Bitmap fonts panel."` | `-` | `REQ-UI-2120` |
| 2 | `no_pairs(Font)` | `"No kerning pairs. Use + pair."` | `-` | `REQ-UI-2120` |
| 3 | `true` | `"{count} {count, plural, one {pair} other {pairs}}"` | `count (en-1)` | `REQ-UI-2120` |

### Data source

- `qry:font.get` for the kerning pairs.
- `qry:font.measure` for the pair preview.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + pair (left, right, value) | `cmd:font.kerning_set` `{ left, right, value }` | Both glyphs exist |
| Value field | `cmd:font.kerning_set` `{ left, right, value }` | A pair is focused |
| Remove pair | `cmd:font.kerning_set` with `value` 0 | A pair is focused |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

No selection is read or written.

### States

| State | Text |
|---|---|
| No font | "Choose a font in the Bitmap fonts panel." |
| No pairs | "No kerning pairs. Use + pair." |
| Pair limit | The refusal line of `err:font.kerning_limit` inline |
| Missing glyph | The refusal line of `err:font.glyph_not_found` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Remove pair | `cmd:font.kerning_set` | A pair is focused |
| Preview pair | Local action | A pair is focused |

### Keyboard

Keymap context: `Panel:font_library`, `Panel:font_glyph_editor`, `Panel:font_metrics`, `Panel:font_kerning` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between pairs |
| Enter | Edit the value |
| Delete | Remove the pair |
| Escape | Cancel |

### Accessibility

The pair list is a `grid` named "Kerning pairs" with columns Left, Right and Value. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2120 — Kerning edits are single commands
- **Statement:** Adding, changing and removing a pair each send one `cmd:font.kerning_set`; removal is value 0.
- **Priority:** must

#### AC-UI-2120.1 — Pair edits
- **Criterion:** Adding pair (A, V) with value -2 sends one `cmd:font.kerning_set`; removing it sends one with value 0; the font's pair count goes 0, 1, 0.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("one-font"), panel("ui:panel.font_kerning")].
do := [add_pair("A", "V", -2), remove_pair("A", "V")].
expect := [commands_sent == ["cmd:font.kerning_set", "cmd:font.kerning_set"], pair_counts == [1, 0]].
```


## Tests

### TEST-UI-2117 — Library actions are single commands; export writes no document
- **Verifies:** AC-UI-2117.1
- **Method:** ui-interaction

### TEST-UI-2118 — One stroke is one glyph command
- **Verifies:** AC-UI-2118.1
- **Method:** ui-interaction

### TEST-UI-2119 — Metric edits are single commands
- **Verifies:** AC-UI-2119.1
- **Method:** ui-interaction

### TEST-UI-2120 — Kerning edits are single commands
- **Verifies:** AC-UI-2120.1
- **Method:** ui-interaction

