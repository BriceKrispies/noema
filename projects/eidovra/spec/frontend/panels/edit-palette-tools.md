# Palette tools, compliance and colour cycling panels

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2110 to REQ-UI-2112. The domain data and commands are EDIT's and RAS's (`raster/palette-tools.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Palette tools (`ui:panel.palette_tools`)

Generates ramps, harmonises colours to a scheme, analyses the palette and optimises it. Every tool shows a preview from its query before its command is sent, and the preview equals the result. The panel never changes a palette itself.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.palette_tools` | Palette tools | left | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Palette tools -------------------------------------------------------------+ 24
| [Ramp] [Harmonise] [Analyse] [Optimise]                                      | 24
+------------------------------------------------------------------------------+
| Ramp from index 5   Steps [ 5 ]  Hue shift [ 12 ]  Sat [ 0 ]  Light [ 8 ]      | 24
| Place: After base v                                                          | 24
| Preview:  [#][#][#][#][#]  (24x24 swatches)                                   | 32
|                                            [Generate]                         | 28
+------------------------------------------------------------------------------+
```

The tab row and rows are 24 px; preview swatches are 24 by 24 px with a 2 px gap; the analysis tab shows a list (`ROW_H` 20 px) of near duplicates, unused entries, and the contrast and hue-spread figures. Colour values are shown as hex and OKLab figures as integers (Q12 display divided by 4096 with 2 decimals, display only).

**Text table: ui:panel.palette_tools.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_palette(Target)` | `"Open a sprite or a palette to use the palette tools."` | `-` | `REQ-UI-2110` |
| 2 | `loading(Plan)` | `"Loading"` | `-` | `REQ-UI-2110` |
| 3 | `error(Plan, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2110` |
| 4 | `no_base_entry(Sel)` | `"Choose a base entry to generate a ramp from."` | `-` | `REQ-UI-2110` |
| 5 | `ramp_over_limit(Ramp)` | `"The ramp does not fit the palette limit."` | `-` | `REQ-UI-2110` |
| 6 | `no_anchor(Sel)` | `"Choose an anchor entry to harmonise to."` | `-` | `REQ-UI-2110` |
| 7 | `no_duplicate_group(Sel)` | `"Select a near-duplicate group to merge."` | `-` | `REQ-UI-2110` |
| 8 | `plan_infeasible(Plan)` | `"This optimisation is not feasible for this palette."` | `-` | `REQ-UI-2110` |
| 9 | `plan_error_over(Plan, Max)` | `"This would change colours by more than {max}"` | `-` | `REQ-UI-2110` |
| 10 | `true` | `"{count} {count, plural, one {entry} other {entries}} affected"` | `count (en-1)` | `REQ-UI-2110` |

Six states: ready (row 10), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (rows 4 to 8), and the panel-specific states (row 9).

### Data source

- `qry:palette.ramp_preview`, `qry:palette.harmonize_preview`, `qry:palette.analyze`, `qry:palette.optimize_plan` for the previews of the four tabs.
- `qry:palette.get` for the entries and `qry:palette.usage` for pixel counts.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Ramp tab: Generate | `cmd:palette.ramp_generate` `{ base, spec, placement }` | A base entry is chosen; the ramp fits the palette limit |
| Harmonise tab: Apply | `cmd:palette.harmonize` `{ scheme, anchor, entries, strength, protect }` | An anchor is chosen |
| Analyse tab | Reads `qry:palette.analyze`; sends no command | Always |
| Analyse tab: Merge selected near duplicates | `cmd:palette.optimize` with `near_threshold` and `protect` | A near-duplicate group is selected |
| Optimise tab: Apply | `cmd:palette.optimize` `{ max_colours, near_threshold, remove_unused, protect, max_error_accepted }` | The plan is feasible |
| Parameter fields | Local; each change refreshes the preview query and sends no command | Always |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active palette target and the selected palette entries through `qry:selection.get` (kind `PaletteEntry`); the panel writes no selection.

### States

| State | Text |
|---|---|
| No palette | row 1 of the text table |
| Infeasible | Apply disabled with the reason of `err:palette.optimize_infeasible` |
| Palette locked | All Apply buttons disabled with the reason of `err:palette.locked` |
| Over the limit | Generate disabled with the reason of `err:palette.size_limit` |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Ramp from this entry | Opens the Ramp tab with the entry as base | An entry is selected |
| Use as harmony anchor | Opens the Harmonise tab with the entry as anchor | An entry is selected |
| Protect this entry | Local list of protected entries | An entry is selected |

### Keyboard

Keymap context: `Panel:palette_tools`, `Panel:palette_compliance`, `Panel:palette_cycling` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Ctrl+Tab | Next tab (browser profile: Alt+Right) |
| Enter | Apply the focused tab |
| Escape | Reset the parameter field being edited |

### Accessibility

The tabs are a `tablist`; each preview swatch has the accessible name "Colour {hex}"; the preview text sentence is a live region announced once after the parameters stop changing for 300 ms. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2110 — Preview equals result
- **Statement:** The command each tool sends produces exactly the colours of the preview shown just before, and a parameter change sends no command.
- **Priority:** must

#### AC-UI-2110.1 — Ramp
- **Criterion:** With base index 5 and 5 steps shown in the preview as 5 colours, Generate sends one `cmd:palette.ramp_generate`; the 5 palette entries it adds equal the 5 preview colours; changing a parameter 10 times sends 0 commands.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("indexed-32"), panel("ui:panel.palette_tools")].
do := [choose_base(5), set("Steps", 5), change_params(10), read_preview(), click("Generate")].
expect := [commands_sent == ["cmd:palette.ramp_generate"], added_colours_equal_preview == true, commands_before_generate == 0].
```


## Palette compliance (`ui:panel.palette_compliance`)

Stores the sprite's palette rules (maximum colours, allowed colours, ramp and contrast rules) and lists every violation with its location. The check is a query; it never edits pixels.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.palette_compliance` | Palette compliance | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Palette compliance ----------------------------------------- [Check] -----+ 24
| Rules: max 16 colours, locked palette, min contrast 3.0                       | 20
|   [Edit rules...]                                                             | 28
+-------------------------------------------------------------------------------+
| Status: 3 violations                                                          | 20
| TooManyColours   palette         17 > 16                                       | 20
| OffPalette       Layer 2 F1      (12, 9)                                       | 20
| LowContrast      indices 3, 4    2.6 < 3.0                                     | 20
+-------------------------------------------------------------------------------+
```

Rows are `ROW_H` 20 px; violation rows are virtualised above 200 rows with `OVERSCAN_ROWS` 8 (`common.md` §9.2). The status line shows the word "compliant" or the count, never colour alone.

**Text table: ui:panel.palette_compliance.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Sprite)` | `"Open a sprite to check its palette."` | `-` | `REQ-UI-2111` |
| 2 | `no_policy(Sprite)` | `"No palette rules. Use Edit rules."` | `-` | `REQ-UI-2111` |
| 3 | `loading(Report)` | `"Loading"` | `-` | `REQ-UI-2111` |
| 4 | `error(Report, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2111` |
| 5 | `invalid_rules(Rules)` | `"Fix the rules before saving."` | `-` | `REQ-UI-2111` |
| 6 | `no_location(Violation)` | `"This violation has no location to go to."` | `-` | `REQ-UI-2111` |
| 7 | `compliant(Report)` | `"Compliant"` | `-` | `REQ-UI-2111` |
| 8 | `true` | `"{count} {count, plural, one {violation} other {violations}}"` | `count (en-1)` | `REQ-UI-2111` |

Six states: ready (rows 7 to 8), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 6), and the panel-specific states (no rows: the file shows no panel-specific message).

