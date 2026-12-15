# Interaction requirements and tests

Owner: UI. Requirements REQ-UI-550 to REQ-UI-562 and invariant INV-UI-511 cover the input mapping, the
interaction state machines and the `selection.*` namespace. The gesture table of
`input-mapping.md` §5 is the list these requirements check. Tests are listed in §5 of this file.

### REQ-UI-550 — Mouse mapping is complete and conflict-free
- **Statement:** Every mouse button, drag and wheel combination of `input-mapping.md` §2 has exactly one meaning in each context, and that meaning is a command or a preview defined in this area or in its owner's area.
- **Priority:** must

#### AC-UI-550.1 — No ambiguous mouse combination
- **Criterion:** For every combination of button (5 values), modifier set (16 values), context (4 values) and wheel unit (2 values), the router resolves to exactly one target. Zero ambiguous or unresolved combinations over 640 cases.
- **Verification:** unit (TEST-UI-580)
- **Class:** exact

```formal
statement := all(B, ui.button, all(M, ui.modifier_set, all(C, ui.context, all(W, ui.wheel_unit, holds(ui.resolved_targets(B, M, C, W) == 1))))).
evidence := exhaustive.
```

#### AC-UI-550.2 — Secondary button never opens a context menu
- **Criterion:** A Secondary press on the canvas with a drawing tool produces the tool's secondary press and no context menu request, over 100 scripted presses. Zero violations.
- **Verification:** ui-interaction (TEST-UI-581)
- **Class:** exact

```test
kind := ui_interaction.
given := [canvas(), drawing_tool_active()].
do := [repeat(100, press(secondary_button(), canvas()))].
expect := [tool_secondary_presses == 100, context_menu_requests == 0].
```

#### AC-UI-550.3 — The middle-button and Space drags have one binding per view (DEF-UI-R11-583)
- **Criterion:** For 200 scripted drags per cell of the table of `interactions/input-mapping.md` §3.2 (middle, Shift+middle, Space+primary and primary on empty canvas, each in an orthographic and in a Perspective view), the chosen `DragTarget` and release command equal the cell: orthographic middle drag issues `viewport.pan`, Perspective middle drag without Shift issues `viewport.set_perspective` with yaw and pitch changed and the pivot unchanged, Shift+middle and Space+primary in Perspective issue `viewport.set_perspective` with the pivot changed and yaw and pitch unchanged. No cell issues two commands. Zero violations.
- **Verification:** unit (TEST-UI-580)
- **Class:** exact

```formal
statement := all(K, ui.drag_cell, all(D, ui.canvas_drag_case,
        (holds(view_kind(K) == Orthographic() and drag_kind(K) \== PrimaryOnEmptyCanvas())
            => holds(drag_target(press_info(D), view_kind(K)) == Canvas(Pan()) and ui.release_commands(D) == ["viewport.pan"]))
      & (holds(view_kind(K) == Orthographic() and drag_kind(K) == PrimaryOnEmptyCanvas())
            => holds(drag_target(press_info(D), view_kind(K)) == Canvas(ToolStroke())))
      & (holds(view_kind(K) == Perspective() and drag_kind(K) == Middle())
            => holds(drag_target(press_info(D), view_kind(K)) == Canvas(Orbit())
                     and ui.release_commands(D) == ["viewport.set_perspective"]
                     and pivot(ui.released_perspective(D)) == pivot(ui.start_perspective(D))
                     and (yaw(ui.released_perspective(D)) \== yaw(ui.start_perspective(D)) or pitch(ui.released_perspective(D)) \== pitch(ui.start_perspective(D)))))
      & (holds(view_kind(K) == Perspective() and (drag_kind(K) == ShiftMiddle() or drag_kind(K) == SpaceWithPrimary()))
            => holds(drag_target(press_info(D), view_kind(K)) == Canvas(Pan())
                     and ui.release_commands(D) == ["viewport.set_perspective"]
                     and pivot(ui.released_perspective(D)) \== pivot(ui.start_perspective(D))
                     and yaw(ui.released_perspective(D)) == yaw(ui.start_perspective(D))
                     and pitch(ui.released_perspective(D)) == pitch(ui.start_perspective(D))))
      & (holds(view_kind(K) == Perspective() and drag_kind(K) == PrimaryOnEmptyCanvas())
            => holds(drag_target(press_info(D), view_kind(K)) == Canvas(Orbit()) and ui.release_commands(D) == ["viewport.set_perspective"]))
      & holds(array.len(ui.release_commands(D)) =< 1))).
evidence := sampled_each(gen.CanvasDragOfCell, 200).
```

### REQ-UI-551 — Keyboard and modifier semantics
- **Statement:** Shift constrains, Ctrl (Mod) never matches an unmodified binding, Alt and Space hold temporary tools for the press, Esc cancels, and modifier changes after press change only constraints.
- **Priority:** must

#### AC-UI-551.1 — Mod chords never trigger plain bindings
- **Criterion:** For each of the 26 letters, Ctrl+letter and Meta+letter resolve to no canvas tool binding (only the chords of `input-mapping.md` §3.2 resolve). Zero violations.
- **Verification:** unit (TEST-UI-582)
- **Class:** exact

```formal
statement := all(L, ui.letter, all(K, ui.mod_chord_key, holds(ui.canvas_tool_binding(L, K) == None()))).
evidence := exhaustive.
```

#### AC-UI-551.2 — Temporary tool restored after release
- **Criterion:** For 1000 scripted Alt and Space holds with random intervening presses, the active tool after release equals the tool before the hold. Zero differences.
- **Verification:** property (TEST-UI-583)
- **Class:** exact

```formal
statement := all(H, ui.modifier_hold, holds(ui.tool_after_release(H) == ui.tool_before_hold(H))).
evidence := sampled(gen.ModifierHold, 1000).
```

#### AC-UI-551.3 — Modifier change mid-drag changes constraint only
- **Criterion:** For 500 scripted drags where Shift is pressed or released mid-drag, the active tool is unchanged at release and the committed value follows the constraint of the modifier state at each move. Zero violations.
- **Verification:** ui-interaction (TEST-UI-584)
- **Class:** exact

