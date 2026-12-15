# ui:ws.art_direction — Art direction workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-750..759. Mockup: [../mockups/art-direction.svg](../mockups/art-direction.svg).

## 1. Purpose

Define and check the shared visual language of a project: the palette and colour ramps, the projection and pixel scale (`pixels_per_metre`), the light, shading, dither, outline and atmosphere rules, and the reference scenes whose renders are the golden images. The workspace shows the effective art direction of the open document, and whether the document uses the project value or its own override (ADR-0401). It is the surface for ART (`contracts.md` §9.1, ART owns `artdir.*`).

## 2. Default panel arrangement

The default tree of this workspace is `preset(art_direction)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `H[a=340, b=*]`, `V[a=560, b=*]`, holding the group `ui:panel.art_direction`, `ui:panel.projection` above the group `ui:panel.palettes`, `ui:panel.ramps`; the centre column `V[a=*, b=280]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.reference_scenes`, `ui:panel.art_metrics`; and the right dock `H[a=*, b=320]`, `V[a=460, b=*]`, holding the group `ui:panel.properties`, `ui:panel.document_overrides` above the group `ui:panel.revision_history`, `ui:panel.log`.

Primary panel: `ui:panel.art_direction`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(art_direction)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Art direction and projection | 40, 56, 340, 560 | 40, 56, 340, 560 | 64, 56, 200, 560 |
| Palette and ramps | 40, 621, 340, 435 | 40, 621, 340, 123 | rail: 40, 56, 24, 560 |
| DOC group | 385, 56, 1210, 715 | 385, 56, 656, 403 | 269, 56, 526, 435 |
| Viewport | 385, 80, 1210, 691 | 385, 80, 656, 379 | 269, 80, 526, 411 |
| Reference scenes and art metrics | 385, 776, 1210, 280 | 385, 464, 656, 280 | 269, 496, 526, 120 |
| Properties and document overrides | 1600, 56, 320, 460 | 1046, 56, 320, 460 | 800, 56, 200, 560 |
| Revision history and log | 1600, 521, 320, 535 | 1046, 521, 320, 223 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 340 − 320 = 1210`; DOC height `995 − 280 = 715`; left groups 560 and `995 − 560 = 435`; right groups 460 and `995 − 460 = 535`.
- 1366×768: no collapse step. Centre width `1316 − 660 = 656`; DOC height `683 − 280 = 403`; left groups 560 and `683 − 560 = 123`; right groups 460 and `683 − 460 = 223`. No clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `984 − 24 − 200 − 5 − 5 − 200 − 24 = 526`; DOC height `560 − 120 − 5 = 435`. Splitters: x 264 to 269, x 795 to 800, y 491 to 496. The viewport is 526 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Scope (Project, Document), Override toggle (`cmd:artdir.override_create` or `cmd:artdir.override_remove`; the document override is a full copy, ADR-0401), Apply preset (`cmd:artdir.apply_preset`), Golden regenerate (`cmd:artdir.golden_regenerate`, a job), Check render (`cmd:artdir.check_render`, section 7.4), Report (`qry:artdir.report`), Effective view (`qry:artdir.effective`).
- **Tool strip:** Select, Pan, Zoom (viewport only).
- **Status bar:** scope, ramp count, palette entry count, `pixels_per_metre`, metric pass count (section 7.4).

## 4. Task-specific tools

- **Art direction panel** (`ui:panel.art_direction`): the scalar settings: `pixels_per_metre` (section 7.2, range 1 to 256, default 16.0), scale, detail, shading bands, dither mode and threshold, outline policy (colour and one-pixel rule only; the outline has no width field, ADR-0402; the policy row shows the text "one pixel, fixed" as read-only text), light, atmosphere.
- **Projection panel** (`ui:panel.projection`): the parametric axonometric family of ADR-0410 (`ProjectionFamily::Axonometric`). Its controls are the five rational values of the projection (`projection.md` section 2): each row has a name, a type, bounds and a default.

  | Control | Field | Type | Bounds | Default (`Dimetric2to1`, `projection.md` §3) |
  |---|---|---|---|---|
  | Ground X, horizontal component | `ground_x.x` (ax) | rational number | `[-8, 8]` | 1 |
  | Ground X, vertical component | `ground_x.y` (ay) | rational number | `[-8, 8]` | 0.5 |
  | Ground Z, horizontal component | `ground_z.x` (bx) | rational number | `[-8, 8]` | −1 |
  | Ground Z, vertical component | `ground_z.y` (by) | rational number | `[-8, 8]` | 0.5 |
  | Vertical | `vertical` (vy) | rational number | `(0, 8]` | 1 |

  A value outside its bound is refused in the field before a command is built, with the renderer owner's invalid-projection code (REN `camera.invalid_projection`, `_interfaces.md` §1). A combination whose depth vector is degenerate is refused with the renderer's projection-degenerate code. Changing any control is `cmd:artdir.set_projection` with the five values (one entry).
