# Basic controls: buttons, toggles, dropdowns, text fields, colour swatches

Dimensions are the names of `../design-system/tokens.md` section 5 and of the component metrics table
`index.md` section 6.1; values are not repeated here. Colours reference `../design-system/color.md`.
Command dispatch is described as "dispatches <command>" and the command belongs to its owner
(contracts.md section 9.1); these components define no commands. Accent use follows the single list
of `../design-system/egui-mapping.md` section 4.

## 1. Common rules

### 1.1 Layout slot and visual

Every control has a layout slot of `control_slot_h` (24 pt) and a visual rectangle of
`control_visual_h` (20 pt Compact, 24 pt Standard), centred vertically in the slot. The pointer hit
rectangle is the slot (`tokens.md` section 5.2).

### type:ControlState

- **Owner:** UI

Derived per frame by the component from its inputs. It is data for rendering and accessibility; it
is not stored.

```rust
pub struct ControlState {
    pub enabled: bool,
    pub hovered: bool,
    pub pressed: bool,            // pointer or Space/Enter held
    pub focused: bool,            // keyboard focus with keyboard modality set (tokens.md section 10)
    pub error: bool,              // carries a validation error
    pub mixed: bool,              // value differs across the selection
}

impl ControlState {
    // Precedence used for the visual, highest first:
    // disabled > pressed > hovered > default. Focus and error are orthogonal overlays.
}
```

### 1.2 State precedence and rendering

| Condition | Fill | Text | Border | Overlay |
|---|---|---|---|---|
| `!enabled` | `disabled_bg` | `text_disabled` | `divider` | none |
| `enabled`, `pressed` | `pressed` | `text_primary` | `control_border` | focus outline if `focused` |
| `enabled`, `hovered`, not pressed | `hover` | `text_primary` | `control_border` | focus outline if `focused` |
| `enabled`, default | `raised` | `text_primary` | `control_border` | focus outline if `focused` |
| `error` (any enabled state) | as above | as above | `error` 1 pt | error message below the control (section 1.4) |
| `mixed` | as above | value text is `—` | as above | none |

A disabled control never shows hover or pressed, and never draws a focus outline, because disabled
controls are not focusable (section 1.3).

### 1.3 Keyboard rules common to all controls

- Tab moves focus to the next focusable control in the surface's order; Shift+Tab moves back.
  Disabled controls are not focusable.
- Space and Enter activate buttons and toggles. Enter on a text field commits; Escape reverts it.
- A focused control shows the focus outline of `tokens.md` section 10 in every state, when keyboard
  modality is set.

### 1.4 Error message

An error message is one line below the control, height `ERROR_LINE_H_PT` (16 pt), `small` text in
`error`, preceded by the 12 px status glyph `ui:icon.status.error_12` and a `ERROR_GAP_PT` (4 pt) gap.
Inside a property row the message uses the property-row rule of `structure.md` section 6. Error
messages never overlay other controls. The message text is the message of the component error
identifier that raised it (`index.md` section 13).

### 1.5 Pointer

- Press activates on release if the pointer is still inside the slot (standard click).
- A drag that leaves the slot cancels the activation of buttons; sliders and numeric fields keep
  dragging outside the slot (`numeric-and-curves.md`).

## 2. Button

### ui:control.button — Button

**Anatomy:** visual rectangle with a label. Optional leading icon 16 px (gap `BUTTON_ICON_GAP_PT`,
4 pt) from `icons.md`.

**Dimensions:**

| Property | Compact | Standard |
|---|---|---|
| Visual height | 20 | 24 |
| Slot height | 24 | 24 |
| Horizontal padding | 6 | 8 |
| Minimum width | `BUTTON_MIN_W_PT` (56) | 56 |
| Label token | `body_strong` | `body_strong` |
| Radius | 2 | 2 |

The width is the label width plus padding, clamped to the minimum width. A label longer than
`BUTTON_LABEL_MAX_PT` (200 pt) is truncated with an ellipsis and its full text is shown as a tooltip.

**Variants:**

- `Default`: `raised` fill, `control_border`, `text_primary`.
- `DefaultAction` (dialog button that Enter activates): as `Default` plus a 1 pt `accent` border
  replacing `control_border` (item 12 of the accent-role list). No accent fill is used, because white
  text on the dark accent is 3.57:1 and fails the 4.5:1 text rule (`color.md` section 4.2).
- `Destructive`: as `Default` with label `error` in the default state (`error` on `raised`
  is 6.54:1 light and 4.92:1 dark). When hovered or pressed the label is
  `text_primary`, because `error` on `hover` is 3.83:1 dark and on `pressed` 3.42:1 dark and neither is a permitted placement
  (`color.md` section 4.3, ADR-1648 item 13). The Destructive border is `control_border` in every state.

