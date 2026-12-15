# Viewport requirements

Owner: UI. Requirements REQ-UI-500 to REQ-UI-519. Each requirement is verified by the tests of
`tests.md`. Behaviour of the input that drives these requirements is in
`interactions/requirements.md`; accessibility of the viewport is in `accessibility/requirements.md`.

Measured quantities in this file are device or logical units as stated. "Frame" means one UI frame.

### REQ-UI-500 — Viewport state is UI state with a closed set of fields
- **Statement:** Every viewport's state is exactly one `ViewportState` in `UiState.viewports`, keyed by `PanelId`, with the fields of `viewport/state.md` §1.1. It is not undoable and it is changed only by `viewport.*` and REN `camera.*`/`render.request_preview` commands.
- **Priority:** must

#### AC-UI-500.1 — Fields and defaults are complete
- **Criterion:** `ViewportState::default_for` returns a value for every field of §1.1; a unit test compares the result with the table of §1.3 field by field. Zero differences.
- **Verification:** unit (TEST-UI-500)
- **Class:** exact

```formal
statement := all(Field, viewport.state_field,
        holds(viewport.field_value(viewport_state.default_for(ui.viewport_panel, viewport_prefs.default()), Field)
              == viewport.default_table_value(Field))).
evidence := exhaustive.
```

#### AC-UI-500.2 — Viewport state never enters the document
- **Criterion:** For 1000 random sequences of 20 `viewport.*` and `camera.set_zoom` (Viewport target) commands, the canonical document hash and the revision count of the branch are unchanged. Zero differences.
- **Verification:** property (TEST-UI-501)
- **Class:** exact

```formal
statement := all(Run, viewport.command_run, holds(canonical_document_hash(after(Run)) == canonical_document_hash(before(Run)) and revision_count(after(Run)) == revision_count(before(Run)))).
evidence := sampled(gen.ViewportCommandRun(20), 1000).
```

#### AC-UI-500.3 — Binding chain reaches the probe readout
- **Criterion:** For 200 random (binding, frame, display zoom) triples over the golden documents, `cmd:viewport.bind` stores the binding, `viewport_request_hash(state, binding, art)` (`viewport/state.md` §1.4.1) equals the hash of the stored `RenderOutput`, and `qry:viewport.pixel_at` returns the `PixelInspection` of that output. Clearing the binding by closing its document leaves `binding == None` and the readout hidden. Zero differences.
- **Verification:** integration (TEST-UI-555)
- **Class:** exact

```test
kind := integration.
given := [generated(200, viewport_request(Binding, Frame, Zoom)), fixture("golden documents")].
do := [cmd:viewport.bind(Binding), qry:viewport.pixel_at(Frame), close_document(Binding)].
expect := [stored_binding == Binding, viewport_request_hash(state, Binding, art) == stored_render_output_hash, pixel_at_result == pixel_inspection(stored_render_output), binding_after_close == None(), readout_visible() == false].
```

#### AC-UI-500.4 — The view size has one writer (DEF-UI-R11-581)
- **Criterion:** For 200 scripted panel rectangles (including a repeated rectangle, a zero side and sizes above 4096 device pixels) and scales s in {1.0, 1.25, 2.0}, the layout pass issues `cmd:camera.set` with a `Viewport` target exactly when the rectangle is the first one or differs from the previous one and has no zero side; the stored `view_width` and `view_height` equal `clamp(floor(w_pt * s), 1, 4096)` and `clamp(floor(h_pt * s), 1, 4096)`; a zero side leaves the camera unchanged and sets `ViewportStatus::Hidden`; and no other transition writes either field. Zero violations.
- **Verification:** unit (TEST-UI-500)
- **Class:** exact

```formal
statement := all(S, viewport.platform_scale, all(R, viewport.panel_rect_run,
        holds(array.all(viewport.layout_steps(S, R), X =>
                  viewport.issues_camera_set_viewport(X) == (viewport.is_first_or_changed(X) and (\+ viewport.has_zero_side(X)))
              and ((\+ viewport.has_zero_side(X)) => viewport.stored_view_width(X) == f64.clamp(f64.floor(width_pt(X) * S), 1.0, 4096.0)
                       and viewport.stored_view_height(X) == f64.clamp(f64.floor(height_pt(X) * S), 1.0, 4096.0))
              and (viewport.has_zero_side(X) => viewport.camera_unchanged(X) and viewport.status_after(X) == Hidden()))
              and array.all(viewport.view_size_writers(R), W => W == LayoutPass())))).
evidence := sampled_each(gen.PanelRectRunAtScale, 200).
```

### REQ-UI-501 — Display zoom uses pixel-perfect levels and anchor-preserving zoom
- **Statement:** Committed display zoom takes values in `DISPLAY_ZOOM_STEPS` (the integer levels 1..=64 and the fractional levels 0.0625, 0.125, 0.25, 0.5) or a multiple of 0.25 in `[0.25, 64.0]`. A continuous value produced by a pinch is transient and is never committed (`viewport/state.md` §3.2). Zoom keeps the canonical pixel under the anchor at the same screen point.
- **Priority:** must

#### AC-UI-501.1 — Step table is exact
- **Criterion:** `next_step` and `prev_step` over `DISPLAY_ZOOM_STEPS` return the listed neighbours for every entry, and clamp at both ends (0.0625 stays at 0.0625 on Out; 64.0 stays on In). Zero differences over all 68 entries.
- **Verification:** unit (TEST-UI-502)
- **Class:** exact

```formal
statement := all(Z, viewport.display_zoom_step, holds(next_step(Z) == display_zoom_next(Z) and prev_step(Z) == display_zoom_prev(Z))) & holds(prev_step(limit.ui_vp_zoom_min) == limit.ui_vp_zoom_min and next_step(limit.ui_vp_zoom_max) == limit.ui_vp_zoom_max).
evidence := [exhaustive, concrete].
```

#### AC-UI-501.2 — Anchor stays under the pointer
- **Criterion:** For 10000 random (z0, z1, anchor) triples with z0, z1 in the step table and anchors inside the canvas, the canonical raster coordinate under the anchor before and after the change differs by at most 1e-9 canonical pixels.
- **Verification:** property (TEST-UI-503)
- **Class:** approximate (tolerance 1e-9 canonical pixels)

```formal
statement := all(T, viewport.zoom_anchor, holds(v3.distance(canonical_under_anchor(z0(T), anchor(T)), canonical_under_anchor(z1(T), anchor(T))) =< 1.0e-9)).
evidence := sampled(gen.ZoomAnchor, 10000).
```

#### AC-UI-501.3 — Pixel-perfect levels map to whole device pixels at scales 1.0 and 2.0
- **Criterion:** At display scale 1.0 and at scale 2.0, and each integer level z in 1..=64, every canonical pixel edge in a 64 by 64 canvas falls on a device pixel boundary (zero fractional edges), checked by the viewport's edge function. Zero violations.
- **Verification:** unit (TEST-UI-504)
- **Class:** exact

```formal
statement := all(S, viewport.pixel_perfect_scale, all(Z, viewport.zoom_level, all(E, viewport.canvas_edge, holds(viewport.edge_fractional(E, Z, S) == 0.0)))).
evidence := exhaustive.
```

#### AC-UI-501.4 — Fit chooses the largest committable level that fits
- **Criterion:** For 5000 random box and viewport sizes, `fit_display_zoom` returns the largest entry of `DISPLAY_ZOOM_STEPS` not above `fit` (capped at 64.0, and 0.0625 when none is), and no committed value larger than fit except the 0.0625 floor. Zero violations.
- **Verification:** property (TEST-UI-505)
- **Class:** exact

```formal
statement := all(B, viewport.fit_sizes, holds(fit_display_zoom(B) == step_floor(f64.min(fit_value(B), limit.ui_vp_zoom_max))) & holds(fit_display_zoom(B) =< fit_value(B) or fit_display_zoom(B) == limit.ui_vp_zoom_min)).
evidence := sampled(gen.FitSizes, 5000).
```

#### AC-UI-501.5 — Zoom keeps the pointer's canonical pixel fixed
- **Criterion:** For 500 random pointer positions inside the canvas and random wheel steps, Ctrl+wheel steps (`Set`) and pinch sequences (`viewport/state.md` §3.3, `interactions/input-mapping.md` §2.2, §4.1), the canonical raster pixel under the pointer before and after the committed change is equal. Zero differences.
- **Verification:** property (TEST-UI-633)
- **Class:** exact

```formal
statement := all(G, viewport.zoom_gesture, holds(canonical_pixel_under(pointer(G), state_before(G)) == canonical_pixel_under(pointer(G), committed_state(G)))).
evidence := sampled(gen.ZoomGesture, 500).
```

#### AC-UI-501.6 — Non-integral device scales draw uneven widths, never another level
- **Criterion:** At display scales 1.25 and 1.50 and each integer level z in 1..=64, every canonical pixel i of a 64 pixel run has its device edges at `floor(i * z * s)` and `floor((i + 1) * z * s)`, so its width is `floor(z * s)` or `ceil(z * s)`, and the device edge after pixel 63 equals `floor(64 * z * s)`. The committed level is the integer z. Zero violations over the 64 levels at each scale.
- **Verification:** unit (TEST-UI-556)
- **Class:** exact

