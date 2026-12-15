# Palettes

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-385 to REQ-UI-389; the gradient, presets, hex copy and view options of §8 carry REQ-ASE-962 to REQ-ASE-965 (`editor/pixel-editor/parity-gaps/colour-ui.md`). The palette model and its
index rules are RAS's (`raster/palette.md`, ADR-0352); this panel is `ui:panel.palettes`, the surface that
palette.md names for add, remove, move, edit, resize, sort and library menu.

## ui:panel.palettes — Palettes

Shows the sprite's palette (1 to 256 entries) as a grid of swatches with indices, the colour editor for the
selected entry, and the palette library. Index-moving commands return an index map that sprite pixels follow
atomically (ADR-0352), so the panel never edits pixels itself. [checks: AC-UI-388.3]

### Layout (px)

```
+-- Palette: fox_sprite (32 colours) ----------------------------- [lib v] [sort v] [size 32] --+ 24
| swatch grid 16 px cells, pitch 18 px, as many columns as the body holds (16 at 1920 wide):      |
| [0][1][2][3][4][5][6][7][8][9][10][11][12][13][14][15]                                          | 18
| [16]...                                                                                         |
| Index 6  #6B4F3A  "bark dark"   [ colour editor: R G B A, hex, OKLab L C h ]                   | 24
| Nearest in palette: index 6 (distance 0.000)                                                    | 20
+-------------------------------------------------------------------------------------------------+
| 32 of 256 entries · index 6 selected · transparent index 0                                       | 20
+-------------------------------------------------------------------------------------------------+
```

- Swatch 16 × 16 px drawn, 2 px gap, grid pitch 18 px; the columns are as many as fit the body between the left margin of 16 px and the right margin of 8 px, and the rows wrap (REQ-UI-385).
  The clickable area of a swatch is the 22 × 22 px hit rectangle of `common.md` §9.1 (the hit rule there resolves overlaps).
- The transparent index is marked with a checker pattern in the swatch.
- The colour editor shows RGB, hex and OKLab values (RAS conversion); edits send `cmd:palette.edit`.
- The nearest-colour line shows the result of `qry:palette.nearest` for the colour in the editor: the index of the
  nearest entry and its OKLab distance (RAS: ties go to the lowest index). It is a readout only; it sends no command.

### Data source

- `qry:palette.get` (entries with names), `qry:palette.usage` (per index usage count for the footer and
  tooltip), `qry:palette.nearest` for the nearest-colour readout of the colour editor.
- `qry:palette.export` only for the export action, not for display.

### Controls

Every palette command takes `target: PaletteTarget` (RAS): the sprite's palette is `PaletteTarget::Sprite`, and the
panel never sends a library palette to a sprite command. Index-moving commands take the index map of their result. [checks: AC-UI-2434.1, AC-UI-2434.2, AC-UI-2434.3, AC-UI-2434.4]

| Control | Command and payload |
|---|---|
| Colour editor fields | `cmd:palette.edit` `{ target, index, rgba: Some(c), name: None }` for a colour change; `name: Some(Some(n))` for a name change. Moves no index (ADR-0352) |
| `add` | `cmd:palette.add` `{ target, at: None, rgba, name: None }` (appends; `at: Some(i)` when the add is inserted from a swatch's context menu) |
| Remove (Delete on a swatch) | `cmd:palette.remove` `{ target, index, remap_to: None }`. Refused with `err:palette.entry_in_use` (details: `index`, `count`) when the usage count is above zero. The refusal opens the remove dialog of § Remove dialog; the remap choice then sends `remap_to: Some(r)` |
| Drag swatch handle | `cmd:palette.move` `{ target, from, to }` (the index map is applied to sprite pixels in the same transaction) [route: P3] |
| Size field (1 to 256) | `cmd:palette.resize` `{ target, new_len }` |
| Sort menu | `cmd:palette.sort` `{ target, key: PaletteSortKey }` (hue, lightness, usage) |
| Library menu | `cmd:palette.library_create`, `cmd:palette.import` (RAS) |
| Paste hex | local parse (§ Paste hex), then `cmd:palette.edit` with `rgba` |
| Gradient (`ui:control.palettes.gradient`) | `cmd:palette.gradient` `{ target, from, to, space }` (§ 8) |
| Presets (`ui:control.palettes.presets`) | `cmd:palette.apply_library` `{ target, source }`; the list is `qry:palette.library`; pin is `cmd:prefs.set` (§ 8) |
| View options (`ui:control.palettes.view_options`) | `cmd:prefs.set` for `general.palette_swatch_size` and `general.palette_separation_px` (§ 8) |
[checks: AC-UI-386.2, AC-UI-387.3, AC-UI-388.2]

#### Remove dialog (DEF-UI-R1-343)

Shown when the usage count of the index is above zero. It states "Index 6 is used by 14 pixels in 3 cels." (the
counts from `qry:palette.usage`) and has the following controls: [checks: AC-UI-387.4]

- Remap target: a drop-down of the other indices of the palette, default "none". The default is `None`.
- Cancel: sends nothing.
- Remove: with "none", the panel sends `remap_to: None` and shows the refusal line `palette.entry_in_use — index 6 is
  used by 14 pixels; choose a remap target`; with a target `r`, it sends `remap_to: Some(r)` and the
  remove's `PaletteIndexMap` is applied to the pixels with the command's transaction.

[checks: AC-UI-387.5, AC-UI-387.6]

Index-moving commands are never sent without the index map; the panel displays the map's effect (count of
pixels remapped) in the confirmation when a remove or sort affects used indices. [checks: AC-UI-2434.5]

#### Paste hex (DEF-UI-R1-344)

```noema panel.hex
def panel.hex_digit :: int -> int.
panel.hex_digit(B) := ( B >= 48 and B =< 57 -> B - 48 ; B >= 65 and B =< 70 -> B - 55 ; B >= 97 and B =< 102 -> B - 87 ; 0 - 1 ).

def panel.hex_pair :: str -> int -> int.
panel.hex_pair(S, I) :=
    Hi is panel.hex_digit(str.byte_at(S, I)),
    Lo is panel.hex_digit(str.byte_at(S, I + 1)),
    ( Hi < 0 or Lo < 0 -> 0 - 1 ; Hi * 16 + Lo ).

def panel.hex_parse :: str -> option(rgba8).
panel.hex_parse(Text) :=
    O is ( str.byte_len(Text) > 0 and str.byte_at(Text, 0) == 35 -> 1 ; 0 ),
    N is str.byte_len(Text) - O,
    ( (\+ (N == 6 or N == 8)) -> None()
    ; ( R is panel.hex_pair(Text, O),
        G is panel.hex_pair(Text, O + 2),
        B is panel.hex_pair(Text, O + 4),
        A is ( N == 8 -> panel.hex_pair(Text, O + 6) ; 255 ),
        ( R < 0 or G < 0 or B < 0 or A < 0 -> None() ; Some(Rgba8(R, G, B, A)) ) ) ).

def panel.hex_digit_text :: int -> str.
panel.hex_digit_text(D) := str.slice("0123456789ABCDEF", D, 1).

def panel.hex_byte :: int -> str.
panel.hex_byte(V) := str.concat(panel.hex_digit_text(V / 16), panel.hex_digit_text(V rem 16)).

def panel.hex_text :: rgba8 -> str.
panel.hex_text(C) :=
    str.concat(str.concat(str.concat(str.concat("#", panel.hex_byte(r(C))), panel.hex_byte(g(C))), panel.hex_byte(b(C))),
               ( a(C) == 255 -> "" ; panel.hex_byte(a(C)) )).
```


Paste reads the clipboard text through `Effect::Clipboard` (PLAT) and parses it locally, as a pure function of the text:
`#RRGGBB` or `#RRGGBBAA` (case-insensitive, the `#` optional, alpha 255 when absent). Text that does not parse shows
`err:panel.invalid_number` in the editor's hex field and sends nothing. A parsed colour is written by one
`cmd:palette.edit` with `rgba` set. The nearest-colour line is not used by Paste. [checks: PC-C3-18, AC-UI-2435.1, AC-UI-2435.2]

### Selection

- One swatch is selected by click; the selected index is `SelectionTarget::PaletteEntry(u8)` in `selection.items`, shown in [route: P1]
  the footer as "index 6 selected". The colour pickers read the same index through `cmd:color.set_foreground` (ASE).
- Ctrl-click and Shift-click on swatches follow `common.md` §5 rule 2. [route: P2]
[checks: PC-C3-19, AC-UI-2436.1]

### Interaction routes

Every interaction stated above is tied to its node and route, or to the task that tracks it (`tools/interactions.py`, WG-6947):

| Row | Interaction | Ids | Handler | Status |
|---|---|---|---|---|
| P1 | swatch click selects the entry and makes it the foreground colour | `21000 + (I - 3)` | `ws.pixel_edit.swatch_click` | routed |
| P2 | Ctrl-click and Shift-click on swatches | - | - | gap WG-6880 |
| P3 | drag a swatch handle | - | - | gap WG-6880 |

### States

| State | Text |
|---|---|
| No sprite | "No sprite is active." |
| Library palette selected | Editor is read-only with the notice "Library palettes are edited in the library; copy it to the sprite to change its colours." |
| Loading, error | As `common.md` §2, §8 |
[checks: PC-C3-20]

