# Product requirements: environments and frontend

Owner: PRD. Source: `requirements/source-brief.md` sections 13 and 14. See `product.md` for the section map.

### REQ-PRD-061 — Continuously positioned assets in 2.5D scenes

- **Statement:** A scene represents assets continuously positioned in 2.5D space, with validated extents and placements.
- **Priority:** must
- **Realised by:** REQ-ENV-001, REQ-ENV-002, REQ-ENV-005, REQ-ENV-006

#### AC-PRD-061.1 — Fractional placements validate

- **Criterion:** A scene fixture places an asset at a fractional world position, the placement validates under REQ-ENV-006, and the same placement at an out-of-extent position is rejected by REQ-ENV-005 and REQ-ENV-094 (`err:scene.outside_extent` of `cmd:scene.object_add`).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(env.transform_ok(transform(fractional_placement_fixture())))
    & holds(env.outside_extent(scene_fixture(), out_of_extent_placement_fixture())).
evidence := [concrete, concrete].
```

### REQ-PRD-062 — Terrain, biomes, vegetation, ecology, water, formations and atmosphere

- **Statement:** Scenes support terrain, elevation, biomes, vegetation distribution, ecological generation rules, water, geological formations and atmospheric effects.
- **Priority:** must
- **Realised by:** REQ-ENV-020, REQ-ENV-021, REQ-ENV-026, REQ-ENV-040, REQ-ENV-042, REQ-ENV-048, REQ-ENV-093, REQ-ENV-094, REQ-ENV-103, REQ-GRM-541

#### AC-PRD-062.1 — Scatter is deterministic per tile and water is consistent

- **Criterion:** A scatter fixture with a fixed seed produces identical instance sets per tile on repeated runs, and the water-level consistency rule of REQ-ENV-103 holds for every water fixture.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scatter_fixture_with_fixed_seed, water_fixtures].
do := [run_scatter_twice(scatter_fixture_with_fixed_seed)].
expect := [instance_sets_per_tile_run_1 == instance_sets_per_tile_run_2, max_water_level_difference_m(water_fixtures) =< 1.0e-9].
```

### REQ-PRD-063 — Parallax, lighting, composition, occlusion, interaction, collision and environmental physics

- **Statement:** Scenes support parallax, lighting, foreground and background composition, occlusion, interactive environmental objects, collision and environmental physics.
- **Priority:** must
- **Realised by:** REQ-ENV-079, REQ-ENV-085, REQ-ENV-087, REQ-ENV-090, REQ-ENV-091, REQ-ENV-101, REQ-ENV-102, REQ-ENV-104

#### AC-PRD-063.1 — Parallax offsets are whole pixels and region colliders are exact

- **Criterion:** Every parallax offset in the fixtures is a whole number of pixels as stated by REQ-ENV-087, and a collider query over a region returns exactly the set stated by REQ-ENV-079.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, parallax_offset_fixture,
        holds(f64.floor(x(O)) == x(O) and f64.floor(y(O)) == y(O)))
    & all(Q, collider_query_fixture,
        holds(env.colliders_in(Q) == array.sort(array.filter(env.bounds_intersect_inclusive(region(Q)), env.all_colliders(Q))))).
evidence := [exhaustive, exhaustive].
```

### REQ-PRD-064 — Repeated vegetation at scale: indexing, instancing, LOD and culling

- **Statement:** Large-scale repeated vegetation is supported with spatial indexing, instancing, level-of-detail policies and visibility culling.
- **Priority:** must
- **Realised by:** REQ-ENV-070, REQ-ENV-072, REQ-ENV-073, REQ-ENV-074, REQ-ENV-075, REQ-ENV-076, REQ-ENV-077, REQ-ENV-078

#### AC-PRD-064.1 — Instancing and culling equal their brute-force references

- **Criterion:** The instanced draw set of a forest fixture equals the non-instanced draw set, and the visible set from the spatial index equals the brute-force visible set for every sampled camera.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, forest_fixture,
        holds(render.instanced_draw_set(F) == render.non_instanced_draw_set(F)))
    & all(C, visibility_case,
        holds(spatial.visible_set(C) == spatial.brute_force_visible_set(C))).
evidence := [exhaustive, universal].
```

