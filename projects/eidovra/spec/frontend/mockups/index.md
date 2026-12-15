# Workspace mockups (UI-WS)

Area `UI`. Index: [../workspaces/index.md](../workspaces/index.md). Interfaces: [../workspaces/_interfaces.md](../workspaces/_interfaces.md).

Each of the <!--n:defs:ui:ws.!ui:ws.user-->fifteen workspaces has one hand-written SVG at 1920×1080 in this folder. The file name is the workspace id with the `ui:ws.` prefix removed and underscores replaced by hyphens (for example `pixel-edit.svg` for `ui:ws.pixel_edit`). The SVG is the reference picture for the arrangement in its workspace document. Numbered callouts (amber circles, numbered 1 to 10) mark the regions and behaviours the workspace document defines. Each callout names the subject it marks; the workspace document owns the rule behind it.

The mockups are drawn to the 1920×1080 reference size only. The 1366×768 and 1024×640 arrangements are specified in each workspace document as tables and are not drawn.

## 1a. What the drawings fix and what the tables fix

The default dock tree of each workspace is `preset(id)` in `../application-shell/workspaces-presets.md` section 2.0b. The drawings are made from the pixel rectangles of every region at 1920×1080, which are the tables of section 2 of each workspace document, derived from the reference metric set of `../application-shell/types.md` section 9.1a: menu bar 24 points (`REF_MENU_BAR_H`, y 0 to 24), tool-options bar 32 points (`REF_CONTEXT_BAR_H`, y 24 to 56), status bar 24 points (`REF_STATUS_BAR_H`, y 1056 to 1080), tool strip 40 points wide (`TOOL_STRIP_W`), and the work area 1880×1000 starting at y 56. Every region edge in a drawing equals the rectangle of the same region in the table: each dock group is a rectangle of the table with its 24-point tab strip (`REF_TAB_STRIP_H`) at its top, and the Document group (DOC) is the rectangle named DOC group with its strip, whose body is the viewport. The tab labels of each group are the registry titles of the panels of that group of `preset(id)`, in tree order, with the first tab of each group active unless the callout text of section 3 says that a drawing shows another tab of the group. A panel that no preset places is not drawn. The 1366×768 and 1024×640 arrangements are tables only and are not drawn. The golden images of the workspace documents (TEST-UI-651) are the pixel oracle at each size; the SVG is the design reference for the contents of each region.

## 1. Palette

Chrome in every SVG uses the dark theme tokens of the design system (`../design-system/color.md` section 2.1). Each role maps to the token with the same meaning; the value is the token's value.

| Role | Value | Design-system token |
|---|---|---|
| Application background | `#1B1D21` | `app_background` |
| Panel background, menu bar | `#22252A` | `panel` |
| Tool-options bar, title bar | `#2A2E35` | `raised` |
| Tab strip | `#16181C` | `sunken` (`chrome.md` section 5) |
| Control fill (tool buttons, option fields) | `#2F343C` | `control_fill` (`ThemeColors::control_fill`, `frontend/design-system/color.md` section 2.1; light `#E2E6EC`) |
| Border and divider | `#3A404A` | `divider` |
| Control border | `#7A8190` | `control_border` |
| Sunken chrome (tool strip, viewport backdrop, callout numerals) | `#16181C` | `sunken` |
| Primary text | `#E6E8EB` | `text_primary` |
| Secondary text | `#A3A9B3` | `text_secondary` |
| Accent (active tab top bar, focus) | `#3D8BD9` | `accent` |
| Selection fill | `#1F4470` | `selection_bg` |
| Warning | `#E0A23B` | `warning` |
| Error | `#F2766B` | `error` |

The canvas checker tokens `viewport_checker_a` (`#2E3238`) and `viewport_checker_b` (`#383D45`) are not drawn: the mockups show no transparency checker.

Fills of artwork are sample content and are not chrome. They are excluded from REQ-UI-781: pixels, meshes, paint and colour swatches, palette entries, the axis markers of the viewport gizmo, and the sample colours of the material and palette panels.

## 2. Callout conventions

- Callout 1 is always the menu bar entry or the tool-options item for the workspace's primary command.
- Callout 10 is always the status bar of the workspace. Its circle is placed on the status bar at the bottom edge.
- Panel names in the mockup are the `ui:panel.*` display titles; the tab strip shows the active tab as the body's surface with the accent bar on its top.
- Sample values (coordinates, counts, file names) are illustrative and need not match any fixture.

