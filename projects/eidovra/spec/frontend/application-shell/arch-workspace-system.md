# Workspace system for the expanded product: catalog, drawing budget, conventions

Owner: UI (written by WG-6849 slice `arch`). Basis: [workspaces-presets.md](workspaces-presets.md) (the dock trees and their single authority), [docking.md](docking.md), [panel-registry.md](panel-registry.md), [command-palette.md](command-palette.md), [dialogs-notifications-progress.md](dialogs-notifications-progress.md), `frontend/workspaces/index.md`, `architecture/derived-content.md`, `mcp/expanded-surface.md`. Decisions: ADR-1503, ADR-1504. Requirements REQ-UI-2200 to REQ-UI-2210.

This file does not add a second shell. It states which workspaces the brief's capabilities live in, what the drawing workspace may never carry, and the conventions every workspace, including the ones other slices add, must follow so that terminology, navigation and shared state stay consistent. Layout trees stay in `workspaces-presets.md` §2.0b; panel rows stay in `panel-registry.md` §1; commands stay with their owners. A conformance checklist for the new workspace and panel files is `frontend/conformance-WG-6849.md`.

## 1. Workspace catalog

A workspace is a dock preset (`type:WorkspaceLayout`) plus the tool set named in its document. The brief's eight workspaces map onto the preset ids as follows. A row marked "added by" has no preset yet: the slice named adds the preset to `workspaces-presets.md` §2.0b, its registry rows to `panel-registry.md` §1 and its document to `frontend/workspaces/`, using the conventions below.

| Brief workspace | Preset id | Document | Status |
|---|---|---|---|
| Drawing | `pixel_edit` (default) | `workspaces/pixel-edit.md` | exists; budget of §2 |
| Animation | `animation` | `workspaces/animation.md` | exists; timeline, curves and dope sheet panels extended by the animation slice |
| Rigging | `skeletal_rigging` | `workspaces/skeletal-rigging.md` | exists |
| Procedural graph | `procedural_synthesis` | `workspaces/procedural-synthesis.md` | exists; node editor extended by the procedural slice |
| 3D | `three_d` | `workspaces/three-d.md` | added by the 3D slice and the UI agent (one workspace: `gen_3d` and `three_d_assist` merged, ADR-1509); `geometry_editing` stays the geometry editor of generated assets |
| Material | `material_palette` | `workspaces/material-palette.md` | exists; palettes and patterns |
| Material channels and lighting | `material_lighting` | `workspaces/material-lighting.md` | added by the lighting slice and the UI agent (`gen_material_lighting` merged, ADR-1509) |
| Scene composition | `scene_composition` | `workspaces/scene-composition.md` | exists; extended by the scenes slice |
| Asset management | `asset_management` | `workspaces/asset-management.md` | added by the scenes slice and the UI agent (`scene_environment` merged into it and `scene_composition`, ADR-1509); `asset_variations` and `export_compilation` stay |

Rules:

1. A workspace never owns data. Switching changes layout only (INV-UI-650); every workspace edits the same open documents through the same commands.
2. A preset holds panels by registry row only. A workspace that needs a panel that has no row adds the row (panel-registry.md §1.2).
3. Every workspace keeps `ui:panel.properties` (the context-sensitive inspector of §4) and `ui:panel.log` or `ui:panel.diagnostics` reachable without leaving the workspace, so that selection details and failures are one place everywhere.
4. The names of concepts are those of the glossary. A workspace document defines no term of its own; a label is the glossary term in sentence case.

## 2. The drawing workspace budget

Traditional pixel drawing stays immediately accessible and does not become more cumbersome (brief section 11).

### REQ-UI-2203 — The default drawing workspace is the classic-editing layout, and new capabilities never add to it
- **Statement:** `preset(pixel_edit)` holds exactly the six panels `ui:panel.palettes`, `ui:panel.tilesets`, `ui:panel.brushes`, `ui:panel.timeline`, `ui:panel.properties`, `ui:panel.selection_properties` (the timeline is the layer list, ADR-1648); a capability of the expansion reaches the drawing workspace only through a menu row, a section of the properties inspector that is shown for a matching selection, a tool-options field of a tool that exists in the workspace, or the command palette; and every drawing action of the classic-editing set is reachable in at most the number of steps it has in the classic-editing matrix.
- **Priority:** must