### REQ-PRD-065 — Arbitrary partitions into exported layers

- **Statement:** The scene has no fixed number of rendering layers. Depth is arbitrary, and the scene is partitioned into exported layers by a configurable partition.
- **Priority:** must
- **Realised by:** REQ-ENV-085, REQ-ENV-086, REQ-ENV-089, REQ-EXP-047

#### AC-PRD-065.1 — Partitions with any depth export in the stated order

- **Criterion:** Partitions of depth 1 through N, for a fixture of arbitrary depth, export layers in the composition order stated by REQ-ENV-089, and each exported layer golden image matches exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [partition_fixtures_of_depth_1_through_N, arbitrary_depth_fixture].
do := [export_layers(each_partition)].
golden := ["golden_image_of_each_exported_layer", "composition_order_stated_by_REQ-ENV-089"].
tolerance := exact.
expect := [exported_layer_order == composition_order("REQ-ENV-089"), each_exported_layer == golden_image].
```

### REQ-PRD-066 — Inspect and edit individual objects without regenerating the environment

- **Statement:** Individual generated objects within an environment can be inspected and edited without regenerating the entire environment.
- **Priority:** must
- **Realised by:** REQ-ENV-005, REQ-ENV-060, REQ-ENV-062, REQ-ENV-063, REQ-ENV-064

#### AC-PRD-066.1 — Neighbours are unchanged by a single object edit

- **Criterion:** After an override on one generated object, every neighbouring instance is byte-identical to its pre-edit value, as stated by REQ-ENV-063.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_scene_with_neighbouring_instances, fixture("REQ-ENV-063")].
do := [override(one_generated_object)].
expect := [every_neighbouring_instance_bytes == pre_edit_bytes].
```

### REQ-PRD-067 — Large environments remain performant

- **Statement:** Large environments remain performant during editing, simulation and rendering within the budgets stated for them.
- **Priority:** must
- **Realised by:** REQ-ENV-120, REQ-ENV-121, REQ-ENV-122, REQ-PERF-022, REQ-PERF-053

#### AC-PRD-067.1 — Environment budgets are met on the reference forest

- **Criterion:** On the reference forest workload, the scatter-tile, one-object-edit and visible-set latencies of REQ-ENV-120 to REQ-ENV-122 each pass their budget verdict in the PERF harness.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := perf_regression.
workload := ["WL-FOR-M", "WL-FOR-L"].
hardware := "HW-A".
percentile := 95.
threshold := [bound(cold_scatter, "AC-PERF-018.4"), bound(rule_edit_regeneration, "AC-PERF-018.3"), bound(one_object_edit, "AC-PERF-022.1"), bound(visible_set, "AC-PERF-020.2")].
pass_share := 95.
expect := [verdict(scatter_tile_latency, "WL-FOR-M") == Pass(), verdict(one_object_edit_latency, "WL-FOR-M") == Pass(), verdict(visible_set_latency, "WL-FOR-L") == Pass()].
```

### REQ-PRD-068 — A mature professional desktop creative tool

- **Statement:** The frontend is a major independent system that feels like a mature professional desktop creative tool. It is restrained and cohesive, and it does not resemble a generic web dashboard, a mobile application or an AI-generated administrative interface.
- **Priority:** must
- **Realised by:** REQ-DS-001, REQ-DS-008, REQ-DS-010, REQ-UI-300

#### AC-PRD-068.1 — Dark default theme and flat chrome hold in the mockups

- **Criterion:** The mockup fixtures for each workspace render with the dark default theme of REQ-DS-010 and flat chrome of REQ-DS-008, and their chrome colours equal the design-system token values exactly.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [mockup_fixture_per_workspace].
golden := [design_system_token_table].
tolerance := exact.
expect := [theme_is_dark_default("REQ-DS-010") == true, chrome_is_flat("REQ-DS-008") == true, chrome_colours == design_system_token_values].
```

### REQ-PRD-069 — Application shell