### Context menu

| Entry | Command |
|---|---|
| Edit colour | Focuses the colour editor (view action) |
| Remove | `cmd:palette.remove` as in the Controls table, with the Remove dialog |
| Move to start, end | `cmd:palette.move` with `to: 0` or `to: len − 1` |
| Sort (submenu) | `cmd:palette.sort` with the chosen key |
| Copy hex | Local action `CopyText` of the hex text of the selected entries, one line each in ascending index order (`colour-ui.md` §7, `panel.hex_lines`; `common.md` §6); sends no envelope |
| Paste hex | § Paste hex |
[checks: PC-C3-21, PC-C3-22]

### Keyboard

Arrow keys move the swatch focus in the grid (one cell per press, row wrap). Mod+C copies the hex of the selected entries (the focused entry when none is selected). Enter opens the colour editor;
Escape returns focus to the grid. Delete removes the focused entry under the rule above. [checks: AC-UI-389.2, AC-UI-389.4, AC-UI-389.5, AC-UI-389.6, AC-UI-389.7]

### Accessibility

The grid is a `grid` with `gridcell` swatches named "Index 6, #6B4F3A, bark dark, used 14 pixels". Colour is
never the only identification: the footer shows the index number of the selected entry ("index I selected") for as long as an entry is selected, and with no entry selected the footer shows no index while every swatch still carries its index in its accessible name (ADR-1643 item 18). [checks: AC-UI-2647.3, AC-UI-2647.4]

### Native and browser

Identical. [unchecked: see docs/prose-pilot-unchecked.md]

### REQ-UI-385 — Swatch grid
- **Statement:** The panel shows the entries of `qry:palette.get` in index order in a grid of 16 × 16 px swatches with 2 px gaps (pitch 18 px), with the transparent index marked. The grid has as many columns as fit the body: the last swatch of a row ends at least 8 px inside the right edge of the body, with at least one column (a body at least 40 wide); the rows wrap, so the grid never reaches beyond the panel at any window size or dock width (owner decision, WG-6861).
- **Priority:** must

#### AC-UI-385.1 — Grid geometry
- **Criterion:** For a palette of 32 entries in a body of width B, with C = max(1, floor((B − 22) / 18)) columns, the swatch at index n is at x = 16 + (n mod C) × 18 and y = 24 + floor(n / C) × 18 px, and the right edge of every swatch is at most B − 8, with zero differences, for B = 40 to 400 and so for every window size and dock width; the transparent swatch shows the checker mark.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.palettes"), palette_fixture(entries(32))].
golden := stored_golden_image(criterion("AC-UI-385.1")).
tolerance := exact.
expect := [array.all(swatches, S => swatch_x(S) == 16 + (index(S) rem C) * 18 and swatch_y(S) == 24 + (index(S) / C) * 18 and swatch_x(S) + 16 =< B - 8), transparent_swatch_mark == CheckerMark()].
```

#### AC-UI-385.2 — Swatch hit tie
- **Criterion:** With the swatch centres at x = 16 + n × 18 + 8 (swatch 5 at x = 114, swatch 6 at x = 132, same row), a pointer at x = 123 (9 px from both centres) resolves to index 5 (equal distances, earlier item), and a pointer at x = 124 (10 px from 5, 8 px from 6) resolves to index 6.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(palette_swatch_centre_x(5) == 114 and palette_swatch_centre_x(6) == 132 and palette_hit_index(123) == 5 and palette_hit_index(124) == 6).
evidence := concrete.
```

#### AC-UI-385.3 — The palettes panel is clear (WG-6858, WG-6861)
- **Criterion:** In the palettes panel of a window of 1920 x 1080, 1366 x 768 and 1024 x 640 points, for the start-up sprite (16 colours) with no selected entry and with each of its entries selected in turn, the nodes of the body satisfy the layout rule of `application-shell/view-models.md` section 1 (REQ-UI-112): no two of the title, the size field, the footer line, the swatch click targets and the hex field share an area, every `Button`, `Number` and `Field` is at least `ds.control_slot_h` (24) points wide and high, and every node lies inside the body, so a row of swatches never reaches beyond the panel. The click target of a swatch is a blank `GlyphButton` of the swatch's rectangle, drawn under it; the checker of the transparent index and the selection border are marks on a swatch and are decoration, which the rule does not compare. The rule is the one of AC-UI-112.1, here for each selection.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(view.palette_clear_in(app_state.initial(runtime_startup.desktop), 1920, 1080)
                   and view.palette_clear_in(app_state.initial(runtime_startup.desktop), 1366, 768)
                   and view.palette_clear_in(app_state.initial(runtime_startup.desktop), 1024, 640)).
evidence := concrete.
```

#### AC-UI-385.4 — Swatch hit rectangle is the larger of the swatch and 22 px
- **Criterion:** For each of 300 generated swatch geometries with width `w` and height `h`, the hit rectangle of the swatch has width `max(w, 22)` and height `max(h, 22)` points. Fails when either dimension differs from the larger of the swatch and 22 px.

- **Verification:** property
- **Class:** exact

```formal
statement := all(W, swatch_geometry,
        holds(palette.hit_rect_width(W) == (palette.swatch_width(W) >= 22 -> palette.swatch_width(W) ; 22)
              and palette.hit_rect_height(W) == (palette.swatch_height(W) >= 22 -> palette.swatch_height(W) ; 22))).
evidence := sampled(gen.SwatchGeometry, 300).
```

### REQ-UI-386 — Colour edit moves no index
- **Statement:** A colour edit sends one `cmd:palette.edit` and changes no index of the palette.
- **Priority:** must

#### AC-UI-386.1 — Index stability
- **Criterion:** After 50 colour edits, every entry's index equals its index before the edits, and the envelope kind is `palette.edit` for each.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(), colour_edits(50)].
do := [edit_colour_each(50)].
expect := [entry_indices_after == entry_indices_before, envelope_kinds_all == "palette.edit"].
```

#### AC-UI-386.2 — One colour edit sends one envelope with the colour
- **Criterion:** A colour change of one entry sends exactly one `cmd:palette.edit` whose payload is `{ target, index, rgba: Some(c), name: None }` with the changed colour `c`, and no index moves. Fails when zero or more than one envelope is sent, the payload differs from that shape, or an index moves.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16)), entry(3)].
do := [edit_colour(3, new_colour)].
expect := [envelopes_sent == 1, envelope_is_palette_edit == true, payload_rgba_equals_new_colour == true, payload_name_is_none == true, entry_indices_after == entry_indices_before].
```

### REQ-UI-387 — Remove refused while in use
- **Statement:** Removing an entry whose usage count is above zero is refused with `err:palette.entry_in_use` (RAS) unless a remap target is chosen in the Remove dialog.
- **Priority:** must

#### AC-UI-387.1 — Refusal
- **Criterion:** Removing an index with usage 3 sends `cmd:palette.remove` with `{ target, index, remap_to: None }`, receives `palette.entry_in_use` with details `index` and `count = 3`, shows the line of § Remove dialog, and leaves the palette unchanged, verified by the revision. Clicking Remove in the opened Remove dialog with the remap target "none" sends `cmd:palette.remove` with `remap_to: None` again and shows the same refusal line.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(), index_with_usage(3)].
do := [click("Remove"), click("Remove", in_dialog("ui:panel.palette_remap"))].
expect := [envelope == cmd:palette.remove(remap_to(None())), dialog_envelope == cmd:palette.remove(remap_to(None())), dialog_refusal_line_shown == true, envelope_payload_fields == ["target", "index", "remap_to"], refusal == Err("palette.entry_in_use"), refusal_detail_index == index, refusal_detail_count == 3, refusal_line_shown == true, palette_revision_after == palette_revision_before].
```

#### AC-UI-387.2 — Remap removal
- **Criterion:** Removing index 6 with remap target 2 sends one `cmd:palette.remove` with `remap_to = Some(2)`; the returned map sends 6 to 2 and the sprite pixels with index 6 read 2 afterwards, zero differences over the fixture sprite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_sprite(), palette_index(6)].
do := [choose_remap_target(2), click("Remove")].
expect := [envelopes_sent == 1, envelope == cmd:palette.remove(remap_to(Some(2))), returned_map_of(6) == 2, pixels_read_2_after == pixels_that_held_6_before, differences == 0].
```

#### AC-UI-387.3 — A refused removal opens the Remove dialog
- **Criterion:** When `cmd:palette.remove` for an entry in use is refused with `palette.entry_in_use`, the Remove dialog of the remove section opens, for each entry with a usage count above zero in 100 generated palettes. Fails when the refusal leaves no dialog open or opens a different dialog.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "palettes with an entry whose usage count is above zero")].
do := [click("remove_entry_in_use")].
expect := [palette_entry_in_use_refusal_received == true, remove_dialog_open == true].
```