```test
kind := ui_interaction.
given := [drag_scripts(500, shift_toggled_mid_drag)].
do := [repeat(500, drag(press_or_release("Shift", mid_drag)))].
expect := [active_tool_at_release == active_tool_before_drag, committed_value == constrained_value(modifiers_at_each_move)].
```

### REQ-UI-552 — Stylus input
- **Statement:** Pen pressure is read from the PLAT `PointerSample` with its declared source; a non-finite or missing pressure becomes 1.0 with source Fallback; the eraser end (`PointerSample.eraser`, rulings-r1 R5.5) acts as Secondary; tilt is passed to the canvas tool unchanged (rulings-r1 R5.4).
- **Priority:** must

#### AC-UI-552.1 — Pressure clamp and fallback
- **Criterion:** For 10000 random pressure values including NaN, infinities and values outside [0, 1], the value used is clamped to [0, 1] or is 1.0 with source Fallback for non-finite values. Zero violations.
- **Verification:** property (TEST-UI-585)
- **Class:** exact

```formal
statement := all(P, f64, holds(( f64.finite(P) -> ui.pressure_used(P) == f64.clamp(P, 0.0, 1.0) ; ui.pressure_used(P) == 1.0 and ui.pressure_source(P) == Fallback() ))).
evidence := sampled(gen.PressureValue, 10000).
```

#### AC-UI-552.2 — Barrel and eraser map to Secondary
- **Criterion:** With `eraser == true` on a press, the press is delivered as `UiButton::Secondary`. Zero violations over 200 scripted presses.
- **Verification:** unit (TEST-UI-586)
- **Class:** exact

```formal
statement := all(P, ui.pointer_press, holds(eraser(P)) => holds(ui.delivered_button(P) == Secondary())).
evidence := sampled(gen.PointerPress, 200).
```

### REQ-UI-553 — Trackpad gestures
- **Statement:** Two-finger scroll pans, pinch zooms about the gesture centre with a quantise-at-rest rule, and browser-reserved gesture defaults are prevented.
- **Priority:** must

#### AC-UI-553.1 — Pinch quantises at rest only
- **Criterion:** For 500 scripted pinch sequences, the transient display zoom during the gesture equals `clamp(z0 * product of factors, 0.0625, 64.0)` within 1e-12, is never stored in `ViewportState` during the gesture, and at gesture end the committed value is the committable value of `input-mapping.md` §4.1 nearest in log-distance (ties to the larger value). Zero violations.
- **Verification:** property (TEST-UI-587)
- **Class:** approximate (tolerance 1e-12 during gesture)

```formal
statement := all(Q, ui.pinch_sequence,
        holds(array.all(ui.pinch_steps(Q), J => f64.abs(ui.transient_display_zoom(J) - f64.clamp(start_zoom(Q) * ui.factor_product_to(Q, J), 0.0625, 64.0)) =< 1.0e-12)
              and array.all(ui.viewport_states_during(Q), S => display_zoom(S) == display_zoom(ui.viewport_state_before(Q)))
              and ui.committed_zoom(Q) == ui.nearest_committable_zoom(ui.final_transient_zoom(Q)))).
evidence := sampled(gen.PinchSequence, 500).
```

#### AC-UI-553.2 — Browser gesture defaults prevented
- **Criterion:** On the browser host, `gesturestart`, `gesturechange` and `gestureend` events on the canvas have `defaultPrevented == true` after dispatch in 100 scripted gestures. Zero violations.
- **Verification:** ui-interaction (TEST-UI-588)
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host(), canvas(), gesture_events(gesturestart, gesturechange, gestureend)].
do := [repeat(100, dispatch_scripted_gesture())].
expect := [default_prevented_all_gesture_events == true].
```

#### AC-UI-553.3 — Pinch and Ctrl+wheel in a Perspective view dolly (DEF-UI-R11-584)
- **Criterion:** In a Perspective view, 200 scripted pinch sequences issue exactly one `viewport.set_perspective` at the pinch end with `distance = clamp(start / product of factors, PERSPECTIVE_DISTANCE_MIN_M, PERSPECTIVE_DISTANCE_MAX_M)` and no `viewport.set_zoom`; 200 Ctrl+wheel notches and 200 unmodified wheel notches (for each `WheelBehaviour`, `Line` and `Pixel` units) each issue `viewport.set_perspective` with `distance` multiplied by `exp(-0.1 * steps)` and never `viewport.set_zoom`; in an orthographic view the pinch sequences, the Ctrl+wheel notches and the unmodified wheel notches of the two zoom cells of `input-mapping.md` §2.2 (G-03 and G-31) issue `viewport.set_zoom` and never `viewport.set_perspective`. A trackpad rotation event is ignored in both. Zero violations.
- **Verification:** property (TEST-UI-587)
- **Class:** exact

```formal
statement := all(Q, ui.perspective_pinch_run,
        holds(ui.issued_count(Q, "viewport.set_perspective") == 1 and ui.issued_count(Q, "viewport.set_zoom") == 0
              and ui.issued_distance(Q) == f64.clamp(ui.start_distance(Q) / ui.factor_product(factors(Q)), limit.perspective_distance_min_m, limit.perspective_distance_max_m)))
    & all(W, ui.wheel_cell, all(N, ui.perspective_ctrl_wheel_run,
        holds(ui.issued_count(N, "viewport.set_perspective") == 1 and ui.issued_count(N, "viewport.set_zoom") == 0
              and ui.issued_distance(N) == ui.start_distance(N) * f64.exp(f64.neg(0.1) * f64.of_int(steps(N))))))
    & all(W, ui.wheel_cell, all(N, ui.perspective_wheel_run,
        holds(ui.issued_count(N, "viewport.set_perspective") == 1 and ui.issued_count(N, "viewport.set_zoom") == 0
              and ui.issued_distance(N) == ui.start_distance(N) * f64.exp(f64.neg(0.1) * f64.of_int(steps(N))))))
    & all(Q, ui.orthographic_pinch_run, holds(ui.issued_count(Q, "viewport.set_zoom") >= 1 and ui.issued_count(Q, "viewport.set_perspective") == 0))
    & all(W, ui.wheel_cell, all(N, ui.orthographic_ctrl_wheel_run, holds(ui.issued_count(N, "viewport.set_zoom") >= 1 and ui.issued_count(N, "viewport.set_perspective") == 0)))
    & all(W, ui.wheel_cell, all(N, ui.orthographic_wheel_run,
        holds(ui.wheel_gesture_row(W) == "G-03" or ui.wheel_gesture_row(W) == "G-31")
        => holds(ui.issued_count(N, "viewport.set_zoom") >= 1 and ui.issued_count(N, "viewport.set_perspective") == 0)))
    & all(V, ui.view_kind_case, holds(ui.commands_after_rotation_event(V) == [])).