**States:** section 1.2. The pressed state is shown from pointer down until release.

**Keyboard:** Space and Enter activate when focused. `DefaultAction` also activates on Enter from
anywhere in its dialog, unless a text field in that dialog has focus.

**Events and commands:** a click dispatches the command bound to the button; the button holds no
domain logic.

**Accessibility:** AccessKit role `Button`; name is the label text; when the label is an icon only,
the name is the command's label (never empty, see section 9 rule REQ-UI-219).

**Undo:** none of its own; the dispatched command defines undo.

**Edge cases:** a button whose command is unavailable is disabled, with its disabled reason as tooltip
(`chrome.md` section 3).

## 3. Icon button

### ui:control.icon_button — Icon button

**Anatomy:** a 16 px icon centred in the visual square.

**Dimensions:** visual square `icon_button_visual` (20 Compact, 24 Standard); slot 24 x 24; the
icon is 16 px, centred with its origin at a device pixel (`icons.md` section 3).

**Variants:**

- `Plain`: as `Default` button fill, no border when not hovered. When hovered the border is
  `control_border` as for every control (section 1.2). Used in toolbars.
- `Toggle`: when on, fill `accent`, glyph `on_accent`, border `accent`; when on and hovered, fill
  `accent_hover`. When off, as `Plain`.

**Icon colour:** `text_primary`, `text_disabled` when disabled, `on_accent` when toggle is on.

**Tooltip:** mandatory. The tooltip is the command label and the chord (`chrome.md` section 3). An
icon button constructed without a tooltip is rendered disabled and reports `err:ui.tooltip_missing`
(section 9, REQ-UI-203).

**Keyboard:** Space and Enter activate. A toggle's state change is announced by the accessibility
checked state.

**Accessibility:** AccessKit role `Button` for `Plain`; `CheckBox` with the checked state for
`Toggle`. Name is the command label.

**State table:**

| State | Visual |
|---|---|
| Default | `raised`, glyph `text_primary` |
| Hover | `hover` |
| Pressed | `pressed` |
| Focused | focus outline (`tokens.md` section 10) |
| Disabled | `disabled_bg`, glyph `text_disabled` |
| Toggle on | `accent`, glyph `on_accent`; on and hovered `accent_hover` |
| Error | not applicable: an icon button has no validation state |
| Mixed | not applicable: an icon button is a single command, not a value |

## 4. Checkbox, radio and toggles

### ui:control.checkbox — Checkbox

**Anatomy:** `CHECKBOX_BOX_PT` (14 x 14 pt) box, 1 pt `control_border` outline, `sunken` fill, then a
12 px check glyph `ui:icon.menu_check` (1 px inset) when checked; a label to the right, gap
`CHECKBOX_LABEL_GAP_PT` (6 pt), `body`.

**States:** unchecked, checked, mixed (dash glyph: a 1 pt horizontal line 8 px long centred in the
box, `text_primary`), each with the states of section 1.2.

Checked fill: `accent` fill with the check glyph in `on_accent`; border `accent`. Checked and hovered
uses `accent_hover`. Disabled: `disabled_bg`, glyph `text_disabled`.

**Pointer target:** the 24 pt slot, which includes the label (`tokens.md` section 5.2). Clicking the
label toggles.

**Keyboard:** Space toggles; Tab moves focus.

**Accessibility:** AccessKit role `CheckBox`, state checked, mixed, or unchecked.

### ui:control.radio — Radio item

**Anatomy:** a 14 x 14 pt square as the checkbox (rectangular, consistent with the pixel style), with
a 4 by 4 px filled `ui:icon.radio_dot` centred when selected. A group of radio items shares one
focus stop with arrow navigation.

**Keyboard:** Up/Down or Left/Right move selection within the group and focus; Space selects.

**Accessibility:** AccessKit role `RadioButton` in a group of role `RadioGroup`.

### Toggle switches are not used

The application has no switch control. Binary settings use the checkbox, and binary tool or view
state uses the toggle icon button. This is a decision (ADR-0955), so implementers do not build a
switch from the brief's "mobile-style controls" exclusion.

## 5. Dropdown

### ui:control.dropdown — Dropdown

**Anatomy:** a visual field with the selected item label (`body`, left padded 6 pt in Compact, 8 in
Standard) and a 12 px caret `ui:icon.disclosure_open` at the right, 6 pt from the edge. The field
fill is `sunken`, border `control_border`, radius 2.

**Dimensions:** visual `control_visual_h`; slot 24; width from its container (minimum
`DROPDOWN_MIN_W_PT`, 96 pt).