#### AC-UI-387.4 — Remove dialog states the usage and its controls
- **Criterion:** When Remove is attempted on index 6 with a usage count of 14 pixels in 3 cels, the Remove dialog opens, states that count from `qry:palette.usage` and shows the Remap target drop-down, Cancel and Remove. Fails when no dialog opens, the stated pixel or cel count differs from `qry:palette.usage`, or a listed control is missing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(), index_with_usage(6, 14, 3), dialog("ui:panel.palette_remap")].
do := [click("Remove")].
expect := [remove_dialog_open == true, remove_dialog_pixels == 14, remove_dialog_cels == 3, remove_dialog_controls == ["Remap target", "Cancel", "Remove"]].
```

#### AC-UI-387.5 — Remap target lists the other indices and defaults to none
- **Criterion:** With the Remove dialog open for index 6 of a 16-entry palette, the remap target drop-down lists the other 15 indices, never index 6, and its default is none. Fails when it lists index 6, omits another index, or defaults to an index.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), index_with_usage(6, 14, 3), dialog("ui:panel.palette_remap")].
do := [click("Remove")].
expect := [remap_target_choices == other_indices(6, 16), remap_target_choices_has_source == false, remap_target_default == None()].
```

#### AC-UI-387.6 — Cancel in the Remove dialog sends nothing
- **Criterion:** With the Remove dialog open, Cancel sends no envelope. Fails when Cancel sends any envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(), index_with_usage(6, 14, 3), dialog_open("ui:panel.palette_remap")].
do := [click("Cancel")].
expect := [envelopes_sent == 0].
```

### REQ-UI-388 — Drag move is one transaction
- **Statement:** A drag of a swatch sends one `cmd:palette.move`, and the index map it returns is applied to sprite pixels in the same transaction.
- **Priority:** must

#### AC-UI-388.1 — Pixels follow
- **Criterion:** After moving index 3 to index 10, the pixel buffer of every cel has the old index 3 values at 10, with zero differences over the fixture sprite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_sprite()].
do := [move_swatch(3, 10)].
expect := [cel_pixels_at_10_after == cel_pixels_at_3_before_for_every_cel, differences == 0].
```

#### AC-UI-388.2 — One drag sends one palette move
- **Criterion:** A drag of a swatch from index `from` to index `to` with `to` different from `from` sends exactly one `cmd:palette.move` with payload `{ target, from, to }`, and the index map of its result is applied to the sprite pixels in that same transaction. Fails when zero or more than one move is sent or the index map is applied in another transaction.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_sprite(), fixture_palette(entries(16))].
do := [drag_swatch(3, 10)].
expect := [palette_move_envelopes == 1, move_payload == PaletteMove(target, 3, 10), index_map_applied_in_same_transaction == true].
```

#### AC-UI-388.3 — Index-moving commands keep pixels following the map
- **Criterion:** Each index-moving palette command returns an index map that the sprite pixels follow atomically, and the panel edits no pixel itself, in 100 generated sessions. Fails when a pixel is not remapped by the returned map, the remap is split across transactions, or the panel writes a pixel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with index-moving palette commands")].
do := [run_index_moving_commands()].
expect := [pixels_follow_index_map_atomically == true, panel_pixel_writes == 0].
```

### REQ-UI-389 — Keyboard grid
- **Statement:** Arrow keys move focus one cell and wrap rows; Enter opens the colour editor.
- **Priority:** must

#### AC-UI-389.1 — Wrap
- **Criterion:** From index 15, Right moves to index 16; from index 31 of a 32-entry palette, Right moves to index 0 with zero exceptions over 64 presses.
- **Verification:** ui-interaction
- **Class:** exact
```test
kind := ui_interaction.
given := [palette(entries(32)), focus(0)].
do := [press_right_times(64)].
expect := [focus_sequence == array.tabulate(64, I => (I + 1) rem 32), exceptions == 0].
```

#### AC-UI-389.2 — Left arrow moves one cell and wraps
- **Criterion:** From index 0 of a 32-entry palette with the grid focused, 32 presses of Left move the focus to 31, 30, 29 down to 0, one cell per press, the first press wrapping from 0 to 31. Fails when a press moves the focus other than one index, or the sequence differs from that order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(32)), focus(0)].
do := [press_left_times(32)].
expect := [focus_sequence == array.tabulate(32, I => 31 - I), exceptions == 0].
```

#### AC-UI-389.3 — Up and Down arrows (question)
- **Criterion:** Arrow keys move the swatch focus in the grid, one cell per press with row wrap, so Up and Down follow the same rule. Fails when an Up or Down press moves the focus by other than one cell, or a vertical press does not wrap as the row rule requires.
- **Verification:** ui-interaction
- **Class:** exact
- **Test:** ? The prose says the arrow keys move the focus one cell per press with row wrap (palettes.md section 6, Keyboard), and AC-UI-389.1 and AC-UI-389.2 settle Left and Right. For Up and Down the spec gives no wrap rule and the cell count of a row is the column count C of view.palette_cols, which varies with the body width. Readings: (a) Up and Down move by C indices and do not wrap; (b) Up and Down wrap within the column; (c) Up and Down move by one index like Left and Right. Owner to choose.

#### AC-UI-389.4 — Mod+C copies the selected hex, or the focused entry
- **Criterion:** With entries 2 and 6 selected and entry 9 focused, Mod+C copies the hex text of entries 2 and 6, one line each in ascending index order; with no entry selected, Mod+C copies the hex text of the focused entry 9. Fails when the copied lines differ from those, or an envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), selection(PaletteEntry(6), PaletteEntry(2)), focus(9)].
do := [key("Mod+C"), clear_selection(), key("Mod+C")].
expect := [clipboard_lines_1 == [panel.hex_text(entry(2)), panel.hex_text(entry(6))], clipboard_lines_2 == [panel.hex_text(entry(9))], envelopes_sent == 0].
```

#### AC-UI-389.5 — Enter opens the colour editor for the focused swatch
- **Criterion:** With the grid focused on swatch 6, Enter opens the colour editor for entry 6. Fails when the editor does not open or opens for another entry.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), focus(6)].
do := [key("Enter")].
expect := [colour_editor_open == true, colour_editor_entry == 6].
```

#### AC-UI-389.6 — Escape returns focus from the colour editor to the grid
- **Criterion:** After Enter has opened the colour editor from swatch 6, Escape returns focus to the grid and takes it from the colour editor. Fails when focus stays in the colour editor or goes anywhere other than the grid.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), focus(6)].
do := [key("Enter"), key("Escape")].
expect := [focus_in_grid == true, focus_in_colour_editor == false].
```

#### AC-UI-389.7 — Delete removes the focused entry under the refusal rule
- **Criterion:** Delete on focused unused entry 6 sends one `cmd:palette.remove` with `remap_to: None` and removes the entry, and Delete on focused entry 9 with a usage count of 3 is refused, so entry 9 stays and the Remove dialog opens. Fails when the unused entry is not removed, the used entry is removed without a remap target, or the dialog does not open.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), index_with_usage(9, 3)].
do := [focus(6), key("Delete"), focus(9), key("Delete")].
expect := [envelopes_sent == 2, entry_6_removed == true, entry_9_removed == false, envelope_remap_to_1 == None(), envelope_remap_to_2 == None(), remove_dialog_open == true].
```

### REQ-UI-2434 — Palette commands name their target
- **Statement:** Every palette command takes a `PaletteTarget`, the sprite's palette is `PaletteTarget::Sprite`, a library palette is never sent to a sprite command, and an index-moving command takes the index map of its result and is never sent without it.
- **Priority:** must

#### AC-UI-2434.1 — Target parameter
- **Criterion:** Every command of the palette panel's command table takes a parameter named `target` of type `PaletteTarget`, with zero exceptions. Fails when a palette command has no `target` parameter or a parameter of another type.

```formal
statement := all(C, palette_command,
        holds(command.has_parameter(C, "target", "PaletteTarget"))).
evidence := exhaustive.
```
- **Verification:** unit
- **Class:** exact

#### AC-UI-2434.2 — Sprite palette target
- **Criterion:** For every palette command the panel sends for the sprite palette, the `target` is `PaletteTarget::Sprite`. Fails when such a command carries any other target value.

```formal
statement := all(C, palette_command_for_sprite_palette,
        holds(command.target_of(C) == Sprite())).
evidence := exhaustive.
```
- **Verification:** unit
- **Class:** exact

#### AC-UI-2434.3 — Library palette never reaches a sprite command
- **Criterion:** In 100 generated sessions with a library palette selected, the panel sends no sprite command carrying that palette. Fails when any such command is sent.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with a library palette selected")].
do := [use_palette_panel_in_sequence()].
expect := [sprite_commands_carrying_library_palette == 0].
```

#### AC-UI-2434.4 — Index-moving commands take the index map of their result
- **Criterion:** For every index-moving palette command, the index map parameter is the index map of the command's result. Fails when the parameter differs from the result's index map.

```formal
statement := all(C, index_moving_palette_command,
        holds(command.index_map_parameter(C) == command.index_map_of_result(C))).
evidence := exhaustive.
```
- **Verification:** unit
- **Class:** exact

#### AC-UI-2434.5 — Index-moving commands are never sent without the map
- **Criterion:** For every index-moving palette command about to be sent, the envelope carries the index map, with zero envelopes without it. Fails when an index-moving command is sent with no index map.

```formal
statement := all(C, index_moving_palette_command,
        holds(command.carries_index_map(C) == true)).
evidence := exhaustive.
```
- **Verification:** unit
- **Class:** exact

### REQ-UI-2435 — Paste parses clipboard text locally
- **Statement:** Paste reads the clipboard text through `Effect::Clipboard` and parses it in the panel as a pure function of the text, accepting `#RRGGBB` or `#RRGGBBAA` with the `#` optional, case-insensitive, and alpha 255 when absent.
- **Priority:** must

