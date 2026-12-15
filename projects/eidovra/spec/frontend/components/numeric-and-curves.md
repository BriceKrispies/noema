# Numeric fields, sliders, curve widget and timeline cells

Dimensions and colours reference `../design-system/tokens.md`, `color.md` and the component metrics
table `index.md` section 6.1. Shared control rules (slot, states, keyboard basics, mixed value) are in
`controls.md` sections 1 and 7. Gesture previews are `UiState.interaction` values (rulings-r1 R11.1), not commands.

## 1. Numeric drag field

### ui:control.numeric_field — Numeric drag field

### 1.1 Anatomy

A visual field (fill `sunken`, border `control_border`, radius 2, height `control_visual_h`) with:
the value text right-aligned in the `numeric` token (12 pt), and an optional unit suffix in `small`
`text_secondary`, separated by one space. Left and right padding `TEXT_FIELD_PAD_PT` (4 pt). The field
has no buttons: adjustment is by drag, keys or typing.

### type:NumericField

- **Owner:** UI

```rust
pub struct NumericField {
    pub value: NumericValue,           // Value(f64) or Mixed
    pub min: Option<f64>,
    pub max: Option<f64>,
    pub step: f64,                     // finite and > 0, default 10^-decimals
    pub decimals: u8,                  // 0..=6
    pub unit: FieldUnit,
}

pub enum NumericValue { Value(f64), Mixed }

pub enum FieldUnit { None, Pixels, Percent, Degrees, Metres, Seconds, Milliseconds }
```

Rules on construction: `min <= max` when both are present; `step` is finite and greater than zero;
`decimals <= 6`. A violated rule makes the field **read-only**: it shows the value (or `—` for a
`Mixed` value), dispatches nothing, and records `err:ui.numeric.invalid_config` through
`eidovra-ui::diag::record`. There is no fallback configuration. `min == max` is a valid configuration
and is read-only (section 8).

A non-finite owner value (NaN or infinity) is not stored: the field shows `—` and is read-only, and
records `err:ui.numeric.non_finite` (contracts.md section 10 item 4). The component keeps no last
valid value.

Unit display (`FieldUnit` to suffix): `None` "", `Pixels` "px", `Percent` "%", `Degrees` "°",
`Metres` "m", `Seconds` "s", `Milliseconds` "ms". The suffix is attached without a space for `%`
and `°` (for example `50%`, `45°`) and with one space for the others (`12 px`).

Value text: formatted with exactly `decimals` digits after the point, rounding half to even
(contracts.md section 10 item 7); thousands separators are never shown.

### 1.2 Drag sensitivity

- Drag begins when the pointer moves at least `NUM_DRAG_START_PT` (2 pt) from the press point while
  the button is held. A press released before that is a click: it enters text edit mode (section 1.5).
- `dx` is the horizontal pointer displacement in logical points since the press point. Vertical
  displacement is ignored, so a drag never changes the value by moving up or down.
- Multiplier `m` from the modifiers held at each frame:

| Modifier | m |
|---|---|
| none | 1 |
| Shift | 0.1 (fine) |
| Mod (Ctrl on Windows and Linux, Cmd on macOS, ADR-0497) | 10 (coarse) |
| Shift and Mod together | 1 |

- Value: `v = round(clamp(v0 + dx * step * m, min, max), decimals)` where `v0` is the value at the
  press (recorded at drag start, not updated per frame, so the value never drifts).
- The arithmetic is computed in `f64`. If `v0 + dx * step * m` is not finite (overflow from a large
  `step`, `dx` or modifier product) and no bound clamps it, the drag result is `v0` and
  `err:ui.numeric.non_finite` is recorded for that frame.
- At 1 pt per step and no modifier, the field changes by `step` for each logical point moved.
  Example: `step = 1`, `dx = 100` gives `v0 + 100`. With Shift, `dx = 100` gives `v0 + 10`.
- For a `Mixed` field, `v0` is the value of the first selected item.

### 1.3 Keyboard