#### AC-UI-2203.1 — Panel set is frozen
- **Criterion:** The panel list of `preset(pixel_edit)` equals the six panels above, in the tree of `workspaces-presets.md` §2.0b, after the expansion; a new panel registry row never appears in it; a panel that exists only for an expansion capability has `default_open = false` in every workspace except the one that owns it.
- **Verification:** unit (TEST-UI-2200)
- **Class:** exact

```formal
statement := holds(ui.preset_panels("pixel_edit") == ["ui:panel.palettes", "ui:panel.tilesets", "ui:panel.brushes", "ui:panel.timeline", "ui:panel.properties", "ui:panel.selection_properties"]).
evidence := concrete.
```

#### AC-UI-2203.2 — Drawing is no slower to reach
- **Criterion:** For each of the 40 drawing actions of the classic-editing task list (select tool, change colour, change brush size, new layer, new frame, toggle onion skin, undo, zoom, pan and the others of `editor/pixel/classic/part-a.md`), the count of pointer clicks and key presses from the default drawing workspace equals the count of the baseline layout measured before the expansion, and each single-key tool shortcut still selects its tool in the same keymap context.
- **Verification:** ui-interaction (TEST-UI-2201)
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("pixel_edit"), drawing_task_list(40)].
do := [replay_each_task_recording_input_count].
expect := [input_count_equals_baseline_for_all_tasks == true, tool_shortcuts_unchanged == true].
```

#### AC-UI-2203.3 — Contextual sections only
- **Criterion:** With a plain pixel layer selected, the properties inspector of `pixel_edit` shows the sections of the classic-editing layout and none of: override, bake stamp, reference, generator, rig and 3D sections; selecting a generated layer, a clone layer, a smart object or a baked cel shows the matching section within the same inspector, in the section order of §4, and never opens a panel.
- **Verification:** ui-interaction (TEST-UI-2202)
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("pixel_edit"), selections(["pixel_layer", "generated_layer", "clone_layer", "smart_object", "baked_cel"])].
do := [select_each_and_read_inspector_sections].
expect := [pixel_layer_extra_sections == 0, matching_section_shown_for_other_four == true, panels_opened == 0].
```

### 2.1 Product marker and correction scope (REQ-UI-2200, REQ-UI-2201)

A user who paints over something that is a product (a generated, skeletal, 3D or lit render) must know it before the stroke, and must be able to choose what the stroke edits (`architecture/derived-content.md` §1.2 rule 3, §6.4).

| ID | Control | Behaviour | Command or query |
|---|---|---|---|
| `ui:control.viewport.product_badge` | A badge in the corner of the viewport and a label in the layer row | Shows the content class of the active layer's target: "Drawn", "Generated", "Skeletal", "3D render", "Lit render", "Baked from ..."; clicking it opens the section of the inspector for that source | `qry:dep.explain`, `qry:dep.overrides` |
| `ui:control.tool_options.correction_scope` | Radio group "Edits: This asset / This instance / Source", shown in tool options only while the active layer is a product | `This asset` and `This instance` write a pixel correction of scope `Definition` or `Instance`; `Source` opens the source (graph, rig, 3D scene) instead of painting | `cmd:override.pixel_paint`, `cmd:override.entry_add`; scope change by the requested command `override.scope_change` |
| `ui:control.layer.stale_marker` | A small hourglass glyph with the word "stale" in the tooltip | Shown on a layer whose product is being recomputed (derived-content.md §4); never the only cue: the row text also reads "updating" | `qry:dep.explain` |
| `ui:control.layer.drift_marker` | A glyph with the word "drifted" in the tooltip | Shown on a layer holding a correction with `drift = true`; the context menu offers "Accept", "Show source", "Discard" | `qry:dep.overrides`, the requested command `override.accept_drift`, `cmd:override.entry_remove` |
| `ui:control.layer.parked_marker` | A glyph with the word "parked" in the tooltip | Shown on a layer holding a parked correction; clicking opens the conflict list | `qry:conflict.list` |

