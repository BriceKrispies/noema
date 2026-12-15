# Pixel tools: stylus pressure curves and touch gestures

Owner: EDIT (the tool-side behaviour); the platform input events (`PointerSample`, `PointerKind`, `PressureSource`) are PLAT's (`platforms/types.md`) and are not redefined. Identifiers: REQ-EDIT-190 to REQ-EDIT-194, TEST-EDIT-190 to TEST-EDIT-194, INV-EDIT-190 and INV-EDIT-191. Decision: ADR-1368. Command and query namespace `input` (request to ARCH for `contracts.md` §9.1). This is the owner brief section 8 items "pressure-sensitive stylus input", "configurable stylus pressure curves", "touch input" and "configurable touch gestures". Like the Stabilizer (`editor/pixel-editor/parity-gaps/stabilizer.md`, ADR-1260) both features live in the UI boundary that builds the stroke samples: the core never sees them, `StrokeInput` has no field for them, and a stroke replayed from its payload gives the same pixels without the settings.

Reference behaviour (own terms): pressure curve editors of Krita and Photoshop, the touch gestures of Procreate and Krita (two-finger undo, three-finger redo, pinch zoom).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.pressure_curve_points_min` | `2` | control points | `REQ-EDIT-190` |
| `limit.pressure_curve_points_max` | `16` | control points | `REQ-EDIT-190` |
| `limit.touch_bindings_max` | `32` | gesture bindings | `REQ-EDIT-192` |
| `limit.touch_events_max` | `100000` | events of one `qry:input.recognise` call | `REQ-EDIT-193` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-190 | The pressure curve and its application to pen samples |
| Requirement | REQ-EDIT-191 | Pressure range, presets and the test area |
| Requirement | REQ-EDIT-192 | Touch gesture profile and bindings |
| Requirement | REQ-EDIT-193 | The deterministic gesture recogniser |
| Requirement | REQ-EDIT-194 | Palm rejection and the draw-versus-gesture rule |
| Invariant | INV-EDIT-190 | The pressure map is monotone for monotone curves and stays in `[0, 1]` |
| Invariant | INV-EDIT-191 | The core is unchanged by the input settings |
| Command | `cmd:input.pressure_set`, `cmd:input.touch_set`, `cmd:input.reset` | §5 |
| Query | `qry:input.get`, `qry:input.pressure_map`, `qry:input.recognise` | §6 |

## 2. Data structures

### type:PressureCurve

- **Owner:** EDIT

```rust
pub struct PressureCurve {
    pub preset: PressurePreset,        // Linear | Soft | Hard | SCurve | Custom; informational once `points` is set, kept so the editor can show the name
    pub points: Vec<(u16, u16)>,       // control points (x, y) in 0..=65535 (Q16 of the unit interval); between limit.pressure_curve_points_min and limit.pressure_curve_points_max; x strictly increasing; first x = 0, last x = 65535
    pub low: u16,                      // input values at or below `low` are 0, in 0..=65534 (dead zone), default 0
    pub high: u16,                     // input values at or above `high` are 65535, in `low + 1..=65535`, default 65535 (saturation)
}
```

### type:PressurePreset

- **Owner:** EDIT

```rust
pub enum PressurePreset { Linear, Soft, Hard, SCurve, Custom }   // the named curves of the table below; Custom when the points were edited
```

The presets (their `points`, with default `low` 0 and `high` 65535):

| Preset | `points` |
|---|---|
| `Linear` | `[(0, 0), (65535, 65535)]` |
| `Soft` (light touch gives more) | `[(0, 0), (16384, 27000), (32768, 43000), (49152, 56000), (65535, 65535)]` |
| `Hard` (needs more force) | `[(0, 0), (16384, 8000), (32768, 20000), (49152, 38000), (65535, 65535)]` |
| `SCurve` | `[(0, 0), (16384, 9000), (32768, 32768), (49152, 56500), (65535, 65535)]` |

### type:TouchProfile

- **Owner:** EDIT

```rust
pub struct TouchProfile {
    pub bindings: Vec<TouchBinding>,        // at most limit.touch_bindings_max; at most one binding per GestureKind
    pub tap_max_ms: u16,                    // 50..=1000, default 250
    pub tap_slop_px: u16,                   // 2..=64 logical pixels, default 10
    pub long_press_ms: u16,                 // 200..=2000, default 500
    pub pinch_threshold_px: u16,            // 2..=64, default 8
    pub swipe_min_px: u16,                  // 16..=400, default 48
    pub swipe_max_ms: u16,                  // 100..=1500, default 400
    pub settle_ms: u16,                     // 0..=200, default 60: the time after a second contact lands in which the gesture's finger count can still grow
    pub draw_delay_ms: u16,                 // 0..=300, default 0: a one-finger stroke starts drawing after this delay (§4 rule 7)
    pub palm_radius_px: u16,                // 0..=200, default 0 (off): a contact whose reported radius is larger is a palm
    pub reject_while_pen: bool,             // default true: touch contacts are ignored while a pen is in proximity
}
pub struct TouchBinding { pub gesture: GestureKind, pub action: GestureAction }
pub enum GestureKind {
    OneFingerDrag, TwoFingerPinch, TwoFingerDrag, TwoFingerTap, ThreeFingerTap, FourFingerTap,
    ThreeFingerSwipeLeft, ThreeFingerSwipeRight, ThreeFingerSwipeUp, ThreeFingerSwipeDown,
    LongPress, DoubleTap,
}
pub enum GestureAction {
    None, Draw, Pan, Zoom, Undo, Redo, FitView, NextFrame, PreviousFrame, TogglePlayback,
    HoldEyedropper, ToggleFullscreen, SelectTool(ToolId),
}
```

The defaults (a new installation and `cmd:input.reset`): `OneFingerDrag` Draw, `TwoFingerPinch` Zoom, `TwoFingerDrag` Pan, `TwoFingerTap` Undo, `ThreeFingerTap` Redo, `ThreeFingerSwipeLeft` PreviousFrame, `ThreeFingerSwipeRight` NextFrame, `FourFingerTap` ToggleFullscreen, `LongPress` HoldEyedropper, `DoubleTap` FitView; no binding for the other kinds (a gesture with no binding does nothing).

The action to command table (every action is a pure UI-boundary choice of one of these existing commands; none is new):

| Action | Command sent |
|---|---|
| `Draw` | the stroke command of the active tool, as for a mouse (`navigation-picking.md` §4) |
| `Pan` | `cmd:viewport.pan` with the midpoint delta |
| `Zoom` | `cmd:viewport.set_zoom` with the pinch factor about the midpoint |
| `Undo` | `cmd:history.undo` |
| `Redo` | `cmd:history.redo` |
| `FitView` | `cmd:viewport.fit` |
| `NextFrame`, `PreviousFrame` | `cmd:frame.seek` to the next or previous frame (wrapping per the timeline's playback setting) |
| `TogglePlayback` | `cmd:frame.play` or `cmd:frame.stop` |
| `HoldEyedropper` | `cmd:tool.select` Eyedropper on contact hold, and the previous tool on release |
| `ToggleFullscreen` | `cmd:ui.fullscreen_set` with the negation of the current value |
| `SelectTool(t)` | `cmd:tool.select` with `t` |

### type:TouchEvent

- **Owner:** EDIT

```rust
pub struct TouchEvent {
    pub contact: u32,           // the platform's contact id
    pub phase: PointerPhase,    // PLAT: Down, Move, Up, Cancel
    pub x: f64,                 // logical pixels of the viewport
    pub y: f64,
    pub t_us: u64,              // host pointer clock, non-decreasing
    pub radius_px: f64,         // reported contact radius; 0.0 when the device reports none
    pub pen_in_proximity: bool, // true while a pen is within range of the surface
}
pub enum GestureEvent {
    Began { gesture: GestureKind },
    Changed { gesture: GestureKind, dx: f64, dy: f64, scale: f64 },   // continuous gestures: Pan (dx, dy), Zoom (scale about the midpoint)
    Ended { gesture: GestureKind },
    Fired { gesture: GestureKind },                                   // discrete gestures: taps, swipes, long press
    Rejected { contact: u32, reason: RejectReason },                  // PalmRadius | PenProximity
}
```

The profile is a user preference (`Preferences.input.touch`) and the curve is `Preferences.input.pressure` (request to UI, row 15); neither is part of any document and the commands that change them are not undoable (like `cmd:prefs.set`).

## 3. The pressure rules

1. **Where it runs.** The boundary applies the curve to the `pressure` of every sample of a `Pen` contact (`PointerKind::Pen`) whose `PressureSource` is a reporting source (`BrowserPointerEvent`, `WindowsPointerPen`, `PlatformAdapter`, `WinitTouchForce`); samples of mouse, trackpad and touch contacts, and of pens with `PressureSource::Fallback` or `NoPressure`, are not changed (their pressure stays 1.0). It runs after the Stabilizer and before the `StrokeSample` is built, and the dither brush `Pressure` source, the dynamics (`symmetry-dynamics.md` §3.5) and every other pressure consumer read the curved value.
2. **The map.** For a raw pressure `p` (finite, `0.0..=1.0`): `q = round_half_even(p * 65535)`; `r = 0` when `q <= low`, `65535` when `q >= high`, else `round_half_even((q - low) * 65535 / (high - low))` (integer arithmetic in `u64`); `y = interpolate(points, r)` where for `x_k <= r <= x_{k+1}` `y = y_k + round_half_even((y_{k+1} - y_k) * (r - x_k) / (x_{k+1} - x_k))` with signed integer arithmetic; the curved pressure is `y / 65535.0` (an IEEE division of two exactly represented integers). A non-finite or out-of-range `p` is clamped to 0.0 or 1.0 before step 1 (NaN to 0.0).
3. **Monotone curves (INV-EDIT-190).** A curve whose `y` values are non-decreasing maps `p <= p'` to `m(p) <= m(p')`; a curve with a decreasing `y` is allowed (the editor shows a warning) and gives the plain `interpolate` result.
4. **Validation.** `points` with fewer than 2 or more than 16 points, an `x` that does not strictly increase, a first `x` other than 0 or last `x` other than 65535, `low >= high` is `err:input.invalid_curve`.
5. **Test area.** The input settings panel shows the live raw and curved pressure of the current pen and a scribble area that draws with the curve; the scribble is session-local and sends no command.
6. **Replay.** Because the stroke payload carries the curved pressure, a stroke replayed from history, the CLI, the SDK or MCP is the same whatever the curve of the machine that replays it (INV-EDIT-191).

## 4. The touch rules

1. **Contacts.** The recogniser keeps the set of down contacts. A `Down` adds a contact; `Move` updates; `Up` or `Cancel` removes. `n` is the largest number of simultaneous contacts since the gesture began; the finger count of a gesture can still grow during `settle_ms` after its second contact lands, and is fixed afterwards.
2. **Palm and pen rejection.** A `Down` event with `radius_px > palm_radius_px` (when `palm_radius_px > 0`) is rejected as `PalmRadius`; any event with `pen_in_proximity` while `reject_while_pen` is rejected as `PenProximity`. A rejected contact produces `Rejected` once and no further event of that contact reaches the recogniser; rejection never cancels a gesture that has already begun with other contacts.
3. **Tap.** When every contact of a gesture of `n >= 2` goes up within `tap_max_ms` of the first `Down` and no contact has moved farther than `tap_slop_px` from its `Down` position, the gesture is `Fired` as `TwoFingerTap`, `ThreeFingerTap` or `FourFingerTap` (`n` of 2, 3 or 4; 5 or more fires nothing). A one-finger tap is a drawing dot, not a gesture, unless it is the second tap of a `DoubleTap`: two one-finger taps whose `Down` events are within `tap_max_ms` of each other's `Up` and within `tap_slop_px` of each other fire `DoubleTap` on the second `Up`, and the dot of the second tap is not drawn (the boundary holds the first tap's dot for `tap_max_ms` when a `DoubleTap` binding exists and cancels it when the second tap arrives).
4. **Long press.** A single contact that stays within `tap_slop_px` for `long_press_ms` fires `LongPress` at that moment (`Began`) and `Ended` on its `Up`; while it is in effect no stroke is drawn.
5. **Two-finger motion.** With `n = 2` after the settle time, the distance `d` between the contacts and the midpoint `m` are tracked from the settle instant (`d0`, `m0`). Pinch begins when `|d - d0| >= pinch_threshold_px`; then `Changed { TwoFingerPinch, scale = d / d0 }` is emitted per update (`Zoom` factor about `m`) and the pan component (`m - m_prev`) is also emitted as `TwoFingerDrag` when that gesture is bound. Pan begins when `|m - m0| >= pinch_threshold_px` first and pinch has not begun; both can then be active together (the usual zoom-and-pan), each only if bound.
6. **Swipe.** With `n >= 3` the contacts' mean position is tracked; when all contacts go up within `swipe_max_ms` of the first `Down` and the mean displacement has length at least `swipe_min_px` with its dominant axis at least twice the other, the gesture is `Fired` as `ThreeFingerSwipeLeft`, `Right`, `Up` or `Down` (more than 3 contacts are read as 3); a swipe that does not satisfy this is a tap if it satisfies rule 3, else nothing.
7. **Draw versus gesture.** With `OneFingerDrag` bound to `Draw`, a one-finger contact begins a stroke after `draw_delay_ms` of contact (0 begins at once); if a second contact lands while a stroke is in progress and within `settle_ms` of the first `Down`, the stroke is cancelled (phase `Cancel`, no command, `qry:draw.preview` shows nothing) and the gesture is the multi-finger gesture; after that time a second contact does not cancel the stroke and is ignored as a gesture contact (so a resting palm of a second finger after drawing began does not interrupt it). With `OneFingerDrag` bound to `Pan` or `None`, one-finger contacts never draw.
8. **Bindings.** A fired or changing gesture whose `GestureKind` has a binding is turned into the command of the table of §2; a gesture with no binding, or bound to `None`, does nothing and does not consume the contacts. Two kinds cannot share one action when that action is `Undo`, `Redo` or `ToggleFullscreen` (`err:input.duplicate_binding`); the others can.
9. **Determinism.** `touch.recognise(profile, events)` is a pure function of the profile and the event list; it reads no clock (time is `t_us` of the events) and gives the same output on every platform.

## 5. Commands

### cmd:input.pressure_set — Set the pressure curve

- **Satisfies:** REQ-EDIT-190, REQ-EDIT-191
- **Payload:** `InputPressureSet { curve: PressureCurve }`
- **Result:** `InputReceipt { curve: PressureCurve }`.
- **Errors:** err:input.invalid_curve
- **Undo:** None: a user preference, not part of any document (as `cmd:prefs.set`); the previous value is returned by `qry:input.get` before the call.
- **Surfaces:** `ui:panel.input_settings` curve editor and presets; MCP `input_pressure_set`; CLI `eidovra input pressure`.

### cmd:input.touch_set — Set the touch profile

- **Satisfies:** REQ-EDIT-192, REQ-EDIT-194
- **Payload:** `InputTouchSet { profile: TouchProfile }`
- **Result:** `InputReceipt`.
- **Errors:** err:input.invalid_profile, err:input.duplicate_binding, err:input.binding_limit
- **Undo:** None (a user preference).
- **Surfaces:** `ui:panel.input_settings` gesture table and thresholds; MCP `input_touch_set`; CLI `eidovra input touch`.

### cmd:input.reset — Restore the defaults

- **Satisfies:** REQ-EDIT-191, REQ-EDIT-192
- **Payload:** `InputReset { which: InputGroup }`; `InputGroup` is `Pressure`, `Touch` or `Both`.
- **Result:** `InputReceipt`.
- **Errors:** none
- **Undo:** None (a user preference).
- **Surfaces:** `ui:panel.input_settings` "Reset"; MCP `input_reset`; CLI `eidovra input reset`.

## 6. Queries

### qry:input.get — Read the input settings

- **Satisfies:** REQ-EDIT-190, REQ-EDIT-192
- **Parameters:** none
- **Result:** `InputSettings { pressure: PressureCurve, touch: TouchProfile }`.
- **Errors:** none

### qry:input.pressure_map — Map pressures through a curve

- **Satisfies:** REQ-EDIT-190
- **Parameters:** `{ curve: PressureCurve, pressures: Vec<f64> }`; at most 4,096 values.
- **Result:** `Vec<f64>` of the curved pressures, in order.
- **Errors:** err:input.invalid_curve, err:input.too_many_values

### qry:input.recognise — Recognise gestures in an event list

- **Satisfies:** REQ-EDIT-193, REQ-EDIT-194
- **Parameters:** `{ profile: TouchProfile, events: Vec<TouchEvent> }`; at most `limit.touch_events_max` events.
- **Result:** `Vec<(u64, GestureEvent)>` of the emitted gesture events with the `t_us` of the event that caused each, in emission order, and the list of cancelled strokes (`Vec<u32>` contact ids).
- **Errors:** err:input.invalid_profile, err:input.too_many_events, err:input.events_not_ordered

## 7. Requirements

### REQ-EDIT-190 — The pressure curve
- **Statement:** The boundary maps the pressure of every reporting pen sample through the curve by §3 rule 2 before building the stroke sample; samples of other devices are unchanged; the result is always in `[0, 1]`; invalid curves are refused; the core is unchanged.
- **Priority:** must

#### AC-EDIT-190.1 — Reference map
- **Criterion:** For 1,000 random valid curves and 100,000 random pressures (including 0.0, 1.0, values outside, NaN), `qry:input.pressure_map` equals the integer reference of §3 rule 2 and lies in `[0.0, 1.0]`; for a curve with non-decreasing `y` the map is monotone over 10,000 sorted pressures; the `Linear` preset with `low` 0 and `high` 65535 maps `p` to `round_half_even(p * 65535) / 65535.0`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.pressure_case,
        holds(input.pressure_map(C) == input.reference_pressure_map(C)) & holds(input.pressure_in_unit_interval(C)) & holds(input.monotone_when_curve_monotone(C))).
evidence := sampled(gen.PressureCase, 1000).
```

