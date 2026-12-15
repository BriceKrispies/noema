# Accessibility requirements and tests

Owner: UI. Requirements REQ-UI-600 to REQ-UI-609 and tests TEST-UI-610 to TEST-UI-628. The behaviour
these requirements rely on is specified in `keyboard-focus.md`, `screen-readers.md`, `colour-blind.md`,
`reduced-motion.md` and `ui-scaling.md`.

### REQ-UI-600 — Every function is keyboard operable
- **Statement:** Every registered command is reachable from the keyboard alone, through the command palette, and every drawing or manipulation that a pointer can do can be done with the canvas cursor.
- **Priority:** must

#### AC-UI-600.1 — Palette reach
- **Criterion:** For every command in the registry with a description, the palette lists it and runs it when its name is typed and Enter pressed. Zero commands missing, checked over the whole registry.
- **Verification:** unit (TEST-UI-610)
- **Class:** exact

```formal
statement := all(C, command_id, holds(ui.has_description(C)) => holds(ui.palette_lists(C) and ui.palette_runs_on_enter(C))).
evidence := exhaustive.
```

#### AC-UI-600.2 — Keyboard drawing equals pointer drawing (DEF-UI-R1-541)
- **Criterion:** Equality holds under these conditions, which the test enforces: (a) the pointer path is quantised to integer canonical positions by rounding each sample half to even, so the canvas cursor visits the same positions; (b) both runs use pressure 1.0 (the ADR-0905 fallback), so pressure is the same; (b2) the tool classes tested are those whose output depends only on the sample positions and the pressure (pencil, eraser, line, rectangle, fill), not on velocity; the brush dynamics of PXL tools with velocity dependence are excluded from this AC. For 200 random stroke paths drawn once with the pointer and once with the canvas cursor under these conditions, the resulting canonical pixels are equal. Zero differences.
- **Verification:** golden-image (TEST-UI-611)
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, stroke_path), quantised(round_half_even), pressure(1.0), tool_classes([pencil(), eraser(), line(), rectangle(), fill()]), excludes(velocity_dependent_brush)].
do := [draw_with_pointer(stroke_path), draw_with_canvas_cursor(stroke_path)].
golden := canonical_pixels(draw_with_pointer(stroke_path)).
tolerance := exact.
expect := [canonical_pixels(draw_with_canvas_cursor(stroke_path)) == canonical_pixels(draw_with_pointer(stroke_path))].
```

### REQ-UI-601 — Focus order and visible focus
- **Statement:** Focus moves in the region order of `keyboard-focus.md` §2, the focused element is drawn with the single focus ring of `keyboard-focus.md` §5 (a 1 pt outline in the `focus_ring` token, ADR-0959 item 4), and exactly one element has focus per window.
- **Priority:** must

#### AC-UI-601.1 — Region order
- **Criterion:** For 200 random dock layouts, `F6` cycles through the regions in the order of `keyboard-focus.md` §2 and wraps; regions that are hidden are skipped. Zero violations.
- **Verification:** unit (TEST-UI-613)
- **Class:** exact

```formal
statement := all(L, dock_layout, holds(ui.f6_cycle(L) == ui.visible_regions_in_order(L))).
evidence := sampled(gen.DockLayout, 200).
```

#### AC-UI-601.3 — Tab order of the regions (DEF-UI-R7-599)
- **Criterion:** From focus in each region of `keyboard-focus.md` §2, Tab and Shift+Tab traverse the regions and the controls inside them in the order of that section, with no control skipped and none visited twice in one cycle, for the 200 random layouts of AC-UI-601.1. Zero violations.
- **Verification:** unit (TEST-UI-636)
- **Class:** exact

```formal
statement := all(L, dock_layout, holds(array.all(ui.visible_regions_in_order(L), R =>
          ui.tab_cycle(L, R) == ui.cycle_from(ui.focus_order(L), R)
          and ui.shift_tab_cycle(L, R) == ui.cycle_from(ui.focus_order_reversed(L), R)
          and array.len(ui.tab_cycle(L, R)) == array.len(ui.focus_order(L))
          and (\+ array.has_repeat(ui.tab_cycle(L, R)))
          and (\+ array.has_repeat(ui.shift_tab_cycle(L, R)))))).