#### AC-UI-2435.1 — Paste reads through the clipboard effect
- **Criterion:** When Paste is chosen with text on the clipboard, the text is read through `Effect::Clipboard` and the colour is parsed from that text alone, in 100 generated clipboard texts. Fails when the text is read another way or the parse depends on any other state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "clipboard texts"), palette_panel()].
do := [choose_paste()].
expect := [text_read_through_effect_clipboard == true, parse_depends_only_on_text == true].
```

#### AC-UI-2435.2 — Colour text forms
- **Criterion:** For each generated text of the forms `#RRGGBB` and `#RRGGBBAA` in any letter case, with and without the leading `#`, the parsed colour equals the hex value of the text with alpha 255 when the alpha pair is absent. Fails when a valid text parses to another colour or an absent alpha is not 255.

```formal
statement := all(T, hex_colour_text,
        holds(palette.parse_colour(T) == palette.colour_of_hex(T, palette.alpha_or_255(T)))).
evidence := sampled(gen.HexColourText, 1000).
```
- **Verification:** property
- **Class:** exact

#### AC-UI-2435.3 — Text that does not parse shows the error and sends nothing
- **Criterion:** For each of 100 generated clipboard texts that are neither `#RRGGBB` nor `#RRGGBBAA` (with or without the `#`, in any letter case), Paste shows `err:panel.invalid_number` in the colour editor's hex field and sends no envelope. Fails when a text that does not parse shows any other message, or any command is sent.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "clipboard texts that do not parse as #RRGGBB or #RRGGBBAA"), palette_panel()].
do := [choose_paste()].
expect := [hex_field_error == Err("panel.invalid_number"), envelopes_sent == 0].
```

#### AC-UI-2435.4 — Parsed text is written by one palette edit
- **Criterion:** When the clipboard holds `#6B4F3A` and Paste is chosen on entry 6, the panel parses the text locally and sends one `cmd:palette.edit` with `rgba` set to that colour. Fails when the parse is not local, zero or several envelopes are sent, the envelope is not `palette.edit`, or its `rgba` is not set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(entries(16)), entry(6), clipboard_text("#6B4F3A")].
do := [choose_paste()].
expect := [parsed_locally == true, envelopes_sent == 1, envelope_kind == "palette.edit", envelope_rgba_set == true].
```

### REQ-UI-2436 — Swatch selection sets the colour pickers
- **Statement:** The colour pickers read the selected swatch index through `cmd:color.set_foreground`.
- **Priority:** must

#### AC-UI-2436.1 — Pickers read the selected index
- **Criterion:** For each swatch selected in 100 generated sessions, the colour pickers read the same index that the selection carries, through `cmd:color.set_foreground`. Fails when a picker reads another index or reads it without that command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions that select a swatch")].
do := [select_swatch_each()].
expect := [picker_index_equals_selected_index == true, set_foreground_command_used == true].
```

### REQ-UI-2437 — The library list shows library palettes only
- **Statement:** The library list shows only palette files of the library, and never palette files of a user folder.
- **Priority:** must

#### AC-UI-2437.1 — User folder palettes are not listed
- **Criterion:** For 100 generated library lists built with palette files in a user folder, no listed item names a file from a user folder. Fails when any file of a user folder is listed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "library lists with palette files in a user folder")].
do := [build_library_list()].
expect := [listed_user_folder_files == 0].
```

### REQ-UI-2640 — Panel body and states
- **Statement:** The palette panel shows the sprite's palette as a grid with an index per entry, with the colour editor and the palette library; with no active sprite it shows the title `Palettes` and the text "No sprite is active."; a library palette is shown read-only with its notice.
- **Priority:** must

#### AC-UI-2640.1 — Grid, index labels, editor and library shown
- **Criterion:** For a palette of 1 entry and a palette of 256 entries, the panel shows one swatch per entry with its index, the colour editor for the selected entry and the palette library. Fails when the swatch count differs from the entry count, an index is not shown, or the colour editor or the palette library is not shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes")].
do := [show_palette(entries(1)), show_palette(entries(256))].
expect := [swatches_shown == [1, 256], swatch_index_labels_shown == true, colour_editor_shown == true, palette_library_shown == true].
```

#### AC-UI-2640.2 — No sprite shows the title and the notice
- **Criterion:** With no active sprite the palette panel body shows the title "Palettes" in the header row and the text "No sprite is active." and shows no swatch. Fails when the title or the text differs, or any swatch is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), no_active_sprite()].
do := [open_panel("ui:panel.palettes")].
expect := [body_title == "Palettes", body_text == "No sprite is active.", swatches_shown == 0].
```

#### AC-UI-2640.3 — Library palette is read-only with its notice
- **Criterion:** With a library palette selected in the panel, the colour editor is read-only and shows the notice "Library palettes are edited in the library; copy it to the sprite to change its colours.", and a typed hex value sends no envelope. Fails when any colour field accepts an edit, the notice text differs, or an envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), library_palette_selected("Gold")].
do := [type("Hex", "#112233")].
expect := [colour_editor_read_only == true, colour_editor_notice == "Library palettes are edited in the library; copy it to the sprite to change its colours.", envelopes_sent == 0].
```

### REQ-UI-2641 — Name edit and add send one command each
- **Statement:** A name change in the colour editor sends one `cmd:palette.edit` with `name: Some(Some(n))` and moves no index; the add control and the add from a swatch's context menu each send one `cmd:palette.add`, appending at the end or inserting at the swatch.
- **Priority:** must

#### AC-UI-2641.1 — Name change is one edit with no index move
- **Criterion:** A name change of entry 3 in the colour editor sends exactly one `cmd:palette.edit` whose payload is `name: Some(Some(n))`, and no index moves. Fails when zero or more than one envelope is sent, the payload name is not `Some(Some(n))`, or any index changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16)), entry(3)].
do := [rename_entry(3, new_name)].
expect := [envelopes_sent == 1, envelope_kind == "palette.edit", payload_name_is_some_some == true, entry_indices_after == entry_indices_before].
```

#### AC-UI-2641.2 — Add control appends one entry
- **Criterion:** Clicking the add control sends one `cmd:palette.add` with `{ target, at: None, rgba, name: None }`, and the palette grows by one entry appended at the end. Fails when the payload has an `at` other than None, the entry is inserted elsewhere, a field is missing, or the count does not grow by one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16))].
do := [click("add")].
expect := [envelopes_sent == 1, envelope == cmd:palette.add(target(Sprite()), at(None()), name(None())), envelope_rgba_present == true, entry_count_after == 17, last_entry_is_added == true].
```

#### AC-UI-2641.3 — Add from a swatch context menu inserts at that swatch
- **Criterion:** Adding from the context menu of swatch 6 sends one `cmd:palette.add` with `at: Some(6)`. Fails when zero or several envelopes are sent or the `at` value is not `Some(6)`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16))].
do := [choose_context(swatch(6), "add")].
expect := [envelopes_sent == 1, envelope == cmd:palette.add(at(Some(6))), envelope_at_is_swatch == true].
```

### REQ-UI-2642 — Resize and header sort send one command each
- **Statement:** Each size from 1 to 256 entered in the size field sends one `cmd:palette.resize` with `new_len` set to that size, and each key chosen in the header Sort menu sends one `cmd:palette.sort` with that `PaletteSortKey`.
- **Priority:** must

#### AC-UI-2642.1 — Size field sends a resize for each size from 1 to 256
- **Criterion:** Entering each size from 1 to 256 in the size field sends one `cmd:palette.resize` with `{ target, new_len }` carrying that size. Fails when a size sends no envelope, sends a different `new_len`, or sends more than one envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16))].
do := [enter_size_each(1, 256)].
expect := [resize_envelopes == 256, resize_new_len_equals_entered == true, envelope_kind_all == "palette.resize"].
```

#### AC-UI-2642.2 — Header Sort menu sends the chosen key
- **Criterion:** Choosing hue and then lightness from the header Sort menu sends one `cmd:palette.sort` each, with `key` set to `PaletteSortKey::Hue` and `PaletteSortKey::Lightness`. Fails when a choice sends zero or several envelopes or another key.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_palette(entries(16))].
do := [choose("Sort", "hue"), choose("Sort", "lightness")].
expect := [envelopes_sent == 2, envelope_kind_all == "palette.sort", envelope_keys == [Hue(), Lightness()]].
```

#### AC-UI-2642.3 — Sort menu usage key (question)
- **Criterion:** The header Sort menu offers the key usage, so a choice of usage sends one `cmd:palette.sort` with `key` set to that key. Fails when the chosen key is not a `PaletteSortKey` variant or another key is sent.
- **Verification:** integration
- **Class:** exact
- **Test:** ? palettes.md section 6 says the Sort menu takes hue, lightness or usage, but RAS defines `PaletteSortKey` (raster/palette.md, type:PaletteSortKey) as Lightness, Hue and Name, with no usage variant. Readings: (a) RAS adds a Usage variant and this panel uses it; (b) the menu offers Name in place of usage. Owner to choose.

### REQ-UI-2643 — Library menu creates or imports
- **Statement:** Each entry of the Library menu sends its own command: `cmd:palette.library_create` for a new library and `cmd:palette.import` for an import.
- **Priority:** must

#### AC-UI-2643.1 — Library entries send library_create and import
- **Criterion:** Choosing the new-library entry sends one `cmd:palette.library_create` and choosing the import entry sends one `cmd:palette.import`, in that order. Fails when either entry sends zero or several envelopes or the wrong command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(entries(16))].
do := [click("ui:menu.tools.palette_library"), click("ui:menu.file.import_palette")].
expect := [envelopes_sent == 2, envelope_kinds == ["palette.library_create", "palette.import"]].
```