#### AC-EDIT-190.2 — Device selection and core unchanged
- **Criterion:** For 500 random pointer streams of mouse, trackpad, touch, a pen with a reporting source and a pen with `Fallback`, the curved samples differ from the raw ones only for the reporting pen, every other sample keeps pressure 1.0; a payload built from curved samples, run through `cmd:draw.stroke`, gives the same pixels and the same document hash with any curve set in the preferences at replay time.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.pointer_stream_case,
        holds(input.only_reporting_pen_changed(S)) & holds(input.replay_independent_of_curve(S))).
evidence := sampled(gen.PointerStreamCase, 500).
```

#### AC-EDIT-190.3 — Validation
- **Criterion:** Each of 200 invalid curves (1 point, 17 points, equal or decreasing `x`, first `x` 1, last `x` 65534, `low` equal to `high`, `high` 0) is `err:input.invalid_curve` and the stored preference is unchanged; each preset is valid.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.pressure_invalid_curve_case,
        holds(input.set_code(C) == Err("input.invalid_curve")) & holds(input.preferences_unchanged(C))).
evidence := sampled(gen.PressureInvalidCurveCase, 200).
```

### REQ-EDIT-191 — Range, presets and the test area
- **Statement:** The dead zone `low` and saturation `high` apply before the curve; the four presets are the point lists of §2; the settings panel offers a live test; reset restores `Linear`.
- **Priority:** must