**Popup list:** width equal to the field width or the longest item plus padding, whichever is larger,
maximum `DROPDOWN_MAX_W_PT` (360 pt). Rows are `menu_row_h` (class E1 hit rule, `tokens.md` section
5.2). At most `DROPDOWN_VISIBLE_ROWS` (12) rows are visible, then the list scrolls with a scrollbar
(`chrome.md` section 6). Popup fill `raised`, border 1 pt `divider`, radius 2. The highlighted row uses
`selection_bg`; the selected item has the `ui:icon.menu_check` glyph.

**Placement (room test):** the popup opens below the field when the space below the field's slot,
within the window, is at least the popup height (`min(12, items)` rows plus the popup padding).
Otherwise it opens above when the space above is larger than the space below. When neither side fits
the full height, it opens on the side with more room and scrolls.

**Keyboard:**

| Key | Closed | Open |
|---|---|---|
| Space, Enter, Alt+Down | open | select highlighted and close |
| Down | select next item | highlight next |
| Up | select previous item | highlight previous |
| Home, End | first, last item | highlight first, last |
| Escape | none | close without change |
| Letters | type-ahead: select the next item starting with the typed text within `TYPEAHEAD_MS` (500 ms) of the previous letter, by `now_ms` | highlight it |

**Pointer:** click the field to open; click an item to select and close; click outside to close
without change.

**Errors:** a dropdown whose current value is not in its item list shows the value in `error` text
and the message of `err:ui.value_not_in_list` (section 1.4), and offers no change until a valid item
is chosen.

**Accessibility:** AccessKit role `ComboBox` with the selected item as value; the popup list has role
`ListBox` with `ListBoxOption` rows; the highlighted row is announced as the active option.

**Undo:** selection dispatches the bound property command.

**State table:** Default, hover, pressed, focused, disabled as section 1.2. Error: the `error` message
and `error` border of section 1.2. Mixed: the em dash of section 7.

## 6. Text field

### ui:control.text_field — Text field

**Anatomy:** a visual field with fill `sunken`, border `control_border`, radius 2; text inside with
horizontal padding `TEXT_FIELD_PAD_PT` (4 pt); caret 1 pt `accent`; selection `selection_bg`.

**Dimensions:** visual `control_visual_h`; slot 24; minimum width `TEXT_FIELD_MIN_W_PT` (64); the
width comes from the container.

**Text token:** `body` for names and free text; `numeric` for values where the field's content is a
number (`numeric-and-curves.md` section 1 for numeric fields).

**Editing:**

- Caret movement: Left, Right, Home, End; Ctrl/Mod+Left and Ctrl/Mod+Right move by word.
- Selection: Shift with any movement extends the selection; Ctrl/Mod+A selects all.
- Clipboard: Ctrl/Mod+C, X, V use the clipboard effect of the platform (PLAT); no clipboard access
  happens in the component directly.
- Enter commits the value (dispatches the bound property command) when the value is valid and has
  changed; a valid unchanged value dispatches nothing. An invalid value keeps the field in edit mode
  with the error border.
- Escape reverts to the value at focus time and dispatches nothing.
- Focus loss: a valid changed value commits, dispatching one command. An invalid value is reverted to
  the value at edit entry, nothing is dispatched, the focus change proceeds, and the error message of
  the invalid input is shown in the notification surface of the shell. Focus never returns to a field
  because of an invalid value.
- Undo while editing: the text field's own edit stack is the platform text undo; once committed, the
  document undo applies.

**Validation:** the bound property owner supplies a validator. A value that fails keeps the field in
edit mode with `error` border and message (Enter, section 1.4) or is reverted on focus loss (above).

**Mixed value:** an empty field showing `—` in `text_secondary` as placeholder-style text until the
user types; typing replaces the mixed state.

**Length:** input above `TEXT_MAX_CHARS` (4096) is truncated and reports `err:ui.text.too_long`.

**Accessibility:** AccessKit role `TextInput` (single line); name is the property label; value is the
text content; when in error, the error message is the description.

**State table:** default, hover, focused, pressed (caret placement by pointer), disabled (no caret, no
selection), error, mixed as above.

## 7. Mixed value and disabled states (rules for every value control)

- A value control whose selection has differing values shows `—` (U+2014), in `text_secondary`, with
  no value text. Editing a mixed control sets all selected items to the entered value in one command.
- Stepping a mixed numeric field with keyboard arrows starts from the first selected item's value.
- A disabled value control shows its value in `text_disabled`. The value is still visible.

## 8. Colour swatch and colour picker

### ui:control.colour_swatch — Colour swatch

**Anatomy:** a `SWATCH_PT` (16 x 16 pt) square with a 1 pt `control_border` outline and radius 2;
inside it the colour; for colours with alpha below 255, a checkerboard of `viewport_checker_a` and
`viewport_checker_b` cells of `SWATCH_CHECKER_PT` (4 pt) sits under the colour.

**Dimensions:** slot 24; the swatch is centred in the slot, the label (if any) to the right with a gap
of `SWATCH_LABEL_GAP_PT` (6 pt).