### REQ-UI-2200 — The product class of the paint target is visible before the first stroke
- **Statement:** When the active layer of a viewport is a product (class `Evaluated` or `Rendered`), the product badge shows its source kind and the cursor shows the correction cursor; the first stroke over a product creates a correction entry and never writes the product.
- **Priority:** must

#### AC-UI-2200.1 — Badge and cursor
- **Criterion:** For each of the 5 target kinds (drawn cel, generated render, skeletal render, 3D render, lit render) the badge text equals the kind and the cursor is the correction cursor for exactly the 4 product kinds; a stroke over a product adds one pixel entry and leaves the product bytes unchanged.
- **Verification:** ui-interaction (TEST-UI-2203)
- **Class:** exact

```test
kind := ui_interaction.
given := [target_kinds(5)].
do := [activate_each_target, read_badge_and_cursor, paint_one_stroke].
expect := [badge_matches_kind == true, correction_cursor_for_product_kinds == 4, product_bytes_unchanged == true, entries_added_per_product_stroke == 1].
```

### REQ-UI-2201 — The scope of a correction is chosen in tool options and defaults by context
- **Statement:** The tool options show the correction scope group while painting over a product; the default is `This asset` in a document opened for editing that asset and `This instance` in a scene; the choice is a preference of the session and changes no document data.
- **Priority:** must