#### AC-EDIT-191.1 — Range and presets
- **Criterion:** With `low` = 6553 and `high` = 58982, pressures at or below 0.1 map to 0.0 and at or above 0.9 map to 1.0 on the `Linear` curve, and 0.5 maps to 0.5 exactly; the `Soft` preset maps 0.25 to `27000 / 65535` and 0.5 to `43000 / 65535` (points at 16384 and 32768 are hit by `round_half_even(0.25 * 65535) = 16384` and `round_half_even(0.5 * 65535) = 32768`); `cmd:input.reset` restores the `Linear` preset with `low` 0 and `high` 65535.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(input.map_with_range(0.1) == 0.0) & holds(input.map_with_range(0.9) == 1.0) & holds(input.map_with_range(0.5) == 0.5)
        & holds(input.soft_quarter() == 27000.0 / 65535.0) & holds(input.soft_half() == 43000.0 / 65535.0) & holds(input.reset_is_linear()).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-EDIT-191.2 — Settings panel behaviour
- **Criterion:** In the input settings panel, dragging a curve point sends exactly one `cmd:input.pressure_set` at pointer release with the stated points, choosing a preset sends one command with that preset's points, an invalid drag (a point past its neighbour) is clamped by the editor so that no invalid command is sent, and Reset sends one `cmd:input.reset`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := ["the input settings panel", "the Linear curve", "a simulated pen device"].
do := [drag("curve point 1", to(0.25, 0.6)), choose("Preset", "Soft"), drag("curve point 1", past_neighbour()), click("Reset")].
expect := [commands_sent == ["cmd:input.pressure_set", "cmd:input.pressure_set", "cmd:input.pressure_set", "cmd:input.reset"], invalid_commands_sent == 0, final_curve == linear].
```

### REQ-EDIT-192 — Touch gesture profile and bindings
- **Statement:** The touch profile has the fields and defaults of §2; bindings are one per gesture kind, at most 32; gestures map to the commands of the table; `Undo`, `Redo` and `ToggleFullscreen` are bound at most once; invalid values are refused; the profile is a preference.
- **Priority:** must

#### AC-EDIT-192.1 — Profile validation and defaults
- **Criterion:** For 500 random profiles, `cmd:input.touch_set` accepts exactly the profiles whose fields are inside their ranges with at most one binding per kind, at most 32 bindings and no duplicate `Undo`, `Redo` or `ToggleFullscreen`; a refused profile leaves the stored profile unchanged; `cmd:input.reset` gives the defaults of §2.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.touch_profile_case,
        holds(input.touch_set_accepts(P) == input.reference_valid_profile(P)) & holds(input.refusal_leaves_profile(P)) & holds(input.reset_gives_defaults(P))).
evidence := sampled(gen.TouchProfileCase, 500).
```