- **Ramps** (`ui:panel.ramps`): colour ramps as sequences of palette indices (ADR-0400): `cmd:artdir.ramp_create`, `cmd:artdir.ramp_update`, `cmd:artdir.ramp_derive`, `cmd:artdir.ramp_remove`. The ramp editor offers only palette entries.
- **Reference scenes** (`ui:panel.reference_scenes`): the scenes whose canonical renders are the golden images (ADR-0014); each row shows the stored golden hash and a pass or fail mark (section 7.5).
- **Art metrics** (`ui:panel.art_metrics`): the measurable constraints of the art direction (palette conformance, outline continuity, dither stability, band count), each with its value and its bound, for the render of the reference scene the viewport shows. When no report is stored for that render the panel shows the state "not checked" (section 7.4), no metric value, and the action Check render.
- **Pattern editor** (`ui:panel.pattern_editor`) with the patterns list (`ui:panel.pattern`), which chooses the focused pattern. The editor edits the parameters of the focused pattern and shows the pattern sampled on a grid. Its scope control has two values, Library and This document. Scope Library edits the library entry with `cmd:material.pattern_update`. Scope This document edits the tune of the active document with `cmd:artdir.set_pattern_tune { document, pattern, kind }` and the action `Use library pattern` (enabled when the pattern has a tune) sends `cmd:artdir.clear_pattern_tune { document, pattern }`. The panel's full behaviour, its refusals and its acceptance criteria are in `panels/pattern-editor.md` (REQ-UI-873, AC-UI-873.1). This workspace's scope control is the session switch of section 7.1 (Project and Document); the pattern editor's scope is a separate control with its own commands. `preset(material_palette)` places `ui:panel.pattern_editor`; neither `ui:panel.pattern_editor` nor `ui:panel.pattern` is in `preset(art_direction)`, so this workspace opens both with `cmd:panel.open` as floating panels. Whether the shell places them in this preset is a shell decision raised as DEF-UI-R7-951.

## 5. Components

```
ArtDirectionWorkspace
├─ ToolOptionsBar: Scope, OverrideToggle, ApplyPreset, GoldenRegenerate, CheckRender, Report, Effective
├─ ToolStrip
├─ DockArea
│  ├─ ArtDirectionPanel / Projection
│  ├─ Palette / Ramps
│  ├─ Viewport (preview of a reference scene under the effective art direction)
│  ├─ ReferenceScenes / ArtMetrics
│  ├─ Properties / DocumentOverrides (scope and override list)
│  └─ RevisionHistory / Log
└─ StatusBar
```

## 6. Interaction state diagram (main task: change the shared palette and check metrics)

`Viewing` (scope Project) → (Override toggle on in a document) `Overridden` (a full copy of the project value is created; edits apply to the copy) → (Override toggle off) `Viewing` (the copy is removed; the document follows the project again, nothing is copied back).

Edit: `Viewing` → (field commit) one command → `Viewing`; a committed command changes the render hash of the shown reference scene, so the Art metrics panel returns to the not-checked state of section 7.4 until the user runs Check render. A metric that fails its bound shows its code and the failing reference scene.

Check render: `NotChecked` → (press Check render) `Checking` (the two-step command of section 7.4) → `Checked` (the stored report is shown) or back to `NotChecked` (cancelled or refused, with the refusal inline). Any committed art direction command moves `Checked` to `NotChecked`, because the render hash changed.

Golden regenerate: `Idle` → (press) `Regenerating` (job) → `Idle`. The job policy of index section 18 applies: the Golden regenerate control is disabled while a regeneration runs, so at most one runs per document. The job computes the new hashes of every reference scene. Only on completion does the boundary send one `cmd:artdir.golden_regenerate` carrying the new hashes; a cancelled job sends nothing, so the previous golden hashes stay.