- **Statement:** The application shell contains the native window or browser-hosted equivalent, title bar, main menu bar, context-sensitive toolbars, dockable panes, resizable split panels, tabbed documents, tabbed pane groups, collapsible panels, floating panels within the workspace, context menus, status bar, command palette, modal dialogs, non-blocking notifications, progress reporting, workspace presets, persistent layouts and fullscreen editing modes.
- **Priority:** must
- **Realised by:** REQ-UI-010, REQ-UI-015, REQ-UI-016, REQ-UI-034, REQ-UI-040, REQ-UI-042, REQ-UI-050, REQ-UI-060, REQ-UI-070, REQ-UI-080, REQ-UI-122, REQ-UI-124

#### AC-PRD-069.1 — Each shell element has a requirement and its interaction test

- **Criterion:** Each element named in this requirement is realised by a listed shell requirement, and the ui-interaction suite passes for the modal stack (REQ-UI-070), notifications (REQ-UI-080) and command palette (REQ-UI-060).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_element_named_by_this_requirement, fixture("ui_interaction_suite")].
do := [run_suite(modal_stack("REQ-UI-070"), notifications("REQ-UI-080"), command_palette("REQ-UI-060"))].
expect := [each_element_realised_by_listed_shell_requirement == true, suite_passes_modal_stack == true, suite_passes_notifications == true, suite_passes_command_palette == true].
```

### REQ-PRD-070 — Docking, dragging, resizing, reordering, closing, restoring and focusing

- **Statement:** The specification defines precisely how panels dock, drag, resize, reorder, close, restore and take focus, and every operation yields one stated dock tree and one stated focus owner.
- **Priority:** must
- **Realised by:** REQ-UI-030, REQ-UI-031, REQ-UI-034, REQ-UI-090, REQ-UI-120, REQ-UI-210

#### AC-PRD-070.1 — Each dock operation yields the stated tree and focus

- **Criterion:** For each docking fixture, the resulting dock tree equals the stated tree and focus moves to the pane that REQ-UI-090 names, and the operation is undone to the prior tree.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [docking_fixtures].
do := [dock(each_fixture), undo_dock_operation].
expect := [resulting_dock_tree == stated_tree, focused_pane == pane_named("REQ-UI-090"), tree_after_undo == prior_tree].
```

### REQ-PRD-071 — Complete hierarchical main menus

- **Statement:** The product provides complete hierarchical menus for File, Edit, View, Image, Layer, Select, Sprite, Generate, Geometry, 3D, Rig, Animation, Physics, Scene, Tools, Window, Settings and Help. Every menu action corresponds to one canonical command, with enabled, disabled and checked states and keyboard shortcuts specified.
- **Priority:** must
- **Realised by:** REQ-UI-020, REQ-UI-021, REQ-UI-022, REQ-UI-023, REQ-UI-100, REQ-PXL-700, REQ-VER-015

#### AC-PRD-071.1 — Each menu row maps to one canonical command

- **Criterion:** Every row in the menu registry maps to exactly one canonical command or shell action, every top-level menu named in this requirement is present, and REQ-VER-015 passes for each menu surface.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [menu_registry, every_top_level_menu_named_by_this_requirement, every_menu_surface].
do := [map_each_registry_row].
expect := [every_row_maps_to_exactly_one_canonical_command_or_shell_action == true, every_named_top_level_menu_present == true, req_ver_015_passes_for_each_menu_surface == true].
```

### REQ-PRD-072 — Twelve editing workspaces with deliberate defaults

- **Statement:** The product provides workspaces for pixel editing, procedural synthesis, asset variations, geometry editing, skeletal rigging, animation, physics experimentation, material and palette editing, scene composition, art direction, export and compilation, and MCP activity and inspection. Each has a deliberate default arrangement and task tools, and users can customize and persist layouts.
- **Priority:** must
- **Realised by:** REQ-UI-050, REQ-UI-055, REQ-UI-650, REQ-UI-660, REQ-UI-670, REQ-UI-680, REQ-UI-690, REQ-UI-700, REQ-UI-710, REQ-UI-720, REQ-UI-730, REQ-UI-740, REQ-UI-750, REQ-UI-760, REQ-UI-770

#### AC-PRD-072.1 — Each workspace default arrangement passes at both reference sizes

- **Criterion:** For each of the twelve workspaces, the default layout fixture passes the layout floors of its workspace requirement at both reference sizes, and a customized layout exported and imported under REQ-UI-055 equals the original.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [twelve_workspaces, reference_sizes(2), customized_layout].
do := [open_default_layout(each_workspace), export_customized_layout, import_customized_layout("REQ-UI-055")].
expect := [default_layout_passes_layout_floors_at_both_reference_sizes == true, reimported_layout == original_customized_layout].
```