evidence := [sampled(gen.PerspectivePinchRun, 200), sampled_each(gen.PerspectiveCtrlWheelRun, 200), sampled_each(gen.PerspectiveWheelRun, 200), sampled(gen.OrthographicPinchRun, 200), sampled_each(gen.OrthographicCtrlWheelRun, 200), sampled_each(gen.OrthographicWheelRun, 200), exhaustive].
```

### REQ-UI-554 — Touch gestures
- **Statement:** One touch point draws or clicks; two points navigate and cancel the first point's press; long press opens the context menu; thresholds are those of `input-mapping.md` §4.4; handles have 32-point hit areas.
- **Priority:** must

#### AC-UI-554.1 — Second point cancels the first
- **Criterion:** For 300 scripted two-point sequences where the second point arrives during a drag, zero commands are issued for the first point and the second point starts a Gesture. Zero violations.
- **Verification:** ui-interaction (TEST-UI-589)
- **Class:** exact

```test
kind := ui_interaction.
given := [two_point_touch_sequences(300), second_point_arrives_during_drag()].
do := [repeat(300, press(point_1), drag(point_1), press(point_2))].
expect := [commands_for_first_point == 0, second_point_starts_gesture == 300].
```

#### AC-UI-554.2 — Thresholds
- **Criterion:** For 1000 random touch sequences, a sequence is a tap if and only if its movement stays within `TOUCH_DRAG_SLOP_PT = 10` points and its release arrives before 500 ms of `Tick` time since the press (a release at 499 ms is a tap, a release at 500 ms or later is not); a long press opens the menu at the first `Tick` with `now - since >= 500` ms without movement; there is no other duration or distance limit (`state-machines.md` §2.1; DEF-UI-R7-589). Zero violations.
- **Verification:** property (TEST-UI-590)
- **Class:** exact

```formal
statement := all(T, ui.touch_sequence,
        holds(ui.is_tap(T) == (ui.max_move_pt(T) =< 10.0 and ui.release_elapsed_ms(T) < 500)
              and ui.menu_open_tick(T) == (ui.stationary(T) -> ui.first_tick_since(T, 500) ; None()))).
