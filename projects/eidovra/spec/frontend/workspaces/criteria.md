# Shell-level acceptance criteria (UI-WS)

Area `UI`. Owner index: [index.md](index.md). This file holds the acceptance criteria of REQ-UI-650 to REQ-UI-659, the requirements that every workspace inherits. Per-workspace criteria are in each workspace document.

## 20. Acceptance criteria


### REQ-UI-650 — Workspace switching never touches document state

- **Statement:** Activating a workspace changes only the `ui` layer of `AppState`.
- **Priority:** must

#### AC-UI-650.1 — Replay invariance

- **Criterion:** Replaying a log containing 50 workspace activations (`cmd:workspace.activate`) yields a `project` and `session` value equal (bit-for-bit canonical encoding) to the value without the activations.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [replay_log("a log containing 50 cmd:workspace.activate"), replay_log("the same log without the activations")].
do := [replay_log("with the activations"), replay_log("without the activations")].
expect := [canonical_encoding(project(final_state_with_activations)) == canonical_encoding(project(final_state_without_activations)), canonical_encoding(session(final_state_with_activations)) == canonical_encoding(session(final_state_without_activations))].
```

### REQ-UI-651 — Fifteen compiled-in templates with valid default trees

- **Statement:** Exactly fifteen `WorkspaceTemplate` values exist, one per `ui:ws.*` identifier, and each default tree passes section 9 validation.
- **Priority:** must

#### AC-UI-651.1 — Template count and validity

- **Criterion:** The template table has 15 rows; each `default_layout` equals `preset(id)` of `application-shell/workspaces-presets.md` section 2.0b by value (the single source, R10.3) and passes validation with zero errors; the identifier set equals the fifteen identifiers of section 2.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, preset_id, holds(map.get(ui.layouts, WorkspaceId(ui.preset_id_text(K))) == ui.preset(K) and array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008"], I => ui.invariant(ui.preset(K), I))))
    & holds(map.len(ui.layouts) == 15 and array.sort(map.keys(ui.layouts)) == array.sort(array.map(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], T => WorkspaceId(T)))).
evidence := [exhaustive, concrete].
```

#### AC-UI-651.2 — Screen geometry

- **Criterion:** For each workspace and each of 1920×1080, 1366×768 and 1024×640, every panel rectangle in the golden image equals the rectangle in its document with tolerance 0 points on every edge (all rectangles are integers; section 11).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [workspaces(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"]), sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace(Workspace, Size)].
golden := stored_golden_image(workspace(Workspace), Size).
tolerance := exact.
expect := [array.all(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], W => array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_panel_rects(W, S) == section_2_rects(W, S)))].
```

### REQ-UI-652 — Layouts persist and round trip

- **Statement:** A committed layout is saved to `Preferences`, reloaded on the next start and restored exactly.
- **Priority:** must

#### AC-UI-652.1 — Round trip

- **Criterion:** Save then load of any validated tree returns a tree equal in every field (split kind, fixed size, active tab, panel id order).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, dock_tree, holds(array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008"], I => ui.invariant(T, I))) => holds(ui.load_layout(ui.save_layout(T)) == T)).
evidence := universal.
```

### REQ-UI-653 — Reset restores the default tree exactly

- **Statement:** `cmd:workspace.reset_layout` replaces the layout of the current workspace with its default tree and deletes its saved layout.
- **Priority:** must

#### AC-UI-653.1 — Reset

- **Criterion:** After reset, `qry:workspace.get` reports state `Default` and the tree equals `default_layout` by equality.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state, all(K, preset_id,
        holds(state(ui.layout_of(ui.layout_reset(S, WorkspaceId(ui.preset_id_text(K))), WorkspaceId(ui.preset_id_text(K)))) == Default()
              and tree(ui.layout_of(ui.layout_reset(S, WorkspaceId(ui.preset_id_text(K))), WorkspaceId(ui.preset_id_text(K)))) == ui.preset(K)))).
