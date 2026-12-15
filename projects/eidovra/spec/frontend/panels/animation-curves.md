# Animation curves

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-405 to REQ-UI-409. The clip model (ANI `Clip`,
`Channel`, `Keyframe`, `AnimCurve`) and its commands are ANI's (`animation/`); this panel is the curve editor
over them.

## ui:panel.animation_curves — Animation curves

A graph editor for the channels of the active clip: value against time, one curve per enabled channel, keys as
handles, tangents as handles. Time is `TimeUs(i64)` (contracts §7.1); the horizontal axis shows seconds. The
panel's channel list is the clip's channel list (the track list of the clip).

### Layout (px)

```
+-- Curves: clip "fox_walk" ---------------------------------- [fit] [snap 1/24 s v] [grid] --+ 24
| Channels          |  value                                                                   |
| [x] root.x        |  ^                                                                       |
| [x] root.y        |  |   . .                                    graph canvas               |
| [ ] spine.rot  ... |  |  .     . .    curve 2px, keys 6×6 square, tangents 4 px circles       |
|  (list 160 px)    |  +-------------------------------------------------------------------> t   |
|                   |  0 s                                  1.0 s                                |
+-------------------+--------------------------------------------------------------------------+
| key 3 of 12 · t 0.458 s · value 1.25 · curve root.y                                          | 20
+-------------------------------------------------------------------------------------------------+
```

- Channel list 160 px wide, rows 20 px; graph canvas flexible; axis labels 12 px font, 24 px margin on left and
  20 px on bottom.
- Keys: 6 × 6 px squares; tangent handles: 4 px circles at 40 px from the key along the tangent when shown.
- Snap grid default 1/24 s. Snap arithmetic (DEF-UI-R1-329): a drop time `t` in seconds gives the grid index
  `k = round_half_even(t × 24)`, and the stored key time is `round_half_even(k × 1 000 000 / 24)` microseconds
  (`TimeUs`). The grid step shown as 41 667 µs is the rounded display of 1 000 000 / 24 = 41 666.67 µs; the step is never
  used in arithmetic, so the stored times are the multiples of the exact 1/24 s grid.
- Value units by channel kind (DEF-UI-R1-330): rotation channels show degrees with 1 decimal (stored in radians,
  `contracts.md` §7.1); translation channels show metres with 3 decimals; scale and other unitless channels show 3 decimals.
  The kind is read from the channel's `ChannelTarget` (ANI).

### Data source

- `qry:clip.get` (channels, targets, timing), `qry:key.list` (keys of a channel), `qry:curve.samples` (sampled
  polyline for drawing, paged by time window), `qry:curve.value` (value at the cursor time), `qry:anim.events`
  for event markers on the time axis.

### Controls

| Control | Command |
|---|---|
| Insert key (double-click on a curve) | `cmd:key.insert` at the snapped time and sampled value |
| Move key (drag) | `cmd:key.move` on release, one envelope per drag |
| Edit key value (field or drag with Shift) | `cmd:key.set_value` |
| Interpolation (per key) | `cmd:key.set_curve` |
| Delete key | `cmd:key.delete` |
| Tangent drag | `cmd:curve.set_tangents` on release |
| Scale time (selection) | `cmd:curve.scale_time` |
| Simplify (channel) | `cmd:curve.simplify` with the tolerance field (linear, px tolerance converted to value units) |
| Channel enabled checkbox | `cmd:clip.set_channel_enabled` |
| Add and remove channel | `cmd:clip.add_channel`, `cmd:clip.remove_channel` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |

Drags follow `common.md` §4.3: one envelope on release; Escape cancels with nothing sent.

### Selection

- Keys are selected in the canvas as `SelectionTarget::Key(Id<Keyframe>)` items of `selection.items` (`frontend/interactions/selection-commands.md`
  §1), with the gestures of `common.md` §5 rule 2. The footer counts them ("3 keys selected").
- The channel checkbox sends `cmd:clip.set_channel_enabled` (undoable, one envelope per click). It is not view state.
  Selecting a channel row (the name, not the checkbox) is view state in `PanelLocalState`, and it does not change the selection.

### States

| State | Text |
|---|---|
| No clip | "Select a clip to edit its curves." |
| Clip with no channels | "This clip has no channels. Add one with + channel." |
| Channel disabled | Curve drawn dimmed, not editable, notice "Channel disabled" |
| Loading | Canvas placeholder with grid after 150 ms |
| Error | `code — message` with Retry |