## 7. Operations

### 7.1 Scope and overrides
- The scope is session state; the document's override set is document state. Creating an override copies the effective project value; removing it copies nothing back (ADR-0401).
- A project change while a document is overridden does not affect that document; the Document overrides panel says so.

### 7.2 Pixels per metre
- `cmd:artdir.set_pixels_per_metre` takes a finite value in `[1, 256]` (the ART range, ADR-0423). Zero, negative, 0.5, values above 256, and NaN are refused in the field before a command is built, with the panel's boundary code (`err:panel.invalid_number`, `panels/art-direction.md` AC-UI-421.1). A value that reaches the command is refused by ART with `err:artdir.field_out_of_range` (path `pixels_per_metre`), or with `err:artdir.non_finite` for a NaN or infinite value. The default is 16.0.

### 7.3 Palette and ramps
- Palette edits in this workspace go through the palette commands of the material workspace's rules (index maps, ADR-0352). Ramps store indices only (ADR-0400); a ramp cannot introduce a colour that is not in the palette.

### 7.4 Metrics
- Each metric has a pass or fail state and a value. The status bar shows the count of passing metrics out of the total. A metric is read from `qry:artdir.report` for the render hash of the shown reference scene; the workspace never computes metrics itself.
- **Not-checked state.** `qry:artdir.report` returns `err:artdir.report_not_found` for every render hash whose check has not completed (`rendering/art-direction/commands-artdir.md`, `qry:artdir.report`; `constraints-metrics.md`, Interaction behaviour). That is the normal state of an unchecked render, not a failure. The metrics section then shows the text "not checked", shows no metric value, no bound comparison and no pass or fail mark for that render, shows the status bar count as "not checked", and offers Check render. It never shows a report stored for a different render hash.
- **Check render** (`cmd:artdir.check_render`, ART; payload `scope` and the `render_hash` of the shown reference scene at zoom 1). The command has two steps (ART, Behaviour). The first issue returns a `CanonicalRender` job when the buffer of that hash is not stored; when that job completes, the workspace issues the command again with the same payload, and the second issue returns the `ArtConstraintCheck` job. When that job completes, ART stores one `ConstraintReport` under the render hash and the section reads it with `qry:artdir.report`. The control is disabled while either job runs (job policy, index section 18). The command has no undo and writes derived data only (ART). A refusal (`err:artdir.buffer_not_found`, `err:artdir.field_out_of_range` with path `zoom`, `err:artdir.buffer_too_large`) shows inline on the metrics section.

### 7.5 Golden hashes are project data
A golden hash is authored project data: the hash of the canonical render of one reference scene, stored in the project's reference-scene records. It is written only by `cmd:artdir.golden_regenerate`, which is one history entry for all the reference scenes it updates, so undo restores the previous hashes. The pass mark of a reference scene compares the hash of its current canonical render with the stored hash; a scene whose render is not yet computed shows no mark.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Scalar field commit | `cmd:artdir.set_scale`, `cmd:artdir.set_detail`, `cmd:artdir.set_shading`, `cmd:artdir.set_dither`, `cmd:artdir.set_outline`, `cmd:artdir.set_light`, `cmd:artdir.set_atmosphere`, `cmd:artdir.set_constraints` | one entry each |
| `pixels_per_metre` commit | `cmd:artdir.set_pixels_per_metre` | one entry |
| Projection field commit | `cmd:artdir.set_projection` | one entry |
| Palette selection for art direction | `cmd:artdir.set_palette` | one entry (index map applies) |
| Ramp create / update / derive / remove | `cmd:artdir.ramp_create`, `cmd:artdir.ramp_update`, `cmd:artdir.ramp_derive`, `cmd:artdir.ramp_remove` | one entry each |
| Family ramp assignment | `cmd:artdir.set_family_ramp` | one entry |
| Override create / remove | `cmd:artdir.override_create`, `cmd:artdir.override_remove` | one entry each |
| Apply preset | `cmd:artdir.apply_preset` | one entry |
| Golden regenerate, on job completion | `cmd:artdir.golden_regenerate` (job, then one command) | one entry for all scenes |
| Check render (press; and the second issue after the `CanonicalRender` job completes) | `cmd:artdir.check_render` (two jobs, section 7.4) | none (derived data only) |
| Report refresh, metrics section shown | `qry:artdir.report`; `err:artdir.report_not_found` is the not-checked state | not applicable |
| Scope change | none (session) | none |
| Pattern parameter field commit, scope Library (`ui:panel.pattern_editor`) | `cmd:material.pattern_update` with the whole `PatternSpec` | one entry |
| Pattern parameter field commit, scope This document (`ui:panel.pattern_editor`) | `cmd:artdir.set_pattern_tune` with the whole `kind` | one entry |
| `Use library pattern` (`ui:panel.pattern_editor`, scope This document) | `cmd:artdir.clear_pattern_tune` | one entry |