### REQ-PRD-073 — Panels and inspectors

- **Statement:** The product provides the asset browser, project explorer, document hierarchy, layer hierarchy, scene hierarchy, generator graph, generation parameters, properties inspector, transform inspector, geometry inspector, skeleton hierarchy, joint constraints, IK targets, physics parameters, materials, palettes, brushes, selection properties, animation timeline, animation curves, frame and cel management, tilesets, art direction, export settings, revision history, diagnostics, performance profiling, MCP operations and agent-generated changes panels.
- **Priority:** must
- **Realised by:** REQ-UI-300, REQ-UI-310, REQ-UI-315, REQ-UI-320, REQ-UI-325, REQ-UI-330, REQ-UI-335, REQ-UI-340, REQ-UI-345, REQ-UI-350, REQ-UI-355, REQ-UI-360, REQ-UI-365, REQ-UI-370, REQ-UI-375, REQ-UI-380, REQ-UI-385, REQ-UI-390, REQ-UI-395, REQ-UI-400, REQ-UI-405, REQ-UI-410, REQ-UI-415, REQ-UI-420, REQ-UI-425, REQ-UI-430, REQ-UI-435, REQ-UI-440, REQ-UI-445, REQ-UI-450

#### AC-PRD-073.1 — Each named panel has a requirement and a fixture

- **Criterion:** Each panel named in this requirement has at least one listed panel requirement, and the ui-interaction suite passes one fixture per panel that checks its data source and its empty, loading and error states.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_panel_named_by_this_requirement, one_fixture_per_panel].
do := [run_ui_interaction_suite].
expect := [each_panel_has_at_least_one_listed_panel_requirement == true, data_source_checked_per_panel == true, empty_state_checked_per_panel == true, loading_state_checked_per_panel == true, error_state_checked_per_panel == true].
```

### REQ-PRD-074 — Complete panel specification content

- **Statement:** Each panel specification defines its layout, data source, controls, interaction behaviour, selection synchronization, empty, loading and error states, contextual actions and keyboard navigation.
- **Priority:** must
- **Realised by:** REQ-UI-300, REQ-UI-210, REQ-UI-325, REQ-UI-398

#### AC-PRD-074.1 — Selection changes propagate per the mirror rules

- **Criterion:** For each panel with a selection mirror, a selection change made in the viewport or another panel updates the panel to the state stated by its mirror requirement in one selection command, as the ui-interaction fixtures show.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_panel_with_selection_mirror, selection_change_in_viewport, selection_change_in_another_panel].
do := [make_selection_change_as_one_selection_command].
expect := [panel_state_after_command == state_stated_by_mirror_requirement, selection_commands_issued == 1].
```

### REQ-PRD-075 — Viewport capabilities

- **Statement:** The viewport supports pan and zoom, pixel-perfect zoom levels, orthographic views, perspective inspection of volumetric source geometry, grid overlays, rulers and guides, depth inspection, layer isolation, pixel inspection, geometry, skeleton, collision and force overlays, joint and IK target manipulation, physics interaction, lighting previews, camera controls, selection outlines, transformation gizmos, multiple synchronized views and side-by-side revision comparison.
- **Priority:** must
- **Realised by:** REQ-UI-500, REQ-UI-501, REQ-UI-502, REQ-UI-503, REQ-UI-504, REQ-UI-505, REQ-UI-506, REQ-UI-507, REQ-UI-508, REQ-UI-509, REQ-UI-510, REQ-UI-511, REQ-UI-512, REQ-UI-513, REQ-UI-514, REQ-UI-515, REQ-UI-516, REQ-UI-517, REQ-UI-518, REQ-REN-050, REQ-REN-051

#### AC-PRD-075.1 — Display zoom levels and fixtures match their ranges