### REQ-UI-2644 — Presets list and apply
- **Statement:** The Presets list shows the project's library palettes with pinned ones first, each with a pin toggle, name and entry count, and a Reload button; a row click sends one `cmd:palette.apply_library` for the sprite palette; the pin toggle sends only a preference; a refusal of apply is shown as the line of the Remove dialog; an empty library shows its text.
- **Priority:** must

#### AC-UI-2644.1 — Presets list order and row content
- **Criterion:** With the library palettes Ash (16 entries), Gold (4) and Earth (8) in query order, with Gold pinned, the Presets drop-down lists Gold, Ash and Earth in that order, each row with a pin toggle, name and entry count, and a Reload button at the foot. Fails when a palette is missing, a pinned palette is listed after an unpinned one, a row lacks its toggle, name or count, or Reload is absent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [library_palettes([palette_named("Ash", 16), palette_named("Gold", 4), palette_named("Earth", 8)]), pinned_presets(["Gold"]), panel("ui:panel.palettes")].
do := [click("Presets")].
expect := [preset_rows_names == ["Gold", "Ash", "Earth"], preset_rows_have_pin_toggle == true, preset_rows_have_name_and_count == true, reload_button_shown == true].
```

#### AC-UI-2644.2 — Row click applies the library palette to the sprite
- **Criterion:** A click on the row Gold sends one `cmd:palette.apply_library` with `{ target, source }`, where `target` is `PaletteTarget::Sprite` and `source` is the clicked library palette. Fails when zero or several envelopes are sent, the target is not the sprite palette, or the source is another palette.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_palettes([palette_named("Ash", 16), palette_named("Gold", 4)]), palette(entries(32)), panel("ui:panel.palettes")].
do := [click("Presets"), click(preset_row("Gold"))].
expect := [envelopes_sent == 1, envelope_kind == "palette.apply_library", envelope_target == Sprite(), envelope_source == "Gold"].
```

#### AC-UI-2644.3 — Pin toggle sends a preference only
- **Criterion:** The pin toggle of the row Ash sends one `cmd:prefs.set` for `general.pinned_palette_presets` and no palette command. Fails when the toggle sends a palette command, sends zero or several preference envelopes, or sets another key.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_palettes([palette_named("Ash", 16), palette_named("Gold", 4)]), panel("ui:panel.palettes")].
do := [click("Presets"), click(pin_toggle("Ash"))].
expect := [envelopes_sent == 1, envelope_kind == "prefs.set", envelope_key == "general.pinned_palette_presets", palette_commands_sent == 0].
```

#### AC-UI-2644.4 — Reload repeats the library query without an envelope
- **Criterion:** The Reload button repeats `qry:palette.library` once and sends no envelope. Fails when Reload sends any envelope or does not repeat the query.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_palettes([palette_named("Ash", 16)]), panel("ui:panel.palettes")].
do := [click("Presets"), click("Reload")].
expect := [library_queries_sent == 2, envelopes_sent == 0].
```

#### AC-UI-2644.5 — Apply refusal is shown on the Remove dialog line
- **Criterion:** When `cmd:palette.apply_library` is refused with `err:palette.entry_in_use`, the refusal is shown as the line of the Remove dialog `ui:panel.palette_remap` and is shown nowhere else. Fails when the refusal is not shown on that dialog line, another code is shown, or the refusal is shown elsewhere.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_palettes([palette_named("Gold", 4)]), palette(entries(32)), apply_library_refusal(Err("palette.entry_in_use")), dialog("ui:panel.palette_remap")].
do := [click("Presets"), click(preset_row("Gold"))].
expect := [refusal_line_in_remove_dialog == true, refusal_code_shown == "palette.entry_in_use", refusal_shown_elsewhere == false].
```

#### AC-UI-2644.6 — Empty library shows its text
- **Criterion:** With no palettes in the library, the Presets list shows the text "No palettes in the library. Save the current palette with the library menu." and no rows. Fails when any row is listed or the text differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [library_palettes([]), panel("ui:panel.palettes")].
do := [click("Presets")].
expect := [list_text == "No palettes in the library. Save the current palette with the library menu.", preset_rows == 0].
```

### REQ-UI-2645 — View options change preferences only
- **Statement:** The View popup offers a swatch size choice of 8, 12, 16, 24 and 32 px with default 16, a separation field from 0 to 8 px with default 2, and the check Draw palette separation; each change sends one `cmd:prefs.set` and redraws the grid at once, with no palette command.
- **Priority:** must

#### AC-UI-2645.1 — Swatch size choices and default
- **Criterion:** Opening the View popup offers the swatch size choices 8, 12, 16, 24 and 32 px with default 16. Fails when the choices differ or the default is not 16.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes")].
do := [click("View")].
expect := [swatch_size_choices == [8, 12, 16, 24, 32], swatch_size_default == 16].
```

#### AC-UI-2645.2 — Separation field range and default
- **Criterion:** Opening the View popup offers the number field Separation with a range of 0 to 8 px and default 2. Fails when the minimum, maximum or default differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes")].
do := [click("View")].
expect := [separation_field_min == 0, separation_field_max == 8, separation_field_default == 2].
```

#### AC-UI-2645.3 — Draw palette separation check is bound to its preference
- **Criterion:** Opening the View popup offers the check Draw palette separation bound to `general.draw_palette_separation`. Fails when the check is not offered or is bound to another key.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes")].
do := [click("View")].
expect := [draw_separation_check_shown == true, draw_separation_check_key == "general.draw_palette_separation"].
```

#### AC-UI-2645.4 — Each view option change sends one preference and no palette command
- **Criterion:** Changing swatch size to 24, separation to 4 and Draw palette separation to off each sends one `cmd:prefs.set` for `general.palette_swatch_size`, `general.palette_separation_px` and `general.draw_palette_separation` respectively, redraws the grid at once, and sends no palette command. Fails when a change sends zero or several envelopes, a palette command is sent, the key differs, or the grid is not redrawn at once.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), palette(entries(16))].
do := [set_view_option("Swatch size", 24), set_view_option("Separation", 4), set_view_option("Draw palette separation", false)].
expect := [envelopes_per_change == [1, 1, 1], prefs_keys == ["general.palette_swatch_size", "general.palette_separation_px", "general.draw_palette_separation"], palette_commands_sent == 0, grid_redrawn_at_once_per_change == true].
```

### REQ-UI-2646 — Index-map effect shown in the confirmation
- **Statement:** A remove or sort that affects used indices, and a preset apply, shows the index map's effect, the count of pixels remapped, in its confirmation.
- **Priority:** must

#### AC-UI-2646.1 — Sort confirmation shows the pixels remapped
- **Criterion:** When a hue sort moves entry 6, which has a usage count of 14 pixels, the confirmation shows the count of pixels the index map remaps, equal to the pixels that change index. Fails when no confirmation is shown or its count differs from the pixels the map remaps.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), index_with_usage(6, 14, 3)].
do := [choose("Sort", "hue")].
expect := [confirmation_shown == true, confirmation_remapped_pixels == remap_count_of(index_map_of_result)].
```

#### AC-UI-2646.2 — Preset confirmation shows the map effect
- **Criterion:** Clicking the preset Gold on a 32-entry sprite palette shows a confirmation line with the index-map effect, and its remapped-pixel count equals the pixels the index map remaps. Fails when the line is not shown or its count differs from the map.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [library_palettes([palette_named("Gold", 4)]), palette(entries(32)), index_with_usage(6, 14, 3), panel("ui:panel.palettes")].
do := [click("Presets"), click(preset_row("Gold"))].
expect := [confirmation_line_shown == true, confirmation_remapped_pixels == remap_count_of(index_map_of_result)].
```

### REQ-UI-2647 — Selection, footer and accessible names
- **Statement:** A plain click selects one swatch as `SelectionTarget::PaletteEntry`, the footer names its index, and each swatch is a named `gridcell` in a `grid`.
- **Priority:** must

#### AC-UI-2647.1 — Click selects one palette entry
- **Criterion:** A click on swatch 6 with no modifier key leaves `selection.items` holding exactly one item, `SelectionTarget::PaletteEntry(6)`. Fails when the click adds another item, selects a different index, or yields no `PaletteEntry` item.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16))].
do := [click(swatch(6))].
expect := [selection_items == [PaletteEntry(6)], selection_items_count == 1].
```

#### AC-UI-2647.2 — Footer reads the selected index
- **Criterion:** With swatch 6 selected, the footer line contains the text "index 6 selected". Fails when the footer does not contain that text or names another index.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16))].
do := [click(swatch(6))].
expect := [footer_contains("index 6 selected") == true].
```