## 9. Focus and keyboard

- Opening the workspace focuses the art direction panel's first field.
- Tab moves through the scalar fields in panel order; Enter commits; Escape reverts the field.
- Ramp editor: arrow keys move between ramp steps; Insert adds a step after the selected step using the selected palette index (one entry); Delete removes the step.
- Ctrl+Enter in the reference scenes list runs `cmd:artdir.golden_regenerate` for all reference scenes. Cancel is Escape while the job runs.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The palette and ramps group of the left dock and the revision history and log group of the right dock become 24-point rails at the window edges.
- `H` minimal (640 to 719): step 3. The reference scenes and art metrics group is 120 high; the metric pass count stays in the status bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical. Golden regeneration runs on the job pool in both hosts; the golden hashes are the same on both (ADR-0004, ADR-0008). The GPU viewport output equals the canonical output bit for bit (ADR-0016); the canonical CPU path is used only where a GPU capability is missing (ADR-0416).

## 12. End-to-end walkthrough

1. The user activates the workspace (`cmd:workspace.activate`); the project art direction is shown in Viewing scope.
2. The user sets `pixels_per_metre` to 20.0: `cmd:artdir.set_pixels_per_metre`; the metrics panel re-evaluates.
3. The user creates a document override for a biome asset: `cmd:artdir.override_create`; its scope switches to Document; the value equals the project value at that moment.
4. The user changes one ramp step to a different palette index: `cmd:artdir.ramp_update`.
5. The user presses Golden regenerate: the job runs; on completion `cmd:artdir.golden_regenerate` writes the new hashes, and the reference scene rows show new hashes with pass marks.

## 13. Requirements and acceptance criteria

### REQ-UI-750 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-750.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)]), fixture("art direction workspace default arrangement")].
do := [open_workspace("art_direction")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => region_rects(S) == section_2_rects("art_direction", S))].
```

#### AC-UI-750.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/art-direction.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("art_direction", Size)].
golden := stored_golden_image(workspace("art_direction"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_region_rects("art_direction", S) == section_2_rects("art_direction", S))].
```

### REQ-UI-751 — Override is a full copy, removal copies nothing back

- **Statement:** Creating a document override copies the whole effective value; removing it copies nothing back to the project.
- **Priority:** must

#### AC-UI-751.1 — Copy semantics

- **Criterion:** After create, the override equals the project value field for field; after changing the project value and removing the override, the document value equals the project value (not the previous override).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project value of the field"), fixture("document with no override")].
do := [cmd:artdir.override_create(), change_project_value(New), cmd:artdir.override_remove()].
expect := [override_value_after_create == project_value_before_change, document_value_after_remove == project_value_after_change, document_value_after_remove \== override_value_after_create].
```

### REQ-UI-752 — Pixels per metre is in range

- **Statement:** `pixels_per_metre` must be a finite number in `[1, 256]`; other values are refused in the field before a command is built.
- **Priority:** must

#### AC-UI-752.1 — Refusal

- **Criterion:** Entering 0, 0.5, −1 or 257 emits 0 commands and shows the field's boundary code inline (`err:panel.invalid_number`, `panels/art-direction.md` AC-UI-421.1); entering NaN emits 0 commands; entering 16 emits one command.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(["0", "0.5", "-1", "257"], D => array.len(ui.field_command_ids("pixels_per_metre", D)) == 0 and ui.field_error("pixels_per_metre", D) == Some("panel.invalid_number"))
              and array.len(ui.field_command_ids("pixels_per_metre", "NaN")) == 0
              and ui.field_command_ids("pixels_per_metre", "16") == ["cmd:artdir.set_pixels_per_metre"]).
evidence := concrete.
```