#### AC-UI-2201.1 — Defaults
- **Criterion:** In the asset editor the default selection is `This asset`; in a scene editor over an instance it is `This instance`; switching it adds no revision.
- **Verification:** ui-interaction (TEST-UI-2204)
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_editor, scene_editor_over_instance].
do := [open_tool_options_in_each, switch_scope].
expect := [asset_default == "asset", scene_default == "instance", revisions_added == 0].
```

## 3. Panels added by this file

Three panels, registry rows in `panel-registry.md` §1, kinds in `panels/common.md` §1. They show derived-content facts and bind only to `dep.*`, `override.*` and `conflict.*` operations.

| Panel | Id | Default side | Opened from | Shows |
|---|---|---|---|---|
| Dependencies | `ui:panel.dependencies` | right | Window › Panels; context menu "Show dependencies" on an asset, node, layer or scene object; the "Used by" link of the asset inspector | `qry:dep.graph` forward ("Uses") and reverse ("Used by") lists of the selected object; unused and missing-reference flags |
| Stage inspector | `ui:panel.stage_inspector` | bottom | context menu "Inspect stages" on a viewport; graph node preview | The products of the stages `Resolve` to `Correct` for the selected host and time, as a strip of thumbnails with the key status; each cell opens a viewport on that product (`qry:dep.product`) |
| Overrides | `ui:panel.overrides` | right | the inspector section "Overrides"; the layer drift and parked markers | The property overrides and corrections of the selected holder with their state, scope and drift flag (`qry:dep.overrides`) and the actions of the table below |

Controls of the Overrides panel (state is the state of the entry; the actions are enabled by it):

| Control | Enabled when | Command |
|---|---|---|
| Accept drift | state `Applied(Drifted)` | the requested command `override.accept_drift` |
| Discard | any entry | `cmd:override.entry_remove` after a confirmation that shows the counts of `qry:dep.impact` |
| Reattach | state `Parked` | `cmd:conflict.reanchor` |
| Bake into layer | state `Parked` or `Drifted` | `cmd:conflict.bake` |
| Keep parked | state `Parked` | `cmd:conflict.keep` |
| Change scope | entry of a product | the requested command `override.scope_change` |
| Rebind or discard (orphaned property override) | state `Orphaned` | the requested commands `override.property_rebind`, `override.property_discard` |

### REQ-UI-2202 — Dependencies, stages and overrides are one click from the object, in every workspace
- **Statement:** Every object that has a dependency edge, a product or an override offers "Show dependencies", "Inspect stages" or "Overrides" in its context menu in every workspace; each panel reads only the queries named above; each shows a state text for no selection, loading, empty and error as `panels/common.md` §2 defines; and each lists no more than `limit.arch_impact_items_max` items, with the truncation stated.
- **Priority:** must

#### AC-UI-2202.1 — Reachable and bounded
- **Criterion:** For each of 8 object kinds (asset, node, layer, cel, scene object, bone, graph node, instance) in each of the 8 workspaces, the context menu holds the applicable entries, each opens its panel on the object, and a project with 150000 reverse edges shows 100000 rows and the truncation text.
- **Verification:** ui-interaction (TEST-UI-2205)
- **Class:** exact

```test
kind := ui_interaction.
given := [object_kinds(8), workspaces(8), project_with_reverse_edges(150000)].
do := [open_context_menu_for_each, open_panels, read_dependencies_rows].
expect := [entries_present_for_all == true, panels_open_on_object == true, rows == 100000, truncation_text_shown == true].
```

## 4. Context-sensitive inspector convention

`ui:panel.properties` is the one inspector of every workspace (`panels/properties-inspector.md`). Its sections for the selected object appear in one fixed order, and a section is shown only when it applies:

| Order | Section | Applies to |
|---|---|---|
| 1 | Identity (name, kind, id, tags) | every object |
| 2 | Transform | objects with a transform |
| 3 | Source (reference kind, origin, "Open source") | instances, clones, smart objects, variants, baked cels, generated layers |
| 4 | Parameters (generator, effect, driver parameters, with the animated-value indicator) | objects with parameters |
| 5 | Material and lighting | renderable objects |
| 6 | Effects and masks | layers and nodes with a stack |
| 7 | Overrides (the `ui:panel.overrides` content in compact form) | holders with overrides or corrections |
| 8 | Constraints and validation | objects under a constraint profile |
| 9 | Export and metadata | assets and layers with export settings |

A section's header names its owner command namespace in the accessibility description, so a screen reader user hears what the section edits. A field commits one command on commit (Enter or blur), never per keystroke (`components/numeric-and-curves.md`). A field whose value is animated shows the keyframe control; its change at a time with no key follows the `Create key on change` preference of the animation settings.

## 5. Progress, cancellation, stale, diagnostics

### REQ-UI-2204 — Expensive operations show progress and can be cancelled from one place
- **Statement:** Any command whose `qry:agent.contract` cost class is `Job` or `Batch` shows one progress entry in the status bar and the jobs panel with a cancel control that issues `cmd:job.cancel`, keeps the previous product displayed marked stale, and never blocks input; cancelling leaves the state equal to before the command.
- **Priority:** must

#### AC-UI-2204.1 — Progress and cancel
- **Criterion:** For each of 6 job-backed operations (procedural evaluation, skeletal bake, 3D render, lighting bake, scene render, atlas export), a progress entry appears within 100 ms of the command, shows a fraction and a text, and a cancel within the run leaves the document `ContentHash` equal to before the command, within 200 ms of the press.
- **Verification:** ui-interaction (TEST-UI-2206)
- **Class:** exact

```test
kind := ui_interaction.
given := [operations(6)].
do := [start_each_operation, read_progress_entry, cancel_each].
expect := [entry_within_ms == 100, fraction_and_text_present == true, cancel_within_ms == 200, document_hash_unchanged == true].
```

### REQ-UI-2205 — Diagnostics are accessible, linked and equal to the MCP view
- **Statement:** Every refusal and warning (a `CommandError`, a `diag` record, a validation finding, an `arch.correction_*` warning) is shown with its code, a message from the catalogue, the objects it concerns as links that select them, and a severity word and glyph; the list equals `qry:diag.records` and `qry:validate.document` content; severity is never carried by colour alone.
- **Priority:** must

#### AC-UI-2205.1 — Equality and links
- **Criterion:** For 50 induced errors and warnings the rows of the diagnostics panel equal the records of `qry:diag.records` in code, severity and object ids; each object link sets the selection to its object through `cmd:selection.set`; each row has a severity word.
- **Verification:** ui-interaction (TEST-UI-2207)
- **Class:** exact

```test
kind := ui_interaction.
given := [induced_diagnostics(50)].
do := [read_panel_rows, read_diag_records, click_each_object_link].
expect := [rows_equal_records == true, selection_set_to_object == true, severity_word_present == true].
```

## 6. One palette search: scopes and typed rows (owner-decided 2026-12-12, ADR-1521)

There is one command palette and one search query, `qry:ui.palette_search` (`commands-queries.md` §6). It takes a `scope` (the chips of the palette: `Commands`, `Project`, `ActiveDocument`) and an optional list of `kinds`, and returns typed rows. A separate global search query does not exist (question I8, option (a)); the earlier separate global search query is withdrawn and its behaviour is `qry:ui.palette_search` with `scope = Project`. The palette's prefix keys select a scope: none or `>` is `Commands`, `@` is `Project` objects, `#` is tags of `ActiveDocument`; `Ctrl+K` opens the palette. The matching rule, scoring and recency of REQ-UI-061 and REQ-UI-062 are unchanged and apply to every kind; objects are those of the active project only.