### Context menu

On a key: Interpolation (submenu, from `key.set_curve`), Delete, Copy, Paste. On the canvas: Insert key here, Fit,
Snap (submenu). On a channel row: Enable, Disable, Simplify, Remove channel.

### Keyboard

| Key | Behaviour |
|---|---|
| `]` and `[` | Next and previous key of the selected channel (DEF-UI-R1-330: Tab is focus movement under `common.md` §7; the bracket keys are unused by the shared keymap) |
| Arrows | Move the selected key by one snap step (horizontal) or 0.01 value units (vertical) |
| Shift+Arrows | Move by 10 snap steps or 0.1 units |
| Delete | Delete selected keys |
| F | Fit view |

### Accessibility

The canvas is a `group` named "Curve editor, clip fox_walk, channel root.y"; the selected key is announced with its
time and value. Channel checkboxes have names "Enable root.y".

### Native and browser

Identical.

### REQ-UI-405 — Curve drawing from samples
- **Statement:** Each enabled channel is drawn from `qry:curve.samples` over the visible time window as a polyline of 2 px width.
- **Priority:** must

#### AC-UI-405.1 — Sample use
- **Criterion:** For a channel with 12 keys, the drawn polyline's vertices equal the returned samples mapped to pixels, with a tolerance of 0.5 px, over 100 zoom and pan states.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [channel_with_keys(12), zoom_pan_states(100)].
do := [draw_polyline_for_each_state()].
golden := samples_mapped_to_pixels(qry_curve_samples()).
tolerance := abs(0.5).
expect := [polyline_vertices == golden].
```

### REQ-UI-406 — Snap rule
- **Statement:** Key times snap to the grid of the snap control, rounding half-even to whole microseconds.
- **Priority:** must

#### AC-UI-406.1 — Snap
- **Criterion:** With snap 1/24 s, a drop at 0.4583 s gives k = 11 and stores 458 333 µs (458 333.33 rounded to whole µs); a drop at 0.4792 s gives k = 12 and stores 500 000 µs; a drop at 0.5 s stores 500 000 µs. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.snapped_index(24, 0.4583) == 11 and ui.stored_us(24, 0.4583) == 458333 and ui.snapped_index(24, 0.4792) == 12 and ui.stored_us(24, 0.4792) == 500000 and ui.stored_us(24, 0.5) == 500000).
evidence := concrete.
```

### REQ-UI-407 — One envelope per drag
- **Statement:** A key or tangent drag sends one envelope on release, and a cancelled drag sends none.
- **Priority:** must

#### AC-UI-407.1 — Drag count
- **Criterion:** A 120-frame drag followed by release sends one `key.move`; a drag cancelled with Escape sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [key_selected(), drag_frames(120)].
do := [drag(frames(120)), release(), begin_drag(), key("Escape")].
expect := [key_move_envelopes_after_release == 1, envelopes_after_escape == 0].
```

### REQ-UI-408 — Disabled channels are not editable
- **Statement:** A disabled channel is drawn dimmed and sends no key or tangent command.
- **Priority:** must

#### AC-UI-408.1 — No edit
- **Criterion:** Double-click insert on a disabled channel sends zero envelopes and shows the notice.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [channel_disabled()].
do := [double_click(insert_on_channel())].
expect := [envelopes_sent == 0, notice_shown == true].
```

### REQ-UI-409 — Simplify tolerance
- **Statement:** The simplify tolerance is entered in pixels and converted to value units by the current view scale before `cmd:curve.simplify` is sent.
- **Priority:** must

#### AC-UI-409.1 — Conversion
- **Criterion:** At a view scale of 100 px per unit, a tolerance of 2 px is sent as 0.02 units, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.simplify_tolerance_units(100.0, 2.0) == 0.02).
evidence := concrete.
```

### TEST-UI-405 — Samples drawn
- **Verifies:** AC-UI-405.1
- **Method:** golden-image

### TEST-UI-406 — Snap
- **Verifies:** AC-UI-406.1
- **Method:** unit

### TEST-UI-407 — Drag envelopes
- **Verifies:** AC-UI-407.1
- **Method:** ui-interaction

### TEST-UI-408 — Disabled channel
- **Verifies:** AC-UI-408.1
- **Method:** ui-interaction

### TEST-UI-409 — Simplify conversion
- **Verifies:** AC-UI-409.1
- **Method:** unit