| Key | Effect |
|---|---|
| Up, Right | `v + step * m` (clamped) |
| Down, Left | `v - step * m` (clamped) |
| PageUp, PageDown | `v ± 10 * step`, clamped |
| Home, End | `min`, `max` when defined; otherwise no effect |
| Enter, F2 | enter text edit |
| Escape | cancel an active drag; otherwise no effect |

Up and Down are the primary keys; Left and Right are provided for horizontal layouts.

### 1.4 Preview and commit

- While dragging, `UiState.interaction` holds `InteractionState::Panel { gesture: PanelGesture::FieldScrub { field, start, preview } }`
  (`application-shell/view-models.md` section 6; `interactions/state-machines.md` section 1.3; rulings-r1 R11.1),
  with `start` equal to `v0`. The machine keeps the press point and the last pointer point, so the drag is replayable as data. The preview value is `apply_preview` of that gesture: a pure function of `v0`, `dx` and the
  modifiers. The viewport and property panels show the preview from `UiState.interaction`. **No command
  is dispatched during the drag.**
- On release, one command with `ExecutionMode::Execute` and the final value is dispatched, when the
  value differs from `v0`. This is the single undo entry of the drag.
- Escape during a drag discards the gesture and dispatches nothing; the visuals return to `v0`.
- Each Up, Down, PageUp or PageDown press dispatches one `Execute` command. Repeated presses from
  key auto-repeat are each a command; the undo grouping of repeated key presses is decided by the
  history owner (PER) and is listed in `frontend/design-system/_interfaces.md`.

### 1.5 Text entry

- Entering text edit shows the stored value rounded to `decimals` digits, with no unit, and selects
  all. A stored value with more digits than `decimals` is shown rounded; the stored value is unchanged
  until a commit.
- Accepted input: an optional `-` or `+`, digits, at most one `.` (decimal point, never a comma),
  optionally followed by the unit suffix of section 1.1 with optional whitespace. Input is at most
  16 characters. Scientific notation is not accepted.
- Enter commits: the parsed value is clamped to `[min, max]`, rounded to `decimals`, and dispatched
  as one `Execute` command when it differs from the current value.
- Escape reverts to the value at edit entry with no command.
- Focus loss commits a valid parsed value, as Enter does. An unparseable value on focus loss is
  reverted to the value at edit entry with no command, and the focus change proceeds
  (`controls.md` section 6).
- Unparseable input while the field is in edit mode keeps the field in edit mode with the error state
  and the message of `err:ui.number.invalid` ("Enter a number", `controls.md` section 1.4).
- A value outside `[min, max]` is clamped silently, and the displayed value after commit is the
  clamped one.

### 1.6 Mixed

A mixed field shows `—` (`controls.md` section 7). Keys and drag start from the first selected
item's value. The first change sets every selected item to the new value in one command.

### 1.7 Accessibility

AccessKit role `SpinButton` with the numeric value, the minimum and maximum when defined, and the
unit as description. Name is the property label.

### 1.8 State table

| State | Visual |
|---|---|
| Default | `sunken` fill, `control_border` |
| Hover | `sunken` fill, `control_border`, cursor change only (the drag affordance) |
| Pressed or dragging | the value shows the preview; border `control_border` |
| Focused | focus outline (`tokens.md` section 10) |
| Disabled | `disabled_bg`, value in `text_disabled`, no interaction |
| Error | `error` border and error line of section 1.5 |
| Mixed | `—` in `text_secondary` |
| Read-only (invalid config, non-finite value, `min == max`) | value in `text_secondary`, no interaction |

## 2. Slider

### ui:control.slider — Slider

### 2.1 Anatomy and dimensions

- Rail: height `SLIDER_RAIL_PT` (4 pt), horizontal length `SLIDER_LEN_PT` (120 pt) or the container
  width if larger, fill `sunken`, 1 pt `divider` border, radius 0.
- Filled part: `accent` (item 6 of the accent-role list), from the rail start to the handle centre,
  height 4 pt, inside the rail.