```formal
statement := all(S, viewport.uneven_scale, all(Z, viewport.zoom_level, all(I, viewport.run_pixel_index, holds(device_edge_start(I, Z, S) == f64.floor(f64.of_int(I) * f64.of_int(Z) * S) and device_edge_end(I, Z, S) == f64.floor(f64.of_int(I + 1) * f64.of_int(Z) * S) and (device_width(I, Z, S) == f64.floor(f64.of_int(Z) * S) or device_width(I, Z, S) == f64.ceil(f64.of_int(Z) * S)))) & holds(device_edge_end(63, Z, S) == f64.floor(64.0 * f64.of_int(Z) * S)) & holds(committed_display_zoom(Z) == f64.of_int(Z)))).
evidence := exhaustive.
```

#### AC-UI-501.7 — The zoom ease is replayable viewport state (DEF-UI-R7-583)
- **Criterion:** For 200 scripted `viewport.set_zoom` and `viewport.fit` commands followed by scripted `Tick` sequences, the drawn zoom and target at each `Tick` equal the formula of `viewport/state.md` §3.7 evaluated from `ViewportState.ease` and the `Tick` time, a replay of the same command and `Tick` log gives equal `UiState` and equal drawn values at every step, the ease is a field of `UiState.viewports` and not of the boundary, and with reduced motion on no ease is stored. Zero differences.
- **Verification:** unit (TEST-UI-664)
- **Class:** exact

```formal
statement := all(R, viewport.zoom_ease_script,
        holds(array.all(ticks(R), T =>
                  viewport.drawn_zoom_at(R, T) == viewport.ease_zoom(viewport.ease_before(R, T), tick_time(T))
              and viewport.drawn_target_at(R, T) == viewport.ease_target(viewport.ease_before(R, T), tick_time(T)))
              and viewport.replayed_ui_state(R) == viewport.final_ui_state(R)
              and viewport.replayed_drawn_values(R) == viewport.drawn_values(R)
              and (reduced_motion(R) -> viewport.ease_stored(R) == None() ; true)))
    & holds(viewport.is_field_of(viewport_state, "ease") and (\+ viewport.is_field_of(ui.boundary, "ease"))).
evidence := [sampled(gen.ZoomEaseScript, 200), static("the type definitions of viewport/state.md section 1.1 and application-shell/types.md: ease is a field of ViewportState and of no boundary type")].
```

#### AC-UI-501.8 — The UI scale does not change the pixel-perfect rules (DEF-UI-R11-588)
- **Criterion:** For each platform scale `s` in {1.0, 2.0, 1.25} and each UI scale `u` in {0.75, 1.00, 1.50}, and each integer level z in 1..=64, the device edges of a 64 pixel run are `floor(i * z * s)` (equal to the edges at `u = 1.00`), `ScaleNotIntegral` is raised exactly when `s` is not an integer and `z * s` is not an integer, and the view size written by the layout pass of `viewport/state.md` §1.3 for a 300 by 200 point panel is `floor(300 * s)` by `floor(200 * s)`. Zero differences between the values at `u = 0.75`, `u = 1.50` and `u = 1.00`.
- **Verification:** unit (TEST-UI-504)
- **Class:** exact

```formal
statement := all(S, viewport.platform_scale, all(U, viewport.ui_scale, all(Z, viewport.zoom_level,
        all(I, viewport.run_pixel_index,
            holds(viewport.device_edge_start(I, Z, S, U) == f64.floor(f64.of_int(I) * f64.of_int(Z) * S)
                  and viewport.device_edge_start(I, Z, S, U) == viewport.device_edge_start(I, Z, S, 1.00)))
        & holds(viewport.scale_not_integral(Z, S, U) == (f64.floor(S) \== S and f64.floor(f64.of_int(Z) * S) \== f64.of_int(Z) * S))
        & holds(viewport.layout_view_width(300.0, S, U) == f64.floor(300.0 * S)
                and viewport.layout_view_height(200.0, S, U) == f64.floor(200.0 * S))))).
evidence := exhaustive.
```

#### AC-UI-501.9 — The window's Ctrl+wheel keeps the sprite pixel under the pointer, within the rounding of the drawn canvas (WG-6866)
- **Criterion:** For 2000 random windows (width 640 to 3840 and height 480 to 2160 points), sprites (1 to 512 pixels on each side), committed zooms, pointer positions inside the Document body and non-zero Ctrl+wheel `Line` deltas, the canonical coordinate under the pointer, `(P - canvas_left) / z` and `(P - canvas_top) / z` of the canvas `view.canvas_draw` draws, differs between the state before and the state after `app.wheel_state` by less than `3 / z0 + 3 / z1` canonical pixels on each axis, where `z0` and `z1` are the zooms before and after. Zero violations. The bound is the three integer roundings of the drawn canvas position (`viewport/state.md` section 3.8) in each of the two states; the zoom itself keeps the point exactly (AC-UI-501.2, AC-UI-501.5), and at a zoom the table clamps (64 on In, 0.0625 on Out) nothing moves.
- **Verification:** property (TEST-UI-2229)
- **Class:** approximate (tolerance `3 / z0 + 3 / z1` canonical pixels)

```formal
statement := all(T, viewport.wheel_zoom_case,
        holds(f64.abs(viewport.canonical_x(app.wheel_state(app_state_of(T), px(T), py(T), win_w(T), win_h(T), 0, dy(T), 1, 2), win_w(T), sprite_w(T), px(T))
                      - viewport.canonical_x(app_state_of(T), win_w(T), sprite_w(T), px(T)))
              < 3.0 / view.zoom_f(app_state_of(T)) + 3.0 / view.zoom_f(app.wheel_state(app_state_of(T), px(T), py(T), win_w(T), win_h(T), 0, dy(T), 1, 2))
              and f64.abs(viewport.canonical_y(app.wheel_state(app_state_of(T), px(T), py(T), win_w(T), win_h(T), 0, dy(T), 1, 2), win_h(T), sprite_h(T), py(T))
                          - viewport.canonical_y(app_state_of(T), win_h(T), sprite_h(T), py(T)))
              < 3.0 / view.zoom_f(app_state_of(T)) + 3.0 / view.zoom_f(app.wheel_state(app_state_of(T), px(T), py(T), win_w(T), win_h(T), 0, dy(T), 1, 2)))).
evidence := sampled(gen.WheelZoomCase, 2000).
```

#### AC-UI-501.10 — A blank sprite opens in Fit: the first view of a document is Fit, the fit rule gives 10 at 1920 by 1080, and a re-activation keeps the view (WG-6975, ADR-1644)
- **Criterion:** After the `Started` step the viewport is in Fit and holds no scale of its own. The fit rule the host's `ZoomFit` realises, for the Document group body of 1308 by 729 points and a 64 x 64 sprite, has `fit = min(1276 / 64, 697 / 64) = 10.890625` and the largest level not above it is 10 (the body size is a hand calculation, to be confirmed on a real launch by AC-UI-501.11). A document activated again keeps the zoom state it had; a zoom action stores a scale and ends Fit; `cmd:viewport.fit` sets Fit again. Zero differences.
- **Verification:** unit (TEST-UI-2696)
- **Class:** exact

```formal
statement := holds(viewport.fit_value(1308, 729, 64, 64) == 10.890625)
    & holds(viewport.fit_level(viewport.fit_value(1308, 729, 64, 64)) == 10.0)
    & holds(zoom_fit(view.viewport_state(app(app.launched))))
    & holds(\+ zoom_fit(view.viewport_state(viewport.zoomed_from(viewport.fit_set(app(app.launched)), 10.0, 1)))).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-UI-501.11 — Behaviour: the app opens on a 64 x 64 sprite shown at the fit zoom, and a click colours the pixel under it (WG-6975, ADR-1644)
- **Criterion:** The application is launched in a 1920 by 1080 window with nothing else done. The canvas shows a 64 x 64 sprite at the display zoom 10 (the label reads `1000%`), 640 by 640 points with its top-left corner at the point (640, 125). Clicking the pencil in the foreground colour at the point (745, 230), which is inside canvas pixel (10, 10), colours that pixel and no other. Fails when the sprite is not 64 x 64, when the zoom is not 10, or when any other pixel changes. The 1308 by 729 body, the origin (640, 125) and the point (745, 230) are hand-computed from the layout definitions and are to be confirmed against a real launch before they are relied on.
- **Verification:** ui-interaction (TEST-UI-2696)
- **Class:** exact

```test
kind := ui_interaction.
given := ["the application launched with the default blank document", "a window of 1920 by 1080 points", "the Pencil tool and the foreground colour of the start-up palette"].
do := ["read the sprite size and the zoom label", "press and release the pointer at the point (745, 230) of the canvas"].
expect := [sprite_width == 64, sprite_height == 64, zoom_label == "1000%", canvas_left == 640, canvas_top == 125, canvas_width == 640, canvas_height == 640, coloured_pixels == [[10, 10]]].
```

### REQ-UI-502 — Pan is fractional for the display and integral for the canonical camera
- **Statement:** Viewport pans move `camera.target` by a fractional display offset. Keyboard pans through `camera.pan` move by whole canonical pixels. Canonical renders always use the REN snapped origin.
- **Priority:** must

#### AC-UI-502.1 — Fractional pan preserves depth
- **Criterion:** For 10000 random pans with `|delta| <= 500` logical points, the target depth component is unchanged to 1e-12 and the target moves by `delta / z` canonical pixels mapped through the inverse projection, within 1e-9.
- **Verification:** property (TEST-UI-506)
- **Class:** approximate (tolerance 1e-9)

```formal
statement := all(P, viewport.pan_args, holds(v3.distance(v3.make(delta_x(P), delta_y(P), 0.0), v3.zero()) =< 500.0) => holds(f64.abs(target_depth(after_pan(P)) - target_depth(before_pan(P))) =< 1.0e-12 and v3.distance(target_move_canonical(P), inverse_projection(v3.div(v3.make(delta_x(P), delta_y(P), 0.0), display_zoom(P)))) =< 1.0e-9)).
evidence := sampled(gen.ViewportPan, 10000).
```

#### AC-UI-502.2 — Canonical render unaffected by fractional pan
- **Criterion:** For 100 random fractional viewport pans, the canonical render of the camera after each pan equals the canonical render of the snapped camera (REN `camera.md` §4.1) byte for byte. Zero differences.
- **Verification:** golden-image (TEST-UI-507)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("golden documents"), generated(100, fractional_viewport_pan(Pan))].
do := [pan_fractional(Pan), render_canonical_camera()].
golden := snapped_camera_render.
tolerance := exact.
expect := [bytes_equal(canonical_render_after_each_pan, snapped_camera_render_after_each_pan)].
```