evidence := sampled(gen.DockLayout, 200).
```

#### AC-UI-601.2 — Exactly one focus
- **Criterion:** After each of 1000 random focus-changing events, exactly one focusable element reports focus, and the accessibility tree's focused node equals it. Zero violations.
- **Verification:** property (TEST-UI-614)
- **Class:** exact

```formal
statement := all(E, focus_event, holds(ui.focused_count(ui.focus_after(E)) == 1 and ui.ax_focused_node(ui.focus_after(E)) == ui.focused_element(ui.focus_after(E)))).
evidence := sampled(gen.FocusEvent, 1000).
```

### REQ-UI-602 — Native accessibility tree
- **Statement:** On Windows and macOS the native host exposes every control of every workspace of `workspaces/index.md` with a name and role through AccessKit; Linux is exposed through AT-SPI and declared degraded until verified.
- **Priority:** must

#### AC-UI-602.1 — Windows tree (sampling rule)
- **Criterion:** On the Windows reference machine, the accessibility inspection tool lists every control of the Pixel and Physics reference workspaces with a non-empty name and a role. The inspection covers those two workspaces in full and one control sample of every other workspace, chosen by the round's seeded sampler. Zero unnamed controls.
- **Verification:** human-visual (TEST-UI-615)
- **Class:** subjective (rubric: the inspection tool's tree lists each sampled control with name and role; bounded by AC-UI-602.3, which is exact for every workspace)

```test
kind := human_visual.
procedure := [inspect_tree(windows_reference_machine), list_controls(pixel_workspace, physics_workspace), sample_one_control(each_other_workspace, seeded_sampler(round)), score(tree_lists_each_sampled_control_with_name_and_role)].
expect := [unnamed_controls == 0, unroled_controls == 0].
```

#### AC-UI-602.2 — macOS tree (sampling rule)
- **Criterion:** On the macOS reference machine, VoiceOver reads the name and role of every control of the two reference workspaces and of the same one-control sample of every other workspace. Zero unnamed controls.
- **Verification:** human-visual (TEST-UI-616)
- **Class:** subjective (rubric as AC-UI-602.1; bounded by AC-UI-602.3)

```test
kind := human_visual.
procedure := [voiceover_reads(pixel_workspace), voiceover_reads(physics_workspace), voiceover_reads(one_control_sample_of_each_other_workspace, seeded_sampler(round))].
expect := [unnamed_controls == 0, unroled_controls == 0].
```

#### AC-UI-602.3 — Node builder names every control in every workspace (DEF-UI-R1-542)
- **Criterion:** For the control list of each workspace in `workspaces/index.md` (all of them, not only the Pixel and Physics workspaces), the node builder emits a node with a non-empty name and a valid role for each control. Zero violations.
- **Verification:** unit (TEST-UI-612)
- **Class:** exact

```formal
statement := all(W, workspace_id, all(C, control, holds(ui.is_control_of(C, W)) => holds(str.char_len(ui.node_name(ui.node_of(C))) > 0 and ui.role_valid(ui.node_role(ui.node_of(C)))))).
evidence := exhaustive.
```

#### AC-UI-602.4 — Viewport canvas node (DEF-UI-R7-598)
- **Criterion:** For 200 random viewport states and sprites, `canvas_description` (`screen-readers.md` §2.1) yields the role `image` and the name `Canvas: <sprite_name>, <width> by <height> pixels` of at most 80 characters, adds the node `Canvas cursor` named `Cursor at <x>, <y>` exactly while the canvas cursor is on, and regenerates at most once per `SR_DESCRIPTION_THROTTLE_MS`. Zero violations.
- **Verification:** unit (TEST-UI-643)
- **Class:** exact

```formal
statement := all(C, ui.canvas_description_case,
        holds(ui.node_role(ui.canvas_node(C)) == Image()
              and ui.node_name(ui.canvas_node(C)) == str.concat("Canvas: ", sprite_name(C), ", ", int.to_text(width(C)), " by ", int.to_text(height(C)), " pixels")
              and str.char_len(ui.node_name(ui.canvas_node(C))) =< 80
              and (ui.cursor_node_present(C) == canvas_cursor_on(C))
              and (canvas_cursor_on(C) -> ui.node_name(ui.cursor_node(C)) == str.concat("Cursor at ", int.to_text(cursor_x(C)), ", ", int.to_text(cursor_y(C))) ; true)
              and array.all(ui.regeneration_times(C), T => array.count(ui.regeneration_times(C), U => U >= T and U < T + 250) =< 1))).