- Handle: `SLIDER_HANDLE_W_PT` (8 pt) wide and `SLIDER_HANDLE_H_PT` (16 pt) tall (both densities), fill
  `raised`, 1 pt `control_border` border, radius 2; hover `hover`; pressed `pressed`; focus outline per
  `tokens.md` section 10.
- Pointer target: the 24 pt slot across the full rail length (`tokens.md` section 5.2). A press on the
  rail sets the value, so the handle needs no separate target.
- Slot height 24; the rail is centred in the slot.
- Numeric value readout to the right of the rail uses the `numeric` token, with the `NumericField`
  unit rules of section 1.1 (read-only text).

### 2.2 Mapping

Let `h = SLIDER_HANDLE_W_PT / 2` (4 pt) and `rail_w = rail length - SLIDER_HANDLE_W_PT` (the travel of
the handle centre). The handle centre is at `x = rail_x0 + h + t * rail_w`, where
`t = (v - min) / (max - min)`. At `t = 0` the centre is `h` from the rail start, so the handle lies
inside the rail at both ends. The inverse for pointer input:
`v = min + clamp((px - rail_x0 - h) / rail_w, 0, 1) * (max - min)`, rounded to `decimals`.

When `min == max` the slider is read-only (section 8).

### 2.3 Pointer

- Press on the rail jumps the value to the pointer position (the press is also the start of a drag,
  so the value follows the pointer while held).
- Drag uses the absolute pointer position, not relative `dx`, so the handle is under the pointer.
- Shift during a drag uses relative `dx` times 0.1 from the press value (fine adjustment).
- Preview and commit rules of section 1.4 apply (gesture state, one command on release).

### 2.4 Keyboard

Left and Down decrease by `step`; Right and Up increase by `step`; Shift multiplies by 0.1 and Mod
by 10, as for drag; PageUp and PageDown change by 10% of `max - min`; Home and End set min and max.
Escape cancels an active drag.

### 2.5 Accessibility

AccessKit role `Slider` with `min`, `max`, `value` and `value_step` set to `step`.

### 2.6 State table

| State | Visual |
|---|---|
| Default | rail `sunken`, handle `raised` |
| Hover | handle `hover` |
| Pressed or dragging | handle `pressed`; the filled part shows the preview |
| Focused | focus outline on the handle |
| Disabled | rail `divider` fill, handle `disabled_bg`, readout in `text_disabled` |
| Error | not applicable: the owner validates the value before it reaches the slider |
| Mixed | handle hidden, readout `—` in `text_secondary`, press and keys set all selected items |
| Read-only (`min == max`) | handle at the rail start, no interaction |

## 3. Curve widget

### ui:control.curve — Curve widget

### 3.1 Anatomy

- Plot area: minimum `CURVE_MIN_W_PT` x `CURVE_MIN_H_PT` (160 x 96 pt); fills the container otherwise.
  Background `sunken`, 1 pt `divider` border, radius 0.
- Value range: when the view is not zoomed, the value range is the span of the curve's key values
  padded by 10 % of the span on each side. If the span is 0, the range is the key value plus and
  minus 1. With no keys the range is -1 to 1.
- Value grid: 1 pt `divider` lines at `CURVE_MAJOR_DIVS` (4) equal divisions of the value range.
- Time grid: lines at frame boundaries when the zoom gives at least 8 pt per frame; otherwise lines
  every 5 frames. Grid colour is `divider`.
- Zoom limits: time zoom is between 2 and 200 pt per frame, default 16 pt per frame. Value zoom is a
  factor between 0.01 and 100 of the fitted value range. A zoom request outside these limits is
  clamped to the limit.
- Axis labels: `numeric_small`, `text_secondary`, 4 pt inside the plot at left and bottom edges.
- Curve line: 1 pt `text_primary` polyline through evaluated samples, one sample per pixel column.
- Keys: `CURVE_KEY_PT` (6 pt) squares, fill `raised`, 1 pt `control_border`; selected keys fill
  `accent`, border `accent`. Hover fill `hover`.