**Value:** the swatch shows encoded 8-bit sRGB RGBA values. A mixed selection shows an empty 16 x 16
square with `panel` fill and the em dash in `text_secondary` centred, instead of a colour.

**Interaction:** click opens the colour picker popup anchored to the swatch. Keyboard: Enter or Space
opens; Escape closes without change; Tab leaves.

**Accessibility:** AccessKit role `ColorWell`; name is the property label; value is the hex string
`#RRGGBB` or `#RRGGBBAA`.

**State table:** default, hover (`hover` ring of the slot), pressed, focused, disabled (swatch drawn
with `text_disabled` border and no open), error (not applicable: the swatch shows the owner's value
and has no validation), mixed (section 8 value rule).

### ui:control.colour_picker — Colour picker popup

**Layout (popup, fill `raised`, border 1 pt `divider`, radius 2, width `PICKER_W_PT` (240 pt), padding
`PICKER_PAD_PT` (8 pt)):**

| Row | Content | Size |
|---|---|---|
| 1 | Saturation-value square | `PICKER_SV_W_PT` x `PICKER_SV_H_PT` (224 x 160 pt) |
| 2 | Hue bar | `PICKER_BAR_W_PT` x `PICKER_BAR_H_PT` (224 x 16 pt) |
| 3 | Alpha bar (shown when alpha is editable) | 224 x 16 pt |
| 4 | Hex field (`numeric` token) and the swatch of the old colour | field `PICKER_HEX_W_PT` (96 pt), swatch 16 x 16 |
| 5 | Red, Green, Blue numeric fields (drag fields, `numeric-and-curves.md`) | each `PICKER_CHANNEL_W_PT` (64 pt), gap `PICKER_CHANNEL_GAP_PT` (6 pt) |
| 6 | Alpha numeric field when alpha is editable | 64 pt |

The saturation-value square and hue bar are drawn in the HSV model for display only; values are
stored as encoded sRGB RGBA. The HSV formulas and the rounding points are in section 18.

**Keyboard:** Tab cycles rows 1 to 6. Within the square, arrows move by 1 step, Shift by 10 steps,
where a step is 1 unit of the encoded 0 to 255 scale. On the hue bar, Left and Right change the hue by
1 degree and Shift by 10 degrees; on the alpha bar, Left and Right change alpha by 1 and Shift by 10.
Each keyboard change of a bar or the square dispatches one `Execute` command with the resulting
encoded RGBA.

**Commit:** dragging inside the square or on a bar shows a gesture preview held in `UiState.interaction` as `PanelGesture::ColourDrag { control, part, start_rgba, preview_rgba }` (`application-shell/view-models.md` section 6 and 6.1; rulings-r1 R11.1). Releasing the pointer dispatches one colour-set command with the final encoded RGBA, when
the value changed. Escape during a drag restores the value at drag start and dispatches nothing.
Closing the popup with Escape dispatches nothing.

## 9. Requirements

### REQ-UI-200 — Control slot and pointer target

- **Statement:** Every control occupies a 24 pt slot and its pointer target is the slot (scaled by the UI scale, `tokens.md` section 5.2).
- **Priority:** must

#### AC-UI-200.1 — Slot height

- **Criterion:** For each control in the catalogue, the layout height is 24.0 pt in both densities at UI scale 1.0.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [catalogue_controls("components/index.md", all), densities([Compact(), Standard()]), ui_scale(1.0)].
do := [layout_each_control()].
golden := expected_geometry(layout_height_pt(24.0)).
tolerance := exact.
expect := [layout_height_pt == 24.0].
```

#### AC-UI-200.2 — Visual height

- **Criterion:** The visual rectangle of a button, text field, dropdown and numeric field is 20 pt tall in Compact and 24 pt tall in Standard, with its top edge at 2 pt below the slot top in Compact and 0 pt in Standard.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [controls([button, text_field, dropdown, numeric_field]), densities([Compact(), Standard()])].
do := [render_visual_rectangle()].
golden := expected_geometry(compact(visual_height_pt(20.0), top_offset_pt(2.0)), standard(visual_height_pt(24.0), top_offset_pt(0.0))).
tolerance := exact.
expect := [compact_visual_height_pt == 20.0, compact_top_offset_pt == 2.0, standard_visual_height_pt == 24.0, standard_top_offset_pt == 0.0].
```

### REQ-UI-201 — Control state model

- **Statement:** Every control's visuals are a pure function of `ControlState` and the token set, with the precedence of section 1.2.
- **Priority:** must

#### AC-UI-201.1 — Precedence

- **Criterion:** A unit test enumerates all 64 combinations of the six `ControlState` booleans and asserts the rendered fill token equals the table of section 1.2 for each (disabled wins over pressed and hovered; pressed wins over hovered).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, control_state,
        holds(ui.rendered_fill_token(S) == ( (\+ enabled(S)) -> "disabled_bg" ; pressed(S) -> "pressed" ; hovered(S) -> "hover" ; "raised" ))).