#### AC-EDIT-192.2 — Gesture to command
- **Criterion:** For each of the 13 `GestureAction` kinds bound to a firing gesture in a fixture profile, the boundary sends exactly the command of the table with the stated payload (undo once per `TwoFingerTap`, a frame seek of plus or minus one frame per swipe, a zoom factor equal to the pinch scale, a pan equal to the midpoint delta), and a gesture with no binding or `None` sends nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := ["a fixture profile that binds one gesture to each of the 13 actions", "a sprite of 4 frames at frame 2", "a simulated touch screen"].
do := [play_events(fixture_events("two_finger_tap")), play_events(fixture_events("three_finger_tap")), play_events(fixture_events("swipe_left_3")), play_events(fixture_events("swipe_right_3")), play_events(fixture_events("pinch_out_scale_2")), play_events(fixture_events("two_finger_drag_10_20")), play_events(fixture_events("unbound_gesture"))].
expect := [commands_sent == ["cmd:history.undo", "cmd:history.redo", "cmd:frame.seek(1)", "cmd:frame.seek(3)", "cmd:viewport.set_zoom(2.0)", "cmd:viewport.pan(10, 20)"], unbound_commands_sent == 0].
```

### REQ-EDIT-193 — The deterministic gesture recogniser
- **Statement:** `touch.recognise` follows §4 rules 1 to 6 and 9: the same events and profile give the same gesture events, with thresholds exactly as in the profile.
- **Priority:** must

#### AC-EDIT-193.1 — Recogniser equals the reference
- **Criterion:** For 2,000 random event streams of 1 to 5 contacts (taps, long presses, pinches, drags, swipes and noise) and random profiles, `qry:input.recognise` equals an independent reference state machine in emitted events, their times and their order; two calls are equal; the boundary cases (a tap of exactly `tap_max_ms`, a movement of exactly `tap_slop_px`, a swipe of exactly `swipe_min_px` and `swipe_max_ms`, a pinch of exactly `pinch_threshold_px`) are included and classify as the inclusive bound states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.touch_stream_case,
        holds(input.recognise(S) == input.reference_recognise(S)) & holds(input.recognise(S) == input.recognise(S))).
evidence := sampled(gen.TouchStreamCase, 2000).
```