- Tangent handles (selected key only): `CURVE_TANGENT_PT` (4 pt) squares joined to their key by a
  1 pt `divider` line, fill `raised`.
- Playhead: 1 pt `accent` vertical line at the current time (item 9 of the accent-role list).

### 3.2 Coordinates

The plot maps time `t` (seconds, `TimeUs` as defined by ANI, converted at the widget boundary for
display only) and value `y` to pixels linearly with the zoom and pan of the widget's view state. The
view state is UI session data (not undoable); it resets when the curve's clip changes.

### 3.3 Pointer

| Gesture | Effect |
|---|---|
| Click on a key | select it; Shift adds or removes from the selection; Mod toggles |
| Click on empty plot | clear selection |
| Drag selected keys | move keys: time snapped to whole frames, value unsnapped; Alt disables snapping |
| Drag a tangent handle | edit the tangent; snapping off |
| Mouse wheel | zoom time around the pointer (Mod: zoom value) |
| Middle drag | pan |

Each key, and each tangent handle, has a 24 by 24 pt hit square centred on it (`tokens.md` section
5.2). Dragging keys shows a gesture preview held in `UiState.interaction` (`PanelGesture::CurveDrag { control, what, press, last, preview_dx, preview_dy }` for a key or tangent handle, `application-shell/view-models.md` sections 6 and 6.1) and commits once on release
(section 1.4 rule). Escape cancels. Creating and deleting keys dispatches the animation owner's key
commands; the widget only sends the request.

### 3.4 Keyboard

With focus on the plot: Tab moves between keys; Left and Right move the focused key by one frame,
Shift by ten frames; Up and Down move the focused key's value by one value-grid unit (the minor grid
step), Shift by ten units; Delete requests key removal; Escape clears selection.

### 3.5 Accessibility

The plot is AccessKit role `Group` with a label; keys are children of role `Image` with name "Key at
frame N, value V" (values in the `numeric_small` display format). The curve values are also available
in the property grid of the owning panel, so the canvas is not the only access to data.

### 3.6 State table

| State | Visual |
|---|---|
| Default | keys `raised`, curve `text_primary` |
| Hover (key) | key fill `hover` |
| Selected (key) | key `accent`, tangent handles shown |
| Focused | focus outline on the plot |
| Disabled | plot `disabled_bg`, curve and keys in `text_disabled`, no selection and no drag |
| Error | not applicable: the owner validates curve keys before display |
| Mixed | not applicable: one curve is displayed at a time; multi-selection is a property-panel rule |

## 4. Timeline cell

### ui:control.timeline_cell — Timeline cell

### 4.1 Anatomy and dimensions

A cell is one frame column in one track row. Width `TIMELINE_CELL_W_PT` (12 pt) at zoom 1; height
`timeline_row_h` (20 Compact, 24 Standard). Contents and fills follow `chrome.md` section 8 (cel, tag
band, key marker, selected states). The cell is the pointer target for keys and cels (class E2 of
ADR-0958), and its rectangle is 12 pt wide at zoom 1 by the row height at every UI scale.

### 4.2 Selection

| Gesture | Effect |
|---|---|
| Click | select this cell only |
| Shift-click | select the range from the anchor to this cell in this track |
| Mod-click | toggle this cell |
| Drag across cells | select the rectangle from the press cell to the current cell. The rectangle preview is held in `UiState.interaction` as `PanelGesture::TimelineRect { control, from_track, from_frame, to_track, to_frame }` (`application-shell/view-models.md` sections 6 and 6.1; rulings-r1 R11.1) and changes no selection while the pointer moves; releasing dispatches one `cmd:selection.set` with mode `Replace` and the cells' `SelectionTarget` items. Escape discards the preview and dispatches nothing |
| Click on a key marker and drag | move the key: a gesture preview in `UiState.interaction` (`PanelGesture::TimelineKeyMove { control, key, from_frame, preview_frame }`, view-models.md section 6.1), then one animation key command with `Execute` on release |