evidence := sampled(gen.CanvasDescriptionCase, 200).
```

#### AC-UI-602.5 — One announcement per committed manipulation (DEF-UI-R7-598)
- **Criterion:** A manipulation with 40 preview moves and one release produces exactly one announcement, and a preview produces none. Zero violations over 200 scripted manipulations.
- **Verification:** unit (TEST-UI-644)
- **Class:** exact

```formal
statement := all(M, ui.manipulation_script,
        holds(array.len(preview_moves(M)) == 40 and ui.announcement_count(M) == 1 and ui.announcements_during_preview(M) == 0)).
evidence := sampled(gen.ManipulationScript(40), 200).
```

### REQ-UI-603 — Browser accessibility situation
- **Statement:** The browser build enables eframe's web screen reader and declares its status as `Degraded`; keyboard operability is not degraded.
- **Priority:** must

#### AC-UI-603.1 — Browser screen reader output
- **Criterion:** In the reference browser with `screen_reader = true`, the menu bar and the toolbar of the Pixel workspace produce spoken or text output for focus moves. Checked by hand on the reference machine.
- **Verification:** human-visual (TEST-UI-617)
- **Class:** subjective (rubric: each focus move in the menu bar and toolbar is announced with the control's name; bounded by AC-UI-600.1)

```test
kind := human_visual.
procedure := [open(browser_reference, screen_reader(true)), workspace(pixel), focus_moves(menu_bar), focus_moves(toolbar), score(each_focus_move_announced_with_control_name)].
expect := [announced_focus_moves == focus_moves, announcement_uses_control_name == true].
```

#### AC-UI-603.2 — Declared degraded
- **Criterion:** The capability report on the browser host lists `CAP-PLAT-SCREEN-READER` with state `Degraded` and the reason of ADR-0979 (no verified browser accessibility adapter, `screen-readers.md` §1). Zero differences.
- **Verification:** unit (TEST-UI-618)
- **Class:** exact

```formal
statement := holds(capability.state_of(capability_report.browser, "CAP-PLAT-SCREEN-READER") == Degraded()
              and capability.reason_of(capability_report.browser, "CAP-PLAT-SCREEN-READER") == "ADR-0979"
              and capability.message_of(capability_report.browser, "CAP-PLAT-SCREEN-READER") == "Screen reader support is limited on this platform. Keyboard operation is unaffected.").
evidence := concrete.
```

#### AC-UI-603.3 — Linux declared degraded (DEF-UI-R7-606)
- **Criterion:** The capability report on the Linux host lists `CAP-PLAT-SCREEN-READER` with state `Degraded` and the message `Screen reader support is limited on this platform. Keyboard operation is unaffected.` of `screen-readers.md` §4.2, and no control is disabled by it. Zero differences.
- **Verification:** unit (TEST-UI-669)
- **Class:** exact

```formal
statement := holds(capability.state_of(capability_report.native_linux, "CAP-PLAT-SCREEN-READER") == Degraded() and capability.message_of(capability_report.native_linux, "CAP-PLAT-SCREEN-READER") == "Screen reader support is limited on this platform. Keyboard operation is unaffected." and capability.disabled_controls_of(capability_report.native_linux, "CAP-PLAT-SCREEN-READER") == 0).
evidence := concrete.
```

### REQ-UI-604 — Labels and announcements
- **Statement:** Every control has a non-empty name; announcements follow the politeness and deduplication rules of `screen-readers.md` §5.
- **Priority:** must

#### AC-UI-604.1 — Non-empty names
- **Criterion:** For every control of every workspace, the name is non-empty and at most 80 characters. Zero violations.
- **Verification:** unit (TEST-UI-619)
- **Class:** exact

```formal
statement := all(W, workspace_id, all(C, control, holds(ui.is_control_of(C, W)) => holds(str.char_len(ui.node_name(ui.node_of(C))) > 0 and str.char_len(ui.node_name(ui.node_of(C))) =< 80))).
evidence := exhaustive.
```

#### AC-UI-604.3 — Keyboard modality drives the focus ring (DEF-UI-R7-593)
- **Criterion:** With `UiState.keyboard_modality` set as data, the focus-ring decision is true exactly when it is true, for 500 random sequences of keyboard focus moves and pointer presses; a pointer press clears it and a keyboard focus move sets it; it is never persisted. Zero violations.
- **Verification:** unit (TEST-UI-614)
- **Class:** exact

```formal
statement := all(Run, ui.focus_modality_run,
        holds(array.all(steps(Run), X =>
                  ui.focus_ring_visible(state_after(X)) == keyboard_modality(state_after(X))
              and (is_pointer_press(X) -> keyboard_modality(state_after(X)) == false ; keyboard_modality(state_after(X)) == true))))
    & holds((\+ ui.is_persisted_field("keyboard_modality"))).