#### AC-UI-502.3 — Content follows the pointer
- **Criterion:** A rightward drag of 10 logical points at display zoom 4 moves `camera.target` left by 2.5 canonical pixels, so the canonical content moves 2.5 canonical pixels rightward on screen. With the canvas cursor off in an orthographic view, Arrow Right (the binding of `interactions/input-mapping.md` §3.5, which is the one statement of it) moves the view right (content left) by one canonical pixel through REN `camera.pan`, and Shift+Arrow Right by 8. Zero differences in both directions.
- **Verification:** unit (TEST-UI-557)
- **Class:** exact

```formal
statement := holds(viewport.drag_target_dx(10.0, 4.0) == -2.5 and viewport.key_pan_dx(ArrowRight(), Unshifted(), CursorOff(), Orthographic()) == 1.0 and viewport.key_pan_dx(ArrowRight(), Shifted(), CursorOff(), Orthographic()) == 8.0).
evidence := concrete.
```

### REQ-UI-503 — Orthographic views are the REN projections
- **Statement:** The orthographic views are `Front`, `Dimetric2to1` and `Custom`, using REN projections only and stored once, as `camera.projection`; the view kind is derived from it (ADR-0073); a Custom projection that REN rejects is refused.
- **Priority:** must

#### AC-UI-503.1 — View preset equals REN default
- **Criterion:** `set_view(ViewChoice::Dimetric2to1)` sets `camera.projection` equal to REN `DEFAULT_PROJECTION` and `set_view(ViewChoice::Front)` sets the REN `Front` preset, both field by field, and `view_kind` of the result is `Dimetric2to1` and `Front` respectively. Zero differences.
- **Verification:** unit (TEST-UI-508)
- **Class:** exact

```formal
statement := holds(projection(viewport.set_view_state(Dimetric2to1())) == ren.default_projection() and view_kind(viewport.set_view_state(Dimetric2to1())) == Dimetric2to1() and projection(viewport.set_view_state(Front())) == ren.front_preset() and view_kind(viewport.set_view_state(Front())) == Front()).
evidence := concrete.
```

#### AC-UI-503.2 — Invalid custom projection is refused without change
- **Criterion:** For each degenerate projection in a set of 20 generated cases, `viewport.set_view` returns `err:viewport.view_invalid` and the `ViewportState` is equal before and after. Zero violations.
- **Verification:** unit (TEST-UI-509)
- **Class:** exact

```formal
statement := all(C, viewport.degenerate_projection_case,
        holds(cmd:viewport.set_view(app_state(C), panel(C), Custom(projection(C))) == Err("viewport.view_invalid")
              and viewport.state_after_refused_view(C) == viewport.stored(app_state(C), panel(C)))).
evidence := sampled(gen.DegenerateProjectionCase, 20).
```

#### AC-UI-503.3 — The view kind is derived, never stored (DEF-UI-R7-585)
- **Criterion:** For 1000 random viewport states, `view_kind` is `Perspective` exactly when `perspective_active` is true, and otherwise `Front`, `Dimetric2to1` or `Custom` by field-by-field equality of `camera.projection` with the REN `Front` preset and `DEFAULT_PROJECTION`. After 1000 random sequences of 50 `viewport.set_view` and `camera.set` (`Viewport` target) commands, no field other than `camera.projection` and `perspective_active` holds the orthographic view, and `view_kind` names the last projection set. Zero violations.
- **Verification:** property (TEST-UI-659)
- **Class:** exact

```formal
statement := all(S, viewport_state,
        holds(( perspective_active(S) -> view_kind(S) == Perspective()
              ; projection(S) == ren.front_preset() -> view_kind(S) == Front()
              ; projection(S) == ren.default_projection() -> view_kind(S) == Dimetric2to1()
              ; view_kind(S) == Custom() )))
    & all(Run, viewport_view_run,
        holds(viewport.view_holding_fields(Run) == ["camera.projection", "perspective_active"]
              and view_kind(final_state(Run)) == kind_of_last_projection(Run))).
evidence := [sampled(gen.ViewportState, 1000), sampled(gen.ViewportViewRun(50), 1000)].
```

### REQ-UI-504 — Perspective inspection is viewport-only
- **Statement:** The perspective inspection view (`perspective_active`) inspects volumetric geometry with a viewport camera. It produces no canonical pixels and is labelled as not canonical in the status line whenever it is active. A camera whose projection has family `Perspective` (ADR-1517) is a canonical view, is not labelled as inspection and is unaffected by this requirement.
- **Priority:** must

#### AC-UI-504.1 — Perspective never reaches canonical output
- **Criterion:** On a 20-asset document, exporting and rendering canonically with `perspective_active` true produces the same bytes as with `perspective_active` false and the same `camera.projection`. Zero differences.
- **Verification:** golden-image (TEST-UI-510)
- **Class:** exact

```test
kind := golden_image.
given := [document(assets(20), perspective_active(true)), document(assets(20), perspective_active(false), same_projection)].
do := [export_canonical, render_canonical].
golden := other_run_bytes.
tolerance := exact.
expect := [bytes_equal(export, export_other), bytes_equal(render, render_other)].
```

#### AC-UI-504.2 — Perspective fields are validated
- **Criterion:** For 1000 random perspective values, `validate` accepts exactly the values with `distance` in `[0.05, 1000]`, `fov_y` in `[pi/18, pi/2]` radians (10 to 90 degrees), `pitch` in `[-pi/2 + 0.01, pi/2 - 0.01]` and `yaw` in `(-pi, pi]`, and refuses any other finite value with `err:viewport.perspective_invalid` (a yaw of 4 radians is refused). Zero violations.
- **Verification:** property (TEST-UI-511)
- **Class:** exact

```formal
statement := all(C, viewport.perspective_case,
        holds(perspective.valid(perspective(C), limit.ui_vp_distance_min, limit.ui_vp_distance_max, limit.ui_vp_fov_min, limit.ui_vp_fov_max,
                                limit.ui_vp_pitch_abs_max, limit.ui_vp_yaw_max)
              == (limit.ui_vp_distance_min =< distance(perspective(C)) and distance(perspective(C)) =< limit.ui_vp_distance_max
                  and limit.ui_vp_fov_min =< fov_y(perspective(C)) and fov_y(perspective(C)) =< limit.ui_vp_fov_max
                  and -limit.ui_vp_pitch_abs_max =< pitch(perspective(C)) and pitch(perspective(C)) =< limit.ui_vp_pitch_abs_max
                  and -limit.ui_vp_yaw_max < yaw(perspective(C)) and yaw(perspective(C)) =< limit.ui_vp_yaw_max))
        & (holds(perspective.valid(perspective(C), limit.ui_vp_distance_min, limit.ui_vp_distance_max, limit.ui_vp_fov_min, limit.ui_vp_fov_max,
                                   limit.ui_vp_pitch_abs_max, limit.ui_vp_yaw_max))
           => holds(not_err(cmd:viewport.set_perspective(app_state(C), panel(C), perspective(C)), "viewport.perspective_invalid")))
        & (holds((\+ perspective.valid(perspective(C), limit.ui_vp_distance_min, limit.ui_vp_distance_max, limit.ui_vp_fov_min, limit.ui_vp_fov_max,
                                       limit.ui_vp_pitch_abs_max, limit.ui_vp_yaw_max)))
           => holds(cmd:viewport.set_perspective(app_state(C), panel(C), perspective(C)) == Err("viewport.perspective_invalid")))).
evidence := sampled(gen.PerspectiveCase, 1000).
```

#### AC-UI-504.3 — Status line names non-canonical perspective
- **Criterion:** While `perspective_active` is true, the status string contains `Perspective inspection: not canonical`, and it does not when false. Verified by a UI test on the status model for all 4 view kinds.
- **Verification:** ui-interaction (TEST-UI-512)
- **Class:** exact

```test
kind := ui_interaction.
given := [for_each(view_kind, [Perspective(), Front(), Dimetric2to1(), Custom()]), status_model()].
do := [set(perspective_active, true), read(status_string), set(perspective_active, false), read(status_string)].
expect := [contains(status_string_when_active, "Perspective inspection: not canonical"), (\+ contains(status_string_when_inactive, "Perspective inspection: not canonical"))].
```