evidence := sampled(gen.TouchSequence, 1000).
```

#### AC-UI-554.3 — Long press runs from scripted Tick time (DEF-UI-R1-520)
- **Criterion:** For 200 scripted touch presses without movement, with `TOUCH_LONG_PRESS_MS = 500` measured from the `Tick` that set `PressInfo.since` (`state-machines.md` row 30, `input-mapping.md` §4.4): the secondary action fires at the first `Tick` whose `now - since >= 500` ms, does not fire for a press released or ticked at 499 ms, and a replay of the same `Tick` sequence fires it at the same step. Zero violations.
- **Verification:** ui-interaction (TEST-UI-649)
- **Class:** exact

```test
kind := ui_interaction.
given := [touch_presses_without_movement(200), scripted_tick_sequence()].
do := [repeat(200, press(), tick_until_elapsed(499), tick_until_elapsed(500)), replay_tick_sequence()].
expect := [fires_at_first_tick_ge_500 == true, fires_at_499 == false, replay_fires_at_same_step == true].
```

### REQ-UI-555 — Drag lifecycle: preview, then one command
- **Statement:** A manipulation drag issues no command until release, and then issues exactly one command, or none when the value is unchanged (state machines §3, §4.3).
- **Priority:** must

#### AC-UI-555.1 — One command per release
- **Criterion:** For 1000 scripted drags of all Preview kinds with random move counts (0 to 200), exactly one command is issued per release with a changed value, and none before release. Zero violations.
- **Verification:** ui-interaction (TEST-UI-591)
- **Class:** exact

```test
kind := ui_interaction.
given := [drags_of_all_preview_kinds(), random_move_count(0, 200), drag_count(1000)].
do := [repeat(1000, drag(random_moves()), release())].
expect := [commands_before_release == 0, commands_per_release_with_changed_value == 1].
```

#### AC-UI-555.2 — Unchanged value issues nothing
- **Criterion:** For 500 scripted drags returning to the start value bit for bit, zero commands are issued. Zero violations.
- **Verification:** unit (TEST-UI-592)
- **Class:** exact

```formal
statement := all(D, ui.drag_to_start_value, holds(ui.commands_issued(D) == 0)).
evidence := sampled(gen.DragToStart, 500).
```

#### AC-UI-555.3 — A stationary drag keeps its preview and readout (DEF-UI-R1-518)
- **Criterion:** For 200 scripted drags that hold still for 2 seconds of `Tick` time at a clamp or at a snapped value, the preview and the numeric readout are drawn in every frame of the hold, and the state stays `Dragging`. Zero frames without the preview.
- **Verification:** ui-interaction (TEST-UI-647)
- **Class:** exact

```test
kind := ui_interaction.
given := [drags_held_at_clamp_or_snapped_value(200)].
do := [repeat(200, drag(), hold_still(seconds(2)))].
expect := [frames_without_preview_or_readout == 0, state == Dragging()].
```

#### AC-UI-555.4 — Drags that start on empty canvas have a defined drag and command (DEF-UI-R11-580)
- **Criterion:** For each drag of `interactions/canvas-drags.md` §2 (tool stroke with a stroke tool and with a selection tool, orbit, orthographic pan, Perspective pan, compare divider, ruler guide), 100 scripted sequences of `PointerPress` with `hit` `None` or the ruler or divider target, moves beyond `DRAG_SLOP_PT`, and `PointerRelease` reach `Dragging` with the `DragTarget` that `drag_target` returns, update the preview on each move, and on release issue exactly the one command of the table with its payload (or none under its stated condition), applied in the same call; Escape, `CaptureLost` and `FocusLost` instead issue none. Zero violations.
- **Verification:** ui-interaction (TEST-UI-591)
- **Class:** exact

```test
kind := ui_interaction.
given := [drag_kinds(["tool_stroke_stroke_tool", "tool_stroke_selection_tool", "orbit", "pan_orthographic", "pan_perspective", "compare_divider", "ruler_guide"]), press_hit(None()), press_hit(Ruler()), press_hit(CompareDivider())].
do := [for_each_kind(repeat(100, press(), move_beyond("DRAG_SLOP_PT"), release())), for_each_kind(for_each_cancel([Escape(), CaptureLost(), FocusLost()], press(), move_beyond("DRAG_SLOP_PT"), cancel()))].
expect := [state_after_first_move_beyond_slop == Dragging(), drag_target_reached == drag_target(press, view), preview_updated_on_each_move == true, release_commands == command_of_table("canvas-drags.md section 2", payload), release_command_applied_in_same_call == true, cancel_commands == 0].
```

### REQ-UI-556 — Cancel with Esc and on focus or capture loss
- **Statement:** Esc, window or canvas focus loss, and pointer capture loss cancel the interaction, discard the preview and issue no command, except that a cancelled body drag releases its attachment with `cmd:sim.drag_release` (once, and never `cmd:sim.release_forces`).
- **Priority:** must

#### AC-UI-556.1 — Cancel issues no command
- **Criterion:** For 500 scripted cancellations at random points of Drag, Keyboard and Gesture states, zero commands are issued and the document hash is unchanged. Zero violations.
- **Verification:** ui-interaction (TEST-UI-593)
- **Class:** exact

```test
kind := ui_interaction.
given := [random_cancellation_points_in(drag, keyboard, gesture_states)].
do := [repeat(500, cancel_at_random_point())].
expect := [commands_issued == 0, document_hash_unchanged == true].
```

#### AC-UI-556.2 — Cancelled body drag releases attachment
- **Criterion:** For 100 scripted body drags cancelled by Esc, the attachment is released (`cmd:sim.drag_release` of `physics/commands.md`, the release of `manipulation.md` §3.1, is issued exactly once) and no further `sim.drag_attachment` is issued; `cmd:sim.release_forces` is issued zero times. Zero violations.
- **Verification:** ui-interaction (TEST-UI-594)
- **Class:** exact

```test
kind := ui_interaction.
given := [body_drags(100)].
do := [repeat(100, begin_body_drag(), key("Escape"))].
expect := [drag_release_per_drag == 1, drag_attachment_after_cancel == 0, release_forces_issued == 0].
```

### REQ-UI-557 — Input latency budgets
- **Statement:** Pointer event to drawn preview and commit submit to transition return have the p95 budgets of `state-machines.md` §9 (`LATENCY_BUDGET_P95_MS = 33.3`, absolute at every refresh rate up to 120 Hz), measured with the fixed harness.
- **Priority:** should

#### AC-UI-557.1 — Preview latency
- **Criterion:** On the reference machine of `performance/`, over 10000 scripted pointer events in a 1000-object scene, at 60 Hz and at 120 Hz (the streamed body case included), the p95 of event-to-preview-drawn is at most 33.3 ms. Measured quantity, reported in the round record.
- **Verification:** perf-regression (TEST-UI-595)
- **Class:** approximate (tolerance 33.3 ms at p95)

```test
kind := perf_regression.
workload := "WL-UI-POINTER".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 33.3).
expect := [measured_quantity == event_to_preview_drawn_ms].
```

#### AC-UI-557.2 — Commit transition time
- **Criterion:** On the same run, the p95 of the transition time of `viewport.*` and `selection.*` commands is at most 2 ms. Measured quantity.
- **Verification:** perf-regression (TEST-UI-596)
- **Class:** approximate (tolerance 2 ms at p95)

```test
kind := perf_regression.
workload := "WL-UI-POINTER".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 2.0).
expect := [measured_quantity == transition_ms_of_viewport_and_selection_commands].
```

### REQ-UI-558 — Hover feedback and coalescing
- **Statement:** Hover runs at most one hit test per frame, highlights the hot target with a non-colour cue, shows the cursor shapes of `state-machines.md` §8, and shows a tooltip after `TOOLTIP_DWELL_MS`.
- **Priority:** should

#### AC-UI-558.1 — One hit test per frame
- **Criterion:** For 200 frames of 50 pointer moves each, the number of `qry:viewport.hit_test` calls is at most 1 per frame. Zero violations.
- **Verification:** ui-interaction (TEST-UI-588)
- **Class:** exact

```test
kind := ui_interaction.
given := [canvas_hover(), frames(200), pointer_moves_per_frame(50)].
do := [repeat(200, frame(repeat(50, pointer_move())))].
expect := [max_hit_test_calls_per_frame =< 1].
```

#### AC-UI-558.2 — Tooltip timing
- **Criterion:** With `TOOLTIP_DWELL_MS = 500` measured from scripted `Tick` times (`state-machines.md` §8), a tooltip appears at the first Tick at or after 500 ms of dwell, on 100 scripted dwells, and does not appear for dwells of 499 ms. Zero violations.
- **Verification:** ui-interaction (TEST-UI-603)
- **Class:** exact

```test
kind := ui_interaction.
given := [hover_target(), tooltip_dwell_ms(500), scripted_tick_times()].
do := [repeat(100, dwell_until_elapsed(500)), repeat(100, dwell_until_elapsed(499))].
expect := [tooltip_at_first_tick_ge_500 == 100, tooltip_for_499_dwells == 0].
```

### REQ-UI-559 — Keyboard drag equals pointer drag
- **Statement:** A keyboard canvas drag (`state-machines.md` §7) produces the same command as a pointer drag to the same canonical position.
- **Priority:** must

#### AC-UI-559.1 — Equivalence
- **Criterion:** For 300 random target positions, the keyboard drag and the pointer drag to the same canonical pixel produce equal command payloads. Zero differences.
- **Verification:** ui-interaction (TEST-UI-597)
- **Class:** exact

```test
kind := ui_interaction.
given := [random_canonical_pixels(300)].
do := [repeat(300, keyboard_drag_to(pixel), pointer_drag_to(pixel))].
expect := [payload_differences == 0].
```

#### AC-UI-559.2 — Keyboard single-pixel click is the tool's click (DEF-UI-R1-502)
- **Criterion:** For 300 random canvas pixels with the Pencil tool, a first Enter, then a second Enter with no arrow between them within `ENTER_TAP_WINDOW_MS = 600` ms of `Tick` time, issues the same `draw.*` command with the same payload as a pointer click on that pixel (G-19). A second Enter after the window issues nothing and drops the arm (row 52), and a `Tick` after the window drops the arm (row 25). The Enter model applies to tool arms only; the Enter of a manipulation arm has no window (DEF-UI-R7-590). Zero differences.
- **Verification:** ui-interaction (TEST-UI-638)
- **Class:** exact

```test
kind := ui_interaction.
given := [random_canvas_pixels(300), pencil_tool_active(), enter_tap_window_ms(600)].
do := [repeat(300, key("Enter"), tick_within_window(), key("Enter"), pointer_click(pixel)), key("Enter"), tick_after_window(), key("Enter"), key("Enter"), tick_after_window(), manipulation_arm_second_enter_after_any_delay()].
expect := [payload_differences == 0, late_enter_commands == 0, arm_dropped_on_late_enter == true, arm_dropped_on_tick_after_window == true, manipulation_arm_second_enter_commits == true].
```

#### AC-UI-559.3 — Keyboard forms of every manipulation kind (DEF-UI-R1-502, DEF-UI-R1-519)
- **Criterion:** For each target kind of `manipulation.md` §1 (bone, IK end effector, IK pole, body, impulse, collider, gizmo handle, light, pixel selection, guide, generated node, stored node), 50 random final values reached by the keyboard form of `state-machines.md` §7.3 produce a command payload equal to the pointer form for the same final value. The keyboard `Ctrl+.` cycle reaches every hit candidate under the cursor in the order of `state-machines.md` §5. Zero differences.
- **Verification:** ui-interaction (TEST-UI-639)
- **Class:** exact

```test
kind := ui_interaction.
given := [target_kinds(["bone", "ik_end_effector", "ik_pole", "body", "impulse", "collider", "gizmo_handle", "light", "pixel_selection", "guide", "generated_node", "stored_node"])].
do := [for_each_kind(repeat(50, keyboard_final_value(random()), pointer_final_value(same_value()))), ctrl_dot_cycle()].
expect := [payload_differences == 0, ctrl_dot_candidates == hit_candidates_under_cursor("state-machines.md section 5", order)].
```

#### AC-UI-559.4 — Enter model timing and repeat (DEF-UI-R1-519)
- **Criterion:** For 300 scripted Enter sequences: an Enter tap with no movement issues no command for a manipulation arm; an Enter, arrows and a second Enter issues exactly one command; an auto-repeated Enter (`repeat == true`) is ignored; and a held arrow produces preview steps with no command until the second Enter. Zero violations.
- **Verification:** ui-interaction (TEST-UI-648)
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_enter_sequences(300), manipulation_arm_active()].
do := [repeat(300, scenario_enter_tap_no_movement()), repeat(300, scenario_enter_arrows_enter()), repeat(300, scenario_enter_auto_repeat(repeat(true))), repeat(300, scenario_held_arrow_then_enter())].
expect := [tap_commands == 0, enter_arrows_enter_commands == 1, auto_repeat_enter_ignored == true, held_arrow_commands_before_second_enter == 0, held_arrow_preview_steps > 0].
```

