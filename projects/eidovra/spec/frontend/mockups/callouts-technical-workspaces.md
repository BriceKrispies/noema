# Callouts and rectangles of the five technical-workspace mockups (WG-6849)

Owner: UI agent `uia` (WG-6849). The five mockups `pixel-edit.svg`, `animation.svg`, `skeletal-rigging.svg`, `procedural-synthesis.svg` and `three-d.svg` of this folder follow the rules of [index.md](index.md) and the checklist items CL-M-01 to CL-M-06 of [../conformance-WG-6849.md](../conformance-WG-6849.md): 1920×1080, chrome in the thirteen design-system values only (sample artwork excepted), region edges equal to the rectangle tables of the workspace files, callouts 1 to 10 with callout 10 on the status bar. Panel names in the drawings are the titles of the rows of `application-shell/panel-registry.md`. The first line comment of each file lists the differences from the mockup it replaced.

| File | Workspace | Tree |
|---|---|---|
| `pixel-edit.svg` | `ui:ws.pixel_edit` | unchanged |
| `animation.svg` | `ui:ws.animation` | sizes unchanged, five tabs added |
| `skeletal-rigging.svg` | `ui:ws.skeletal_rigging` | sizes unchanged, four tabs added |
| `procedural-synthesis.svg` | `ui:ws.procedural_synthesis` | two fixed sizes changed, tabs added |
| `three-d.svg` | `ui:ws.three_d` | new, as `preset(three_d)` |

## 1. pixel-edit.svg (drawing, kept uncluttered)

Rectangles equal the table of `workspaces/pixel-edit.md` section 2 at all three sizes; the tree is unchanged, the left dock is 320 points and the strip has 24 buttons with Text before Pan (ADR-1646, CL-W-23). Nothing is added to the default arrangement except what an existing control already shows:

- **Tool-options bar** (Pencil): Dither pattern (Bayer 4×4), Auto-advance, Pressure curve. The items appear for the tools that use them and are absent for the others.
- **Layer hierarchy rows** carry badges: mask, clip, effects, clone, smart object, text, vector, adjustment.
- **Palettes group**: tabs Palettes and Brushes (the frozen panel set of REQ-UI-2203); the Palettes tab shows a ramp strip and a compliance line with Analyse palette and Harmonise.
- **Properties**: sections Layer, Effects (reorderable stack with per-effect enable, opacity and mask, Add effect, Presets, Bake effects), Masks and clipping, Source.
- **Viewport strip**: effect preview toggle (FX: live) and the reference image count; the reference board itself is a floating panel opened from the Window menu and absent by default.
- **Status bar**: effect preview state, timelapse recording time, pen pressure availability.

Callouts: 1 Dither and auto-advance items of the tool-options bar. 2 Tool strip, unchanged. 3 Layer rows with badges. 4 Palettes group (ramp strip and compliance line). 5 Viewport effect toggle and reference count. 6 Effects stack. 7 Masks and clipping section. 8 Timeline with auto-advance control. 9 Window menu (reference board, timelapse). 10 Status bar.

## 2. animation.svg

Rectangles equal the table of `workspaces/animation.md` section 2 at all three sizes. Differences:

- **Timeline** has a Frames or Dope sheet switch. The dope sheet shows one time axis with channel lanes (clip, skeleton, bones), a pixel-cel lane (frame-by-frame cels with a correction mark), parameter lanes (opacity, effect parameter), an audio lane with waveform and an event and marker lane; the playhead shows microseconds.
- **Viewport** has overlay toggles (onion skin, bones, motion paths, skin preview) and an editable motion path with key squares and handles.
- **Properties** shows the selected key (time, value, interpolation, easing preset, in and out handles) and the Clip and Audio track sections.
- **Animation states** shows the state graph, the transition blend settings, a parameter slider and a trigger; Open larger view floats the panel.
- **Asset browser** shows the clip library with a Clips filter, loop badges and an inherited variant.

Callouts: 1 Transport and speed. 2 Auto-key, default interpolation and snap. 3 Viewport overlay toggles. 4 Editable motion path. 5 Dope sheet switch and time ruler. 6 Pixel-cel lane beside keyed lanes. 7 Audio waveform lane. 8 Key interpolation fields. 9 State machine transition. 10 Status bar.

## 3. skeletal-rigging.svg

Rectangles equal the table of `workspaces/skeletal-rigging.md` section 2 at all three sizes. Differences:

- Mode selector: Rest edit, Pose test, Mesh edit, Weight paint; Retarget joins the tool-options bar.
- Lower left group tabs: IK targets, Joint constraints, Bone constraints (`ui:panel.anim_constraints`).
- Lower right group tabs: Skin weights, Weight painting (`ui:panel.anim_weight_paint`, shown), Sprite mesh, Slots and skin sets.
- Viewport: mesh wireframe, weight overlay and brush ring, IK chain with pole target, equipment socket.
- Log: validation and retarget messages with select links.

Callouts: 1 Mode selector. 2 Tool strip (weight brush, mesh vertex). 3 Skeleton tree with sockets. 4 Bone constraint stack. 5 Weight overlay and brush. 6 IK chain and pole target. 7 Viewport overlay toggles. 8 Weight brush settings. 9 Bone list with locks. 10 Status bar.

## 4. procedural-synthesis.svg (changed tree)

`preset(procedural_synthesis)`, in the notation of `workspaces/shared-rules.md`:

```
H[a=300, b=*](
  Tabs(0)[ui:panel.project_explorer, ui:panel.asset_browser],
  H[a=*, b=340](
    V[a=*, b=300]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.generator_graph, ui:panel.generator_source, ui:panel.gen_shader_editor] ),
    V[a=520, b=*]( Tabs(0)[ui:panel.generation_params, ui:panel.properties, ui:panel.gen_bake],
                   Tabs(0)[ui:panel.gen_graph_inspector, ui:panel.performance, ui:panel.jobs, ui:panel.log] ) ) )
```

The node library is a drawer of the graph panel (the Library button). Two sizes change from the shipped preset: the generator group is 300 high (was 260) and the first right group is 520 high (was 600). Rectangles (x, y, width, height):

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Left group | 48, 56, 300, 1000 | 48, 56, 300, 688 | 48, 56, 200, 560 |
| DOC group | 353, 56, 1222, 695 | 353, 56, 668, 383 | 253, 56, 542, 435 |
| Viewport | 353, 80, 1222, 671 | 353, 80, 668, 359 | 253, 80, 542, 411 |
| Generator graph, source and shader | 353, 756, 1222, 300 | 353, 444, 668, 300 | 253, 496, 542, 120 |
| Parameters, properties, bake | 1580, 56, 340, 520 | 1026, 56, 340, 520 | 800, 56, 200, 560 |
| Inspector and debugger, performance, jobs, log | 1580, 581, 340, 475 | 1026, 581, 340, 163 | rail: 1000, 56, 24, 560 |

Arithmetic: 1920×1080 centre width `1862 − 300 − 340 = 1222`; DOC height `995 − 300 = 695`; right groups 520 and `995 − 520 = 475`. 1366×768 centre width `1308 − 640 = 668`; DOC height `683 − 300 = 383` and the viewport 359 is above the 320 floor, so no step applies; the right first group is `clamp(520, 120, 563) = 520` and the second is `683 − 520 = 163`. 1024×640 equals the shipped arrangement of `workspaces/procedural-synthesis.md` section 2.

Differences in content: the graph shows live node previews, an exposed-parameter pin, a probe on a wire and a node group frame; the tool-options bar adds Time, Loop: seamless and Live preview; the viewport has a frame scrubber over the output; Generation parameters shows the exposed parameters, Variations and the Conflicts with manual edits section; the Graph inspector and debugger lists intermediate outputs per node with cost and cache state, Step, Run to node and a breakpoint.

Callouts: 1 Evaluate and cancel. 2 Seed and output selector. 3 Time, loop and live preview. 4 Project explorer (the node library drawer opens over the graph). 5 Live preview of the output. 6 Graph canvas (previews, probe, group). 7 Graph inspector and debugger. 8 Exposed parameters. 9 Conflicts with manual edits. 10 Status bar.

## 5. three-d.svg (new workspace)

`preset(three_d)`:

```
H[a=300, b=*](
  V[a=460, b=*]( Tabs(0)[ui:panel.scene_hierarchy, ui:panel.asset_browser, ui:panel.gen_model_import], Tabs(0)[ui:panel.materials, ui:panel.gen_modifiers] ),
  H[b=340, a=*](
    V[b=300, a=*]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.gen_directional_sprites, ui:panel.timeline, ui:panel.log] ),
    V[a=480, b=*]( Tabs(0)[ui:panel.properties, ui:panel.transform, ui:panel.gen_camera_presets], Tabs(0)[ui:panel.render_bindings, ui:panel.lights, ui:panel.preview] ) ) )
```

The Document viewport shows two viewports side by side (Layout: 2-up): the 3D view and the pixel preview at the configured pixel resolution, integer-scaled for display. Rectangles:

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Hierarchy and assets | 48, 56, 300, 460 | 48, 56, 300, 460 | 72, 56, 200, 560 |
| Materials and modifiers | 48, 521, 300, 535 | 48, 521, 300, 223 | rail: 48, 56, 24, 560 |
| DOC group | 353, 56, 1222, 695 | 353, 56, 668, 383 | 277, 56, 518, 435 |
| Viewport | 353, 80, 1222, 671 | 353, 80, 668, 359 | 277, 80, 518, 411 |
| Directional sprites, timeline, log | 353, 756, 1222, 300 | 353, 444, 668, 300 | 277, 496, 518, 120 |
| Properties, transform, camera presets | 1580, 56, 340, 480 | 1026, 56, 340, 480 | 800, 56, 200, 560 |
| Render bindings, lights, preview | 1580, 541, 340, 515 | 1026, 541, 340, 203 | rail: 1000, 56, 24, 560 |

Arithmetic: 1920×1080 centre width `1862 − 300 − 340 = 1222`; DOC height `995 − 300 = 695`; left groups 460 and `995 − 460 = 535`; right groups 480 and `995 − 480 = 515`. 1366×768 centre width `1308 − 640 = 668`; DOC height `683 − 300 = 383` and viewport 359 (above the floor); left first group `clamp(460, 120, 563) = 460`, second `683 − 460 = 223`; right first group 480, second `683 − 480 = 203`. 1024×640: both docks hold two groups, so `RL = RR = 24`; centre width `976 − 24 − 200 − 5 − 5 − 200 − 24 = 518`; DOC height `560 − 120 − 5 = 435`; splitters x 272 to 277, x 795 to 800, y 491 to 496.

Callouts: 1 Pixel preview toggle and bake. 2 Tool strip (select, transform gizmos, camera, measure). 3 Scene hierarchy with source link and version. 4 Material channel list. 5 Viewport layout and view presets (Iso 2:1). 6 Directional sprites set presets (4, 8, custom). 7 Direction cells with the selected direction. 8 Camera properties and presets. 9 Render bindings settings (resolution, palette lock, shading bands, dither, outline, bake target). 10 Status bar.