Selection is session state (`selection.*`, contracts.md section 9.1), not undoable.

### 4.3 Keyboard

Arrows move the focused cell (Left and Right by one frame, Up and Down by one track); Shift with
arrows extends the selection; Mod with arrows moves the focus without selecting; Space toggles the
selection of the focused cell; Enter activates the cell's primary action (open the cel in the active
panel, or select the key); Escape clears the selection.

### 4.4 Accessibility

Role `Cell` within a `Table`-like grid of the timeline; the name is "Track <name>, frame <N>, <content>"
where content is "empty", "cel", "key" or "tag <name>".

### 4.5 State table

| State | Visual |
|---|---|
| Default | no fill when empty; cel `raised` |
| Hover | empty cell `hover` |
| Pressed | `pressed` |
| Selected | `selection_bg` |
| Focused | focus outline around the cell |
| Disabled | track disabled: cells drawn without fills, no interaction |
| Error | not applicable: cel and key content is owner-validated |
| Mixed | not applicable: a cell is one frame in one track |

## 5. Requirements

### REQ-UI-207 — Numeric drag field

- **Statement:** Numeric drag fields follow section 1 for value, drag, keys, preview, commit and text entry.
- **Priority:** must

#### AC-UI-207.1 — Drag arithmetic

- **Criterion:** With step 1, decimals 0, no bounds, and a press at x = 100, a drag to x = 200 with no modifier gives value v0 + 100; with Shift held for the whole drag gives v0 + 10; with Mod held gives v0 + 1000. A unit test computes these from the formula of section 1.2.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? v0 is not fixed by the text: 'gives value v0 + 100' with no value or domain for v0 (no bounds, step 1). Readings: (a) every finite f64 v0 (all(V0, f64, ...), which needs a sample size the text does not state, or universal); (b) one fixed v0 (concrete). The section 1.2 drag function has no noema block.

#### AC-UI-207.2 — Vertical ignored

- **Criterion:** A drag with dx = 0 and any dy leaves the value at v0 after the drag ends.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field("ui:control.numeric_field", value(v0))].
do := [drag(dx(0), dy(any))].
expect := [value_after_drag_end == v0].
```

#### AC-UI-207.3 — Clamp and round

- **Criterion:** With min 0, max 10, decimals 2, a computed value 10.004 commits as 10.00 and 12.5 commits as 10.00; 0.125 commits as 0.12 (round half to even).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.committed(Some(0.0), Some(10.0), 2, 10.004) == 10.0 and ui.committed(Some(0.0), Some(10.0), 2, 12.5) == 10.0 and ui.committed(Some(0.0), Some(10.0), 2, 0.125) == 0.12).
evidence := concrete.
```

#### AC-UI-207.4 — One undo entry per drag, no command during drag

- **Criterion:** A drag over 50 frames with changes dispatches zero commands during the drag and exactly one `Execute` command on release; the gesture preview of each frame equals `apply_preview` of the gesture start and pointer position.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field("ui:control.numeric_field", value(v0)), drag_frames(50)].
do := [drag(frames(50), each_frame_changes_value)].
expect := [commands_during_drag == 0, execute_commands_on_release == 1, preview_each_frame == apply_preview(gesture_start, pointer_position_each_frame)].
```

#### AC-UI-207.5 — Escape restores

- **Criterion:** Escape during a drag restores v0 in the visuals and dispatches no command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field("ui:control.numeric_field", value(v0))].
do := [begin_drag(), key("Escape")].
expect := [visual_value == v0, dispatched_commands == 0].
```

#### AC-UI-207.6 — Text entry