#### AC-UI-559.5 — One gesture at a time (DEF-UI-R7-581)
- **Criterion:** For 500 random event sequences of 40 events, `InteractionState` has exactly one value at every step; a `PanelBegin` during a pointer gesture, a pointer press during a panel gesture, and a second touch point during `Pressed` or `Dragging` each follow the rows of `state-machines.md` §4.2 (rows 51, 47 and 56); no step leaves a gesture without a release or cancel path. Zero violations.
- **Verification:** property (TEST-UI-667)
- **Class:** exact

```formal
statement := all(E, ui.event_sequence,
        holds(array.all(ui.steps(E), P => ui.state_value_count(next_state(P)) == 1
                  and ( ui.is_panel_begin_in_pointer_gesture(P) -> applied_row(P) == 51 ; true )
                  and ( ui.is_press_in_panel_gesture(P) -> applied_row(P) == 47 ; true )
                  and ( ui.is_second_touch_in_press_or_drag(P) -> applied_row(P) == 56 ; true )
                  and array.len(ui.release_or_cancel_rows(next_state(P))) > 0))).
evidence := sampled(gen.EventSequence(40), 500).
```

#### AC-UI-559.6 — Streamed drag issues at the Tick
- **Criterion:** For 200 scripted streamed drags (`DragInfo.sent`) with 3 pointer moves between consecutive `Tick`s, exactly one streamed command is issued per `Tick` and only when the preview value differs from `DragInfo.sent` (rows 54 and 55), the command carries the preview value of that `Tick`, and a replay of the same event log issues the same commands. Zero violations.
- **Verification:** ui-interaction (TEST-UI-668)
- **Class:** exact

```test
kind := ui_interaction.
given := [streamed_drags(200), pointer_moves_between_ticks(3)].
do := [repeat(200, drag(three_moves_between_ticks()), replay_event_log())].
expect := [commands_per_tick_when_value_changed == 1, commands_when_value_unchanged == 0, streamed_value_is_tick_preview == true, replay_commands_equal == true].
```

#### AC-UI-559.7 — Arrow keys follow the one binding table (DEF-UI-R7-580)
- **Criterion:** For each of the three columns of `input-mapping.md` §3.5 (cursor on, cursor off in an orthographic view, cursor off in a Perspective view), Enter in a Perspective view has no effect and Tab enters the canvas in every view (`accessibility/keyboard-focus.md` §2); each arrow with and without Shift and Ctrl produces the command or no-op the table lists, and `F8` toggles the cursor of the focused viewport and nothing else. Zero violations.
- **Verification:** ui-interaction (TEST-UI-635)
- **Class:** exact