evidence := [sampled(gen.FocusModalityRun, 500), static("the persisted preference and layout types of application-shell/types.md hold no keyboard_modality field")].
```

#### AC-UI-604.2 — Deduplicated announcements
- **Criterion:** For 500 random announcement sequences with repeats inside 1 second, each text is announced at most once per 1-second window, under the rules of `screen-readers.md` §3. Zero violations.
- **Verification:** property (TEST-UI-620)
- **Class:** exact

```formal
statement := all(S, announcement_sequence,
        holds(array.all(ui.texts_of(S), T => ui.max_announcements_in_window(S, T, 1000) =< 1))).
evidence := sampled(gen.AnnouncementSequence, 500).
```

### REQ-UI-605 — Colour-blind-safe overlays
- **Statement:** Overlay categories shown together are pairwise separated under simulated deficiencies (by colour distance, or by a distinct cue at a smaller distance), and every category has a non-colour cue.
- **Priority:** must

#### AC-UI-605.1 — Pairwise separation
- **Criterion:** For each test set generated from the `OverlayKind` table by the rules of `colour-blind.md` §6.1 (twelve sets), every pair of categories of the set is colour-separated (OKLab distance at least 0.10 after protanopia, deuteranopia and tritanopia simulation at severity 1.0) or cue-separated (distance at least 0.02 and different cues in the Cue column of `colour-blind.md` §2.2), as `colour-blind.md` §6.3 defines, and no two categories of a set share a colour before simulation or share a cue. Zero failing pairs.
- **Verification:** unit (TEST-UI-621)
- **Class:** approximate (tolerance: OKLab distance 0.10 after simulation, or 0.02 with a distinct cue)

```formal
statement := all(S, ui.overlay_test_set, all(D, ui.colour_deficiency,
        holds(array.all(ui.category_pairs(S), X =>
                  (ui.oklab_distance_after(D, first(X), second(X)) >= 0.10
                   or (ui.oklab_distance_after(D, first(X), second(X)) >= 0.02 and ui.cue(first(X)) \== ui.cue(second(X))))
              and ui.base_colour(first(X)) \== ui.base_colour(second(X))
              and ui.cue(first(X)) \== ui.cue(second(X)))))).
evidence := exhaustive.
```

#### AC-UI-605.2 — Non-colour cue table complete (DEF-UI-R1-539)
- **Criterion:** Every overlay category of `OverlayKind`, every handle class of `viewport/manipulation.md` §4.2, and the two compare categories of `colour-blind.md` §2.2 (Compare difference, with its colour-channel and alpha-only cues, and Compare unchanged, with its opacity step; `colour-blind.md` §5) has an entry in the cue table of `colour-blind.md` §7. The colour-channel difference cue is one physical pixel dot at the centre of each 4 by 4 block. Zero missing entries.
- **Verification:** unit (TEST-UI-622)
- **Class:** exact

```formal
statement := all(K, ui.cue_required_category, holds(ui.cue_table_entry_count(K) >= 1))
    & holds(ui.compare_colour_difference_cue() == Dot(physical_pixels(1), Centre(), Block(4, 4))).