- **Criterion:** Input "1,5" is rejected with `err:ui.number.invalid` and the field stays in edit mode; input "1.5 px" on a `Pixels` field commits 1.5; input of 17 characters is refused.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [numeric_field("ui:control.numeric_field", unit(pixels))].
do := [enter_edit(), type("1,5"), observe(), clear_input(), type("1.5 px"), commit(), enter_edit(), type(characters(17))].
expect := [rejected_with == Err("ui.number.invalid"), in_edit_mode_after_1_5 == true, committed_value == 1.5, characters_17_refused == true].
```

#### AC-UI-207.7 — Invalid configuration is read-only

- **Criterion:** A field constructed with `min` greater than `max`, with `step` 0, with a NaN step, or with `decimals` 7 is read-only: its drag, keys and text entry dispatch nothing, and `err:ui.numeric.invalid_config` is recorded once per construction.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.invalid_config_outcome(Some(10.0), Some(0.0), 1.0, 2) == ReadOnlyRecorded("ui.numeric.invalid_config")
              and ui.invalid_config_outcome(None(), None(), 0.0, 2) == ReadOnlyRecorded("ui.numeric.invalid_config")
              and ui.invalid_config_outcome(None(), None(), f64.nan(), 2) == ReadOnlyRecorded("ui.numeric.invalid_config")
              and ui.invalid_config_outcome(None(), None(), 1.0, 7) == ReadOnlyRecorded("ui.numeric.invalid_config")).
evidence := concrete.
```

#### AC-UI-207.8 — Non-finite values

- **Criterion:** A NaN owner value renders as `—` read-only and records `err:ui.numeric.non_finite`; a drag whose arithmetic overflows to infinity with no bound leaves the value at v0 and records the same code.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.numeric_display(f64.nan()) == "—" and ui.numeric_read_only(f64.nan()) and ui.recorded_codes(f64.nan()) == ["ui.numeric.non_finite"])
    & all(D, ui.overflowing_drag, holds(ui.drag_result(D) == start_value(D) and ui.drag_recorded_codes(D) == ["ui.numeric.non_finite"])).
evidence := [concrete, universal].
```

### REQ-UI-208 — Slider

- **Statement:** Sliders follow section 2.
- **Priority:** must

#### AC-UI-208.1 — Handle inside rail

- **Criterion:** At min and max, the handle's outer edges are inside the rail's outer edges (handle centre at rail_x0 + 4 pt and rail_x0 + rail_length - 4 pt).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [slider("ui:control.slider"), values([Min(), Max()])].
do := [render_slider()].
golden := expected_geometry(handle_centre_at_min(rail_x0 + 4.0), handle_centre_at_max(rail_x0 + rail_length - 4.0)).
tolerance := exact.
expect := [handle_centre_x(Min()) == rail_x0 + 4.0, handle_centre_x(Max()) == rail_x0 + rail_length - 4.0, handle_outer_edges_inside_rail_outer_edges == true].
```

#### AC-UI-208.2 — Pointer maps to value

- **Criterion:** A press at the rail's horizontal centre sets the value to min + (max - min) / 2 rounded to decimals, within one decimal unit.
- **Verification:** ui-interaction
- **Class:** approximate
- **Tolerance:** one unit of the last decimal place.

```test
kind := ui_interaction.
given := [slider("ui:control.slider")].
do := [press(rail_horizontal_centre)].
expect := [f64.abs(value - (min + (max - min) / 2.0)) =< decimal_unit(decimals)].
```

#### AC-UI-208.3 — Read-only at min equal max

- **Criterion:** With min equal to max, a press, drag and every key dispatch nothing and the handle is drawn at the rail start.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [slider("ui:control.slider"), min_equals_max()].
do := [press(rail), drag(any), every_key()].
expect := [dispatched_commands == 0, handle_position == rail_start].
```

### REQ-UI-209 — Slider and field keyboard

- **Statement:** Keyboard behaviour of sliders and numeric fields matches sections 1.3 and 2.4.
- **Priority:** must

#### AC-UI-209.1 — Key table

- **Criterion:** For each key row of sections 1.3 and 2.4, a ui-interaction test asserts the value change; Home and End with no bounds change nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [key_rows("numeric-and-curves.md sections 1.3 and 2.4"), bounds_cases([defined, undefined])].
do := [for_each_key_row(key(row_key))].
expect := [value_change(row) == row_effect_on_value, enter_f2_enter_text_edit == true, escape_cancels_active_drag == true, home_end_value_change_without_bounds == 0].
```