#### AC-EDIT-193.2 — Concrete gestures
- **Criterion:** With the default profile: two contacts that go down at t = 0 and up at t = 200 ms without moving fire `TwoFingerTap` once; three contacts moving 60 pixels to the left within 300 ms fire `ThreeFingerSwipeLeft`; a contact held still for 500 ms fires `LongPress` at t = 500 ms; two contacts moving apart from 100 to 150 pixels emit `Changed { TwoFingerPinch }` with scale 1.5 at the end; two contacts that stay 400 ms fire no tap.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(input.fixture_two_tap() == [Fired(TwoFingerTap())]) & holds(input.fixture_swipe_left() == [Fired(ThreeFingerSwipeLeft())])
        & holds(input.fixture_long_press_time() == 500000) & holds(input.fixture_pinch_scale() == 1.5) & holds(input.fixture_slow_two_contacts() == []).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

### REQ-EDIT-194 — Palm rejection and the draw-versus-gesture rule
- **Statement:** Palm rejection by radius and by pen proximity follows §4 rule 2; the draw-versus-gesture rule follows §4 rule 7; a rejected contact never draws and never starts a gesture; a stroke cancelled by a second contact leaves no history entry.
- **Priority:** must

#### AC-EDIT-194.1 — Rejection and cancellation
- **Criterion:** For 500 random streams mixing pen and touch contacts, a touch `Down` with `radius_px` over `palm_radius_px` (when above 0) and every touch event while a pen is in proximity (when `reject_while_pen`) is `Rejected` and has no other effect; a second contact within `settle_ms` of a one-finger stroke's start cancels that stroke (no command, no history entry) and one after `settle_ms` does not; with `OneFingerDrag` bound to `Pan` no stroke is ever started; the same streams give the same results twice.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.touch_stream_case,
        holds(input.rejections(S) == input.reference_rejections(S)) & holds(input.cancelled_strokes(S) == input.reference_cancelled_strokes(S))
        & holds(input.pan_binding_starts_no_stroke(S)) & holds(input.cancelled_stroke_history_entries(S) == 0)).