### REQ-UI-505 — Grid overlay is pixel-aligned and hidden below four device pixels
- **Statement:** The grid is drawn at canonical pixel boundaries from the sprite grid, and only when one canonical pixel covers at least four device pixels.
- **Priority:** must

#### AC-UI-505.1 — Visibility threshold
- **Criterion:** For display zoom z and scale s, the grid is drawn if and only if `z * s >= 4`, checked for 1000 random pairs. Zero violations.
- **Verification:** unit (TEST-UI-513)
- **Class:** exact

```formal
statement := all(P, ui.zoom_scale_pair,
        holds(ui.grid_drawn(zoom(P), scale(P)) == (zoom(P) * scale(P) >= 4.0))).
evidence := sampled(gen.ZoomScalePair, 1000).
```

#### AC-UI-505.3 — The grid rule ignores the UI scale (DEF-UI-R11-588)
- **Criterion:** For 1000 random (z, s, u) triples with u in {0.75, 1.00, 1.50}, the grid is drawn if and only if `z * s >= 4`; the result is equal for the three values of u. Zero violations.
- **Verification:** unit (TEST-UI-513)
- **Class:** exact

```formal
statement := all(P, ui.zoom_scale_ui_triple,
        holds(ui.grid_drawn_at_ui_scale(zoom(P), scale(P), ui_scale(P)) == (zoom(P) * scale(P) >= 4.0)
              and ui.grid_drawn_at_ui_scale(zoom(P), scale(P), ui_scale(P)) == ui.grid_drawn(zoom(P), scale(P)))).
evidence := sampled(gen.ZoomScaleUiTriple, 1000).
```

#### AC-UI-505.2 — Lines on boundaries
- **Criterion:** For a grid with origin and cell size from 1 to 64, every drawn line lies at a canonical pixel boundary (integer raster coordinate) with zero fractional offset. Zero violations over 500 generated grids.
- **Verification:** golden-image (TEST-UI-514)
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, grid(Origin, CellSize), cell_size(range(1, 64))), drawn_grid_lines(Grid)].
do := [draw_grid(Grid)].
golden := integer_raster_boundaries(Grid).
tolerance := exact.
expect := [array.all(drawn_line_coordinates, C => fractional_offset(C) == 0.0)].
```

### REQ-UI-506 — Rulers and guides use canonical coordinates and stay outside the canvas
- **Statement:** Rulers show canonical pixel coordinates with tick spacing chosen from the table of `overlays-inspection.md` §3.1, in strips outside the canvas. Guides are drawn with the dash pattern and colour of §3.2 and are created by dragging from a ruler.
- **Priority:** must

#### AC-UI-506.1 — Tick spacing is the smallest power of two giving at least 40 points
- **Criterion:** For 2000 random zoom values, the spacing returned is the smallest value in {1,...,256} with `z * spacing >= 40`, or 256 when none exists below. Zero violations.
- **Verification:** unit (TEST-UI-515)
- **Class:** exact

```formal
statement := all(Z, viewport.zoom_value,
        holds(array.any(viewport.tick_spacing_set(), S => S == viewport.tick_spacing(Z))
              and (Z * f64.of_int(viewport.tick_spacing(Z)) >= 40.0 or viewport.tick_spacing(Z) == 256)
              and array.all(array.filter(viewport.tick_spacing_set(), S => S < viewport.tick_spacing(Z)), S => Z * f64.of_int(S) < 40.0))).
evidence := sampled(gen.ZoomValue, 2000).
```

#### AC-UI-506.2 — Ruler strips never overlap canvas pixels
- **Criterion:** For 100 layouts, the ruler rectangles and the canvas rectangle have zero overlapping device pixels.
- **Verification:** golden-image (TEST-UI-516)
- **Class:** exact

```test
kind := golden_image.
given := [generated(100, viewport_layout(Layout)), rulers_and_canvas_rectangles(Layout)].
do := [layout_viewport(Layout)].
golden := device_pixel_overlap_count(0).
tolerance := exact.
expect := [overlapping_device_pixels(ruler_rectangles(Layout), canvas_rectangle(Layout)) == 0].
```

#### AC-UI-506.3 — Guide drag creates one guide with rounded position
- **Criterion:** A scripted drag from ruler to canvas at 200 random positions issues exactly one `guide.create` with `position = round_half_even(canonical position)`; a release over the ruler issues none. Zero violations.
- **Verification:** ui-interaction (TEST-UI-517)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, ruler_to_canvas_drag(Position)), fixture("viewport with rulers and canvas")].
do := [drag(ruler, canvas, Position), drag(ruler, ruler, Position)].
expect := [guide_create_count == 1, guide_create_position == round_half_even(canonical_position(Position)), guide_create_on_release_over_ruler == 0].
```

### REQ-UI-507 — Depth, part and band inspection read canonical buffers
- **Statement:** Depth, Part and Band inspection modes display canonical buffers through the ramps of `overlays-inspection.md` §3.3, with patterns in addition to colour, and never re-render or write a buffer.
- **Priority:** must

#### AC-UI-507.1 — Depth ramp is monotone
- **Criterion:** For a depth buffer with 1000 random covered pixels, the ramp value is non-decreasing in depth, 0 at the minimum and 255 at the maximum. Zero violations.
- **Verification:** property (TEST-UI-518)
- **Class:** exact

```formal
statement := all(B, viewport.covered_depth_buffer,
        holds(array.all(depths(B), D1 => array.all(depths(B), D2 => D1 > D2 or viewport.ramp_value(B, D1) =< viewport.ramp_value(B, D2)))
              and viewport.ramp_value(B, viewport.min_depth(B)) == 0
              and viewport.ramp_value(B, viewport.max_depth(B)) == 255)).
evidence := sampled(gen.CoveredDepthBuffer(1000), 1).
```

#### AC-UI-507.2 — Inspection does not change canonical bytes
- **Criterion:** Switching among Normal, Depth, Part and Band 100 times leaves the canonical render hash unchanged. Zero differences.
- **Verification:** golden-image (TEST-UI-519)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("golden document"), inspection_modes([Normal(), Depth(), Part(), Band()])].
do := [repeat(100, switch_inspection_mode(next_of([Normal(), Depth(), Part(), Band()])))].
golden := canonical_render_hash_before_switching.
tolerance := exact.
expect := [canonical_render_hash_after == canonical_render_hash_before_switching].
```

#### AC-UI-507.3 — Depth bands are distinguishable without colour
- **Criterion:** Rubric: on the depth-ramp scene of `rendering/testing.md` golden scenes, at 1x on the golden sheet, a reviewer can tell apart the depth bands of the scene (adjacent depth values that differ by one step of the ramp are not required to be told apart, but every band of at least 8 covered pixels is), and the uncovered pixels are visibly the 4 by 4 checkerboard of `overlays-inspection.md` §3.3.1. Pass when the reviewer records a pass on every golden scene in the round record. The rubric is a judgement about what the sheet shows; it does not restate AC-UI-507.1, which bounds the ramp exactly.
- **Verification:** human-visual (TEST-UI-520)
- **Class:** subjective (rubric above; bounded by AC-UI-507.1, which is exact)

```test
kind := human_visual.
procedure := [review(depth_ramp_scene_of_golden_scenes, at("1x"), sheet("golden"), who("reviewer"), score("band distinguishable: every band of at least 8 covered pixels"), score("uncovered pixels: 4 by 4 checkerboard of overlays-inspection.md section 3.3.1"))].
expect := [every_band_of_at_least_8_covered_pixels_distinguishable == true, uncovered_pixels_show_4x4_checkerboard == true, pass_recorded_for_every_golden_scene_in_round_record == true].
```

### REQ-UI-508 — Layer isolation is a display filter
- **Statement:** Isolation hides or shows layers for display without changing layer properties; references to removed layers are dropped without error.
- **Priority:** must

#### AC-UI-508.1 — Isolation leaves layer properties unchanged
- **Criterion:** For 500 random isolation sets, the layer property table of the sprite is equal before and after. Zero differences.
- **Verification:** unit (TEST-UI-521)
- **Class:** exact

```formal
statement := all(C, viewport.isolation_on_sprite_case,
        holds(viewport.layer_property_table(sprite(C)) == viewport.layer_property_table(viewport.sprite_after_isolation(C)))).
evidence := sampled(gen.IsolationOnSpriteCase, 500).
```

#### AC-UI-508.2 — Removed layers are dropped silently
- **Criterion:** After deleting a layer named by an isolation set, the next viewport read contains no reference to it and no error is returned. Verified for 100 random deletions.
- **Verification:** unit (TEST-UI-522)
- **Class:** exact

```formal
statement := all(D, viewport.isolated_layer_deletion,
        holds(qry:viewport.get(app_state_after_delete(D), panel(D)) == Ok(viewport.stored(app_state_after_delete(D), panel(D)))
              and (\+ array.any(isolated_layers(viewport.stored(app_state_after_delete(D), panel(D))), L => L == deleted_layer(D))))).