### REQ-UI-216 — Curve widget

- **Statement:** The curve widget follows section 3 for anatomy, pointer and keyboard.
- **Priority:** must

#### AC-UI-216.1 — Snapping

- **Criterion:** Dragging a key with the pointer at a time between frames 4 and 5 (4.4 frames) commits time 4 frames; holding Alt commits the unsnapped time within 0.5 frames of the pointer.
- **Verification:** ui-interaction
- **Class:** approximate
- **Tolerance:** plus or minus 0.5 frame for the Alt case.

```test
kind := ui_interaction.
given := [curve("ui:control.curve"), key_selected()].
do := [drag_key(pointer_frame(4.4)), drag_key(pointer_frame(4.4), hold("Alt"))].
expect := [committed_frames == 4, f64.abs(alt_committed_frames - 4.4) =< 0.5].
```

#### AC-UI-216.2 — Key keyboard step

- **Criterion:** With one key selected at frame 10, Right moves it to frame 11 and Shift+Right to frame 21; each commits one Execute command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [curve("ui:control.curve"), key_selected(frame(10))].
do := [key("Right"), key("Shift+Right")].
expect := [frame_after_right == 11, frame_after_shift_right == 21, execute_commands_per_key_press == 1].
```

#### AC-UI-216.3 — Value range and zoom limits

- **Criterion:** A curve with keys of values 2 and 6 has the fitted range 1.6 to 6.4 (span 4, padding 0.4). A zoom request of time zoom 0.5 pt per frame is clamped to 2 pt per frame, and 1000 pt per frame to 200.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.fitted_min([2.0, 6.0]) == 1.6 and ui.fitted_max([2.0, 6.0]) == 6.4 and ui.clamp_time_zoom(0.5) == 2.0 and ui.clamp_time_zoom(1000.0) == 200.0).
evidence := concrete.
```

### REQ-UI-217 — Timeline cell selection

- **Statement:** Timeline cells follow section 4.2 and 4.3.
- **Priority:** must

#### AC-UI-217.1 — Range selection

- **Criterion:** Shift-click from frame 3 to frame 9 in one track selects exactly 7 cells in that track and no cells in other tracks.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [timeline("ui:control.timeline_cell"), other_tracks_present()].
do := [click(cell(track_1, frame(3))), shift_click(cell(track_1, frame(9)))].
expect := [selected_cells_in_track == 7, selected_cells_in_other_tracks == 0].
```

#### AC-UI-217.2 — Cell minimum size

- **Criterion:** At zoom 1 and UI scale 1.0, each timeline cell rectangle is 12 pt wide and `timeline_row_h` tall, and each cell's pointer target equals its rectangle.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [timeline("ui:control.timeline_cell"), zoom(1), ui_scale(1.0)].
do := [render_timeline_cells()].
golden := expected_geometry(cell_width_pt(12.0), cell_height_pt(timeline_row_h), pointer_target("equals the cell rectangle")).
tolerance := exact.
expect := [cell_width_pt == 12.0, cell_height_pt == timeline_row_h, pointer_target == cell_rectangle].
```

## 6. Invariants

### INV-UI-201 — Values are finite

- **Statement:** No `NumericField`, slider or curve widget holds a NaN or infinite value in its state, and no computed value is dispatched unless it is finite. Non-finite owner values are not stored and are reported (sections 1.1 and 1.2); out-of-range values are clamped.
- **Verification:** property

```formal
statement := all(W, ui.numeric_widget, holds(array.all(ui.state_values(W), V => f64.finite(V) and ui.within_bounds(W, V))))
    & all(O, f64, holds(f64.finite(O) or (ui.stored_owner_value(O) == None() and ui.recorded_codes(O) == ["ui.numeric.non_finite"])))
    & all(D, ui.dispatch, holds(f64.finite(ui.dispatched_value(D)))).
evidence := [universal, universal, universal].
```