```test
kind := ui_interaction.
given := [viewport_cursor_on(), viewport_cursor_off_orthographic(), viewport_cursor_off_perspective()].
do := [for_each_column(press("Enter"), press("Tab"), arrows_with_and_without("Shift", "Ctrl"), press("F8"))].
expect := [enter_in_perspective_effects == 0, tab_enters_canvas_in_every_view == true, arrow_outcomes == input_mapping_3_5, f8_toggles_only_focused_viewport == true].
```

#### AC-UI-559.8 — Gesture registry rows match behaviour (DEF-UI-R7-599)
- **Criterion:** For every G-row of `input-mapping.md` §5 except the withdrawn G-24 (G-01 to G-35), a scripted case produces the command or no-op and the preview flag that the row states. Zero violations.
- **Verification:** ui-interaction (TEST-UI-629)
- **Class:** exact

```test
kind := ui_interaction.
given := [gesture_rows("input-mapping.md section 5", all_except("G-24"))].
do := [for_each_row(scripted_case())].
expect := [command_or_noop == row_command, preview_flag == row_preview].
```

### REQ-UI-560 — selection.* commands behave as specified
- **Statement:** `selection.*` commands validate every target before changing `items`, apply the mode exactly, are not undoable, and report the error codes of `interactions/selection-commands.md` §5 (commands of §2 and §7).
- **Priority:** must

#### AC-UI-560.1 — Mode semantics
- **Criterion:** For 2000 random item sets and modes, the resulting `items` equals the set operation of the mode (union, difference, symmetric difference, replacement) exactly. Zero violations.
- **Verification:** property (TEST-UI-598)
- **Class:** exact

```formal
statement := all(C, ui.selection_set_case,
        holds(( mode(C) == Replace() -> selection.set_items(state(C), actor(C), document(C), mode(C), targets(C), None()) == ui.item_set(targets(C))
              ; mode(C) == Add() -> selection.set_items(state(C), actor(C), document(C), mode(C), targets(C), None()) == ui.item_union(ui.items_before(C), ui.item_set(targets(C)))
              ; mode(C) == Toggle() -> selection.set_items(state(C), actor(C), document(C), mode(C), targets(C), None()) == ui.item_symmetric_difference(ui.items_before(C), ui.item_set(targets(C)))
              ; selection.set_items(state(C), actor(C), document(C), mode(C), targets(C), None()) == ui.item_difference(ui.items_before(C), ui.item_set(targets(C))) ))).
evidence := sampled(gen.SelectionSetCase, 2000).
```

#### AC-UI-560.2 — Validation before change
- **Criterion:** For 300 random commands that include one missing target, the command returns `err:selection.not_in_document` and the `SelectionSet` is unchanged. Zero violations.
- **Verification:** unit (TEST-UI-599)
- **Class:** exact

```formal
statement := all(C, ui.selection_command_missing_target,
        holds(cmd:selection.set(document(C), mode(C), targets(C), scope(C), actor(C), state(C)) == Err("selection.not_in_document")
              and ui.selection_set_after(C) == selection_of(session(state(C)), actor(C), document(C)))).
evidence := sampled(gen.SelectionCommandMissing, 300).
```

#### AC-UI-560.3 — An agent's selection leaves the human's primary alone (DEF-UI-R11-582)
- **Criterion:** With the interactive actor holding items {A, B} and primary A, 200 sequences of `cmd:selection.set`, `add`, `clear`, `prune` and `set_primary` issued by an agent actor leave the interactive actor's `SelectionSet.items`, `UiState.selection_primary` and `qry:selection.get` result unchanged; `qry:selection.get` run by the agent returns the agent's items with `primary` equal to the last item of those items (`None` when empty), never A; `cmd:selection.set_primary` by the agent stores nothing. Zero differences.
- **Verification:** property (TEST-UI-598)
- **Class:** exact

```formal
statement := all(Q, ui.agent_selection_sequence,
        holds(items(ui.interactive_set_after(Q)) == items(ui.interactive_set_before(Q))
              and ui.ui_selection_primary(ui.state_after(Q)) == ui.ui_selection_primary(ui.state_before(Q))
              and ui.interactive_get_after(Q) == ui.interactive_get_before(Q)
              and primary(ui.agent_get(Q)) == ( array.len(items(ui.agent_get(Q))) > 0 -> Some(array.at(items(ui.agent_get(Q)), array.len(items(ui.agent_get(Q))) - 1)) ; None() )
              and primary(ui.agent_get(Q)) \== Some(item("A"))
              and primary(ui.agent_stored_set(Q)) == None())).
evidence := sampled(gen.AgentSelectionSequence, 200).
```

### REQ-UI-561 — Selection limits and removal
- **Statement:** Selection never holds a target that does not exist, and never exceeds `SELECTION_ITEMS_MAX`.
- **Priority:** must

#### AC-UI-561.1 — Removal is automatic
- **Criterion:** For 500 random deletions of selected objects, no item in `items` refers to a deleted object after the transition that deleted it. Zero violations.
- **Verification:** property (TEST-UI-600)
- **Class:** exact

```formal
statement := all(D, ui.deletion_case,
        holds(array.all(items(ui.selection_after(D)), I => (\+ array.any(ui.deleted_targets(D), X => X == I))))).
evidence := sampled(gen.DeletionCase, 500).
```

#### AC-UI-561.2 — Limit enforced
- **Criterion:** A `selection.set` that would exceed `SELECTION_ITEMS_MAX` (4096 items, `selection-commands.md` §1) returns `err:selection.limit_exceeded` and leaves `items` unchanged, for 20 random cases. Zero violations.
- **Verification:** unit (TEST-UI-601)
- **Class:** exact

```formal
statement := all(C, ui.selection_set_case,
        holds(array.len(selection.set_items(state(C), actor(C), document(C), mode(C), targets(C), scope(C))) > limit.ui_sel_items_max)
        => holds(cmd:selection.set(document(C), mode(C), targets(C), scope(C), actor(C), state(C)) == Err("selection.limit_exceeded")
                 and ui.items_after(C) == ui.items_before(C))).
evidence := sampled(gen.SelectionSetCase, 20).
```

### REQ-UI-562 — Every gesture is registered
- **Statement:** Every gesture that changes state is a row of `input-mapping.md` §5, and every row names a registered command.
- **Priority:** must