### Data source

- `qry:palette.compliance` for the violation list (keyed by the document epoch).
- `qry:sprite.info` for the stored rules (the field is requested in row 11).

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Edit rules form: Save | `cmd:palette.policy_set` `{ rules: Some }` | The rules are valid |
| Remove rules | `cmd:palette.policy_set` `{ rules: None }` | Rules exist |
| Check | Runs `qry:palette.compliance`; sends no command | Always |
| Violation row click | Sets the canvas focus to the location through `cmd:viewport.pan` | A location exists |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Clicking a violation focuses its location only; the panel writes no selection.

### States

| State | Text |
|---|---|
| No rules | row 2 of the text table |
| Compliant | row 7 of the text table |
| Invalid rules | The refusal line of `err:palette.invalid_rules` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Go to location | `cmd:viewport.pan` | The row has a location |
| Copy report | Local action | Always |

### Keyboard

Keymap context: `Panel:palette_tools`, `Panel:palette_compliance`, `Panel:palette_cycling` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between violations |
| Enter | Go to the location |
| F5 | Check |

### Accessibility

The violation list is a `list` named "Violations"; the status line is a live region announced after each check. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2111 — Check is read-only and rules are one command
- **Statement:** Check sends no command and changes no pixel; Save sends one `cmd:palette.policy_set`.
- **Priority:** must