#### AC-UI-752.2 — Projection bounds

- **Criterion:** Entering 8.5 for `ground_x.x` or 0 for `vertical` emits 0 commands and shows the invalid-projection code on that field; entering the Dimetric2to1 defaults of section 4 emits one `cmd:artdir.set_projection` with the five default values.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.field_command_ids("ground_x.x", "8.5")) == 0 and ui.field_error("ground_x.x", "8.5") == Some("camera.invalid_projection")
              and array.len(ui.field_command_ids("vertical", "0")) == 0 and ui.field_error("vertical", "0") == Some("camera.invalid_projection")
              and ui.field_command_ids("projection", "1 0.5 -1 0.5 1") == ["cmd:artdir.set_projection"]
              and ui.field_command_values("projection", "1 0.5 -1 0.5 1") == [1.0, 0.5, -1.0, 0.5, 1.0]).
evidence := concrete.
```

### REQ-UI-753 — Outline width is not editable

- **Statement:** The outline panel has no width field; outlines are one pixel (ADR-0402).
- **Priority:** must

#### AC-UI-753.1 — No field

- **Criterion:** A ui-interaction query of the outline section of the art direction panel returns exactly the colour and policy controls, and no control whose label contains "width"; the policy row's text reads "one pixel, fixed".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("art direction panel outline section")].
do := [query_controls("outline section of art direction panel")].
expect := [controls_of_outline_section == [colour_control(), policy_control()], controls_with_width_in_label == 0, policy_row_text == "one pixel, fixed"].
```

### REQ-UI-754 — Ramps hold palette indices only

- **Statement:** The ramp editor offers palette entries only; no colour can be entered into a ramp.
- **Priority:** must

#### AC-UI-754.1 — Index only

- **Criterion:** Choosing a ramp step opens the palette grid; a ui-interaction query of the ramp editor returns zero RGBA input controls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ramp editor with a ramp")].
do := [choose_ramp_step(), query_ramp_editor_controls()].
expect := [palette_grid_opened == true, rgba_input_controls == 0].
```

### REQ-UI-755 — Golden regenerate keeps hashes on cancel

- **Statement:** A cancelled golden regeneration keeps every previous golden hash; a completed one writes all new hashes in one entry.
- **Priority:** must

#### AC-UI-755.1 — Cancel

- **Criterion:** Cancelling a regeneration of 3 scenes after the first leaves the hashes of all 3 unchanged and the history head unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("3 reference scenes with golden hashes")].
do := [cmd:artdir.golden_regenerate(scenes(3)), cancel_after(1)].
expect := [hashes_unchanged_count == 3, history_head_after == history_head_before].
```

#### AC-UI-755.2 — Completion is one entry

- **Criterion:** A completed regeneration of 3 scenes emits one `cmd:artdir.golden_regenerate` and one undo restores the three previous hashes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("3 reference scenes with golden hashes")].
do := [cmd:artdir.golden_regenerate(scenes(3)), undo()].
expect := [golden_regenerate_commands == 1, hashes_restored_by_one_undo == previous_hashes].
```

### REQ-UI-756 — Metrics come from the report only

- **Statement:** Metric values and pass states are read from `qry:artdir.report`; the workspace computes none. A render with no stored report shows the not-checked state and the Check render action, and no metric value.
- **Priority:** must

#### AC-UI-756.1 — Source

- **Criterion:** For 20 committed commands, each metric row equals the corresponding row of `qry:artdir.report` for the same revision.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(20, committed_art_command(Command))].
do := [apply(Command), read_metric_rows()].
expect := [metric_rows == rows(qry:artdir.report(current_revision))].
```

#### AC-UI-756.2 — Not checked, then checked