evidence := exhaustive.
```

### REQ-UI-202 — Button

- **Statement:** Buttons follow section 2.
- **Priority:** must

#### AC-UI-202.1 — Minimum width

- **Criterion:** A button with a one-character label is 56 pt wide in Compact.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [button(label_chars(1)), density(Compact())].
do := [render_button()].
golden := expected_geometry(button_width_pt(56.0)).
tolerance := exact.
expect := [button_width_pt == 56.0].
```

#### AC-UI-202.2 — Activation keys

- **Criterion:** With keyboard focus, Space and Enter each dispatch the button's command exactly once (ui-interaction count = 1); Escape dispatches nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [button_with_keyboard_focus(), command_dispatch_counter()].
do := [key("Space"), key("Enter"), key("Escape")].
expect := [dispatch_count_after_space == 1, dispatch_count_after_enter == 1, dispatch_count_after_escape == 0].
```

#### AC-UI-202.3 — Destructive label

- **Criterion:** A Destructive button's label is `error` in the default state and `text_primary` in the hover and pressed states, in both themes (golden pixel sampling of the glyph interiors).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [button(role(Destructive())), themes([Dark(), Light()]), states([Default(), Hover(), Pressed()])].
do := [render_button_and_sample_glyph_interiors()].
golden := expected_label_colour(default("error"), hover("text_primary"), pressed("text_primary")).
tolerance := exact.
expect := [label_colour(Default()) == "error", label_colour(Hover()) == "text_primary", label_colour(Pressed()) == "text_primary"].
```

### REQ-UI-203 — Icon buttons and toggles

- **Statement:** Icon buttons follow section 3. An icon button constructed without a tooltip is rendered disabled and its error is recorded; it is never rendered enabled.
- **Priority:** must

#### AC-UI-203.1 — Tooltip mandatory

- **Criterion:** Constructing an icon button with an empty tooltip returns a control in the disabled state, and the UI boundary function `eidovra-ui::diag::record` receives `err:ui.tooltip_missing` with the control identifier, in every build profile; no panic occurs. A unit test asserts the disabled state and the recorded code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ui.build_profile,
        holds(ui.control_state(ui.icon_button_with_empty_tooltip(P)) == Disabled()
              and ui.diag_records(P) == [Record("ui.tooltip_missing", ui.control_id(ui.icon_button_with_empty_tooltip(P)))]
              and (\+ ui.panics(ui.icon_button_with_empty_tooltip(P))))).
evidence := exhaustive.
```

#### AC-UI-203.2 — Toggle accent

- **Criterion:** An on toggle icon button has fill `accent` (`#3D8BD9` dark, `#1F6FD1` light) and glyph colour `on_accent`, verified by golden pixel sampling at the glyph's interior pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [icon_button_toggle(On()), themes([Dark(), Light()])].
do := [render_icon_button_and_sample_glyph_interiors()].
golden := expected_colours(fill("accent", dark("#3D8BD9"), light("#1F6FD1")), glyph("on_accent")).
tolerance := exact.
expect := [sampled_fill(Dark()) == theme.dark.accent, sampled_fill(Light()) == theme.light.accent, sampled_glyph(Dark()) == theme.dark.on_accent, sampled_glyph(Light()) == theme.light.on_accent, theme.dark.accent == "#3D8BD9", theme.light.accent == "#1F6FD1"].
```

### REQ-UI-204 — Checkbox and radio

- **Statement:** Checkboxes and radio items follow section 4; no switch control exists.
- **Priority:** must

#### AC-UI-204.1 — Box size

- **Criterion:** The checkbox box is 14 x 14 pt in both densities at UI scale 1.0.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [checkbox(), densities([Compact(), Standard()]), ui_scale(1.0)].
do := [render_checkbox_box()].
golden := expected_geometry(box_size_pt(14.0, 14.0)).
tolerance := exact.
expect := [box_width_pt == 14.0, box_height_pt == 14.0].
```

#### AC-UI-204.2 — No switch

- **Criterion:** The component catalogue contains no control with role `Switch`, verified by static search of the catalogue table in `components/index.md`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, catalogue_control, holds(ui.accesskit_role(C) \== Switch())).
evidence := static("static search of the catalogue table in components/index.md").
```

### REQ-UI-205 — Dropdown

- **Statement:** Dropdowns follow section 5, including the keyboard table and the room test.
- **Priority:** must

#### AC-UI-205.1 — Keyboard table

- **Criterion:** For each row of the keyboard table in section 5, a ui-interaction test presses the listed key in the listed state and asserts the expected state change, with zero unexpected state changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [keyboard_table("controls.md section 5", all_rows), dropdown_in_row_state()].
do := [for_each_row(key(row_key))].
expect := [state_after_row == row_effect, unexpected_state_changes == 0].
```