evidence := sampled(gen.ViewportLayerDeletion, 100).
```

### REQ-UI-509 — Pixel inspection reports canonical values only
- **Statement:** The pixel readout shows the values of `PixelInspection` from the canonical render of the viewport's current request, with the field order of `overlays-inspection.md` §5.
- **Priority:** must

#### AC-UI-509.1 — Readout equals canonical value
- **Criterion:** For 2000 random probed pixels of 10 golden renders, the readout colour equals the canonical `PixelInspection.colour` and the palette index equals the canonical index. Zero differences.
- **Verification:** golden-image (TEST-UI-523)
- **Class:** exact

```test
kind := golden_image.
given := [generated(2000, probed_pixel(Pixel, Render)), fixture("10 golden renders")].
do := [probe_pixel(Pixel, Render)].
golden := canonical_pixel_inspection(Pixel, Render).
tolerance := exact.
expect := [readout_colour == canonical_colour(Pixel, Render), readout_palette_index == canonical_palette_index(Pixel, Render)].
```

#### AC-UI-509.2 — Readout is refreshed at most once per frame
- **Criterion:** A scripted pointer that moves 200 times within one frame causes at most one `qry:render.inspect_pixel` per frame. Zero violations over 100 frames.
- **Verification:** ui-interaction (TEST-UI-524)
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scripted pointer: 200 moves within one frame"), frames(100)].
do := [move_pointer(200, within_one_frame), advance_frame()].
expect := [inspect_pixel_queries_per_frame_max =< 1, frames_with_more_than_one_inspect_pixel == 0].
```

#### AC-UI-509.3 — Keyboard-only probing (DEF-UI-R1-513)
- **Criterion:** With the canvas cursor on at canonical pixel (x, y) and the pointer outside the window, the readout shows the canonical `PixelInspection` of (x, y) and the position row reads x, y. With the cursor off and the pointer outside the canvas, the readout box is hidden and no `qry:render.inspect_pixel` is issued. Zero differences over 300 scripted cursor positions.
- **Verification:** ui-interaction (TEST-UI-558)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(300, cursor_position(X, Y)), fixture("canonical render of the viewport")].
do := [cursor_on(at(X, Y)), pointer_outside_window(), read_readout(), cursor_off(), pointer_outside_canvas(), read_readout()].
expect := [readout_value == canonical_pixel_inspection(X, Y), position_row == position(X, Y), readout_box_hidden_when_cursor_off == true, inspect_pixel_queries_while_hidden == 0].
```

### REQ-UI-510 — Geometry, skeleton, collision and force overlays
- **Statement:** Overlays for geometry, skeleton, colliders and forces draw from domain and sandbox values by the formulas of `overlays-inspection.md` §6, with colour and dash patterns that do not rely on colour alone.
- **Priority:** must

#### AC-UI-510.1 — Force arrow length formula
- **Criterion:** For 5000 random forces, the arrow length equals `clamp(0.5 * |F|, 8, 256)` logical points within 1e-12. Zero violations.
- **Verification:** unit (TEST-UI-525)
- **Class:** approximate (tolerance 1e-12 points)

```formal
statement := all(F, viewport.force, holds(f64.abs(arrow_length(F) - f64.clamp(0.5 * v3.distance(force(F), v3.zero()), 8.0, 256.0)) =< 1.0e-12)).
evidence := sampled(gen.Force, 5000).
```

#### AC-UI-510.2 — Collider states are distinguishable in greyscale
- **Criterion:** The three collider states (static, kinematic, in contact) have pairwise different dash patterns or widths, verified by the overlay style table. Zero collisions.
- **Verification:** unit (TEST-UI-526)
- **Class:** exact

```formal
statement := all(A, viewport.collider_state, all(B, viewport.collider_state, holds(A \== B) => holds(dash_pattern(A) \== dash_pattern(B) or line_width(A) \== line_width(B)))).
evidence := exhaustive.
```

#### AC-UI-510.3 — Sockets, contacts, constraints, anchors and displacement are drawn with their cue (brief sections 10 and 11)
- **Criterion:** `OverlayKind` has the categories `Sockets`, `ContactPoints`, `Constraints`, `Anchors` and `Displacement` (`overlays-inspection.md` §6.5), and each has a row of the cue table of `accessibility/colour-blind.md` §7 with a shape, dash or letter besides colour. The overlay style table draws each category with its shape. Zero missing rows or cues over the 5 categories.
- **Verification:** unit (TEST-UI-559)
- **Class:** exact

```formal
statement := all(K, viewport.overlay_category, holds(cue_table_row_count(K) >= 1 and (cue_has_shape(K) or cue_has_dash(K) or cue_has_letter(K))) & holds(overlay_style_draws_shape(K))).
evidence := exhaustive.
```

#### AC-UI-510.4 — Geometry edge colour rule (DEF-UI-R7-595)
- **Criterion:** For 2000 random (edge segment, canonical buffer) pairs, the edge colour of `overlays-inspection.md` §6.1 is `#000000` when the mean relative luminance over the canonical pixels the segment crosses and their 4-neighbours (alpha-zero pixels excluded) is greater than 0.5, and `#FFFFFF` otherwise, including the mean 0 when no pixel qualifies and the tie at exactly 0.5. The colour computed again under an unchanged cache key (render request hash, geometry content hash, view transform hash) is the cached value, and it is recomputed when any one of the three changes. Zero violations.
- **Verification:** unit (TEST-UI-655)
- **Class:** exact

```formal
statement := all(C, viewport.edge_colour_case,
        holds(viewport.edge_colour(C) == (viewport.mean_relative_luminance(C) > 0.5 -> viewport.black() ; viewport.white()))
        & all(K, viewport.edge_cache_key_part,
              holds(viewport.edge_colour_under_unchanged_key(C) == viewport.cached_edge_colour(C)
                    and viewport.edge_colour_recomputed_after_change(C, K)))).
evidence := sampled(gen.EdgeColourCase, 2000).
```

#### AC-UI-510.5 — Geometry vertex and normal visibility (DEF-UI-R7-595)
- **Criterion:** For 1000 random (display zoom, view kind, selected-vertex) triples, a vertex is drawn if and only if `z >= 2`, as a 4 by 4 physical-pixel square when selected and 3 by 3 otherwise; a normal is drawn if and only if `GeometryNormals` is on and the view is `Perspective` or `z >= 8`, as a segment of 12 logical points ending in a filled dot of radius 2 logical points. Zero violations.
- **Verification:** unit (TEST-UI-656)
- **Class:** exact

```formal
statement := all(T, viewport.vertex_normal_case,
        holds(vertex_drawn(T) == (zoom(T) >= 2.0))
        & (holds(zoom(T) >= 2.0) => holds(vertex_square_px(T) == (selected(T) -> 4 ; 3)))
        & holds(normal_drawn(T) == (normals_on(T) and (view_kind(T) == Perspective() or zoom(T) >= 8.0)))
        & (holds(normal_drawn(T)) => holds(normal_length_logical(T) == 12.0 and normal_dot_radius_logical(T) == 2.0))).
evidence := sampled(gen.VertexNormalCase, 1000).
```

#### AC-UI-510.6 — Bone and joint-limit drawing (DEF-UI-R7-595, DEF-UI-R7-596)
- **Criterion:** For 500 random skeletons and poses, each bone is drawn solid in dark orange at even parent-chain depth and dashed (4 on, 2 off) in dark sky at odd depth, with a joint circle of radius 3 logical points at its head and a double outline (2 px and 4 px) when selected. Each hinge limit is an arc from `min` to `max` in the plane perpendicular to the hinge axis; each ball limit (`JointLimit::Ball`) is an ellipse with conjugate semi-diameters `24 * tan(swing_y) * p(Y_b)` and `24 * tan(swing_z) * p(Z_b)` logical points (`overlays-inspection.md` §6.2), equal to the formula within 1e-9 points in orthographic and Perspective views, plus the twist arc; a limit is dashed (4 on, 2 off) exactly when `qry:pose.limit_status` flags its bone. Zero violations.
- **Verification:** unit (TEST-UI-657)
- **Class:** approximate (tolerance 1e-9 logical points)

```formal
statement := all(K, viewport.skeleton_pose, all(B, skeleton.bone, holds(array.any(bones(K), Same(B))) => holds(bone_style(K, B) == (parent_chain_depth(K, B) rem 2 == 0 -> solid_style(dark_orange()) ; dashed_style(dark_sky(), 4, 2)) and joint_circle_radius(K, B) == 3.0 and (selected(K, B) -> outline_widths(K, B) == pair(2.0, 4.0) ; true) and (hinge(K, B) -> hinge_arc_min_to_max(K, B) ; f64.abs(ball_ellipse_semi_y(K, B) - 24.0 * f64.tan(swing_y(K, B)) * project_y(K, B)) =< 1.0e-9 and f64.abs(ball_ellipse_semi_z(K, B) - 24.0 * f64.tan(swing_z(K, B)) * project_z(K, B)) =< 1.0e-9) and twist_arc_drawn(K, B) and (limit_dashed(K, B) == limit_status_flags(K, B))))).
evidence := sampled(gen.SkeletonPose, 500).
```

### REQ-UI-511 — Joint and IK target manipulation
- **Statement:** Joint rotation and IK target drags show a preview and issue exactly one `pose.set_bone` or `pose.set_ik_target` on release, with the snapping and drag-plane rules of `manipulation.md` §2.
- **Priority:** must