evidence := [exhaustive, concrete].
```

### REQ-UI-606 — Reduced motion
- **Statement:** With reduced motion on, decorative animations are off, no timer is requested for them, and the effective value follows `reduced-motion.md` §1.
- **Priority:** must

#### AC-UI-606.1 — No timer under reduced motion
- **Criterion:** With reduced motion on, 10 seconds of scripted time with a selection, a progress indicator and a viewport zoom produce zero redraw or animation timer requests. Zero requests.
- **Verification:** ui-interaction (TEST-UI-623)
- **Class:** exact

```test
kind := ui_interaction.
given := [reduced_motion(on), scripted_clock(seconds(10)), selection(), progress_indicator(), viewport_zoom()].
do := [advance_clock(10), select(), start_progress(), zoom_viewport()].
expect := [timer_requests(redraw_or_animation) == 0].
```

#### AC-UI-606.2 — Durations when off
- **Criterion:** With reduced motion off, `Motion::view_zoom_ease_ms` is 120 and `Motion::view_fit_ease_ms` is 200 (`reduced-motion.md` §2, ADR-0959 item 3), and `Style::animation_time` is 0.0, so no chrome element has a transition. With reduced motion on, both view easings are 0. Zero differences.
- **Verification:** unit (TEST-UI-624)
- **Class:** exact

```formal
statement := holds(motion.view_zoom_ease_ms(Off()) == 120 and motion.view_fit_ease_ms(Off()) == 200 and style.animation_time(Off()) == 0.0 and ui.chrome_transitions(Off()) == 0 and motion.view_zoom_ease_ms(On()) == 0 and motion.view_fit_ease_ms(On()) == 0).
evidence := concrete.
```

#### AC-UI-606.3 — Effective value resolution
- **Criterion:** For all 9 combinations of preference (`Some(true)`, `Some(false)`, `None`) and platform (`Some(true)`, `Some(false)`, `None`), `effective_reduced_motion` returns the value of `reduced-motion.md` §1. Zero differences.
- **Verification:** unit (TEST-UI-624)
- **Class:** exact

```formal
statement := all(P, option(bool), all(Q, option(bool), holds(ui.effective_reduced_motion(P, Q) == (P == Some(true) -> On() ; P == Some(false) -> Off() ; Q == Some(true) -> On() ; Off())))).
evidence := exhaustive.
```

### REQ-UI-607 — UI scaling from 75 to 200 percent
- **Statement:** Every workspace lays out without clipped focus targets or overlapping controls at UI scales 0.75, 1.00, 1.25, 1.50, 1.75 and 2.00 (the range of `ui-scaling.md` §2, DEF-UI-R1-545), and minimum sizes scale as `ui-scaling.md` §3 and §4 state.
- **Priority:** must

#### AC-UI-607.1 — Layout at six scales
- **Criterion:** For each workspace and each of the six scales, the layout test finds zero clipped focus targets and zero overlapping control rectangles. Zero violations.
- **Verification:** ui-interaction (TEST-UI-625)
- **Class:** exact

```test
kind := ui_interaction.
given := [workspaces(all), ui_scales([0.75, 1.00, 1.25, 1.50, 1.75, 2.00])].
do := [layout(workspace, scale)].
expect := [clipped_focus_targets == 0, overlapping_control_rectangles == 0].
```

#### AC-UI-607.2 — Minimum sizes scale, touch targets do not (DEF-UI-R1-544)
- **Criterion:** For each scaled element of `ui-scaling.md` §3 and each scale, the laid-out minimum equals the base value times the UI scale, within 0.5 logical points. Touch hit areas of §4 are excluded from scaling: at every scale each is 32 logical points (ADR-0982). Zero violations.
- **Verification:** unit (TEST-UI-626)
- **Class:** approximate (tolerance 0.5 logical points)

```formal
statement := all(U, ui.ui_scale_of_six, all(E, ui.scaled_element, holds(f64.abs(ui.laid_out_minimum(E, U) - ui.base_value(E) * U) =< 0.5))
        & all(H, ui.touch_hit_area, holds(ui.hit_area_size(H, U) == 32.0))).