#### AC-UI-2647.3 — Swatch is a named gridcell in a grid
- **Criterion:** For entry 6, colour #6B4F3A named "bark dark" and used by 14 pixels, the swatch is a `gridcell` inside a `grid` named "Index 6, #6B4F3A, bark dark, used 14 pixels". Fails when the swatch role, its container role or the name differs in any part.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), entry(6, "#6B4F3A", "bark dark"), index_with_usage(6, 14, 3)].
do := [inspect_accessibility_tree("ui:panel.palettes")].
expect := [swatch_role_of_6 == "gridcell", swatch_container_role == "grid", swatch_name_of_6 == "Index 6, #6B4F3A, bark dark, used 14 pixels"].
```

#### AC-UI-2647.4 — The index is in the footer while an entry is selected and in the name of every swatch
- **Criterion:** In a 16-colour palette, a click on swatch 6 makes the footer read "index 6 selected", and a click on swatch 11 makes it read "index 11 selected"; after a click on the empty body area, which clears the selection, the footer shows no index text, and swatch 6 is still announced as "Index 6, ..." (ADR-1643 item 18). Fails when the footer names another index, keeps an index with nothing selected, or a swatch name lacks its index.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), palette(entries(16)), "no selection"].
do := [click("swatch 6"), read_footer(), click("swatch 11"), read_footer(), click("empty body area"), read_footer(), read_accessible_name("swatch 6")].
expect := [contains(footer_1, "index 6 selected") == true, contains(footer_2, "index 11 selected") == true, contains(footer_3, "index") == false, starts_with(accessible_name_of_swatch_6, "Index 6") == true].
```

### REQ-UI-2648 — Swatch context menu
- **Statement:** The swatch context menu's Edit colour focuses the colour editor without a command; Move to start and Move to end each send one `cmd:palette.move` to 0 or to the last index; its Sort submenu sends `cmd:palette.sort` with the chosen key; Copy hex copies the hex lines of the selected entries and sends no envelope.
- **Priority:** must

#### AC-UI-2648.1 — Edit colour focuses the colour editor
- **Criterion:** Choosing Edit colour from the context menu of swatch 6 focuses the colour editor and sends no command. Fails when the colour editor is not focused or any envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16))].
do := [choose_context(swatch(6), "Edit colour")].
expect := [colour_editor_focused == true, envelopes_sent == 0].
```

#### AC-UI-2648.2 — Move to start and end send a move to 0 and to the last index
- **Criterion:** Choosing Move to start on swatch 5 of a 16-entry palette sends one `cmd:palette.move` with `to: 0`, and Move to end sends one with `to: 15` (len − 1). Fails when either choice sends zero or several envelopes, or its `to` differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(entries(16))].
do := [choose_context(swatch(5), "Move to start"), choose_context(swatch(5), "Move to end")].
expect := [envelopes_sent == 2, envelope_kind_all == "palette.move", envelope_to_1 == 0, envelope_to_2 == 16 - 1].
```

#### AC-UI-2648.3 — Context menu Sort submenu sends the chosen key
- **Criterion:** Choosing the Hue key and then the Lightness key from the Sort submenu of swatch 6 sends one `cmd:palette.sort` each, with `key` set to `PaletteSortKey::Hue` and `PaletteSortKey::Lightness`. Fails when a choice sends zero or several envelopes or another key.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(entries(16))].
do := [choose_context(swatch(6), "Sort", "Hue"), choose_context(swatch(6), "Sort", "Lightness")].
expect := [envelopes_sent == 2, envelope_kind_all == "palette.sort", envelope_keys == [Hue(), Lightness()]].
```

#### AC-UI-2648.4 — Copy hex copies selected entries in ascending order
- **Criterion:** With entries 9, 2 and 6 selected, Copy hex copies their hex text one line each in ascending index order, as the copy action CopyText, and sends no envelope. Fails when the lines are not in ascending index order, a line is missing or extra, or an envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), selection(PaletteEntry(9), PaletteEntry(2), PaletteEntry(6))].
do := [choose_context(swatch(6), "Copy hex")].
expect := [copy_action == CopyText(), clipboard_lines == [panel.hex_text(entry(2)), panel.hex_text(entry(6)), panel.hex_text(entry(9))], envelopes_sent == 0].
```

### REQ-UI-2649 — Gradient control
- **Statement:** The palette menu's Gradient entry is enabled with two or more selected entries in a writable target and is disabled when the smallest and largest selected indices differ by less than 2; it opens a dialog with RGB or HSL (default RGB) and the two indices; OK sends one `cmd:palette.gradient`, Cancel sends nothing; a span below 2 is refused with its line.
- **Priority:** must

#### AC-UI-2649.1 — Gradient entry enabled with two entries selected
- **Criterion:** With palette entries 3 and 9 selected in a target that is not read-only, the palette menu's Gradient entry is enabled. Fails when the entry is disabled in that state.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), selection(PaletteEntry(3), PaletteEntry(9))].
do := [open_palette_menu("ui:control.palettes.gradient")].
expect := [gradient_entry_enabled == true].
```

#### AC-UI-2649.2 — Gradient dialog offers RGB or HSL and the two indices
- **Criterion:** Choosing Gradient with entries 3 and 9 selected opens a dialog with a choice "RGB" or "HSL" whose default is RGB, and the indices 3 and 9 as the smallest and largest selected indices. Fails when the choices differ, the default is not RGB, or the indices are not those of the smallest and largest selected entries.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), selection(PaletteEntry(3), PaletteEntry(9))].
do := [choose("Gradient…")].
expect := [gradient_dialog_open == true, space_choices == ["RGB", "HSL"], space_default == "RGB", dialog_from == 3, dialog_to == 9].
```

#### AC-UI-2649.3 — OK sends one gradient, Cancel sends nothing
- **Criterion:** With entries 3 and 9 selected, choosing HSL and OK sends one `cmd:palette.gradient` with `{ target, from, to, space }` and `space` set to HSL, and a later Cancel sends no envelope. Fails when OK sends zero or several envelopes, the `space` differs from the choice, or Cancel sends any envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette(entries(16)), selection(PaletteEntry(3), PaletteEntry(9))].
do := [choose("Gradient…"), choose_space("HSL"), click("OK"), choose("Gradient…"), click("Cancel")].
expect := [envelopes_sent == 1, envelope_kind == "palette.gradient", envelope_fields == ["target", "from", "to", "space"], envelope_from == 3, envelope_to == 9, envelope_space == Hsl()].
```

#### AC-UI-2649.4 — Span below 2 is refused with its line and sends nothing
- **Criterion:** When the selected span is below 2 (entries 4 and 5), the gradient is refused with `err:palette.gradient_range`, the panel shows the line "Select two colours with at least one colour between them.", and no envelope is sent. Fails when the code or the line differs, or an envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16)), selection(PaletteEntry(4), PaletteEntry(5))].
do := [request_gradient_over_selection(space(Rgb()))].
expect := [refusal == Err("palette.gradient_range"), refusal_line_shown == "Select two colours with at least one colour between them.", envelopes_sent == 0].
```