evidence := sampled(gen.TouchStreamCase, 500).
```

### INV-EDIT-190 — The pressure map is monotone for monotone curves and stays in [0, 1]
- **Statement:** For every valid curve with non-decreasing `y`, `m(p) <= m(p')` for `p <= p'`, and every output is in `[0.0, 1.0]`.
- **Verification:** property

### INV-EDIT-191 — The core is unchanged by the input settings
- **Statement:** No type of ASE or RAS holds a field of the pressure curve or the touch profile, and replaying a stroke payload gives the same document with any input preference.
- **Verification:** property

## Tests

### TEST-EDIT-190 — Pressure curves
- **Verifies:** AC-EDIT-190.1, AC-EDIT-190.2, AC-EDIT-190.3, INV-EDIT-190, INV-EDIT-191
- **Method:** property tests against an independent integer reference and over recorded pointer streams.

### TEST-EDIT-191 — Range, presets, panel
- **Verifies:** AC-EDIT-191.1, AC-EDIT-191.2
- **Method:** unit and UI interaction tests.

### TEST-EDIT-192 — Touch profile
- **Verifies:** AC-EDIT-192.1, AC-EDIT-192.2
- **Method:** property test and UI interaction test with a simulated touch screen.

### TEST-EDIT-193 — Recogniser
- **Verifies:** AC-EDIT-193.1, AC-EDIT-193.2
- **Method:** property tests against a reference state machine and unit tests of the fixtures.

### TEST-EDIT-194 — Palm rejection
- **Verifies:** AC-EDIT-194.1
- **Method:** property test.

## Terms

- **Pressure curve** (`term:pressure-curve`): The user's piecewise-linear map from the reported pen pressure to the pressure that strokes use.
- **Touch gesture** (`term:touch-gesture`): A multi-contact pattern recognised from touch events and bound to one viewport, history or timeline action.

## Generated cases of the criteria

### type:EditPressureCase

- **Owner:** EDIT

```rust
pub struct EditPressureCase { pub curve: PressureCurve, pub pressures: Vec<f64> }
```

### type:EditPointerStreamCase

- **Owner:** EDIT

```rust
pub struct EditPointerStreamCase { pub samples: Vec<PointerSample>, pub curve: PressureCurve }
```

### type:EditPressureInvalidCurveCase

- **Owner:** EDIT

```rust
pub struct EditPressureInvalidCurveCase { pub curve: PressureCurve }
```

### type:EditTouchProfileCase

- **Owner:** EDIT

```rust
pub struct EditTouchProfileCase { pub profile: TouchProfile }
```

### type:EditTouchStreamCase

- **Owner:** EDIT

```rust
pub struct EditTouchStreamCase { pub profile: TouchProfile, pub events: Vec<TouchEvent> }
```