## 3. Callouts per mockup

### 3.1 pixel-edit.svg (`ui:ws.pixel_edit`)

1. Menu bar and Edit actions. 2. Tool strip (24 buttons, active tool highlighted). 3. Tool options bar (brush size, symmetry, pixel-perfect). 4. Brushes tab in the palettes group. 5. Layer hierarchy tab in the left group. 6. Viewport tab with zoom readout. 7. Timeline tab. 8. Properties tab with the layer panel. 9. Menu bar Window entry (workspace switcher). 10. Status bar with pointer position and frame.

### 3.2 procedural-synthesis.svg (`ui:ws.procedural_synthesis`)

1. Evaluate, regenerate and cancel buttons. 2. Project explorer tree. 3. Viewport of the generated output. 4. Generator graph tab (node graph of the generator). 5. Generator source tab (generator source text). 6. Generation parameters tab. 7. Performance profiling tab (`ui:panel.performance`) with evaluation progress and cost. 8. `err:generator.syntax` line (the Log tab, `ui:panel.log`, is the second tab of the lower right group, after Performance profiling). 9. Bake instance action in the tool options bar. 10. Status bar with job state and fuel against the resource limits.

### 3.3 asset-variations.svg (`ui:ws.asset_variations`)

1. Set selector and member count. 2. Asset browser. 3. Viewport showing the active member. 4. Variations tab with the contact sheet. 5. Variation set tab. 6. Parameter ranges. 7. Log (`ui:panel.log`). 8. Regenerate and materialize actions. 9. Contact sheet cell for the active member (highlighted). 10. Status bar with member counts.

### 3.4 geometry-editing.svg (`ui:ws.geometry_editing`)

1. Selection mode. 2. Hierarchy tree. 3. Gizmo mode and snap settings. 4. Wireframe mesh with the selected vertices. 5. Translate gizmo. 6. Log tab (`ui:panel.log`) with mesh warning. 7. Transform tab. 8. Geometry tab with counts. 9. Surface section of `ui:panel.geometry` with corner UV fields. 10. Status bar with selection counts.

### 3.5 skeletal-rigging.svg (`ui:ws.skeletal_rigging`)

1. Rig mode and validation. 2. Skeleton tab. 3. IK targets tab. 4. Chain and pole target in the viewport. 5. Bone and joint in the viewport. 6. IK target clamp warning. 7. Joint limits and transform properties. 8. Skin weights with the influence bars. 9. Left column (the skeleton group above the IK targets group, 560 points high for the first group at 1920×1080 and at 1366×768, workspace document section 2). 10. Status bar with rig counts.

### 3.6 animation.svg (`ui:ws.animation`)

1. Transport controls. 2. Speed and loop settings. 3. Onion skin readout in the viewport. 4. Timeline keys. 5. Playhead time in microseconds. 6. Curves tab. 7. Properties tab (key time, value, tangent). 8. Layers tab (layer weight). 9. Animation states tab. 10. Status bar with clip and playhead.

### 3.7 physics-experimentation.svg (`ui:ws.physics_experimentation`)

1. Simulation transport (Init, Play, Pause, Step, Stop, Reset). 2. Physics bodies tab. 3. Force fields tab. 4. Contact marker and force readout. 5. Parameters (step rate, substeps, friction). 6. Sim timeline with checkpoint and event markers. 7. Log (`ui:panel.log`) readout. 8. Simulation controls tab (step count, bake). 9. Replay and recording state. 10. Status bar with simulation time and staleness.

### 3.8 material-palette.svg (`ui:ws.material_palette`)

1. Palette selector and count (43 entries of 256). 2. Palette grid (index order). 3. Palette usage tab. 4. Selected index readout. 5. Materials tab. 6. Viewport preview of the material. 7. Pattern editor. 8. Palette remap table (index-moving commands show it first). 9. Properties of the selected entry. 10. Status bar with contrast pair count.

### 3.9 scene-composition.svg (`ui:ws.scene_composition`)

1. Snap and grid settings. 2. Scene hierarchy with derived scatter entries. 3. Asset browser with biomes. 4. Ghost placement of the object being placed. 5. Transform tab. 6. Scatter rules tab (derived members shown as counts). 7. Lights tab, which shows the key light of the art direction (ADR-0417). 8. Performance profiling tab (LOD and tiles readout). 9. Overrides count. 10. Status bar with object and member counts.

### 3.10 art-direction.svg (`ui:ws.art_direction`)