#### AC-UI-511.1 — One command per drag
- **Criterion:** For 300 scripted joint and IK drags with 50 intermediate samples each, exactly one RIG command is issued per drag, on release. Zero violations.
- **Verification:** ui-interaction (TEST-UI-527)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(300, joint_or_ik_drag(Drag, Samples(50)))].
do := [drag(Drag, samples(50)), release()].
expect := [rig_commands_per_drag == 1, rig_command_issued_only_on_release == true].
```

#### AC-UI-511.2 — Joint snap is 15 degrees under Shift
- **Criterion:** For 1000 random drags with Shift held, the committed angle is a multiple of `pi/12` within 1e-12 radians. Zero violations.
- **Verification:** property (TEST-UI-528)
- **Class:** approximate (tolerance 1e-12 rad)

```formal
statement := all(D, viewport.shift_drag, holds(f64.abs(committed_angle(D) - (3.141592653589793 / 12.0) * f64.round(committed_angle(D) / (3.141592653589793 / 12.0))) =< 1.0e-12)).
evidence := sampled(gen.ShiftDrag, 1000).
```

#### AC-UI-511.3 — Cancel issues no command
- **Criterion:** For 200 scripted drags cancelled by Esc at random points, zero RIG commands are issued and the pose is unchanged. Zero violations.
- **Verification:** ui-interaction (TEST-UI-529)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, drag_cancelled_by_esc(Drag, Point))].
do := [drag(Drag), press_esc_at(Point)].
expect := [rig_commands_issued == 0, pose_after == pose_before].
```

#### AC-UI-511.5 — Command payloads are complete and carry the clamped value (DEF-UI-R7-584, DEF-UI-R7-604)
- **Criterion:** For 300 scripted end-effector drags, the committed `IkTargetState` equals the base state `S0` of `manipulation.md` §2.2 in every field except `position`. For 300 scripted joint drags on bones with `Hinge` and `Ball` limits, the committed `rotation` equals `Evaluation.pose.bones[bone].rotation` of `qry:rig.evaluate` for the dragged pose, and the preview pose equals `Evaluation.pose`. Zero violations.
- **Verification:** ui-interaction (TEST-UI-666)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(300, end_effector_drag(Drag)), generated(300, joint_drag_hinge_or_ball_limits(Drag))].
do := [drag(Drag), qry:rig.evaluate(pose_of(Drag))].
expect := [ik_target_fields_except_position(committed) == ik_target_fields_except_position(base_state_S0()), committed_rotation == evaluation_bone_rotation(Drag, bone_of(Drag)), preview_pose == evaluation_pose(Drag)].
```

#### AC-UI-511.6 — A joint drag rotates about the view normal (DEF-UI-R7-599)
- **Criterion:** For 1000 random rest rotations and parent rotations, with `n_w` the view normal, the head-to-tail direction `d` of the dragged bone satisfies `dot(d_new, n_w) == dot(d_old, n_w)` to 1e-12 for `rot_new = Quat::from_axis_angle(conj(P) * n_w, delta) * rot0`, and the worked example of `manipulation.md` §2.1 gives 120 degrees from +X. Zero violations.
- **Verification:** property (TEST-UI-552)
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, viewport.joint_drag_case,
        holds(f64.abs(v3.dot(viewport.dragged_direction(C, delta(C)), view_normal(C)) - v3.dot(viewport.rest_direction(C), view_normal(C))) =< 1.0e-12))
    & holds(viewport.worked_example_angle_from_x_degrees() == 120.0).
evidence := [sampled(gen.JointDragCase, 1000), concrete].
```

#### AC-UI-511.4 — Shift pressed mid-drag snaps only at a move that holds it (DEF-UI-R1-528)
- **Criterion:** For 500 scripted joint drags in which Shift is pressed at a random move and held to release, the preview snaps from that move on, and the committed angle is a multiple of `pi/12` within 1e-12 radians if and only if Shift is held on the release move. Zero violations.
- **Verification:** ui-interaction (TEST-UI-528)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(500, joint_drag_shift_pressed_at_random_move(Drag))].
do := [drag(Drag, shift_pressed_at_random_move_and_held_to_release)].
expect := [preview_snaps_from_shift_move == true, committed_angle_multiple_of_pi_over_12_within_1e12 == shift_held_on_release].
```

### REQ-UI-512 — Physics interaction: streamed body drag and single impulse
- **Statement:** A body drag streams `sim.drag_attachment` at most once per frame and releases through the declared release command; an impulse is one `sim.apply_impulse` on release. Both follow `manipulation.md` §3.
- **Priority:** must

#### AC-UI-512.1 — Streamed rate bound
- **Criterion:** For a 2-second scripted drag at 120 Hz frame rate, the number of `sim.drag_attachment` commands is at most 120 per second and equals the number of frames in which the pointer moved, and every command carries `at_step` equal to `state.step` of the running sandbox at its application, so zero `err:sim.input_out_of_range` is returned (`manipulation.md` §1). Zero violations.
- **Verification:** ui-interaction (TEST-UI-530)
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sandbox running"), drag_script(duration_seconds(2), frame_rate_hz(120))].
do := [drag_script(duration_seconds(2))].
expect := [drag_attachment_commands_per_second =< 120, drag_attachment_commands == frames_with_pointer_moved, array.all(drag_attachment_commands, C => at_step(C) == running_sandbox_step_at_application(C)), input_out_of_range_errors == 0].
```

#### AC-UI-512.3 — Collider move is preview then one command, kinematic only (brief section 11, DEF-UI-R1-506)
- **Criterion:** For 200 scripted collider drags, zero `sim.move_collider` commands are issued before release, exactly one is issued on release with the final transform, and a press on a static or dynamic collider issues none. Every `sim.move_collider` carries the `ColliderId` of the hit unchanged (REQ-PHY-068). A kinematic body whose kind changes during the drag yields `err:sim.collider_not_kinematic` on release, shown as a notification, with the preview discarded. Zero violations.
- **Verification:** ui-interaction (TEST-UI-645)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, collider_drag(Drag)), fixture("kinematic body whose kind changes during drag")].
do := [drag_collider(Drag), release()].
expect := [move_collider_before_release == 0, move_collider_on_release == 1, move_collider_final_transform == release_transform, press_on_static_or_dynamic_move_collider == 0, move_collider_collider_id == hit_collider_id, kind_change_release_error == Err("sim.collider_not_kinematic"), notifications == [notification(Err("sim.collider_not_kinematic"))], collider_preview_after_release == None()].
```

#### AC-UI-512.2 — Impulse magnitude formula and clamp
- **Criterion:** For 2000 random drags, the committed impulse equals `mass * drag / 0.25` clamped to `|impulse| <= 10000` within 1e-9 N s. Zero violations.
- **Verification:** property (TEST-UI-531)
- **Class:** approximate (tolerance 1e-9 N s)

```formal
statement := all(D, viewport.impulse_drag, holds(v3.distance(committed_impulse(D), clamp_norm(mass(D) * drag(D) / 0.25, 10000.0)) =< 1.0e-9)).
evidence := sampled(gen.ImpulseDrag, 2000).
```

### REQ-UI-513 — Lighting previews
- **Statement:** Lights are shown with gizmos in the light colour and outline. The key light is moved by one `cmd:artdir.set_light` on release (ART, ADR-0417). A point or spot light is a scene object of kind `SceneObjectKind::Light` and is moved by one `scene.object_update` on release (rulings-r1 R9.1). Preview mode switching changes presentation only.
- **Priority:** should

#### AC-UI-513.1 — Light move is one command
- **Criterion:** For 100 scripted drags of the key light and 100 of a point or spot light, exactly one `cmd:artdir.set_light` or `scene.object_update` respectively is issued per drag, on release, and none before. Zero violations.
- **Verification:** ui-interaction (TEST-UI-532)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, key_light_drag(Drag)), generated(100, point_or_spot_light_drag(Drag))].
do := [drag(Drag), release()].
expect := [set_light_commands_per_key_light_drag == 1, object_update_commands_per_point_or_spot_drag == 1, commands_before_release == 0].
```

#### AC-UI-513.2 — Preview switch leaves canonical bytes unchanged
- **Criterion:** Toggling `PreviewMode` 50 times leaves the canonical render hash unchanged. Zero differences.
- **Verification:** golden-image (TEST-UI-533)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("golden document")].
do := [toggle_preview_mode(50)].
golden := canonical_render_hash_before_toggling.
tolerance := exact.
expect := [canonical_render_hash_after == canonical_render_hash_before_toggling].
```

### REQ-UI-514 — Camera controls
- **Statement:** Orbit, dolly and pan in Perspective follow `manipulation.md` §7; zoom and pan in orthographic views follow REQ-UI-501 and REQ-UI-502.
- **Priority:** must

#### AC-UI-514.1 — Orbit clamp
- **Criterion:** For 10000 random orbit drags, the pitch stays within `[-pi/2 + 0.01, pi/2 - 0.01]` and the yaw is in `(-pi, pi]`. Zero violations.
- **Verification:** property (TEST-UI-534)
- **Class:** exact

```formal
statement := all(D, viewport.orbit_drag, holds(-limit.ui_vp_pitch_abs_max =< pitch(viewport.orbit(D)) and pitch(viewport.orbit(D)) =< limit.ui_vp_pitch_abs_max) & holds(-limit.ui_vp_yaw_max < yaw(viewport.orbit(D)) and yaw(viewport.orbit(D)) =< limit.ui_vp_yaw_max)).
evidence := sampled(gen.OrbitDrag, 10000).
```

#### AC-UI-514.2 — Dolly bounds
- **Criterion:** For 10000 random dolly steps, `distance` stays in `[0.05, 1000]`. Zero violations.
- **Verification:** property (TEST-UI-535)
- **Class:** exact

```formal
statement := all(S, viewport.dolly_step, holds(limit.ui_vp_distance_min =< distance(viewport.dolly(S)) and distance(viewport.dolly(S)) =< limit.ui_vp_distance_max)).
evidence := sampled(gen.DollyStep, 10000).
```

### REQ-UI-515 — Selection outlines use marching ants with a fixed pattern
- **Statement:** Selection outlines use the two-colour dash pattern and timing of `overlays-inspection.md` §8, and are static under reduced motion.
- **Priority:** must

#### AC-UI-515.1 — Phase is a function of elapsed time
- **Criterion:** For elapsed times sampled at 1000 random instants, the phase equals `floor(elapsed_ms / 100) mod 8`. Zero violations.
- **Verification:** unit (TEST-UI-536)
- **Class:** exact

```formal
statement := all(E, viewport.elapsed_ms, holds(marching_phase(E) == floor_div(E, 100) rem 8)).
evidence := sampled(gen.ElapsedMs, 1000).
```

#### AC-UI-515.2 — Dash pattern is black and white
- **Criterion:** Each dash of the outline has one pass of `#000000` and one of `#FFFFFF`, verified by the outline style constant and a golden image of a 3-pixel selection. Zero differences.
- **Verification:** golden-image (TEST-UI-537)
- **Class:** exact