#### AC-UI-205.2 — Type-ahead window

- **Criterion:** Typing "b" then "a" with `now_ms` values differing by 499 ms selects the first item beginning with "ba"; with a difference of 501 ms the search restarts from "a". The test drives `now_ms` explicitly.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dropdown_with_items_beginning_ba_and_a(), now_ms_driven()].
do := [type_sequence(("b", 0), ("a", 499)), type_sequence(("b", 0), ("a", 501))].
expect := [selected_after_499_ms == first_item_beginning_with("ba"), selected_after_501_ms == first_item_beginning_with("a")].
```

#### AC-UI-205.3 — Popup visible rows

- **Criterion:** A popup of 20 items shows exactly 12 rows and a scrollbar, at Compact row height 20 pt (popup content height 240 pt).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [dropdown_popup(items(20)), density(Compact())].
do := [open_popup_and_render()].
golden := expected_geometry(visible_rows(12), scrollbar(true), row_height_pt(20.0), content_height_pt(240.0)).
tolerance := exact.
expect := [visible_rows == 12, scrollbar_shown == true, row_height_pt == 20.0, popup_content_height_pt == 240.0].
```

#### AC-UI-205.4 — Room test

- **Criterion:** With the field 100 pt above the window bottom and a popup of 12 rows (240 pt) needed, the popup opens above the field; with 400 pt below it opens below (ui-interaction).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dropdown_popup(rows(12), height_pt(240.0)), field_above_window_bottom_pt(100.0), field_above_window_bottom_pt(400.0)].
do := [open_popup_in_each_case()].
expect := [popup_side_at_100_pt == Above(), popup_side_at_400_pt == Below()].
```

#### AC-UI-205.5 — Value not in list

- **Criterion:** A dropdown whose owner value is not one of its items (3 generated values, including one off by a case) shows the owner value in `error` text with the message of `err:ui.value_not_in_list` (section 5, Errors), offers no change until a valid item is chosen and reports `err:ui.value_not_in_list` once per construction, with 0 commands dispatched.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dropdown_owner_values_not_in_items(generated(3), includes_case_off_by_one(true))].
do := [construct_dropdown_for_each_value(), attempt_change_before_valid_choice(), choose_valid_item()].
expect := [field_text == owner_value, field_text_colour == "error", message == "err:ui.value_not_in_list", changes_offered_before_valid_choice == 0, value_not_in_list_reports_per_construction == 1, commands_dispatched == 0].
```

### REQ-UI-206 — Text field

- **Statement:** Text fields follow section 6, including the focus-loss rule.
- **Priority:** must

#### AC-UI-206.1 — Escape reverts

- **Criterion:** Typing into a text field and pressing Escape restores the value present at focus time and dispatches no command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_field_with_value_at_focus(), typed_text()].
do := [press_key("Escape")].
expect := [value_restored == value_present_at_focus_time, commands_dispatched == 0].
```

#### AC-UI-206.2 — Enter commits once

- **Criterion:** Enter after a changed valid value dispatches exactly one command; Enter with an unchanged value dispatches none; Enter with an invalid value keeps edit mode and dispatches none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_field_changed_valid(), text_field_unchanged(), text_field_invalid()].
do := [press_key_in_each_case("Enter")].
expect := [commands_after_changed_valid == 1, commands_after_unchanged == 0, commands_after_invalid == 0, invalid_keeps_edit_mode == true].
```

#### AC-UI-206.3 — Focus loss with invalid value

- **Criterion:** Moving focus away from a text field holding an invalid value dispatches no command, shows the field's value as it was at edit entry, and moves the focus to the next control in the same frame. Moving focus away from a valid changed value dispatches one command before the focus moves.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_field_invalid_value(), text_field_valid_changed_value()].
do := [move_focus_to_next_control_each_case()].
expect := [invalid_commands == 0, invalid_shows_value_at_edit_entry == true, invalid_focus_moves_in_same_frame == true, valid_commands_before_focus_moves == 1].
```

#### AC-UI-206.4 — Over-long input

- **Criterion:** Pasting a 4097-character and a 10 000-character text into a text field keeps the first `TEXT_MAX_CHARS` (4096) characters and reports `err:ui.text.too_long` once for each paste, with 0 commands dispatched before Enter.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pasted_text(chars(4097)), pasted_text(chars(10000)), limit("TEXT_MAX_CHARS", 4096)].
do := [paste_each_text_into_text_field()].
expect := [kept_chars_per_paste == 4096, reports_per_paste("ui.text.too_long") == 1, commands_before_enter == 0].
```

### REQ-UI-219 — Accessible names

