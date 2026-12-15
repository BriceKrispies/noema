# ui:ws.three_d — 3D-assisted pixel art workspace

Area `UI`. Index: [index.md](index.md). Identifier ranges REQ-UI-970..973 and REQ-UI-1412. Slice WG-6849 (gen, then the UI agents). Shared rules: [shared-rules.md](shared-rules.md). The tree is `preset(three_d)` in `application-shell/workspaces-presets.md` section 2.0b (single source, ADR-1509); the panel rows are in `application-shell/panel-registry.md`. Mockup: [../mockups/three-d.svg](../mockups/three-d.svg). The menu is the **3D** menu between Geometry and Rig (`application-shell/menus-sprite-generate-geometry-rig.md`).

## 1. Purpose

Import or build 3D models, pose and animate them, choose camera and pixel settings, render palette-constrained pixel art, generate four-, eight- or arbitrary-direction sprite sets, trace over 3D reference renders, correct the pixels by hand and regenerate without losing the corrections.

## 2. Default panel arrangement

The default tree is `preset(three_d)`; this document does not restate it. Its groups in tree order are: the left upper group `ui:panel.scene_hierarchy`, `ui:panel.asset_browser`, `ui:panel.gen_model_import` (`H[a=300, b=*]`, `V[a=460, b=*]`); the left lower group `ui:panel.materials`, `ui:panel.gen_modifiers`; the centre column `V[b=300, a=*]` holding the Document group (DOC, `ui:panel.viewport`, whose view control `ui:control.viewport.three_d_view` switches Free, Pixel and Split) above the group `ui:panel.gen_directional_sprites`, `ui:panel.timeline`, `ui:panel.log`; and the right dock `H[b=340, a=*]`, `V[a=480, b=*]`, holding the group `ui:panel.properties`, `ui:panel.transform`, `ui:panel.gen_camera_presets` above the group `ui:panel.render_bindings`, `ui:panel.lights`, `ui:panel.preview`. Primary panel: `ui:panel.viewport`. The dope sheet and the animation curves of a posed model are reached through the timeline tab (`ui:control.timeline.dopesheet_view`) and `ui:panel.animation_curves` from Window > Panels; skeleton, weight and constraint panels belong to `ui:ws.skeletal_rigging` and are not repeated here.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(three_d)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Scene, assets, model import | 40, 56, 300, 460 | 40, 56, 300, 460 | 64, 56, 200, 560 |
| Materials and modifiers | 40, 521, 300, 535 | 40, 521, 300, 223 | rail: 40, 56, 24, 560 |
| DOC group | 345, 56, 1230, 695 | 345, 56, 676, 383 | 269, 56, 526, 435 |
| Viewport | 345, 80, 1230, 671 | 345, 80, 676, 359 | 269, 80, 526, 411 |
| Directional sprites, timeline, log | 345, 756, 1230, 300 | 345, 444, 676, 300 | 269, 496, 526, 120 |
| Properties, transform, camera presets | 1580, 56, 340, 480 | 1026, 56, 340, 480 | 800, 56, 200, 560 |
| Render bindings, lights, preview | 1580, 541, 340, 515 | 1026, 541, 340, 203 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 300 − 340 = 1230`; DOC height `995 − 300 = 695`, so the viewport is 671 high; left groups 460 and `995 − 460 = 535`; right groups 480 and `995 − 480 = 515`. Splitter rows: y 516 to 521 on the left, y 536 to 541 on the right, y 751 to 756 in the centre.
- 1366×768: no collapse step. Centre width `1316 − 640 = 676`; DOC height `683 − 300 = 383`, so the viewport is 359 high, above the 320-point floor; left groups 460 and `683 − 460 = 223`; right groups 480 and `683 − 480 = 203`. No clamp applies (`clamp(480, 120, 563) = 480`, `docking.md` section 5.2).
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `984 − 24 − 200 − 5 − 5 − 200 − 24 = 526`; DOC height `560 − 120 − 5 = 435`. Splitters: x 264 to 269, x 795 to 800, y 491 to 496. The viewport is 526 × 411, above the floor. The rails open their group as an overlay.

### Panels used

| Panel | Role here | Defined in |
|---|---|---|
| see `ui:control.viewport.three_d_view` | Free, pixel and split views, gizmo | `panels/gen-viewport-3d.md` |
| see `ui:panel.gen_model_import`, `ui:panel.gen_modifiers` | Import, modifiers | `panels/gen-model-import.md`, `panels/gen-modifiers.md` |
| see `ui:panel.gen_camera_presets`, `ui:panel.gen_directional_sprites` | Cameras (orthographic, isometric, perspective), directional sets | `panels/gen-camera-presets.md`, `panels/gen-directional-sprites.md` |
| Existing panels | Scene hierarchy, timeline, render bindings, materials, lights, preview, properties, transform | `panels/` |

## 3. Toolbar and menu contents

| Control | Sends or reads | Enabled when |
|---|---|---|
| Import model | `local:OpenPanel(gen_model_import)` | document open |
| Add primitive (box, sphere, cylinder, cone, plane) | `cmd:node.create` then `cmd:geometry.shape_set` | asset open |
| Camera preset selector | `cmd:camera.preset_apply` | a binding camera is active |
| Render now | `cmd:render.canonical` | binding active |
| Render all directions | `cmd:render.directional_render` | a set is selected |
| Show as reference | `cmd:render.reference_create` | sprite open |
| Bake to pixels | `cmd:render.detach_range` | binding with renders |
| Play, seek | `cmd:anim.play`, `cmd:anim.pause`, `cmd:anim.seek` | a clip is bound |

Menu rows: Geometry menu (Import model, Add primitive, Modifiers), Scene menu (Cameras, Directional sprites), Animation menu (existing).

## 4. Task-specific tools

- Gizmo Move, Rotate, Scale (W, E, R) as `shared-rules.md`.
- Pose and skeleton edits use the rigging commands of `ui:ws.skeletal_rigging` (`cmd:anim.key_pose`, IK targets); this workspace shows them but defines none.
- Pixel correction: the sprite tab of the document group uses the pixel editor-parity tools on the derived layer; each stroke is a tier-4 overlay (`editor/non-destructive/overrides-commands.md`).
- Reference: Show as reference adds a `RenderReference`; Trace by painting on a normal layer.

## 5. Components

```
Gen3dWorkspace
|- ToolOptionsBar: ImportButton, PrimitiveMenu, CameraPresetSelect, RenderButton, RenderAllButton, ReferenceButton, BakeButton, PlayControls
|- DockArea
|  |- SceneHierarchy / AssetBrowser / ModelImport
|  |- Viewport3d (free | pixel | split) / SpriteViewport
|  |  |- DirectionalSprites / Timeline / Log
|  |- Properties / Transform / CameraPresets
|  |- RenderBindings / Lights / Preview
|  |- ModelImport (tab of the scene group) / Modifiers / Materials
|- StatusBar
```

## 6. Interaction states of the main task

`Idle` -> (input committed) `Dirty` -> (Evaluate, Render or the auto timer) `Queued` (an `Effect::Job` exists) -> `Running` (progress from the job query) -> `Done` (result applied only when its input hash equals the current input hash) or `Failed` (code shown, previous result kept) or `Cancelled` (`cmd:job.cancel`). A commit while `Running` makes the state `Dirty` again without cancelling the running job (`shared-rules.md` job policy). Import adds `Importing`; render adds per-binding states. A canonical render superseded by a newer request is discarded when it arrives.

## 7. Event to command mapping

| Event | Command or query | Undo |
|---|---|---|
| Import | `cmd:model.import`, `cmd:model.reimport` | one entry on commit (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Move, rotate, scale object | `cmd:node.set_transform` on release | one entry |
| Reparent | `cmd:node.reparent` | one entry |
| Modifier edit | `cmd:model.modifier_add`, `_update`, `_remove`, `_reorder` | one entry each |
| Material edit | `cmd:material.update`, `cmd:material.assign` | one entry |
| Camera preset apply, camera edit, pan | `cmd:camera.preset_apply`, `cmd:camera.set`, `cmd:camera.pan` | one entry |
| Create or update directional set | `cmd:render.directional_create`, `cmd:render.directional_update` | one entry |
| Render | `cmd:render.canonical`, `cmd:render.directional_render` | none (derived) |
| Reference | `cmd:render.reference_create`, `_update`, `_delete` | one entry |
| Bake | `cmd:render.detach_range` | one entry |
| Pixel correction | tier-4 overlay commands of the pixel editor | one entry per stroke |

## 8. Focus and keyboard

- Opening the workspace focuses the 3D viewport.
- W, E, R select the gizmo mode; F frames the selection; Ctrl+R renders (keymap context `Workspace:three_d`; the chords shadow no drawing key, REQ-UI-2207).
- Tab order follows the tree order of section 2; the viewport is first.

## 9. Responsive behaviour

- `W` compact (1024 to 1279): steps 1, 2 and 4 of `index.md` section 10. Both side docks are 200 wide; the lower group of each dock becomes a 24-point rail.
- `H` minimal (640 to 719): step 3; the bottom group is 120 high.
- 1366 x 768: no collapse step; the viewport is 359 high; rectangles in section 2.

## 10. Accessibility

- The 3D viewport exposes the object list through `ui:panel.scene_hierarchy`; every gizmo operation has a numeric field alternative in `ui:panel.transform`.
- Render completion is announced per binding.
- All general rules of `shared-rules.md` (names and roles, focus ring, contrast, reduced motion, pointer targets) apply unchanged.

## 11. Native and browser

The free view uses the GPU renderer; the pixel view shows the canonical CPU render (a GPU preview of it is marked approximate). Model files come from the platform picker (no paths). Perspective renders are allowed (owner decision 2026-12-12): the camera selector of `ui:panel.gen_camera_presets` and the camera fields of the 3D viewport offer the Perspective projection family (`ProjectionFamily::Perspective`), and the pixel view shows the canonical render of whichever family the binding camera has. The free view's perspective toggle remains session state and never changes a binding.

## 12. End-to-end walkthrough

1. Import `knight.glb` (`cmd:model.import`). 2. Add a mirror modifier (`cmd:model.modifier_add`). 3. Choose the camera preset `isometric-slope-2-1` (`cmd:camera.preset_apply`) at 128 x 128. 4. Create an eight-direction set with `W <- E` style mirrors (`cmd:render.directional_create`). 5. Render all directions (`cmd:render.directional_render`). 6. Paint a correction on the SE frame 2 (tier-4 overlay). 7. Change the sword colour in the material (`cmd:material.update`) and render again: the correction is kept or becomes a conflict, never lost. 8. Export the sheet through the export panel.

### REQ-UI-970 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with `preset(three_d)` and the rectangles of section 2 at 1920×1080, 1366×768 and 1024×640; the viewport keeps at least 480×320.
- **Priority:** must

#### AC-UI-970.1 — Rectangles

- **Criterion:** Each region's rectangle equals the table of section 2 with tolerance 0 points on every edge at all three sizes, and the viewport is at least 480×320 at each size.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("three_d")].
do := [open_workspace("ws.three_d")].
expect := [region_rect("doc_group", 1920, 1080) == rect(345, 56, 1230, 695), region_rect("doc_group", 1366, 768) == rect(345, 56, 676, 383), region_rect("doc_group", 1024, 640) == rect(269, 56, 526, 435), region_rect("viewport", 1920, 1080) == rect(345, 80, 1230, 671), region_rect("viewport", 1366, 768) == rect(345, 80, 676, 359), region_rect("viewport", 1024, 640) == rect(269, 80, 526, 411), region_rect("directional_sprites_group", 1920, 1080) == rect(345, 756, 1230, 300), region_rect("directional_sprites_group", 1366, 768) == rect(345, 444, 676, 300), region_rect("directional_sprites_group", 1024, 640) == rect(269, 496, 526, 120), region_rect("camera_group", 1920, 1080) == rect(1580, 56, 340, 480), region_rect("camera_group", 1366, 768) == rect(1026, 56, 340, 480), region_rect("camera_group", 1024, 640) == rect(800, 56, 200, 560), region_rect("render_group", 1920, 1080) == rect(1580, 541, 340, 515), region_rect("render_group", 1366, 768) == rect(1026, 541, 340, 203), region_rect("scene_group", 1920, 1080) == rect(40, 56, 300, 460), region_rect("materials_group", 1920, 1080) == rect(40, 521, 300, 535), region_rect("materials_group", 1366, 768) == rect(40, 521, 300, 223), region_rect("materials_group", 1024, 640) == rect(40, 56, 24, 560)].
```