## 7. Testing requirements

- TEST-UI-017 verifies AC-UI-207.1, AC-UI-207.3, AC-UI-207.7, AC-UI-207.8, INV-UI-201 (unit and property: random finite and non-finite inputs).
- TEST-UI-018 verifies AC-UI-207.2, AC-UI-207.4, AC-UI-207.5, AC-UI-207.6, AC-UI-208.2, AC-UI-208.3, AC-UI-209.1 (ui-interaction).
- TEST-UI-019 verifies AC-UI-208.1, AC-UI-217.2 (golden-image).
- TEST-UI-020 verifies AC-UI-216.1, AC-UI-216.2, AC-UI-217.1 (ui-interaction).
- TEST-UI-024 verifies AC-UI-216.3 (unit).

### TEST-UI-017 — Numeric arithmetic and invariants

- **Verifies:** AC-UI-207.1, AC-UI-207.3, AC-UI-207.7, AC-UI-207.8, INV-UI-201
- **Method:** unit and property (random finite and non-finite inputs).

### TEST-UI-018 — Drag, keys and text entry

- **Verifies:** AC-UI-207.2, AC-UI-207.4, AC-UI-207.5, AC-UI-207.6, AC-UI-208.2, AC-UI-208.3, AC-UI-209.1
- **Method:** ui-interaction with a scripted pointer and key sequence.

### TEST-UI-019 — Slider and cell geometry

- **Verifies:** AC-UI-208.1, AC-UI-217.2
- **Method:** golden-image.

### TEST-UI-020 — Curve and timeline interaction

- **Verifies:** AC-UI-216.1, AC-UI-216.2, AC-UI-217.1
- **Method:** ui-interaction.

### TEST-UI-024 — Curve value range

- **Verifies:** AC-UI-216.3
- **Method:** unit.

## 8. Edge cases

- `min == max`: the field and the slider are read-only; drag, keys and text entry dispatch nothing.
- Very large values (beyond 1e15): displayed with `decimals` digits and no exponent; the 16-character
  input limit applies to typing only.
- A curve with a single key: the value range is the key value plus and minus 1 (section 3.1); no
  tangent handles are shown until the key is selected.
- Timeline with zero tracks: the cell grid is empty and shows the empty-state text of the timeline
  panel.

## 9. Resource constraints

Curve evaluation for display: at most one sample per pixel column of the plot, computed per frame
only while the curve is visible; a curve of 10 000 keys is drawn from the samples of the owning
panel's cache, not recomputed per key.

## 10. Platform considerations

Pointer events use the logical coordinate system. Pen pressure does not affect values in these
widgets: drag and handle positions use pointer position only; pen input ownership is in the platform
documents (ADR-0905).

## 11. Security considerations

Typed numeric input is parsed by the bounded parser of section 1.5 and never evaluated as an
expression.

## 12. Interaction behaviour

Sections 1 to 4. Focus order: a numeric field and slider are single focus stops; a curve is one
focus stop with internal key navigation (section 3.4); timeline cells are one focus stop per grid
with arrow navigation.

## 13. Error behaviour

Parse errors show the error state of `controls.md` section 1.4 with `err:ui.number.invalid`.
Invalid configuration and non-finite values are reported and make the field read-only (sections 1.1
and 1.2). A dispatched command that fails returns its error to the owner; the field then shows the
owner's value.

## 14. Mathematical semantics

- Drag: `v = round_dp(clamp(v0 + dx * step * m, min, max))`, `m` from section 1.2.
- Slider mapping: section 2.2.
- Round to decimals: `round_dp(x) = round_half_even(x * 10^dp) / 10^dp` computed in `f64` with the
  rounding rule of contracts.md section 10 item 7.

## 15. Invariants

INV-UI-201 (section 6).

## 16. Testing requirements

Section 7.

## 17. Acceptance criteria

The `AC-UI-2xx` headings of section 5.