- **Criterion:** Display zoom accepts exactly the range from 0.0625 to 64.0 inclusive, the pixel-perfect levels are the integers 1 to 64 as stated by REQ-REN-051 and REQ-UI-501, and each viewport fixture listed in REQ-UI-500 to REQ-UI-518 passes its ui-interaction verdict.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [display_zoom_range, pixel_perfect_levels_of("REQ-REN-051", "REQ-UI-501"), viewport_fixtures("REQ-UI-500", "REQ-UI-518")].
do := [set_display_zoom(0.0625), set_display_zoom(64.0), set_display_zoom(f64.prev(0.0625)), set_display_zoom(f64.next(64.0))].
expect := [zoom_accepted(0.0625) == true, zoom_accepted(64.0) == true, zoom_accepted(f64.prev(0.0625)) == false, zoom_accepted(f64.next(64.0)) == false, pixel_perfect_levels == range(1, 64), viewport_fixtures_pass_verdict == true].
```

### REQ-PRD-076 — Exact mouse, keyboard, stylus, trackpad and touch behaviour

- **Statement:** Interaction behaviour is specified exactly for mouse, keyboard, stylus, trackpad and touch input, including pen pressure, tilt and eraser end.
- **Priority:** must
- **Realised by:** REQ-UI-550, REQ-UI-551, REQ-UI-552, REQ-UI-553, REQ-UI-554, REQ-UI-555, REQ-UI-556, REQ-UI-559, REQ-PLAT-005, REQ-PLAT-033

#### AC-PRD-076.1 — Each input modality maps as specified

- **Criterion:** Each input fixture for mouse, keyboard, stylus, trackpad and touch produces the command stated by REQ-UI-550 to REQ-UI-554, Escape cancels every drag lifecycle as stated by REQ-UI-556, and keyboard drag equals pointer drag under REQ-UI-559.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [input_fixture_mouse, input_fixture_keyboard, input_fixture_stylus, input_fixture_trackpad, input_fixture_touch].
do := [send_each_input_fixture, press_escape_during_every_drag, keyboard_drag, pointer_drag].
expect := [command_per_input == command_stated_by("REQ-UI-550", "REQ-UI-554"), every_drag_lifecycle_cancelled_by_escape == true, keyboard_drag_result == pointer_drag_result].
```

### REQ-PRD-077 — Complete visual design system tokens

- **Statement:** The design system specifies typography, font sizes and weights, iconography, spacing scale, panel dimensions, minimum control sizes, density, border weights, corner radii, colour tokens, surface hierarchy, selection colours, hover, pressed, focus and disabled states, error and warning states, tooltip appearance, menu, tab and scrollbar styling, inspector and timeline styling, and light and dark themes, as concrete tokens and measurements.
- **Priority:** must
- **Realised by:** REQ-DS-001, REQ-DS-003, REQ-DS-004, REQ-DS-005, REQ-DS-006, REQ-DS-007, REQ-DS-011, REQ-DS-012, REQ-DS-013, REQ-DS-014, REQ-DS-016, REQ-DS-017, REQ-DS-024, REQ-DS-025, REQ-DS-026, REQ-DS-027

#### AC-PRD-077.1 — Every token resolves from the single source

- **Criterion:** Every design token used by a component resolves from the single token source of REQ-DS-001 to the value stated in its requirement, and the snapshot of each theme matches its golden token table exactly.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [every_design_token_used_by_a_component, every_theme].
golden := [golden_token_table_of_each_theme].
tolerance := exact.
expect := [token_resolution_from_req_ds_001_source == value_stated_in_requirement, snapshot_of_each_theme == golden_token_table].
```

### REQ-PRD-078 — Restrained visual language

- **Statement:** The visual language uses compact controls, strong alignment, subtle borders, restrained accent colour and predominantly rectangular surfaces, and it avoids excessive rounded corners, gradients, decorative glow, oversized cards, unnecessary whitespace and mobile-style controls.
- **Priority:** must
- **Realised by:** REQ-DS-007, REQ-DS-008, REQ-DS-009, REQ-DS-015

#### AC-PRD-078.1 — Chrome has no gradient, shadow or transition

- **Criterion:** The chrome style builder emits no gradient, decorative shadow or transition for any chrome element in the snapshot fixtures, and accent colour appears only in the places REQ-DS-015 lists.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [chrome_style_builder_snapshot_fixtures].
golden := [chrome_style_snapshot_fixtures].
tolerance := exact.
expect := [gradient_count_on_chrome == 0, decorative_shadow_count_on_chrome == 0, transition_count_on_chrome == 0, accent_colour_places == places_listed_by("REQ-DS-015")].
```