#### AC-UI-2649.5 — Gradient entry disabled for a span below 2
- **Criterion:** With entries 4 and 5 selected the Gradient entry is disabled, and with entries 4 and 6 selected it is enabled, the rule being the difference of the smallest and largest selected indices. Fails when the entry is enabled with a span below 2 or disabled with a span of 2 or more.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(16))].
do := [select_entries(4, 5), open_palette_menu("ui:control.palettes.gradient"), select_entries(4, 6), open_palette_menu("ui:control.palettes.gradient")].
expect := [gradient_enabled_per_open == [false, true]].
```

### TEST-UI-2434 — Palette command targets
- **Verifies:** AC-UI-2434.1, AC-UI-2434.2, AC-UI-2434.3, AC-UI-2434.4, AC-UI-2434.5
- **Method:** unit and integration

### TEST-UI-2435 — Paste parsing
- **Verifies:** AC-UI-2435.1, AC-UI-2435.2, AC-UI-2435.3, AC-UI-2435.4
- **Method:** integration and property

### TEST-UI-2436 — Picker index
- **Verifies:** AC-UI-2436.1
- **Method:** integration

### TEST-UI-2437 — Library list
- **Verifies:** AC-UI-2437.1
- **Method:** integration

### TEST-UI-385 — Grid geometry and hit tie
- **Verifies:** AC-UI-385.1, AC-UI-385.2, AC-UI-385.3, AC-UI-385.4
- **Method:** golden-image, unit

### TEST-UI-386 — Index stability
- **Verifies:** AC-UI-386.1, AC-UI-386.2
- **Method:** integration

### TEST-UI-387 — In-use refusal and remap
- **Verifies:** AC-UI-387.1, AC-UI-387.2, AC-UI-387.3, AC-UI-387.4, AC-UI-387.5, AC-UI-387.6
- **Method:** integration

### TEST-UI-388 — Pixels follow
- **Verifies:** AC-UI-388.1, AC-UI-388.2, AC-UI-388.3
- **Method:** integration

### TEST-UI-389 — Keyboard wrap
- **Verifies:** AC-UI-389.1, AC-UI-389.2, AC-UI-389.3, AC-UI-389.4, AC-UI-389.5, AC-UI-389.6, AC-UI-389.7
- **Method:** ui-interaction

### TEST-UI-2640 — Panel body and states
- **Verifies:** AC-UI-2640.1, AC-UI-2640.2, AC-UI-2640.3
- **Method:** ui-interaction

### TEST-UI-2641 — Name edit and add
- **Verifies:** AC-UI-2641.1, AC-UI-2641.2, AC-UI-2641.3
- **Method:** integration

### TEST-UI-2642 — Resize and header sort
- **Verifies:** AC-UI-2642.1, AC-UI-2642.2, AC-UI-2642.3
- **Method:** integration

### TEST-UI-2643 — Library menu
- **Verifies:** AC-UI-2643.1
- **Method:** integration

### TEST-UI-2644 — Presets list and apply
- **Verifies:** AC-UI-2644.1, AC-UI-2644.2, AC-UI-2644.3, AC-UI-2644.4, AC-UI-2644.5, AC-UI-2644.6
- **Method:** ui-interaction and integration

### TEST-UI-2645 — View options
- **Verifies:** AC-UI-2645.1, AC-UI-2645.2, AC-UI-2645.3, AC-UI-2645.4
- **Method:** ui-interaction

### TEST-UI-2646 — Index-map effect in the confirmation
- **Verifies:** AC-UI-2646.1, AC-UI-2646.2
- **Method:** ui-interaction

### TEST-UI-2647 — Selection, footer and accessible names
- **Verifies:** AC-UI-2647.1, AC-UI-2647.2, AC-UI-2647.3, AC-UI-2647.4
- **Method:** ui-interaction

### TEST-UI-2648 — Swatch context menu
- **Verifies:** AC-UI-2648.1, AC-UI-2648.2, AC-UI-2648.3, AC-UI-2648.4
- **Method:** ui-interaction and integration

### TEST-UI-2649 — Gradient control
- **Verifies:** AC-UI-2649.1, AC-UI-2649.2, AC-UI-2649.3, AC-UI-2649.4, AC-UI-2649.5
- **Method:** ui-interaction and integration

## 7. The body as definitions (WG-6736)

`view.palettes(State, W, H)` is the body of `ui:panel.palettes` in the first tab of the palettes group (group 0 of `preset(pixel_edit)`, ADR-1648), at the body rectangle `view.body_x(W, 0)`, `view.side_body_y(H, 0)`, `view.body_w(W, 0)`,
`view.side_body_h(H, 0)`. It reads the palette of the active sprite and the primary selected item.

**States.** With no active sprite the body is the title `Palettes` in the header row and the text "No sprite is active." of the States table below it. The specification gives no palette for a panel with no sprite: the
default palette of `raster/palette.md` section 8.8 is the palette of a sprite being created, not of the panel (ledger of WG-6736). [checks: PC-C3-24]

**With a sprite.** The header row is the title `Palette: <sprite name> (N colours)` and the size field (a `Number` of 72 points, id 20100, range 1 to 256, `limit.palette_min_entries` and `limit.palette_max_entries`; the
`size` control of the layout drawing, `cmd:palette.resize`). The swatch of index `n` is the 16 by 16 rectangle at `x = 16 + (n mod C) * 18`, `y = 24 + floor(n / C) * 18` from the top left of the body, with `C = view.palette_cols(W)` columns, as many as fit the body (REQ-UI-385,
AC-UI-385.1) filled with the entry's colour, in index order. Under each swatch lies its click target, a `Button` of the same 16 by 16 rectangle with id `21000 + n` and the name "Index n", drawn before the swatch so the swatch covers it; a click on it is the swatch click of the colour bar, `cmd:color.set_foreground` (`frontend/workspaces/pixel-edit.md` section 3, `ws.pixel_edit.swatch_click`; ledger WG-6784). The transparent index of an Indexed sprite (`ColorMode::Indexed`, when it lies inside the palette) is marked by a checker of four 8-point cells in the
two tokens `viewport_checker_a` and `viewport_checker_b` (`design-system/color.md` section 6) drawn over its swatch. The swatch of the primary selected item when that is a `PaletteEntry` has a 1-point `accent` border one
point outside the swatch (the selection of the panel is `SelectionTarget::PaletteEntry`, Selection section; the border is the mark of ledger WG-6736). The footer line at the bottom of the body is "N of 256 entries", then
" · index I selected" when a palette entry is the primary item, then " · transparent index T" for an Indexed sprite. The colour editor, the readout line and the nearest-colour line of the layout drawing, the library and sort
drop-downs and the hit rectangles of `common.md` section 9.1 are not drawn (ledger of WG-6736). The hex field of the colour editor is drawn when a palette entry is the primary item: a `Field` with id 20101 and the name "Hex", 96 points wide, to the right of the swatches of the last row, 6 points after the last one, when 96 points fit there before the right margin of 8, and otherwise at the left of the grid, 2 points below its last row (the rows wrap at `C` columns; so the field lies within the last row's height whenever it can, and the body of the least height the dock allows, `shell.bottom_dock_min_h`, holds the title row, two rows of swatches, the field and the footer), holding `panel.hex_text` of the selected entry (`#RRGGBB`, with `AA` added when the alpha is not 255). Its committed text (`FieldCommitted`, `common.md` section 4.3) is parsed by `panel.hex_parse`, the rule of § Paste hex, and a colour that parses is written by one `cmd:palette.edit` of that entry (`ws.pixel_edit.hex_commit`, `frontend/workspaces/pixel-edit.md` section 3). Text that does not parse sends nothing (ledger WG-6784).