### REQ-UI-971 — Perspective is a camera choice, not a view mode

- **Statement:** Choosing Perspective in the camera selector sends one `cmd:camera.set` carrying the perspective projection family and its field of view, near and far values; the free view's perspective toggle sends nothing.
- **Priority:** must

#### AC-UI-971.1 — One command and no command

- **Criterion:** Choosing Perspective and committing a field of view sends exactly 1 envelope of `cmd:camera.set` and adds 1 history entry; 20 toggles of the free view's perspective switch send 0 envelopes and leave the render request hash unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("three_d workspace with an orthographic binding camera")].
do := [choose_projection("Perspective"), commit_field_of_view(45), toggle_free_view_perspective_times(20)].
expect := [envelopes_of("cmd:camera.set") == 1, history_entries_added == 1, render_request_hash_after_toggles == render_request_hash_after_commit].
```

### REQ-UI-972 — Import and render are jobs and never block the workspace

- **Statement:** Model import, canonical render and directional render run as jobs; while one runs the viewport keeps the last applied result, every other control stays enabled, and the status bar names the job state; the job policy of `shared-rules.md` governs supersession.
- **Priority:** must

#### AC-UI-972.1 — Controls during a render

- **Criterion:** With a directional render in state `Running`, orbit, display zoom, selection and 6 of 6 panel-tab switches respond, and the pixel view equals the previous canonical render until the result arrives.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("three_d workspace"), job_state("Running")].
do := [orbit(10), zoom_display(2), select_object("sword"), switch_each_panel_tab(6)].
expect := [responded == true, pixel_view_pixels == previous_canonical_render_pixels].
```

### REQ-UI-1412 — The 3D workspace changes the document only through commands

- **Statement:** Orbit, display zoom, perspective view, overlays and shading views are session state; every other action is a command of section 7; the pixel view equals the canonical render of the binding.
- **Priority:** must

#### AC-UI-1412.1 — Knight walkthrough

- **Criterion:** Running the walkthrough of section 12 sends only commands of section 7, the render request hash is unchanged by 6 display zoom changes and 10 orbits, and the SE correction is present after the second render.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project-with-knight-glb")].
do := [run_knight_walkthrough()].
expect := [envelope_names_subset_of_section_7 == true, request_hash_equal_after_zoom_orbit == true, se_correction_present_or_conflict == true].
```

### TEST-UI-970 — Layout of the 3D workspace
- **Verifies:** AC-UI-970.1
- **Method:** ui-interaction

### TEST-UI-971 — Perspective camera choice
- **Verifies:** AC-UI-971.1
- **Method:** ui-interaction

### TEST-UI-972 — Jobs do not block
- **Verifies:** AC-UI-972.1
- **Method:** ui-interaction

### TEST-UI-1412 — 3D-assisted pixel art workspace
- **Verifies:** AC-UI-1412.1
- **Method:** ui-interaction