evidence := exhaustive.
```

### REQ-UI-608 — Canvas cursor stays on the canvas
- **Statement:** The canvas cursor is always inside its sprite's canvas, and cursor moves follow `keyboard-focus.md` §3.3.
- **Priority:** must

#### AC-UI-608.1 — Cursor clamp
- **Criterion:** For 10000 random cursor moves and canvas resizes, the cursor's raster index (`cursor_raster` of `keyboard-focus.md` §3.1) lies within `0 <= x < width` and `0 <= y < height` after each transition. Zero violations.
- **Verification:** property (TEST-UI-627)
- **Class:** exact

```formal
statement := all(M, cursor_transition, holds(0 =< ui.cursor_raster_x(ui.after_transition(M)) and ui.cursor_raster_x(ui.after_transition(M)) < ui.canvas_width(ui.after_transition(M)) and 0 =< ui.cursor_raster_y(ui.after_transition(M)) and ui.cursor_raster_y(ui.after_transition(M)) < ui.canvas_height(ui.after_transition(M)))).
evidence := sampled(gen.CursorTransition, 10000).
```

#### AC-UI-608.2 — Cursor stays on its pixel (DEF-UI-R7-600)
- **Criterion:** For 1000 random zoom and pan transitions with the cursor on, the raster index of the cursor is unchanged, the stored point equals `cursor_point` of that index, and an arrow move changes the index by exactly 1 (Shift: 8) before clamping. Zero violations.
- **Verification:** property (TEST-UI-627)
- **Class:** exact

```formal
statement := all(C, ui.cursor_zoom_pan_case,
        holds(ui.cursor_raster_after(C) == ui.cursor_raster_before(C)
              and ui.stored_cursor_point_after(C) == ui.cursor_point(ui.cursor_raster_before(C), ui.view_after(C))
              and ui.cursor_raster_after_arrow(C) == ui.clamp_to_canvas(ui.raster_moved(ui.cursor_raster_after(C), arrow(C), (shifted(C) -> 8 ; 1)), canvas_size(C)))).
evidence := sampled(gen.CursorZoomPanCase, 1000).
```

### REQ-UI-609 — Non-text contrast of focus and overlays
- **Statement:** The focus ring and the overlay colours drawn on design-system surfaces have a contrast ratio of at least 3:1 against those surfaces, computed by the WCAG 2.2 relative-luminance formula. Overlays drawn over canvas pixels, whose colour is not bounded, are bounded by their non-colour cue and by the luminance rule of `overlays-inspection.md` §6.1 (DEF-UI-R1-540).
- **Priority:** must

#### AC-UI-609.1 — Contrast ratio on design-system surfaces
- **Criterion:** For the surfaces of the dark and light themes (DS tokens) and every focus ring and overlay colour of `colour-blind.md` §2 drawn on them, the WCAG contrast ratio is at least 3.0. Zero pairs below 3.0. Where an overlay is drawn with alpha, the composited colour is used.
- **Verification:** unit (TEST-UI-628)
- **Class:** approximate (tolerance: ratio 3.0, computed in f64)

```formal
statement := all(S, ds_surface, all(C, focus_or_overlay_colour, holds(ui.drawn_on(C, S)) => holds(ui.contrast_ratio(ui.composited_over(C, S), S) >= 3.0))).
evidence := exhaustive.
```

#### AC-UI-609.2 — Canvas overlay luminance rule bounds the worst mean (DEF-UI-R1-540)
- **Criterion:** For every canvas mean luminance `Ȳ` in [0, 1], the geometry edge colour chosen by `overlays-inspection.md` §6.1 (black when `Ȳ > 0.5`, white otherwise) has a contrast ratio against the mean of at least 1.9 (white against `Ȳ = 0.5` gives `1.05 / 0.55 = 1.909`; black against `Ȳ > 0.5` gives at least `0.55 / 0.05 = 11`). The bound is on the mean only; individual pixels may have less contrast and are covered by the non-colour cue of `colour-blind.md` §7. Zero violations over 10000 sampled means.
- **Verification:** unit (TEST-UI-640)
- **Class:** approximate (tolerance: ratio 1.9, computed in f64)

```formal
statement := all(Y, f64, holds(0.0 =< Y and Y =< 1.0) => holds((Y > 0.5 -> ui.luminance_ratio(0.0, Y) ; ui.luminance_ratio(1.0, Y)) >= 1.9)).
evidence := sampled(gen.CanvasMeanLuminance, 10000).
```

## 5. Tests

Tests verify the requirements above. Each runs in the stack gate (verification/); none runs per change.
Human-visual tests are run by the coordinator on the reference machines and recorded in the round record.

### TEST-UI-610 — Palette reaches every command
- **Verifies:** AC-UI-600.1
- **Method:** unit over the command registry

### TEST-UI-611 — Keyboard and pointer drawing produce equal pixels
- **Verifies:** AC-UI-600.2
- **Method:** golden-image comparison of 200 stroke paths drawn both ways

### TEST-UI-612 — Node builder names every control
- **Verifies:** AC-UI-602.3
- **Method:** unit over the control list of each workspace

### TEST-UI-613 — Region cycling order
- **Verifies:** AC-UI-601.1
- **Method:** unit over 200 random dock layouts

### TEST-UI-614 — Single focus invariant
- **Verifies:** AC-UI-601.2, AC-UI-604.3
- **Method:** property over 1000 random focus events

### TEST-UI-615 — Windows accessibility tree inspection
- **Verifies:** AC-UI-602.1
- **Method:** human-visual on the Windows reference machine

### TEST-UI-616 — VoiceOver reading of the workspaces
- **Verifies:** AC-UI-602.2
- **Method:** human-visual on the macOS reference machine

### TEST-UI-617 — Browser screen reader announcements
- **Verifies:** AC-UI-603.1
- **Method:** human-visual in the reference browser

### TEST-UI-618 — Browser capability declared degraded
- **Verifies:** AC-UI-603.2
- **Method:** unit on the capability report of the browser host

### TEST-UI-619 — Control names non-empty and bounded
- **Verifies:** AC-UI-604.1
- **Method:** unit over every control of every workspace

### TEST-UI-620 — Announcement deduplication
- **Verifies:** AC-UI-604.2
- **Method:** property over 500 announcement sequences

### TEST-UI-621 — Pairwise colour separation under simulated deficiency
- **Verifies:** AC-UI-605.1
- **Method:** unit: Machado et al. (2009) simulation at severity 1.0, OKLab distances and the pair classes of `colour-blind.md` §6.3 over the twelve sets generated from the `OverlayKind` table by `colour-blind.md` §6.1 (the sets are enumerated by the test, not listed by hand); golden values of `colour-blind.md` §6.2 for `#D55E00`