```noema view.palettes
def view.palette_transparent :: sprite -> int.
view.palette_transparent(S) :=
    case(colour_mode(S),
         [ Indexed(T) => ( case(T, [ PaletteIndex(V) => V ]) < array.len(entries(palette(S))) -> case(T, [ PaletteIndex(V) => V ]) ; 0 - 1 )
         , _ => 0 - 1 ]).

def view.palette_selected :: app_state -> sprite -> int.
view.palette_selected(State, S) :=
    case(view.primary_target(State),
         [ None() => 0 - 1
         , Some(Target) => case(Target, [ PaletteEntry(I) => ( I < array.len(entries(palette(S))) -> I ; 0 - 1 ), _ => 0 - 1 ]) ]).

def view.palette_count_of :: int -> int -> int -> int.
view.palette_count_of(N, Tr, Sel) :=
    3 + 2 * N + ( Tr >= 0 -> 4 ; 0 ) + ( Sel >= 0 -> 2 ; 0 ).

def view.palette_count :: app_state -> sprite -> int.
view.palette_count(State, S) :=
    view.palette_count_of(array.len(entries(palette(S))), view.palette_transparent(S), view.palette_selected(State, S)).

def view.palette_footer_of :: sprite -> int -> str.
view.palette_footer_of(S, Sel) :=
    str.concat(str.concat(str.concat(view.int_text(array.len(entries(palette(S)))), " of 256 entries"),
                          ( Sel >= 0
                            -> str.concat(str.concat(" · index ", view.int_text(Sel)), " selected")
                            ; "" )),
               ( view.palette_transparent(S) >= 0 -> str.concat(" · transparent index ", view.int_text(view.palette_transparent(S))) ; "" )).

def view.palette_footer :: app_state -> sprite -> str.
view.palette_footer(State, S) := view.palette_footer_of(S, view.palette_selected(State, S)).

def view.palette_cols :: i32 -> int.
view.palette_cols(W) := palette.view_columns(16, 2, view.body_w(W, 0)).

def view.palette_swatch_x :: i32 -> int -> int.
view.palette_swatch_x(W, N) := view.body_x(W, 0) + palette.view_swatch_x(16, 2, view.palette_cols(W), N).

def view.palette_rows :: i32 -> int -> int.
view.palette_rows(W, N) := (N + view.palette_cols(W) - 1) / view.palette_cols(W).

def view.palette_last_row_n :: i32 -> int -> int.
view.palette_last_row_n(W, N) := N - view.palette_cols(W) * (view.palette_rows(W, N) - 1).

def view.palette_hex_beside :: i32 -> int -> bool.
view.palette_hex_beside(W, N) :=
    ( view.body_w(W, 0) - ds.content_inset - (ds.content_inset + view.palette_last_row_n(W, N) * 18 + 2) >= 96 -> true ; false ).

def view.palette_hex_x :: i32 -> int -> int.
view.palette_hex_x(W, N) :=
    ( view.palette_hex_beside(W, N) -> view.body_x(W, 0) + ds.content_inset + view.palette_last_row_n(W, N) * 18 + 2 ; view.palette_swatch_x(W, 0) ).

def view.palette_hex_y :: i32 -> i32 -> int -> int.
view.palette_hex_y(W, H, N) :=
    ( view.palette_hex_beside(W, N)
      -> view.palette_swatch_y(W, H, view.palette_cols(W) * (view.palette_rows(W, N) - 1))
      ; view.palette_swatch_y(W, H, view.palette_cols(W) * view.palette_rows(W, N)) + 2 ).

def view.palette_swatch_y :: i32 -> i32 -> int -> int.
view.palette_swatch_y(W, H, N) := view.side_body_y(H, 0) + palette.view_swatch_y(16, 2, view.palette_cols(W), N).

def view.palette_node_at :: int -> sprite -> int -> i32 -> i32 -> int -> ui.node.
view.palette_node_at(T, S, Sel, W, H, I) :=
    Bx is view.body_x(W, 0),
    By is view.side_body_y(H, 0),
    Bw is view.body_w(W, 0),
    N is array.len(entries(palette(S))),
    Tr is view.palette_transparent(S),
    ( I == 0 -> view.title_node(T, Bx, By + ds.space.xs, Bw - ds.content_inset - 72,
                                str.concat(str.concat(str.concat(str.concat("Palette: ", case(name(S), [ SpriteName(Nm) => Nm ])), " ("),
                                                      view.int_text(N)), " colours)"))
    ; I == 1 -> Number(At(Name("size"), NoKey(), Auto(), 20100), Rect(Bx + Bw - ds.content_inset - 72, By + ds.space.xs, 72, ds.control_slot_h), view.label("Size"), N, 1, 256, help.tip(20100), help.text(20100))
    ; I == 2 -> view.text(Bx + ds.content_inset, By + view.side_body_h(H, 0) - panel.row_h - ds.space.xs, Bw - 2 * ds.content_inset, panel.row_h,
                          view.palette_footer_of(S, Sel), ds.size.small, Proportional(), theme.text_secondary(T), Start())
    ; I < 3 + N -> GlyphButton(At(Name("swatch"), KeyNum(I - 3), Auto(), 21000 + (I - 3)), Rect(view.palette_swatch_x(W, I - 3), view.palette_swatch_y(W, H, I - 3), 16, 16),
                               view.label(str.concat("Index ", view.int_text(I - 3))),
                               Glyph(1, 1, array.tabulate(1, K, ds.glyph.cell(".", K))), true, false, help.tip(21000 + (I - 3)), help.text(21000 + (I - 3)))
    ; I < 3 + 2 * N -> Fill(Rect(view.palette_swatch_x(W, I - 3 - N), view.palette_swatch_y(W, H, I - 3 - N), 16, 16),
                            Color(r(rgba(array.at(entries(palette(S)), I - 3 - N))), g(rgba(array.at(entries(palette(S)), I - 3 - N))),
                                  b(rgba(array.at(entries(palette(S)), I - 3 - N))), a(rgba(array.at(entries(palette(S)), I - 3 - N)))))
    ; I < 3 + 2 * N + ( Tr >= 0 -> 4 ; 0 )
      -> Fill(Rect(view.palette_swatch_x(W, Tr) + 8 * ((I - 3 - 2 * N) rem 2), view.palette_swatch_y(W, H, Tr) + 8 * ((I - 3 - 2 * N) / 2), 8, 8),
              ( (I - 3 - 2 * N) == 0 or (I - 3 - 2 * N) == 3 -> theme.viewport_checker_a(T) ; theme.viewport_checker_b(T) ))
    ; view.stroke(view.palette_swatch_x(W, Sel) - 1, view.palette_swatch_y(W, H, Sel) - 1, 18, 18, theme.accent(T)) ).

def view.palette_hex :: sprite -> int -> i32 -> i32 -> array(ui.node).
view.palette_hex(S, Sel, W, H) :=
    ( Sel >= 0
      -> [ Field(At(Name("hex"), NoKey(), Auto(), 20101), Rect(view.palette_hex_x(W, array.len(entries(palette(S)))), view.palette_hex_y(W, H, array.len(entries(palette(S)))), 96, ds.control_slot_h), view.label("Hex"),
                 panel.hex_text(rgba(array.at(entries(palette(S)), Sel))), help.tip(20101), help.text(20101)) ]
      ; array.empty() ).

def view.palette_nodes_of :: int -> sprite -> int -> i32 -> i32 -> array(ui.node).
view.palette_nodes_of(T, S, Sel, W, H) :=
    array.concat(array.tabulate(view.palette_count_of(array.len(entries(palette(S))), view.palette_transparent(S), Sel) - ( Sel >= 0 -> 1 ; 0 ), I,
                                view.palette_node_at(T, S, Sel, W, H, I)),
                 view.palette_hex(S, Sel, W, H)).

def view.palette_body :: app_state -> sprite -> i32 -> i32 -> array(ui.node).
view.palette_body(State, S, W, H) := view.palette_nodes_of(ds.theme_id(State), S, view.palette_selected(State, S), W, H).

def view.palette_clear :: int -> sprite -> int -> i32 -> i32 -> bool.
view.palette_clear(T, S, Sel, W, H) :=
    Nodes is view.palette_nodes_of(T, S, Sel, W, H),
    ( view.nodes_clear(Nodes) and array.all(Nodes, Nd => view.inside_if_space(Nd, view.side_body_rect(W, H, 1))) -> true ; false ).

def view.palette_clear_in :: app_state -> i32 -> i32 -> bool.
view.palette_clear_in(State, W, H) :=
    case(view.active_sprite(State),
         [ Some(S) => ( array.all(array.range(0 - 1, array.len(entries(palette(S)))), Sel => view.palette_clear(ds.theme_id(State), S, Sel, W, H))
                        -> true ; false )
         , None() => false ]).

def view.palettes :: app_state -> i32 -> i32 -> array(ui.node).
view.palettes(State, W, H) :=
    case(view.active_sprite(State),
         [ None() => view.palettes_empty(State, W, H)
         , Some(S) => view.palette_body(State, S, W, H) ]).

def view.palettes_empty :: app_state -> i32 -> i32 -> array(ui.node).
view.palettes_empty(State, W, H) :=
    array.tabulate(2, I,
                   ( I == 0 -> view.title_node(ds.theme_id(State), view.body_x(W, 0), view.side_body_y(H, 0), view.body_w(W, 0), "Palettes")
                   ; view.empty_node(ds.theme_id(State), view.body_x(W, 0), view.side_body_y(H, 0) + panel.header_h, view.body_w(W, 0),
                                     view.side_body_h(H, 0) - panel.header_h, "No sprite is active.") )).
```

## 8. Gradient, presets and view options (WG-6836)

The requirements, criteria and tests are `editor/pixel-editor/parity-gaps/colour-ui.md` (REQ-ASE-962 to REQ-ASE-965; ADR-1223); this section is the panel's definition of the three controls. Presets are the project's palette library only; palette files of a user folder are not presets (ADR-1223 item 4, decided by the owner 2026-12-12).

### ui:control.palettes.gradient — Gradient

An entry of the palette's menu (the header drop-down of the layout drawing) labelled "Gradient…", enabled when `selection.items` holds at least two `PaletteEntry` items and the target is not read-only. It opens a small dialog with a choice "RGB" or "HSL" (default RGB) and the two indices it will use ("from index 3 to index 9", the smallest and largest selected indices), and OK sends one `cmd:palette.gradient` with `space` as chosen. Cancel sends nothing. A span below 2 (`err:palette.gradient_range`) shows "Select two colours with at least one colour between them." and sends nothing; the entry is disabled when the smallest and largest selected indices differ by less than 2. [checks: AC-UI-2649.1, AC-UI-2649.2, AC-UI-2649.3, AC-UI-2649.4, AC-UI-2649.5]

**Text table: ui:control.palettes.gradient.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.gradient_refused(State)` | `"Select two colours with at least one colour between them."` | `-` | `REQ-ASE-962` |
| 2 | `true` | `"Fill the colours between index {from} and index {to}."` | `-` | `REQ-ASE-962` |

### ui:control.palettes.presets — Palette presets

The "Presets" drop-down in the header: a list of the project's library palettes from `qry:palette.library` with pinned ones first (each group in the query's order), each row showing a pin toggle, the name and the entry count; a Reload button at the foot of the list. A click on a row sends one `cmd:palette.apply_library` for the sprite palette (a confirmation line shows the index-map effect like the Remove dialog: "Replaces 32 colours with 16; 14 pixels are remapped"). The pin toggle sends `cmd:prefs.set` for `general.pinned_palette_presets` and no palette command; Reload repeats `qry:palette.library` and sends no envelope. Refusals of `cmd:palette.apply_library` (`err:palette.entry_in_use` and the other codes of the command) are shown as the line of the Remove dialog. The list is empty with the text "No palettes in the library. Save the current palette with the library menu." Palette files of a user folder never appear in the list. [checks: AC-UI-2437.1]

**Text table: ui:control.palettes.presets.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.presets_empty(State)` | `"No palettes in the library. Save the current palette with the library menu."` | `-` | `REQ-ASE-963` |
| 2 | `ui.preset_is_pinned(State, Row)` | `"Unpin"` | `-` | `REQ-ASE-963` |
| 3 | `true` | `"Pin to the top"` | `-` | `REQ-ASE-963` |

### ui:control.palettes.view_options — Palette view options

A popup of the header ("View"): a choice "Swatch size" (8, 12, 16, 24, 32 px; default 16), a number field "Separation" (0 to 8 px; default 2) and the check "Draw palette separation" (`general.draw_palette_separation`). Each change sends one `cmd:prefs.set` and redraws the grid at once; no palette command is sent. The grid has as many columns as fit the body (`palette.view_columns`) and uses the pitch and positions of `colour-ui.md` §8 (`palette.view_swatch_x`, `palette.view_swatch_y`), which at the defaults are the 18 px pitch of REQ-UI-385. The hit rectangle of a swatch is the larger of the swatch and the 22 px of `common.md` §9.1. [checks: AC-UI-385.1, AC-UI-385.4]

**Text table: ui:control.palettes.view_options.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `true` | `"Palette view"` | `-` | `REQ-ASE-965` |