evidence := universal.
```

### REQ-UI-654 — Responsive collapse follows one fixed order

- **Statement:** When the window is below a breakpoint, the derived tree applies the steps of section 10 in order, each only when its condition holds, and never shrinks the viewport below 480×320.
- **Priority:** must

#### AC-UI-654.1 — Viewport floor

- **Criterion:** For every window size from 1024×640 to 1920×1080 in steps of 16 points in each axis (the heights run 640, 656, ..., 1072 and then 1080, the stated upper bound), the viewport rectangle is at least 480×320 points.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window_sizes(widths(from(1024), to(1920), step(16)), heights(from(640), to(1080), step(16), includes_end(true)))].
do := [open_each_workspace_at_each_window_size()].
expect := [array.all(window_sizes_checked, S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

#### AC-UI-654.2 — Collapse order

- **Criterion:** For each workspace, shrinking the window width from 1920 to 1024 in steps of 8 points at height 1080 changes the layout only in the order: side dock widths to 200 (step 1), then secondary tab groups to rails (step 2), then tool labels hide (step 4); shrinking the height from 1080 to 640 at width 1920 applies only step 3. No step is skipped or reversed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspaces(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"])].
do := [shrink_width(from(1920), to(1024), step(8), height(1080)), shrink_height(from(1080), to(640), width(1920))].
expect := [array.all(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], W => steps_applied_by_width_shrink(W) == [step(1), step(2), step(4)] and steps_applied_by_height_shrink(W) == [step(3)])].
```

#### AC-UI-654.3 — No step at 1366×768

- **Criterion:** At window size 1366×768 every workspace's rectangles equal those of `preset(id)` allocated by `docking.md` section 5.2 on the 1318×688 work area (section 11), with no step of section 10 applied except step 3 where its floor rule fires (the animation workspace only, section 10).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [workspaces(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"]), size(1366, 768), work_area(1318, 688)].
do := [screenshot_workspace(Workspace, size(1366, 768))].
golden := ui.allocation_rects(ui.preset(Workspace), 1318, 688).
tolerance := exact.
expect := [array.all(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], W => region_rects(W, size(1366, 768)) == ui.allocation_rects(ui.preset(W), 1318, 688) and steps_applied(W, size(1366, 768)) == ( W == "ui:ws.animation" -> [step(3)] ; []))].
```

### REQ-UI-655 — Focus order is fixed

- **Statement:** `F6` and `Shift+F6` cycle regions in the order of section 18.
- **Priority:** must

#### AC-UI-655.1 — Region cycle

- **Criterion:** Starting at the viewport, N presses of `F6` visit each region present in the workspace exactly once in the section 18 order and return to the viewport, where N = 4 + S + G. The 4 are the menu bar, the tool-options bar, the viewport (the DOC group) and the status bar, which are present in every workspace. S is 1 when the workspace's `task_tools` (`index.md` section 6) is non-empty, the left tool strip being then present, and 0 otherwise. G is the number of tab groups of `preset(id)` other than the DOC group. N is computed from the preset and the task tools by this formula; no workspace document restates it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspaces(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"])].
do := [focus("ui:panel.viewport"), press_n("F6", focus_cycle_length(Workspace))].
expect := [array.all(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], W => focus_sequence(W) == regions_after_viewport_in_section_18_order(W) and array.len(focus_sequence(W)) == 4 + ( task_tools(W) == [] -> 0 ; 1 ) + (ui.tab_group_count(ui.preset(W)) - 1) and last(focus_sequence(W)) == "ui:panel.viewport")].
```

### REQ-UI-656 — No browser-reserved chord is bound

- **Statement:** No workspace binds a chord listed as reserved in ADR-0903.
- **Priority:** must

#### AC-UI-656.1 — Reserved set

- **Criterion:** The keymap for the `browser` profile contains no binding whose chord is in the reserved list of ADR-0903 and `platforms/browser-host.md` §9.1.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(B, ui.browser_keymap_binding, holds((\+ array.any(ui.reserved_chords(), C => C == ui.binding_chord(B))))).
evidence := static("static search of the browser keymap profile against ADR-0903 and platforms/browser-host.md section 9.1").
```

#### AC-UI-656.2 — Browser bindings of workspace actions

- **Criterion:** Against the table of `index.md` section 18, for each of its seven rows (evaluate, cancel, refresh, duplicate keys, deselect, next tab, previous tab): the `browser` keymap profile has no binding for the row's native chord (`F5`, `Shift+F5`, `Ctrl+D`, `Ctrl+Tab` or `Ctrl+Shift+Tab`), the row's browser binding reads "not bound", and the row's reach entry names an existing menu item (`ui:menu.generate.evaluate` or `ui:menu.select.none`) or a control named in the workspace document that the row cites. The `Mod+Alt` alternatives that index.md section 18 cites are bound in the `browser` profile only to next and previous document, never to a tab-group action.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, ui.reach_row, holds(ui.browser_binding_for_native_chord(ui.native_chord(R)) == None() and ui.browser_binding_text(R) == "not bound" and ui.menu_item_or_cited_control_exists(ui.reach_entry(R))))
    & all(A, ui.mod_alt_alternative, holds(ui.browser_binding_target(A) == NextDocument() or ui.browser_binding_target(A) == PreviousDocument())).
evidence := [exhaustive, exhaustive].
```