- **Statement:** Every control exposes an accessible name and role per the component's section; icon-only controls take the name from their command label.
- **Priority:** must

#### AC-UI-219.1 — Names non-empty

- **Criterion:** For every control in the catalogue, the AccessKit node has a non-empty name and the role listed in its section; a test walks the accessibility tree of a rendered catalogue screen. Each role is a variant of the accesskit 0.25.2 `Role` enum and appears in the role table of `frontend/design-system/egui-mapping.md` section 8.1.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [rendered_catalogue_screen(all_controls), accesskit_tree_walk()].
do := [walk_accessibility_tree()].
expect := [every_node_name_non_empty == true, node_role_equals_section_role == true, every_role_in_accesskit_0_25_2_role_enum == true, every_role_in_egui_mapping_section_8_1 == true].
```

### REQ-UI-221 — Mixed value

- **Statement:** Value controls show the em dash for mixed values and set all selected items on edit.
- **Priority:** must

#### AC-UI-221.1 — Mixed display

- **Criterion:** A mixed numeric field, text field and colour swatch show `—` (U+2014) in `text_secondary` in a golden rendering.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [mixed_numeric_field(), mixed_text_field(), mixed_colour_swatch()].
do := [render_mixed_values()].
golden := expected_mixed_display(text("—"), colour("text_secondary")).
tolerance := exact.
expect := [each_mixed_display_text == "—", each_mixed_display_colour == theme.dark.text_secondary].
```

#### AC-UI-221.2 — Single command for mixed edit

- **Criterion:** Entering a value in a mixed field over three selected items dispatches one command whose payload lists all three targets.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [mixed_field_over_selected_items(3)].
do := [enter_value_in_mixed_field()].
expect := [commands_dispatched == 1, command_payload_targets == 3].
```

### REQ-UI-222 — Colour picker

- **Statement:** The colour picker follows section 8, including the HSV formulas of section 18.
- **Priority:** must

#### AC-UI-222.1 — Picker round trip

- **Criterion:** Opening the picker on a colour, changing nothing and closing dispatches no command; opening, typing the same hex value and closing dispatches no command; a changed hex value dispatches one command with that exact encoded RGBA.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [colour_picker_opened_on(colour), hex_value_changed_to(new_hex)].
do := [open_and_close_without_change(), open_type_same_hex_and_close(), open_change_hex_and_close()].
expect := [no_change_commands == 0, same_hex_commands == 0, changed_hex_commands == 1, changed_command_encoded_rgba == exact_encoded_rgba].
```

#### AC-UI-222.2 — Display equals value

- **Criterion:** For every encoded RGB triple `(r, g, b)` with each channel in 0..=255 (16,777,216 triples), the HSV conversion of section 18 followed by the RGB conversion of section 18 returns the same integer triple. The test is exhaustive over all 16,777,216 triples in one unit test.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, rgb8_triple, holds(ui.hsv_to_rgb(ui.rgb_to_hsv(T)) == T)).
evidence := exhaustive.
```

#### AC-UI-222.3 — Bar keyboard

- **Criterion:** On the hue bar, Right changes the hue by 1 degree and Shift+Right by 10 degrees, each dispatching one `Execute` command; on the alpha bar, Right changes alpha by 1 and Shift+Right by 10 (ui-interaction).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [hue_bar_focused(), alpha_bar_focused()].
do := [key_on_hue_bar("Right"), key_on_hue_bar("Shift+Right"), key_on_alpha_bar("Right"), key_on_alpha_bar("Shift+Right")].
expect := [hue_change_degrees(Right) == 1, hue_change_degrees(ShiftRight) == 10, alpha_change(Right) == 1, alpha_change(ShiftRight) == 10, execute_commands_per_key == 1].
```

## 10. Invariants

### INV-UI-200 — No command in a control

- **Statement:** A control component never reads or writes document state; it reads its inputs and emits a dispatch request for a command owned elsewhere.
- **Verification:** static-analysis

```formal
statement := all(C, control_component, holds(array.len(ui.document_state_accesses(C)) == 0)).
evidence := static("static analysis of the control component sources of the eidovra-ui crate for reads and writes of document state").
```

## 11. Testing requirements

- TEST-UI-010 verifies AC-UI-200.1, AC-UI-200.2 (golden-image of the control catalogue).
- TEST-UI-011 verifies AC-UI-201.1, AC-UI-203.1 (unit).
- TEST-UI-012 verifies AC-UI-202.1, AC-UI-202.2, AC-UI-205.1, AC-UI-205.2, AC-UI-205.4, AC-UI-205.5, AC-UI-206.1, AC-UI-206.2, AC-UI-206.3, AC-UI-206.4, AC-UI-221.2, AC-UI-222.1, AC-UI-222.3 (ui-interaction).
- TEST-UI-013 verifies AC-UI-202.3, AC-UI-203.2, AC-UI-204.1, AC-UI-205.3, AC-UI-221.1 (golden-image).
- TEST-UI-014 verifies AC-UI-204.2, INV-UI-200 (static-analysis).
- TEST-UI-015 verifies AC-UI-219.1 (ui-interaction over the accessibility tree).
- TEST-UI-016 verifies AC-UI-222.2 (unit, exhaustive).