### TEST-UI-622 — Non-colour cue table complete
- **Verifies:** AC-UI-605.2
- **Method:** unit over `OverlayKind` and the handle classes; also checks that no two categories of one test set have equal cues in `colour-blind.md` §2.2

### TEST-UI-623 — No timers under reduced motion
- **Verifies:** AC-UI-606.1
- **Method:** ui-interaction with a scripted clock of 10 seconds

### TEST-UI-624 — Reduced motion values and resolution
- **Verifies:** AC-UI-606.2, AC-UI-606.3
- **Method:** unit over the durations table and the 9 resolution combinations

### TEST-UI-625 — Layout at six UI scales
- **Verifies:** AC-UI-607.1
- **Method:** ui-interaction layout test per workspace and scale at 0.75, 1.00, 1.25, 1.50, 1.75 and 2.00

### TEST-UI-626 — Minimum sizes scale
- **Verifies:** AC-UI-607.2
- **Method:** unit over the table of `ui-scaling.md` §2

### TEST-UI-627 — Canvas cursor clamp
- **Verifies:** AC-UI-608.1, AC-UI-608.2
- **Method:** property over 10000 random moves and resizes

### TEST-UI-628 — Contrast ratios
- **Verifies:** AC-UI-609.1
- **Method:** unit computing the WCAG 2.2 contrast ratio in f64

### TEST-UI-640 — Canvas overlay worst-case mean contrast
- **Verifies:** AC-UI-609.2
- **Method:** unit: 10000 sampled canvas mean luminances in [0, 1]; the edge colour of `overlays-inspection.md` §6.1 and the WCAG ratio of §8 of `colour-blind.md` against the mean; minimum 1.9

### TEST-UI-641 — Layout at the scale range
- **Verifies:** AC-UI-607.1
- **Method:** scripted: render the viewport header and handles at UI scales 0.75, 1.00, 1.25, 1.50, 1.75, 2.00; no clipped control and scaled sizes round to device pixels (`accessibility/ui-scaling.md` §5)

### TEST-UI-642 — Touch hit areas do not scale
- **Verifies:** AC-UI-607.2
- **Method:** unit: every touch hit area of `viewport/manipulation.md` §4.2 is at least 32 logical points at each scale in TEST-UI-641

### TEST-UI-643 — Accessibility tree names and roles of the viewport
- **Verifies:** AC-UI-602.4
- **Method:** inspection of the AccessKit tree on each host, once the verification of `accessibility/screen-readers.md` §1 has passed; roles and names of §2 present

### TEST-UI-644 — One announcement per committed manipulation
- **Verifies:** AC-UI-602.5
- **Method:** scripted: a manipulation with 40 preview moves and one release produces exactly one announcement; a preview produces none

### TEST-UI-669 — Linux screen-reader capability declared degraded
- **Verifies:** AC-UI-603.3
- **Method:** unit on the capability report of the Linux host