```test
kind := golden_image.
given := [selection(pixels(3)), outline_style_constant()].
do := [draw_selection_outline()].
golden := stored_golden_image(fixture("3-pixel selection")).
tolerance := exact.
expect := [outline_dash_passes == [rgb(0, 0, 0), rgb(255, 255, 255)]].
```

#### AC-UI-515.3 — No timer under reduced motion
- **Criterion:** With reduced motion on, a selection outline requests zero redraw timers over 10 seconds. Zero requests.
- **Verification:** ui-interaction (TEST-UI-538)
- **Class:** exact

```test
kind := ui_interaction.
given := [preferences(reduced_motion(true)), selection_outline()].
do := [wait(10)].
expect := [redraw_timer_requests_over_10_seconds == 0].
```

### REQ-UI-516 — Transformation gizmos: dimensions, hit areas and snapping
- **Statement:** Gizmos have the sizes, hit areas, hit order and snapping rules of `manipulation.md` §4, and commit one command per release.
- **Priority:** must

#### AC-UI-516.1 — Hit areas contain their visuals
- **Criterion:** For every handle of §4.2, the hit area contains the visual shape with zero pixels outside the hit area, at display scale 1.0 and 2.0. Zero violations.
- **Verification:** unit (TEST-UI-539)
- **Class:** exact

```formal
statement := all(H, gizmo.handle, all(S, viewport.test_display_scale, holds(visual_pixels_outside_hit_area(H, S) == 0))).
evidence := exhaustive.
```

#### AC-UI-516.2 — Snap rules
- **Criterion:** For 5000 random translate drags with snapping on, the committed displacement along each axis is an integer multiple of `1 / pixels_per_metre` within 1e-12 metres; with `Ctrl` held it is not snapped. Zero violations.
- **Verification:** property (TEST-UI-540)
- **Class:** approximate (tolerance 1e-12 m)

```formal
statement := all(D, viewport.translate_drag,
        holds(snapping_on(D)) => holds((ctrl_held(D) -> viewport.committed_displacement(D) == viewport.raw_displacement(D)
              ; array.all(viewport.committed_axis_values(D), V => f64.abs(V - f64.round(V * pixels_per_metre(D)) / pixels_per_metre(D)) =< 1.0e-12)))).
evidence := sampled(gen.TranslateDrag, 5000).
```

#### AC-UI-516.3 — Touch hit areas are at least 32 points
- **Criterion:** With touch input, every hit area of `manipulation.md` §4.2 is at least 32 by 32 logical points, including the joint ring, the IK end effector, the IK pole, the ruler strips and the guide hit areas. Zero violations.
- **Verification:** unit (TEST-UI-541)
- **Class:** exact

```formal
statement := all(H, viewport.touch_hit_area, holds(hit_area_width(H) >= 32.0 and hit_area_height(H) >= 32.0)).
evidence := exhaustive.
```

#### AC-UI-516.4 — Drag on a generated node and on a stored node (DEF-UI-R1-507)
- **Criterion:** For 200 scripted gizmo drags, a drag on a `GeneratedNode` issues exactly one `cmd:override.entry_set` (or `entry_add`) with a transform entry, anchored as ADR-0502 states, and a drag on a `StoredNode` issues exactly one `node.set_transform` with the new `Transform`. A node selected through a generated instance is never addressed by `node.set_transform`. Zero violations.
- **Verification:** ui-interaction (TEST-UI-646)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, gizmo_drag(Drag, Node)), fixture("generated node"), fixture("stored node")].
do := [drag(Drag, generated_node), drag(Drag, stored_node)].
expect := [drag_on_generated_node_commands == 1, generated_node_command_is_entry_set_or_entry_add == true, generated_node_transform_entry_anchored_as("ADR-0502") == true, drag_on_stored_node_commands == 1, stored_node_command_is_node_set_transform == true, node_set_transform_addressed_to_generated_instance == 0].
```

#### AC-UI-516.5 — A Multi release is one transaction (DEF-UI-R1-508)
- **Criterion:** For 100 scripted releases of a Multi gizmo with N from 2 to 8 targets, exactly one `Command::Transaction` with N commands reaches `transition`; a failing target aborts the transaction and no target changes; one undo restores all N. Zero violations.
- **Verification:** ui-interaction (TEST-UI-554)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, multi_gizmo_release(N, targets_from(2, 8)))].
do := [release_multi(N), fail_one_target(), undo()].
expect := [transactions_reaching_transition == 1, commands_in_transaction == N, failing_target_aborts_transaction == true, targets_changed_on_failure == 0, one_undo_restores_all_targets == true].
```

#### AC-UI-516.6 — Pole drag commits only the pole field (DEF-UI-R1-526)
- **Criterion:** For 40 scripted pole drags, exactly one `pose.set_ik_target` is issued per drag on release; only its `pole` field differs from the base state `S0` of `manipulation.md` §2.2 (written `Some(position)`, type `Option<Vec3>`), and the committed position is the clamped position of `manipulation.md` §2.2. Zero violations.
- **Verification:** ui-interaction (TEST-UI-553)
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(40, pole_drag(Drag))].
do := [drag_pole(Drag), release()].
expect := [set_ik_target_commands_per_drag == 1, fields_differing_from_S0 == [pole], pole_field == Some(clamped_position(Drag)), committed_position == clamped_position(Drag)].
```

#### AC-UI-516.7 — Every selection kind has a defined attachment (DEF-UI-R11-587)
- **Criterion:** For each of the 21 `SelectionTarget` variants, a selection of one item, of three items of that variant, and of that variant mixed with a `Node` gives the `GizmoAttachment` and warning of `viewport/gizmo-attachment.md` §1 and §2: `Single` or `Multi` for the spatial variants, `None` with no warning for a selection of only non-spatial variants (`Layer`, `Frame`, `Cel`, `Tag`, `Tileset`, `Tile`, `PaletteEntry`, `Asset`, `Material`, `Key`, `GenNode`, `Chain`, `Socket`, `Body`, `Constraint`), `None` with `GizmoMixedSelection` for a mixture; an empty selection with a pixel selection gives `Single(PixelSelection)`; no case returns an error or panics. Zero violations.
- **Verification:** unit (TEST-UI-554)
- **Class:** exact

```formal
statement := all(V, selection_target_variant, all(S, viewport.gizmo_selection_shape,
        holds(viewport.gizmo_attachment_kind(V, S) == (viewport.gizmo_spatial_variant(V)
                  -> (S == OneItem() -> Single() ; S == ThreeItems() -> Multi() ; V == Node() -> Multi() ; None())
              ; None()))
        & holds(viewport.gizmo_warning(V, S) == (S == MixedWithNode() and V \== Node() -> Some(GizmoMixedSelection()) ; None()))
        & holds((\+ viewport.gizmo_attachment_fails(V, S)))))
    & holds(viewport.gizmo_attachment_of_empty_selection_with_pixel_selection() == Single(PixelSelection())).
evidence := [exhaustive, concrete].
```

### REQ-UI-517 — Multiple synchronized views
- **Statement:** Views in one synchronized group share the fields named in `SyncFields` and change them in one transition; groups hold at most `SYNC_GROUP_MEMBERS_MAX` members.
- **Priority:** should

#### AC-UI-517.1 — Shared field change is atomic
- **Criterion:** For 500 random zoom and pan actions in a group of 4 views, all four members have equal shared fields after each action, and no intermediate state is observable (one transition). Zero violations.
- **Verification:** property (TEST-UI-542)
- **Class:** exact

```formal
statement := all(A, viewport.sync_action, holds(all_members_shared_fields_equal(group_after(A))) & holds(observable_intermediate_states(A) == 0)).
evidence := sampled(gen.ViewportSyncAction(4), 500).
```

#### AC-UI-517.2 — Member limit
- **Criterion:** Adding a fifth member to a group returns `err:viewport.sync_group_full` and the group is unchanged. Zero violations.
- **Verification:** unit (TEST-UI-543)
- **Class:** exact

```formal
statement := holds(viewport.add_member_result(viewport.group_with_members(limit.ui_vp_sync_members_max), viewport.new_member()) == Err("viewport.sync_group_full")
              and viewport.group_after_add(viewport.group_with_members(limit.ui_vp_sync_members_max), viewport.new_member()) == viewport.group_with_members(limit.ui_vp_sync_members_max)).
