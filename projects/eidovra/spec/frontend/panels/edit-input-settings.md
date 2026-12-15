# Pen and touch settings panel

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2116. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/pt-input.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Pen and touch (`ui:panel.input_settings`)

Sets the stylus pressure curve and the touch gestures. Both are preferences of this machine, not part of any document. The panel shows the live raw and curved pressure of the current pen and a scribble area that draws with the curve without sending any command.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.input_settings` | Pen and touch | right | no | no | `panels/` (edit) |

### Layout (px)

```
+-- Pen and touch ---------------------------------------------- [Reset] ----+ 24
| Pressure curve   [Linear v]                                                  | 24
|  +----------------------------+   Dead zone [ 0 ]  Saturation [ 100 ]       | 160
|  |        curve editor        |   Raw 0.42  Curved 0.55                      |
|  +----------------------------+                                              |
|  Test area: [ scribble ........................................ ]           | 64
+-------------------------------------------------------------------------------+
| Touch gestures                                                                | 24
| Two-finger tap       [Undo v]        Three-finger tap  [Redo v]                | 24
| Pinch                [Zoom v]        Two-finger drag   [Pan v]                  | 24
| Three-finger swipe L [Previous frame v]  R [Next frame v]                      | 24
| Tap time [250] ms  Slop [10] px  Long press [500] ms  Settle [60] ms            | 24
| Palm radius [0] px   [x] Ignore touch while a pen is near                       | 24
+-------------------------------------------------------------------------------+
```

The curve editor is 160 by 160 px; control points are 8 by 8 px with 22 by 22 hit areas; points are clamped between their neighbours in the editor so no invalid curve is sent. Gesture rows are `PROP_ROW_H` 24 px with drop-downs `FIELD_H` 24 px. The test area is 64 px high and shows the scribble in the `text` token colour.

**Text table: ui:panel.input_settings.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_pen(Device)` | `"No pen detected. The curve applies when a pen with pressure is used."` | `-` | `REQ-UI-2116` |
| 2 | `loading(Readout)` | `"Loading"` | `-` | `REQ-UI-2116` |
| 3 | `error(Readout, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2116` |
| 4 | `no_pointer_device(Device)` | `"Connect a pointer device to use the test area."` | `-` | `REQ-UI-2116` |
| 5 | `at_defaults(Settings)` | `"Settings are already at their defaults."` | `-` | `REQ-UI-2116` |
| 6 | `true` | `"Pressure {raw} becomes {curved}"` | `-` | `REQ-UI-2116` |

Six states: ready (row 6), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (rows 4 to 5), and the panel-specific states (no rows: the file shows no panel-specific message).

### Data source

- `qry:input.get` for the stored curve and touch profile.
- `qry:input.pressure_map` for the curve preview and the live raw to curved readout.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Preset drop-down | `cmd:input.pressure_set` `{ curve }` with the preset points | Always |
| Curve points drag | `cmd:input.pressure_set` `{ curve }` on release | Always |
| Dead zone and saturation fields | `cmd:input.pressure_set` `{ curve }` | Always |
| Gesture drop-downs and thresholds | `cmd:input.touch_set` `{ profile }` | Always |
| Palm radius, ignore-with-pen toggle | `cmd:input.touch_set` `{ profile }` | Always |
| Reset | `cmd:input.reset` `{ which: Both }` | The settings differ from the defaults |
| Test area | Session only; sends no command | A pointer device exists |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

No selection is read or written.

### States

| State | Text |
|---|---|
| No pen | row 1 of the text table |
| Duplicate binding | The refusal line of `err:input.duplicate_binding` inline; the profile is unchanged |
| Invalid curve | Blocked in the editor; `err:input.invalid_curve` is shown only if a value is typed outside the range |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Reset curve | `cmd:input.reset` `{ which: Pressure }` | The curve is not the default |
| Reset gestures | `cmd:input.reset` `{ which: Touch }` | The profile is not the default |

### Keyboard

Keymap context: `Panel:input_settings` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Arrow keys on a curve point | Move the point by 1 percent (Shift 10) and send on key release |
| Tab | Next control |
| Escape | Cancel a drag and send nothing |

### Accessibility

The curve editor is a `slider` group whose points are focusable and announce their x and y in percent; the test area is named "Pressure test area". Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2116 — Settings are preferences, one command per edit
- **Statement:** Each edit of the panel sends one `cmd:input.*` command on release; the test area and the live readout send none; no document history entry or revision is created.
- **Priority:** must

#### AC-UI-2116.1 — Edits and history
- **Criterion:** Dragging curve point 1 sends one `cmd:input.pressure_set` on release; scribbling 200 samples in the test area sends 0 commands; none of these changes the document history length.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("empty"), panel("ui:panel.input_settings"), simulated_pen()].
do := [drag_point(1, to(0.25, 0.6)), scribble(200)].
expect := [commands_sent == ["cmd:input.pressure_set"], history_entries_added == 0].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.settings.pen_and_touch` | Pen and touch... | `cmd:panel.open { panel: input_settings }` | — | `always` | — | Opens the Pen and touch panel. |

## Tests

### TEST-UI-2116 — Settings are preferences, one command per edit
- **Verifies:** AC-UI-2116.1
- **Method:** ui-interaction