### REQ-PRD-079 — Full specification depth for each significant interface

- **Statement:** For every significant interface the specification gives the screen layout, an annotated wireframe, the component hierarchy, dimensions and spacing, interaction state diagrams, event-to-command mapping, focus behaviour, keyboard behaviour, accessibility requirements, responsive behaviour, native and browser behaviour and acceptance criteria.
- **Priority:** must
- **Realised by:** REQ-UI-780, REQ-UI-200, REQ-UI-550, REQ-UI-600, REQ-UI-650, REQ-UI-710

#### AC-PRD-079.1 — Each workspace has an annotated 1920×1080 mockup

- **Criterion:** Every workspace has one mockup at 1920×1080 with callouts (REQ-UI-780), and every panel named in REQ-PRD-073 has an acceptance criterion row in its requirement file.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["count the mockups of each workspace at 1920x1080 and check that each carries callouts as REQ-UI-780 requires", "check that every panel named in REQ-PRD-073 has an acceptance criterion row in its requirement file"].
expect := [mockups_per_workspace == 1, callouts_present_on_each_mockup == true, panels_named_in_req_prd_073_with_ac_row == panels_named_in_req_prd_073].
```

### REQ-PRD-080 — Frontend workflows followable end to end, mapped to commands

- **Statement:** The major frontend workflows can be followed from beginning to end without unspecified interface behaviour, and every frontend command maps to the canonical command system.
- **Priority:** must
- **Realised by:** REQ-VER-015, REQ-UI-100, REQ-UI-780, REQ-UI-300

#### AC-PRD-080.1 — Every UI surface sends a canonical command and changes no state directly

- **Criterion:** For every UI surface, REQ-VER-015 passes: the surface emits exactly its mapped canonical command and no state field changes without that command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_ui_surface].
do := [invoke_each_surface_action].
expect := [req_ver_015_passes_for_every_surface == true, emitted_command == mapped_canonical_command, state_fields_changed_without_command == 0].
```

### REQ-PRD-081 — Accessibility

- **Statement:** The interface is accessible: every function is keyboard operable, focus is visible with a defined indicator, status is conveyed by text and glyph and not by colour alone, and text meets contrast requirements.
- **Priority:** must
- **Realised by:** REQ-UI-600, REQ-UI-601, REQ-UI-602, REQ-DS-012, REQ-DS-013, REQ-DS-014

#### AC-PRD-081.1 — Every function is keyboard operable and focus is visible

- **Criterion:** Each function in the command registry is reachable by keyboard alone in the ui-interaction fixtures, and the focus indicator meets the contrast stated by REQ-DS-013 on every focusable control.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_function_in_command_registry, every_focusable_control].
do := [navigate_with_keyboard_alone].
expect := [each_registry_function_reachable_by_keyboard == true, focus_indicator_contrast_on_every_focusable_control_meets("REQ-DS-013") == true].
```

### REQ-PRD-082 — Responsive resizing and native and browser behaviour of the interface

- **Statement:** The interface resizes responsively within stated layout floors, and its window, fullscreen and close behaviour is defined for native and browser hosts.
- **Priority:** must
- **Realised by:** REQ-UI-710, REQ-UI-010, REQ-UI-040, REQ-PLAT-003, REQ-PLAT-013

#### AC-PRD-082.1 — Layout floors hold and window behaviour follows the host

- **Criterion:** The workspace layout floors hold at every breakpoint in the layout fixtures, and window close and fullscreen transitions on each host follow the behaviour stated in REQ-UI-010, REQ-UI-040 and REQ-PLAT-013.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layout_fixtures, every_breakpoint].
do := [close_window_on_each_host, enter_fullscreen_on_each_host].
expect := [workspace_layout_floors_hold_at_every_breakpoint == true, close_transition == behaviour_stated("REQ-UI-010"), fullscreen_transition == behaviour_stated("REQ-UI-040"), fullscreen_transition_per_host == behaviour_stated("REQ-PLAT-013")].
```