- **Criterion:** For a reference scene whose render hash has no stored report (`qry:artdir.report` returns `err:artdir.report_not_found`), the metrics section contains the text "not checked", the action Check render, and zero metric value cells and zero pass or fail marks. Pressing Check render once emits one `cmd:artdir.check_render`; after the `CanonicalRender` job completes the workspace emits a second `cmd:artdir.check_render` with the identical payload; after the `ArtConstraintCheck` job completes the section shows one row per metric of the stored report and no "not checked" text. After any committed art direction command the section shows "not checked" again.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("reference scene with render hash and no stored report, qry:artdir.report returns err:artdir.report_not_found")].
do := [press("Check render"), complete_job("CanonicalRender"), complete_job("ArtConstraintCheck"), commit_art_command()].
expect := [metrics_section_text_contains("not checked") == true, check_render_action_shown == true, metric_value_cells_before_check == 0, pass_or_fail_marks_before_check == 0, check_render_commands_after_first_press == 1, check_render_commands_after_canonical_job == 2, second_check_render_payload == first_check_render_payload, metric_rows_after_constraint_job == stored_report_metric_rows, not_checked_text_after_constraint_job == false, not_checked_text_after_committed_command == true].
```

### REQ-UI-757 — Scope switch is session-only

- **Statement:** Switching scope between Project and Document changes session state only.
- **Priority:** must

#### AC-UI-757.1 — No history

- **Criterion:** 50 scope switches leave the history head unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("art direction workspace"), generated(50, scope_switch(Scope))].
do := [switch_scope(Scope)].
expect := [history_head_after == history_head_before].
```

#### AC-UI-757.2 — Pattern editor scope This document

- **Criterion:** In the pattern editor's scope This document, one committed field edit sends exactly one `cmd:artdir.set_pattern_tune` with the whole `kind`; `Use library pattern` then sends exactly one `cmd:artdir.clear_pattern_tune`, after which the fields show the library values; the library entry read through `qry:material.list` is unchanged after both. This is the criterion AC-UI-873.1 of `panels/pattern-editor.md`, applied in this workspace.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pattern editor with scope This document"), fixture("library pattern")].
do := [edit_committed_field(Field, Value), press("Use library pattern")].
expect := [set_pattern_tune_commands_after_edit == 1, set_pattern_tune_payload_kind == whole_kind, clear_pattern_tune_commands == 1, fields_show_library_values_after_clear == true, qry_material_list_library_entry_after == qry_material_list_library_entry_before].
```

### REQ-UI-758 — Keyboard reach

- **Statement:** Every scalar, ramp and report action is reachable by keyboard.
- **Priority:** must

#### AC-UI-758.1 — Keyboard only

- **Criterion:** A keyboard-only script sets pixels per metre, adds a ramp step and runs golden regeneration with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("art direction workspace")].
do := [keyboard_set_pixels_per_metre(), keyboard_add_ramp_step(), keyboard_run_golden_regeneration()].
expect := [pointer_events == 0, commands_issued == ["cmd:artdir.set_pixels_per_metre", "cmd:artdir.ramp_update", "cmd:artdir.golden_regenerate"]].
```

### REQ-UI-759 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-759.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [open_workspace("art_direction")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

## 14. Errors

The panel boundary code of the pixels-per-metre field and the ART field-range code (`err:artdir.field_out_of_range`, path `pixels_per_metre`, for a value that reaches the command), the REN invalid-projection and projection-degenerate codes, and the ART codes of its commands and metrics are shown inline on the field that raised them (`_interfaces.md` §1). Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Metric rows announce the metric name, its value, its bound and its pass or fail state as text.
- Reference scene pass and fail marks carry text labels, not colour alone.
- Keyboard-only use is complete (REQ-UI-758). Reduced motion removes the golden-regeneration progress animation.

## 16. Test identifiers

### TEST-UI-750 — Layout, keyboard reach and floors

- **Verifies:** AC-UI-750.1, AC-UI-758.1, AC-UI-759.1
- **Method:** ui-interaction

### TEST-UI-751 — Overrides, golden cancel and completion, report source

- **Verifies:** AC-UI-751.1, AC-UI-755.1, AC-UI-755.2, AC-UI-756.1, AC-UI-757.1
- **Method:** integration

### TEST-UI-754 — Not-checked state and Check render

- **Verifies:** AC-UI-756.2
- **Method:** ui-interaction

### TEST-UI-752 — Pixels per metre and projection bounds

- **Verifies:** AC-UI-752.1, AC-UI-752.2
- **Method:** unit

### TEST-UI-753 — Outline and ramp control inventory

- **Verifies:** AC-UI-753.1, AC-UI-754.1
- **Method:** ui-interaction

### TEST-UI-755 — Golden screenshots at three sizes

- **Verifies:** AC-UI-750.2
- **Method:** golden-image

### TEST-UI-756 — Pattern editor scope commands

- **Verifies:** AC-UI-757.2
- **Method:** ui-interaction