### REQ-UI-2206 — The palette search is one ranked query over commands and objects with typed rows
- **Statement:** `qry:ui.palette_search` ranks matches of every kind by the palette's token rule, includes objects of the active project only, and activating a row either runs the command, opens the setting or panel, or selects and reveals the object (`cmd:selection.set`, and `cmd:panel.open` for the owning panel).
- **Priority:** must

#### AC-UI-2206.1 — Ranking and activation
- **Criterion:** For 200 queries of 1 to 8 tokens over a project of 5000 objects, results are in descending score with ascending id as tie-break, rows of kind `Command` are exactly those of scope `Commands`, and activating each of the 5 row kinds produces its documented command with the p95 of the query at most 8 ms on the reference native host.
- **Verification:** ui-interaction (TEST-UI-2208)
- **Class:** exact

```test
kind := ui_interaction.
given := [project_objects(5000), queries(200)].
do := [run_queries, activate_each_row_kind].
expect := [order_correct == true, command_rows_equal_palette == true, activation_commands_correct == true, p95_ms_at_most == 8].
```

## 7. Shortcuts, layouts and preferences

Shortcuts are the keymaps of `shortcuts/` and `application-shell/focus-and-keyboard.md`; a workspace document adds rows to a keymap context named for that workspace, never to the global context, so a workspace key never shadows a drawing key (`INV-UI-650` family; conflicts are listed by the shortcut editor before a binding is accepted). Layouts persist as `WorkspaceState` (`workspaces-presets.md` §5); a user layout is a copy of a preset identified by a user id (§2.2) and is exported and imported strictly (§6).

### REQ-UI-2207 — A workspace key never shadows a drawing key
- **Statement:** Every keymap row added by a workspace is in a context that is active only while that workspace's panels or viewports have focus; the global and canvas contexts of the drawing workspace are unchanged by any workspace document.
- **Priority:** must

#### AC-UI-2207.1 — No shadowing
- **Criterion:** For each of the 8 workspaces and each key bound by it, the key's binding in the `Canvas` context of the drawing workspace is the baseline binding, and the static check finds zero rows of any workspace document in the global context.
- **Verification:** static-analysis (TEST-UI-2209)
- **Class:** exact

```formal
statement := all(W, workspace_id, holds(ui.global_context_rows_added_by(W) == 0) & holds(ui.canvas_bindings_equal_baseline(W))).
evidence := static("keymap context audit of the workspace documents").
```

## 8. Platform considerations

One architecture serves both hosts (`platforms/capability-matrix.md`). The differences that the expansion adds:

| Concern | Native desktop | Browser | Rule |
|---|---|---|---|
| Linked external files (smart objects, engine sync) | file watcher on the project and linked paths | picked directory handle where the File System Access API exists, otherwise a manual "Refresh" button | The capability row decides; a missing capability disables the control with its reason (`diagnostics-capabilities.md`), never hides it |
| Background compute | thread pool | worker pool without shared memory (ADR-0005) | Same job protocol; same cancellation |
| GPU resources | `wgpu` native backend; budget from adapter limits | `wgpu` WebGPU; budget from adapter limits, lower default | Budgets in `performance/expanded-workloads.md` §3 |
| Pressure and touch input | OS tablet and touch events | pointer events | The input mapping of `interactions/input-mapping.md` is the single translation |
| Window layout | multiple windows allowed | one window; floating panels stay inside it | Layout tree is identical; floating panels are in-window on browser |
| File dialogs | native | browser pickers | Same command payloads; the boundary supplies the path or handle |

### REQ-UI-2208 — Platform differences are capability rows, not code paths of the shell
- **Statement:** A control whose behaviour differs between native and browser is enabled or disabled by a named capability of the capability matrix; the shell has no `cfg` of the platform in view-model code (`archlint`), and the control's disabled state explains its reason.
- **Priority:** must