1. Document selector and override state. 2. Pixels per metre setting. 3. Regenerate golden action. 4. Colour ramps tab (index-only editing). 5. Base preview. 6. Override preview (full copy). 7. Reference scenes and art metrics group with the stale golden warning. 8. Properties tab. 9. Outline policy row (read-only text: one pixel, fixed). 10. Status bar with document name and override state.

### 3.11 export-compilation.svg (`ui:ws.export_compilation`)

1. Profile selector. 2. Targets section of the export settings panel (`ui:panel.export_settings`). 3. Destination action. 4. Sources section with unaccepted state. 5. Preview of the compiled output. 6. Jobs tab (`ui:panel.jobs`) with compile progress and staging path. 7. Conflict message with the active policy. 8. Destination row of the Settings section. 9. If-exists policy row. 10. Status bar with job and policy state.

### 3.12 mcp-activity.svg (`ui:ws.mcp_activity`)

1. Agent filter and browser pairing state in the tool-options bar. 2. Filter bar (session, tool prefix, outcome, dry run) and the redaction notice (secret fields shown as `***`; there is no reveal control). 3. MCP operations tab (audit log), drawn active; the preset opens the group on its Agent sessions tab. 4. Operations table with outcomes. 5. Refused row (`err:branch.not_fast_forward`). 6. Failed row (`err:export.destination_exists`). 7. Agent changes tab with the expected head. 8. Promote control (disabled unless the head equals the expected head and is an ancestor). 9. Properties tab showing a redacted argument summary, drawn active; the preset opens the group on its Revision history tab. 10. Status bar with connection state and row counts.

## 4. Requirements

### REQ-UI-780 — Each workspace has a 1920×1080 mockup with callouts

- **Statement:** Every workspace document `ui:ws.<name>` has exactly one SVG in this folder at 1920×1080 that illustrates its default arrangement (the groups of `preset(id)` with their contents; region edges equal the workspace document's rectangles, section 1a) and carries the numbered callouts of section 3 for that workspace.
- **Priority:** must

#### AC-UI-780.1 — One file per workspace

- **Criterion:** This folder contains twelve files (the fifteen workspaces of REQ-UI-780 gain `x-` drawings that phase B of the UI agents merge into their mockups) named as section 3 headings, each with the `width="1920" height="1080"` attributes on its root `svg` element.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [list_files(mockups_folder), check_root_svg_attributes(width("1920"), height("1080")), compare_names_with_section_3_headings()].
expect := [svg_files_in_folder == 12, files_named_as_section_3_headings == 12, root_width == 1920, root_height == 1080].
```

#### AC-UI-780.2 — Callouts present

- **Criterion:** Each SVG contains the callout numbers 1 to 10, each as a circle with the text of its number; callout 10 sits on the status bar; and each callout number in section 3 for that file has the same subject as the workspace document's section that describes it.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [inspect_each_svg(callouts_numbered_1_to_10()), inspect_callout_circles_with_text(), inspect_callout_10_position(status_bar), compare_callout_subjects_with_workspace_sections()].
expect := [callout_numbers_present == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10], callout_10_on_status_bar == true, callout_subjects_match_workspace_sections == true].
```

### REQ-UI-781 — Mockup chrome colours equal design-system tokens

- **Statement:** Every fill and stroke used for application chrome in a mockup is one of the token values of section 1, and each value equals the design-system token of the same role.
- **Priority:** must

#### AC-UI-781.1 — Palette closed set

- **Criterion:** The set of distinct `fill` and `stroke` values in chrome elements (excluding the artwork of section 1) is a subset of the thirteen values of section 1.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [collect_fill_and_stroke_values(chrome_elements, excluding(artwork_of_section_1)), compare_with_section_1_values()].
expect := [section_1_value_count == 13, chrome_values_outside_section_1 == 0].
```

#### AC-UI-781.2 — Token equality

- **Criterion:** Each value of section 1 equals the value of the design-system token named in its row in `../design-system/color.md` section 2.1; a mismatch fails the test.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [compare_each_section_1_value_with_token(color_md_section_2_1)].
expect := [mismatched_values == 0].
```

## 5. Tests

### TEST-UI-780 — Mockup files, size and callouts

- **Verifies:** AC-UI-780.1, AC-UI-780.2
- **Method:** inspection

### TEST-UI-781 — Mockup colours against design-system tokens

- **Verifies:** AC-UI-781.1, AC-UI-781.2
- **Method:** inspection