evidence := concrete.
```

### REQ-UI-518 — Side-by-side revision comparison
- **Statement:** A compare view shows two revisions canonically in Split, Blend or Difference mode, reports exact differing pixel counts, and is never computed from GPU output.
- **Priority:** should

#### AC-UI-518.1 — Difference count is exact
- **Criterion:** For 20 revision pairs with known differences, the reported count equals the number of pixels whose encoded channels differ, exactly. Zero differences.
- **Verification:** golden-image (TEST-UI-544)
- **Class:** exact

```test
kind := golden_image.
given := [generated(20, revision_pair_with_known_differences(Pair))].
do := [compare(Pair)].
golden := known_difference_count(Pair).
tolerance := exact.
expect := [reported_count == pixels_with_differing_encoded_channels(Pair)].
```

#### AC-UI-518.2 — Split divider partitions pixels
- **Criterion:** For 100 random dividers, the left pane covers exactly the pixels with `x < divider * width` (rounded half to even) and the right pane the rest. Zero violations.
- **Verification:** unit (TEST-UI-545)
- **Class:** exact

```formal
statement := all(D, viewport.divider_case, all(X, viewport.pixel_column,
        holds(X < width(D)) => holds(left_pane_covers(D, X) == (X < round_half_even(divider(D) * width(D)))
                                       and right_pane_covers(D, X) == (\+ left_pane_covers(D, X))))).
evidence := sampled(gen.DividerCase, 100).
```

#### AC-UI-518.3 — Blend is one integer rule (DEF-UI-R7-594)
- **Criterion:** For 100000 random (left, right, `alpha_256`) with channels in `0..=255` and weights in `0..=256`, the blended channel equals `manipulation.md` §6.1 exactly, with every intermediate at most 65280; weight 0 gives the right channel and weight 256 the left; the GPU shader and the canonical path give equal bytes; and for 10000 random real `alpha` in `[0.0, 1.0]` the quantised weight is `round_half_even(alpha * 256)`. Zero differences.
- **Verification:** property (TEST-UI-658)
- **Class:** exact

```formal
statement := all(B, viewport.blend_case, holds(blend_channel(B) == blend_6_1(left(B), right(B), weight(B)) and max_intermediate(B) =< 65280) & holds((weight(B) == 0 -> blend_channel(B) == right(B) ; true)) & holds((weight(B) == 256 -> blend_channel(B) == left(B) ; true)) & gpu_blend(B) ~~ canonical_blend(B)) & all(A, viewport.alpha_case, holds(quantised_weight(A) == round_half_even(alpha(A) * 256.0))).
evidence := [sampled(gen.BlendCase, 100000), sampled(gen.AlphaCase, 10000)].
```

### REQ-UI-519 — Viewport state and probes are reachable through commands and queries
- **Statement:** Every viewport state change a user makes through a gesture is also available as a `viewport.*` command, and every value the viewport shows (state, hit candidates, pixel values) is available through a `qry:viewport.*` or REN query, so agents and tests reach the same state.
- **Priority:** must

#### AC-UI-519.1 — Gesture-to-command coverage
- **Criterion:** Every gesture row of `interactions/input-mapping.md` that changes viewport state names a `viewport.*`, `selection.*` or REN `camera.*` command. Zero rows without a command, verified by the traceability check of `interactions/input-mapping.md` §7.
- **Verification:** unit (TEST-UI-546), a test over the command registry and the gesture table
- **Class:** exact

```formal
statement := all(R, interaction.gesture_row, holds(changes_viewport_state(R) => (command_namespace(R) == "viewport" or command_namespace(R) == "selection" or command_namespace(R) == "camera"))).
evidence := static("traceability check of interactions/input-mapping.md section 7").
```

#### AC-UI-519.2 — Query agrees with state
- **Criterion:** After 500 random `viewport.*` commands, `qry:viewport.get` returns a value equal to the stored `ViewportState`. Zero differences.
- **Verification:** mcp-contract (TEST-UI-547)
- **Class:** exact

```test
kind := mcp_contract.
given := [generated(500, viewport_command(Command))].
do := [apply_each(Command), qry:viewport.get()].
expect := [qry_viewport_get_result == stored_viewport_state].
```

#### AC-UI-519.3 — One error code for a refused hit-test input (DEF-UI-R7-592)
- **Criterion:** For 200 `qry:viewport.hit_test` calls with a non-finite `x`, `y` or `radius_pt`, or a `radius_pt` outside `[0.0, 32.0]`, the error is `err:viewport.invalid_input` with `details.field` naming the field; none returns `err:viewport.invalid_pan`. A non-finite `x` or `y` of `qry:viewport.pixel_at` returns `err:viewport.invalid_pan`. Zero violations.
- **Verification:** unit (TEST-UI-665)
- **Class:** exact

```formal
statement := all(C, viewport.hit_test_invalid_case,
        holds(qry:viewport.hit_test(app_state(C), panel(C), x(C), y(C), radius_pt(C), kinds(C)) == Err("viewport.invalid_input")
              and viewport.error_field(qry:viewport.hit_test(app_state(C), panel(C), x(C), y(C), radius_pt(C), kinds(C))) == invalid_field(C)
              and not_err(qry:viewport.hit_test(app_state(C), panel(C), x(C), y(C), radius_pt(C), kinds(C)), "viewport.invalid_pan")))
    & all(P, viewport.pixel_at_nonfinite_case,
        holds(qry:viewport.pixel_at(app_state(P), panel(P), x(P), y(P)) == Err("viewport.invalid_pan"))).
evidence := [sampled(gen.HitTestInvalidCase, 200), sampled(gen.PixelAtNonFiniteCase, 200)].
```

## Invariants

#### INV-UI-500 — Display zoom and target bounds
- **Statement:** At all times `camera.display_zoom.0` is in `[0.0625, 64.0]` and every component of `camera.target` has absolute value at most `2^20`.
- **Verification:** property (TEST-UI-548)

```formal
statement := all(S, viewport_state, holds(limit.ui_vp_zoom_min =< display_zoom(S) and display_zoom(S) =< limit.ui_vp_zoom_max) & all(C, viewport.target_component, holds(f64.abs(target_component(S, C)) =< 1048576.0))).
evidence := universal.
```

#### INV-UI-501 — Canonical independence of viewport state
- **Statement:** The canonical request of a viewport (`viewport/state.md` §1.4.1) is a function of its `binding`, the art direction, `camera.projection`, and the snapped camera origin only. `camera.projection` is an input: `Front` and `Dimetric2to1` give different canonical bytes. The fields `isolation`, `overlays`, `inspect`, `preview`, `pixel_probe`, `sync`, `compare`, `gizmo`, `status`, `perspective_active`, `perspective`, `ease`, `tiled` and `camera.display_zoom` are never inputs to a canonical render, export, or golden image; only the choice of the Perspective inspection is excluded from canonical output. Layer isolation is a presentation filter (ADR-0987).
- **Verification:** golden-image (TEST-UI-549)

```test
kind := golden_image.
given := [fixture("golden documents"), fixture("Front and Dimetric2to1 projections")].
do := [set_isolation(Isolation), set_overlays(Overlays), set_inspect(Inspect), set_preview(Preview), set_pixel_probe(Probe), set_sync(Sync), set_compare(Compare), set_gizmo(Gizmo), set_status(Status), set_perspective_active(true), set_perspective(Perspective), set_ease(Ease), set_tiled(Tiled), set_display_zoom(Zoom), render_canonical(), export_canonical()].
golden := canonical_bytes_at_baseline.
tolerance := exact.
expect := [canonical_bytes_unchanged_by_every_listed_field == true, canonical_render_front_bytes \== canonical_render_dimetric_bytes, layer_isolation_is_presentation_filter == true].
```

#### INV-UI-502 — One stored preview per viewport
- **Statement:** A viewport has exactly one `PreviewMode` and one view at any time; the view kind is derived by `view_kind` from `camera.projection` and `perspective_active` and is stored nowhere else (contracts.md §17 rule 2, ADR-0073), so the panel and the query return the same value.
- **Verification:** mcp-contract (TEST-UI-550)

```test
kind := mcp_contract.
given := [fixture("viewport in each view kind")].
do := [qry:viewport.get(), read_panel_view_kind()].
expect := [view_kind(qry_viewport_get_result) == panel_view_kind, preview_mode_count == 1, view_kind_stored_elsewhere == false].
```

#### INV-UI-503 — Viewport addressing
- **Statement:** A viewport command or query whose `PanelId` is not a viewport of the session returns `err:viewport.not_found` and leaves `UiState` unchanged (`viewport/commands.md` §5).
- **Verification:** property (TEST-UI-551)

```formal
statement := all(C, viewport.addressed_command,
        holds((\+ map.has(viewports(app_state(C)), panel(C)))) => holds(viewport.dispatch_result(C) == Err("viewport.not_found") and ui_state_after(C) == ui_state_before(C))).
evidence := universal.
```