#### AC-UI-2208.1 — Capability gating
- **Criterion:** On a browser host without the directory-handle capability, the linked-file watch control is disabled with the capability's reason text and the manual refresh control is enabled; the static check finds zero platform `cfg` attributes in the view-model modules.
- **Verification:** ui-interaction (TEST-UI-2210)
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host_without_directory_handle].
do := [open_smart_object_inspector, read_controls, scan_view_model_modules].
expect := [watch_control_disabled_with_reason == true, refresh_control_enabled == true, platform_cfg_count == 0].
```

## 9. Every control sends a command

### REQ-UI-2209 — Every control of every workspace names the command or query it sends
- **Statement:** Every `ui:` element of a workspace or panel document that changes document, project, session or preference state lists the `cmd:` it sends, every element that reads lists its `qry:`, and the shell has no handler that edits state outside a command; a purely local action (focus, scroll, panel open) is named as such.
- **Priority:** must

#### AC-UI-2209.1 — Registry audit
- **Criterion:** The static audit over all frontend documents finds, for each interactive `ui:` element, at least one `cmd:`, `qry:` or "local action" mark, and the dispatcher audit finds zero state writes that do not go through `transition`.
- **Verification:** static-analysis (TEST-UI-2211)
- **Class:** exact

```formal
statement := all(E, ui_element, holds(ui.element_is_interactive(E)) => holds(ui.element_names_command_query_or_local(E))).
evidence := static("audit of ui element definitions against their Command or Local fields; archlint dispatcher rule").
```

### REQ-UI-2210 — Long lists and large trees are virtualized with stable scrolling
- **Statement:** Browsers of assets, layers, nodes, dependencies and search results draw only visible rows plus a margin, keep scroll position across data changes by row id, and stay at or below the frame budget of `performance/budgets-interactive.md` for the workloads of `performance/expanded-workloads.md`.
- **Priority:** must

#### AC-UI-2210.1 — Large list frame time
- **Criterion:** The workload WL-LIST-64K scrolled from the first row to the last on the reference native host has p95 frame time at most 8 ms and at most 80 row widgets built per frame; after a data change the visible first row id is unchanged.
- **Verification:** perf-regression (TEST-UI-2212)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-LIST-64K".
hardware := "HW-A".
percentile := 95.
threshold := 8.
runs := 3.
```

## 10. Tests

### TEST-UI-2200 — Drawing preset panels
- **Verifies:** AC-UI-2203.1
- **Method:** unit

### TEST-UI-2201 — Drawing action input counts
- **Verifies:** AC-UI-2203.2
- **Method:** ui-interaction

### TEST-UI-2202 — Contextual inspector sections
- **Verifies:** AC-UI-2203.3
- **Method:** ui-interaction

### TEST-UI-2203 — Product badge and correction cursor
- **Verifies:** AC-UI-2200.1
- **Method:** ui-interaction

### TEST-UI-2204 — Correction scope defaults
- **Verifies:** AC-UI-2201.1
- **Method:** ui-interaction

### TEST-UI-2205 — Dependency, stage and override panels reachable
- **Verifies:** AC-UI-2202.1
- **Method:** ui-interaction

### TEST-UI-2206 — Progress and cancel
- **Verifies:** AC-UI-2204.1
- **Method:** ui-interaction

### TEST-UI-2207 — Diagnostics equality
- **Verifies:** AC-UI-2205.1
- **Method:** ui-interaction

### TEST-UI-2208 — Global search
- **Verifies:** AC-UI-2206.1
- **Method:** ui-interaction

### TEST-UI-2209 — Keymap shadowing audit
- **Verifies:** AC-UI-2207.1
- **Method:** static-analysis

### TEST-UI-2210 — Capability gating
- **Verifies:** AC-UI-2208.1
- **Method:** ui-interaction

### TEST-UI-2211 — Control-to-command audit
- **Verifies:** AC-UI-2209.1
- **Method:** static-analysis

### TEST-UI-2212 — Large list scrolling
- **Verifies:** AC-UI-2210.1
- **Method:** perf-regression