#### AC-UI-2111.1 — Check and save
- **Criterion:** Pressing Check 3 times sends 0 commands and leaves the document hash unchanged; Save of valid rules sends one `cmd:palette.policy_set`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("indexed-17-colours"), panel("ui:panel.palette_compliance")].
do := [click("Check"), click("Check"), click("Check"), set_rules("max 16"), click("Save")].
expect := [commands_sent == ["cmd:palette.policy_set"], document_hash_unchanged_by_check == true].
```


## Colour cycling (`ui:panel.palette_cycling`)

Lists the cycle ranges of an indexed sprite, edits them, previews the cycling live and bakes a cycle into frames. The live preview is a view effect: it calls `qry:palette.cycle_frame` and changes no document data.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.palette_cycling` | Colour cycling | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Colour cycling -------------------------------- [+ range] [Bake...] -----+ 24
| [on] Water   idx 8..11   Forward  rate 4.0/s   phase 0                    | 24
| [on] Fire    idx 12..15  Pingpong rate 8.0/s   phase 0                    | 24
+-----------------------------------------------------------------------------+
| Preview: [Play] [Pause]  time 00:02.4                                       | 24
| Range  First [ 8 ] Last [ 11 ] Direction: Forward v  Rate [ 4000 ] mHz      | 24
+-----------------------------------------------------------------------------+
```

Rows are `PROP_ROW_H` 24 px; the rate field is in millihertz so the stored value is shown; the display column shows hertz with one decimal for reading only. Range index chips use 16 by 16 swatches of the palette colours.

**Text table: ui:panel.palette_cycling.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Doc)` | `"Open a sprite to use colour cycling."` | `-` | `REQ-UI-2112` |
| 2 | `not_indexed(Sprite)` | `"Colour cycling needs an indexed sprite."` | `-` | `REQ-UI-2112` |
| 3 | `no_cycles(Sprite)` | `"No cycle ranges. Use + range."` | `-` | `REQ-UI-2112` |
| 4 | `loading(Ranges)` | `"Loading"` | `-` | `REQ-UI-2112` |
| 5 | `error(Ranges, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2112` |
| 6 | `no_range_focused(Range)` | `"Focus a range to edit or remove it."` | `-` | `REQ-UI-2112` |
| 7 | `no_enabled_range(Sprite)` | `"Enable a range to bake or preview it."` | `-` | `REQ-UI-2112` |
| 8 | `true` | `"{count} {count, plural, one {range} other {ranges}}"` | `count (en-1)` | `REQ-UI-2112` |

Six states: ready (row 8), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (rows 6 to 7), and the panel-specific states (no rows: the file shows no panel-specific message).

### Data source

- `qry:sprite.info` for the cycle ranges of the sprite (the field is requested in row 11).
- `qry:palette.cycle_frame` for the live preview at the preview time.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + range | `cmd:palette.cycle_add` `{ first, last, direction, rate_mhz, name }` | The sprite is indexed |
| Range fields | `cmd:palette.cycle_set` with the field | A range is focused |
| On/off toggle | `cmd:palette.cycle_set` `{ enabled }` | A range exists |
| Remove | `cmd:palette.cycle_remove` `{ cycle }` | A range is focused |
| Bake | `cmd:palette.cycle_bake` `{ source_frame, frames, frame_duration_ms }` after the inline parameters | At least one enabled range |
| Play, Pause | Session preview; sends no command | At least one enabled range |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active frame through `qry:selection.get`; the panel writes no selection.

### States

| State | Text |
|---|---|
| Not indexed | row 2 of the text table with all controls disabled |
| No ranges | row 3 of the text table |
| Overlap | The refusal line of `err:palette.cycle_overlap` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Duplicate range | `cmd:palette.cycle_add` with the values of the range | A range is focused |
| Remove | `cmd:palette.cycle_remove` | A range is focused |
| Bake | `cmd:palette.cycle_bake` | At least one enabled range |

### Keyboard

Keymap context: `Panel:palette_tools`, `Panel:palette_compliance`, `Panel:palette_cycling` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Space | Play or pause the preview |
| Delete | Remove the focused range |
| Enter | Send the typed value |

### Accessibility

The range list is a `list` named "Cycle ranges"; play and pause toggle one button named by its state; the preview is silent. With reduced motion on, playback starts paused and steps with the arrow keys. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2112 — Preview is a view effect
- **Statement:** Play, pause and time changes send no command and leave the document hash unchanged; Bake sends one `cmd:palette.cycle_bake`.
- **Priority:** must

#### AC-UI-2112.1 — Preview
- **Criterion:** Playing the preview for 100 frames sends 0 commands and leaves the document hash unchanged; Bake with `AutoLoop` sends one `cmd:palette.cycle_bake`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("indexed-water-cycle"), panel("ui:panel.palette_cycling")].
do := [click("Play"), advance_frames(100), click("Pause"), click("Bake"), choose("AutoLoop"), click("Confirm")].
expect := [commands_sent == ["cmd:palette.cycle_bake"], document_hash_unchanged_by_preview == true].
```


## Tests

### TEST-UI-2110 — Preview equals result
- **Verifies:** AC-UI-2110.1
- **Method:** ui-interaction

### TEST-UI-2111 — Check is read-only and rules are one command
- **Verifies:** AC-UI-2111.1
- **Method:** ui-interaction

### TEST-UI-2112 — Preview is a view effect
- **Verifies:** AC-UI-2112.1
- **Method:** ui-interaction