#### AC-UI-562.1 — Registry check
- **Criterion:** The check of TEST-UI-546 passes: zero rows naming an unknown command, zero state-changing gestures without a row. Zero violations.
- **Verification:** unit (TEST-UI-546)
- **Class:** exact

```formal
statement := holds(array.count(ui.gesture_rows(), R => (\+ ui.command_registered(row_command(R)))) == 0
                   and array.count(ui.state_changing_gestures(), G => (\+ array.any(ui.gesture_rows(), R => row_gesture(R) == G))) == 0).
evidence := concrete.
```

## Invariants

#### INV-UI-511 — Preview and commit agree
- **Statement:** The command produced on release is built from the same function that produced the last preview value; for any drag, the committed value equals the preview value shown in the frame of release.
- **Verification:** property (TEST-UI-602)

```formal
statement := all(D, ui.drag,
        holds(ui.release_command(D) == ui.command_of_preview(ui.last_preview(D))
              and ui.committed_value(D) == ui.preview_shown_at_release(D))).
evidence := universal.
```

#### INV-UI-510 — Selection items exist
- **Statement:** After every transition, every item of `SelectionSet.items` exists in its open document (`selection-commands.md` INV-UI-560).
- **Verification:** property (TEST-UI-604)

```formal
statement := all(S, ui.selection_in_state, holds(selection.targets_in_document(app_state(S), document(set(S)), items(set(S))))).
evidence := universal.
```

## 5. Tests

Tests named here verify the requirements above. Each runs in the stack gate (verification/); none runs per change.

### TEST-UI-580 — Verifies AC-UI-550.1
- **Verifies:** AC-UI-550.1, AC-UI-550.3
- **Method:** unit over the 640-case matrix; every cell of the drag table of input-mapping.md §3.2

### TEST-UI-581 — Verifies AC-UI-550.2
- **Verifies:** AC-UI-550.2
- **Method:** ui-interaction, 100 presses

### TEST-UI-582 — Verifies AC-UI-551.1
- **Verifies:** AC-UI-551.1
- **Method:** unit over 26 letters, Ctrl and Meta

### TEST-UI-583 — Verifies AC-UI-551.2
- **Verifies:** AC-UI-551.2
- **Method:** property, 1000 holds

### TEST-UI-584 — Verifies AC-UI-551.3
- **Verifies:** AC-UI-551.3
- **Method:** ui-interaction, 500 drags

### TEST-UI-585 — Verifies AC-UI-552.1
- **Verifies:** AC-UI-552.1
- **Method:** property, 10000 pressure values

### TEST-UI-586 — Verifies AC-UI-552.2
- **Verifies:** AC-UI-552.2
- **Method:** unit, 200 presses

### TEST-UI-587 — Verifies AC-UI-553.1
- **Verifies:** AC-UI-553.1, AC-UI-553.3
- **Method:** property, 500 pinch sequences; Perspective dolly by pinch, wheel and Ctrl+wheel against the orthographic zoom

### TEST-UI-588 — Verifies AC-UI-553.2 and AC-UI-558.1
- **Verifies:** AC-UI-553.2 and AC-UI-558.1
- **Method:** ui-interaction

### TEST-UI-589 — Verifies AC-UI-554.1
- **Verifies:** AC-UI-554.1
- **Method:** ui-interaction, 300 sequences

### TEST-UI-590 — Verifies AC-UI-554.2
- **Verifies:** AC-UI-554.2
- **Method:** property, 1000 touch sequences

### TEST-UI-591 — Verifies AC-UI-555.1
- **Verifies:** AC-UI-555.1, AC-UI-555.4
- **Method:** ui-interaction, 1000 drags; each drag of canvas-drags.md §2 through press, move, release and cancel

### TEST-UI-592 — Verifies AC-UI-555.2
- **Verifies:** AC-UI-555.2
- **Method:** unit, 500 drags

### TEST-UI-593 — Verifies AC-UI-556.1
- **Verifies:** AC-UI-556.1
- **Method:** ui-interaction, 500 cancellations

### TEST-UI-594 — Verifies AC-UI-556.2
- **Verifies:** AC-UI-556.2
- **Method:** ui-interaction, 100 body drags

### TEST-UI-595 — Verifies AC-UI-557.1
- **Verifies:** AC-UI-557.1
- **Method:** perf-regression, reference harness

### TEST-UI-596 — Verifies AC-UI-557.2
- **Verifies:** AC-UI-557.2
- **Method:** perf-regression, reference harness

### TEST-UI-603 — Verifies AC-UI-558.2
- **Verifies:** AC-UI-558.2
- **Method:** ui-interaction, dwell timing from scripted `Tick` times (`state-machines.md` §8; no host clock is read)

### TEST-UI-597 — Verifies AC-UI-559.1
- **Verifies:** AC-UI-559.1
- **Method:** ui-interaction, 300 positions

### TEST-UI-598 — Verifies AC-UI-560.1
- **Verifies:** AC-UI-560.1, AC-UI-560.3
- **Method:** property, 2000 random sets; agent commands leave the interactive actor's primary unchanged; the agent reads a derived primary

### TEST-UI-599 — Verifies AC-UI-560.2
- **Verifies:** AC-UI-560.2
- **Method:** unit, 300 commands

### TEST-UI-600 — Verifies AC-UI-561.1
- **Verifies:** AC-UI-561.1
- **Method:** property, 500 deletions

### TEST-UI-601 — Verifies AC-UI-561.2
- **Verifies:** AC-UI-561.2
- **Method:** unit, 20 cases

### TEST-UI-602 — Verifies INV-UI-511
- **Verifies:** INV-UI-511
- **Method:** property over drags

### TEST-UI-604 — Verifies INV-UI-510
- **Verifies:** INV-UI-510
- **Method:** property over command sequences

### TEST-UI-605 — Verifies INV-UI-512
- **Verifies:** INV-UI-512
- **Method:** property over selection command sequences, primary checked after each transition

#### INV-UI-512 — Primary selection is a member of the selection
- **Statement:** `SelectionSet.primary`, when present, is an element of `items` after every transition.
- **Verification:** property (TEST-UI-605)