### REQ-UI-657 — Native and browser show the same layout

- **Statement:** With the same window size, the native and browser builds show identical default trees, menu entries and status bar contents, except the differences named in each workspace document.
- **Priority:** must

#### AC-UI-657.1 — Cross-host equality

- **Criterion:** The rectangles of the workspace's document (its section 2) at 1920×1080 agree between the native and browser builds with zero differing edges.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [workspaces(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"]), size(1920, 1080)].
do := [screenshot_native(Workspace), screenshot_browser(Workspace)].
golden := native_build_rectangles(Workspace, size(1920, 1080)).
tolerance := exact.
expect := [array.all(["ui:ws.pixel_edit", "ui:ws.procedural_synthesis", "ui:ws.asset_variations", "ui:ws.geometry_editing", "ui:ws.skeletal_rigging", "ui:ws.animation", "ui:ws.physics_experimentation", "ui:ws.material_palette", "ui:ws.scene_composition", "ui:ws.art_direction", "ui:ws.export_compilation", "ui:ws.mcp_activity", "ui:ws.three_d", "ui:ws.material_lighting", "ui:ws.asset_management"], W => differing_edges(browser_build_rectangles(W, size(1920, 1080)), native_build_rectangles(W, size(1920, 1080))) == 0)].
```

### REQ-UI-658 — Minimum window is enforced

- **Statement:** The window cannot be made smaller than 1024×640 points; below that size the browser page scrolls and the layout is not changed.
- **Priority:** must

#### AC-UI-658.1 — Minimum size (native)

- **Criterion:** A native resize request below 1024×640 results in a window of exactly 1024×640.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("native window"), resize_requests(below(size(1024, 640)))].
do := [resize_window_to_request()].
expect := [window_width == 1024, window_height == 640].
```

#### AC-UI-658.2 — Minimum size (browser)

- **Criterion:** With the page viewport at 900×600 CSS pixels, the page scrolls both axes, the canvas is exactly 1024×640 CSS pixels, the rectangles equal those at 1024×640, and a click on any panel control reaches its handler (no lock, no message replacing the layout).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("browser page with viewport 900 by 600 CSS pixels")].
do := [render_page(), click_every_panel_control()].
expect := [page_scroll_axes == ["x", "y"], canvas_css_size == size(1024, 640), region_rects(size(1024, 640)) == page_region_rects, controls_not_reaching_handler == [], layout_replacing_messages == 0, page_lock_active == false].
```

### REQ-UI-659 — Preset naming and limits

- **Statement:** Preset (user workspace) names and counts follow section 15 of `index.md`.
- **Priority:** must

#### AC-UI-659.1 — Limits

- **Criterion:** The 33rd user workspace is refused with `err:workspace.limit_reached`, as is the 9th user workspace of one built-in workspace; a name of 41 scalar values is refused with `err:workspace.name_invalid`; a name equal to a built-in title is refused with `err:workspace.name_taken`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:workspace.save_preset(ui.state_with_user_presets(32), "extra", Active(), false) == Err("workspace.limit_reached")
              and cmd:workspace.save_preset(ui.state_with_user_presets_of_one_workspace(8), "extra", Active(), false) == Err("workspace.limit_reached")
              and cmd:workspace.save_preset(ui.state_with_user_presets(0), str.repeat("a", 41), Active(), false) == Err("workspace.name_invalid")
              and cmd:workspace.save_preset(ui.state_with_user_presets(0), "Pixel editing", Active(), false) == Err("workspace.name_taken")).
evidence := concrete.
```

### TEST-UI-675 — Replay invariance of workspace activations

- **Verifies:** AC-UI-650.1
- **Method:** replay

### TEST-UI-676 — Reset restores the default tree

- **Verifies:** AC-UI-653.1
- **Method:** unit

### TEST-UI-677 — No step at 1366×768

- **Verifies:** AC-UI-654.3
- **Method:** golden-image

### TEST-UI-678 — Browser keymap free of reserved chords

- **Verifies:** AC-UI-656.1
- **Method:** static-analysis

### TEST-UI-687 — Browser bindings of workspace actions

- **Verifies:** AC-UI-656.2
- **Method:** static-analysis

### TEST-UI-679 — Workspace and name limits

- **Verifies:** AC-UI-659.1
- **Method:** unit