### TEST-UI-010 — Control geometry golden set

- **Verifies:** AC-UI-200.1, AC-UI-200.2
- **Method:** golden-image of the catalogue in both densities.

### TEST-UI-011 — State precedence and icon button tooltip

- **Verifies:** AC-UI-201.1, AC-UI-203.1
- **Method:** unit.

### TEST-UI-012 — Control interaction

- **Verifies:** AC-UI-202.1, AC-UI-202.2, AC-UI-205.1, AC-UI-205.2, AC-UI-205.4, AC-UI-205.5, AC-UI-206.1, AC-UI-206.2, AC-UI-206.3, AC-UI-206.4, AC-UI-221.2, AC-UI-222.1, AC-UI-222.3
- **Method:** ui-interaction.

### TEST-UI-013 — Control visuals

- **Verifies:** AC-UI-202.3, AC-UI-203.2, AC-UI-204.1, AC-UI-205.3, AC-UI-221.1
- **Method:** golden-image.

### TEST-UI-014 — No switch and no command in controls

- **Verifies:** AC-UI-204.2, INV-UI-200
- **Method:** static-analysis.

### TEST-UI-015 — Accessibility tree

- **Verifies:** AC-UI-219.1
- **Method:** ui-interaction.

### TEST-UI-016 — Colour round trip

- **Verifies:** AC-UI-222.2
- **Method:** unit, exhaustive over 16,777,216 triples.

## 12. Edge cases

- A dropdown with zero items: the field shows the empty string and opens no popup.
- A text field with a 10 000-character value: the field scrolls horizontally; the widget keeps a
  character cap of `TEXT_MAX_CHARS` (4096) on input (longer pastes are truncated with the error
  `err:ui.text.too_long`, "Too long").
- An icon button in a 20-pt-wide container: the slot is 24 pt and the container clips it.

## 13. Resource constraints

Popups are created on open and dropped on close; no popup persists. Text field history is the
platform's, not the component's.

## 14. Platform considerations

- Clipboard access goes through the platform clipboard effect (PLAT). In the browser, the clipboard
  is available only in response to a user gesture; the component issues the paste request on key
  press, which is a gesture.
- Keyboard: Mod is Ctrl on Windows and Linux and Cmd on macOS (ADR-0497).

## 15. Security considerations

Text entered into fields is data. It is never interpreted as a command, expression or markup.

## 16. Interaction behaviour

Sections 1.3, 2 to 8. Focus order follows the layout order of the surface; the catalogue does not
change it.

## 17. Error behaviour

Invalid input keeps the field in edit with the error state (section 6). A dispatched command that
fails returns its error to the owner, which displays it through the notification surface of the
shell; the control then shows the value of the document as the owner reports it. Component errors are
the identifiers of `index.md` section 13.

## 18. Mathematical semantics

HSV display conversion for the colour picker. Inputs are encoded integers `r, g, b` in 0..=255.
Let `R = r / 255`, `G = g / 255`, `B = b / 255` in `f64`, `M = max(R, G, B)`, `m = min(R, G, B)`,
`C = M - m`.

- Value: `V = M`.
- Saturation: `S = 0` if `M = 0`, else `C / M`.
- Hue in degrees: `H = 0` if `C = 0`; else if `M = R`: `60 * ((G - B) / C mod 6)`; else if `M = G`:
  `60 * ((B - R) / C + 2)`; else `60 * ((R - G) / C + 4)`. If `H < 0`, add 360.

The picker places the square marker at `(S, V)` and the hue marker at `H`. Display colours are not
rounded further.

Inverse (display back to RGB): `C = V * S`, `X = C * (1 - |(H / 60) mod 2 - 1|)`, `m = V - C`, and
`(R', G', B')` is `(C, X, 0)`, `(X, C, 0)`, `(0, C, X)`, `(0, X, C)`, `(X, 0, C)` or `(C, 0, X)` for
`floor(H / 60) mod 6` equal to 0, 1, 2, 3, 4 or 5. Each channel is
`round_half_even((channel' + m) * 255)` (contracts.md section 10 item 7).

Round trip: the forward values are exact multiples of `1/255` up to a rounding error of at most
`10^-12`, which is far below the `0.5` rounding distance, so every channel returns to its integer.
AC-UI-222.2 verifies this exhaustively.

## 19. Testing requirements

See section 11.

## 20. Acceptance criteria

The `AC-UI-2xx` headings of section 9 in this file.