```formal
statement := all(S, ui.selection_in_state,
        holds(primary(set(S)) \== None()) => holds(array.any(items(set(S)), X => Some(X) == primary(set(S))))).
evidence := universal.
```

#### INV-UI-560 — Selection items belong to the document
- **Statement:** every item of `SelectionSet.items` is a member of the document named by `document`, or it is removed in the same transition that removed it (`interactions/selection-commands.md` §2 `prune`, §4).
- **Verification:** property (TEST-UI-560)

```formal
statement := all(T, ui.selection_transition,
        holds(array.all(items(ui.set_after(T)), I => ui.target_in_document(ui.state_after(T), I)))).
evidence := universal.
```

#### INV-UI-561 — Anchor is a selected item
- **Statement:** `anchor`, when present, is an element of `items`; a `Range` without an anchor is refused (`selection-commands.md` §4).
- **Verification:** property (TEST-UI-561)

```formal
statement := all(S, ui.selection_in_state,
        holds(anchor(set(S)) \== None()) => holds(array.any(items(set(S)), X => Some(X) == anchor(set(S)))))
    & all(R, ui.range_command,
        holds(selection.anchor(state(R), actor(R), document(R)) == None())
        => holds(cmd:selection.set(document(R), mode(R), [], None(), actor(R), state(R)) == Err("selection.range_without_anchor"))).
evidence := [universal, universal].
```

### TEST-UI-560 — Deleting selected items prunes in one transition
- **Verifies:** INV-UI-560
- **Method:** property: 500 random delete commands over selections; after each `Command::Transaction`, no selected item names a missing node, layer or frame

### TEST-UI-561 — Range requires an anchor and selects the list interval
- **Verifies:** INV-UI-561
- **Method:** property: 300 random ranges with and without anchor; a range without anchor returns `err:selection.range_without_anchor`; with anchor, the result equals the list interval

### TEST-UI-629 — Gesture registry rows match behaviour
- **Verifies:** AC-UI-559.8
- **Method:** scripted: one case per G-row of `interactions/input-mapping.md` §5 (G-24 is withdrawn and has none); the command or no-op and the preview flag match the row

### TEST-UI-630 — Interaction transition table is total
- **Verifies:** AC-UI-559.5
- **Method:** exhaustive: the 7 by 13 product of the states and events of `interactions/state-machines.md` §4.1 (91 cells); every pair has exactly one row of §4.2 or is marked `—`; no pair falls through

### TEST-UI-631 — Keyboard and pointer forms produce equal payloads
- **Verifies:** AC-UI-559.1, AC-UI-559.3
- **Method:** scripted: for each target kind of `interactions/state-machines.md` §7.3, the keyboard form and the pointer form for the same final value produce equal command payloads; `qry:ui.canvas_cursor` is read to place the cursor. TEST-UI-639 is the per-kind form of the same check.

### TEST-UI-632 — Command result is delivered before the transition returns
- **Verifies:** AC-UI-559.6
- **Method:** unit: a stub `transition` returns Ok and Err; `CommandResult` is delivered within the same call (`state-machines.md` §4.3)

### TEST-UI-633 — Zoom keeps the anchor canonical pixel under the pointer
- **Verifies:** AC-UI-501.5
- **Method:** property: 500 random pointer positions and zoom steps, Ctrl+wheel `Set` steps and pinch sequences; the canonical pixel under the anchor is the same before and after (G-03, G-05, G-22)

### TEST-UI-634 — Pinch quantisation is nearest in log scale
- **Verifies:** AC-UI-553.1
- **Method:** unit over a grid of 400 pinch scales; each result is the committable value minimising `|ln(v) - ln(z)|`; ties to the larger value

### TEST-UI-635 — Arrow keys follow the one binding table
- **Verifies:** AC-UI-559.7
- **Method:** scripted: every cell of the table of `interactions/input-mapping.md` §3.5 (cursor on, cursor off in Front and Dimetric views, cursor off in a Perspective view) with Shift and Ctrl combinations; F8 toggles only the focused viewport's cursor (G-25, G-28, G-32, G-33)

### TEST-UI-636 — Tab order of the regions
- **Verifies:** AC-UI-601.3
- **Method:** scripted: focus traversal from each region; order equals `accessibility/keyboard-focus.md` §2

### TEST-UI-637 — Focus ring contrast on every DS surface
- **Verifies:** AC-UI-609.1
- **Method:** unit: WCAG 2.2 contrast of the focus ring against each DS surface with canvas bound, computed as in `accessibility/colour-blind.md` §8; minimum 3:1

### TEST-UI-638 — Keyboard single-pixel click
- **Verifies:** AC-UI-559.2
- **Method:** scripted: 300 pixels, Enter Enter with the Pencil tool against the pointer click; equal payloads; the late second Enter issues nothing

### TEST-UI-639 — Keyboard forms per manipulation kind
- **Verifies:** AC-UI-559.3
- **Method:** scripted: 50 final values for each kind of `state-machines.md` §7.3; keyboard and pointer payloads compared; `Ctrl+.` cycle order checked

### TEST-UI-647 — Stationary drag keeps readout
- **Verifies:** AC-UI-555.3
- **Method:** ui-interaction: 200 holds of 2 s of scripted `Tick` time; preview and readout present each frame; state `Dragging`

### TEST-UI-648 — Enter model timing and repeat
- **Verifies:** AC-UI-559.4
- **Method:** ui-interaction: 300 scripted Enter sequences with `repeat` flags and held arrows

### TEST-UI-649 — Long press and tooltip timing from scripted Tick time
- **Verifies:** AC-UI-554.3
- **Method:** ui-interaction: 200 scripted touch presses with a scripted `Tick` sequence, each run twice; the long-press step of AC-UI-554.3 and the tooltip step of TEST-UI-603 (AC-UI-558.2) are compared between the two runs; no host clock is read

### TEST-UI-667 — One gesture at a time
- **Verifies:** AC-UI-559.5
- **Method:** property: 500 random event sequences of 40 events over the 7 states; the invariant of `state-machines.md` §1.3 holds at every step

### TEST-UI-668 — Streamed drag issues at the Tick
- **Verifies:** AC-UI-559.6
- **Method:** ui-interaction: 200 scripted streamed drags with 3 moves per `Tick`; commands counted per `Tick`; replay equality
