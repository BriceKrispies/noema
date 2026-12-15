# Procedural images, materials and effects: extension of `ui:ws.procedural_synthesis`

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-1411. Slice WG-6849 gen. Shared rules: [shared-rules.md](shared-rules.md). This file extends [procedural-synthesis.md](procedural-synthesis.md) (one workspace, ADR-1509: the earlier `gen_procedural` workspace is merged into `ui:ws.procedural_synthesis`). The tree is `preset(procedural_synthesis)`; the image-domain panels (`ui:panel.gen_graph_inspector`, `ui:panel.gen_shader_editor`, `ui:panel.gen_bake`) are tabs of its groups and the node editor is `ui:panel.generator_graph`. Rectangles and the arrangement of section 2 are re-derived with the UI agents' changed tree (generator group 300, first right group 520) in phase B.

## 1. Purpose

Build image, texture, material, particle, fluid, terrain, vegetation and effect graphs visually in the one Eidos graph model; see live previews and intermediate results; expose parameters; loop and animate them; bake the output into layers, frames, tiles or new sprites and keep manual corrections across regeneration.

## 2. Default panel arrangement

The tree and the rectangles are those of `preset(procedural_synthesis)` and [procedural-synthesis.md](procedural-synthesis.md) section 2 (one arrangement per workspace; this file defines none). In that tree the image-domain panels sit as follows: `ui:panel.gen_shader_editor` is the third tab of the generator group; `ui:panel.gen_bake` is the third tab of the first right group; `ui:panel.gen_graph_inspector` is the first tab of the lower right group, beside `ui:panel.performance`, `ui:panel.jobs` and `ui:panel.log`. Primary panel: `ui:panel.generator_graph`.

### Panels used

| Panel | Role here | Defined in |
|---|---|---|
| see `ui:panel.generator_graph` | Node canvas | `panels/gen-graph-editor.md` |
| see `ui:panel.gen_graph_inspector` | Node, parameters, output, environment, probes | `panels/gen-graph-inspector.md` |
| see `ui:panel.gen_shader_editor` | Shader node bodies | `panels/gen-shader-editor.md` |
| see `ui:panel.gen_bake` | Bake and links | `panels/gen-bake.md` |
| see `ui:panel.generation_params`, `ui:panel.generator_source`, `ui:panel.jobs`, `ui:panel.log` | Existing | `panels/` |

## 3. Toolbar and menu contents

| Control | Sends or reads | Enabled when |
|---|---|---|
| Evaluate (F5) | `cmd:generator.evaluate` | an instance is selected and not running |
| Cancel (Shift+F5) | `cmd:job.cancel` | a job is running |
| Seed field and dice | `cmd:generator.instance_set_seed` | instance selected |
| Frame field and Play | `local:preview_frame` (session), each released frame is `qry:generator.probe` of the output | output has a loop or animated parameter |
| Output selector | `local:output_select` | generator has several outputs |
| Bake | `local:OpenPanel(gen_bake)` | raster output |
| Library | `qry:generator.library_search` | always |
| New from preset | `cmd:generator.instance_create` of a `vfx.*` library generator | document open |

Menu rows (Generate menu): New procedural asset (`cmd:generator.create` then `cmd:generator.instance_create`), Library, Bake, Group, Make node, Open shader editor.

## 4. Task-specific tools

- Select, Pan, Zoom, Measure viewport tools (as `workspaces/procedural-synthesis.md` section 4); no pixel tools.
- Graph editor, inspector, shader editor, bake panel as their panel files.
- Library drag: a library row dropped on the graph canvas creates an instance node or a group (`cmd:generator.instance_create` for a generator, `cmd:generator.graph_edit` for a node).
- Preview frame scrubber for looping outputs: scrubbing sends queries, never commands.

## 5. Components

```
ProceduralWorkspace
|- ToolOptionsBar: EvaluateButton, CancelButton, SeedField(dice), FrameScrubber, OutputSelect, BakeButton
|- ToolStrip (viewport tools)
|- DockArea
|  |- ProjectExplorer / AssetBrowser (library)
|  |- Viewport (output preview, pixel grid)
|  |- GraphEditor / Source / ShaderEditor
|  |- Inspector / GenerationParams / Bake
|  |- Jobs / Log
|- StatusBar
```

## 6. Interaction states of the main task

`Idle` -> (input committed) `Dirty` -> (Evaluate, Render or the auto timer) `Queued` (an `Effect::Job` exists) -> `Running` (progress from the job query) -> `Done` (result applied only when its input hash equals the current input hash) or `Failed` (code shown, previous result kept) or `Cancelled` (`cmd:job.cancel`). A commit while `Running` makes the state `Dirty` again without cancelling the running job (`shared-rules.md` job policy). A simulation node adds the state `Simulating` (a `VfxSim` job with checkpoints); the viewport shows the last completed frame.

## 7. Event to command mapping

| Event | Command or query | Undo |
|---|---|---|
| Parameter committed | `cmd:generator.instance_set_params` | one entry |
| Node edited, wired, moved, grouped | `cmd:generator.graph_edit`, `cmd:generator.group_create`, `cmd:generator.group_expand` | one entry each |
| Custom or shader node saved | `cmd:generator.node_def_create`, `cmd:generator.node_def_update` | one entry |
| Loop declared | `cmd:generator.output_set_loop` | one entry |
| Evaluate | `cmd:generator.evaluate` | none (derived) |
| Probe, scrub | `qry:generator.probe` | none |
| Bake, rebake, unlink | `cmd:generator.bake_raster`, `cmd:generator.rebake`, `cmd:generator.bake_unlink` | one entry on commit (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Cancel | `cmd:job.cancel` | none |

## 8. Focus and keyboard

- Opening the workspace focuses the graph canvas.
- F5 evaluates; Shift+F5 cancels (native; the browser profile binds neither, ADR-0903).
- Ctrl+B opens Bake; Ctrl+Enter in the source or shader editor commits.
- Tab order across panels follows the registry order of the preset.

## 9. Responsive behaviour

- `W` compact (1024 to 1279): steps 1, 2 and 4 of `index.md` section 10. Both side docks are 200 wide; the lower right group becomes a 24-point rail.
- `H` minimal (640 to 719): step 3; the bottom dock is 120 high.
- 1366 x 768: no collapse step; rectangles in section 2.

## 10. Accessibility

- The canvas exposes nodes and ports in the accessibility tree (`panels/gen-graph-editor.md`).
- Loop preview announces the frame number every 4 frames while playing and at pause.
- All general rules of `shared-rules.md` (names and roles, focus ring, contrast, reduced motion, pointer targets) apply unchanged.

## 11. Native and browser

Jobs run on the thread pool natively and in the worker pool in the browser (ADR-0908); outputs are identical by construction (one definition emitted for both hosts, ADR-0015). GPU shader previews are optional and marked approximate.

## 12. End-to-end walkthrough

1. Create a procedural asset from the `vfx.fire` library entry: `cmd:generator.instance_create`. 2. Open its graph; add a `field_noise` node and connect it to `field_to_ramp` (two `cmd:generator.graph_edit`). 3. Expose `height` as a parameter and set the loop to 24 frames (`cmd:generator.output_set_loop`). 4. Evaluate (`cmd:generator.evaluate`) and scrub the 24 frames. 5. Probe the noise node to check the intermediate. 6. Bake the output into frames 0 to 23 of a new layer (`cmd:generator.bake_raster`). 7. Paint a correction on frame 4, change the wind parameter and rebake (`cmd:generator.rebake`): the corrected pixels are kept and the counts are shown.

### REQ-UI-1411 — The procedural workspace uses the graph and bake commands

- **Statement:** Every state-changing action of the workspace is one of the commands of section 7; scrubbing, probing and viewing send queries or nothing.
- **Priority:** must

#### AC-UI-1411.1 — Fire effect walkthrough

- **Criterion:** Running the walkthrough of section 12 sends only commands of section 7 in order, ends with 1 `cmd:generator.bake_raster` and 1 `cmd:generator.rebake`, and the corrected pixel of frame 4 is unchanged after the rebake.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project-with-vfx-library")].
do := [run_fire_walkthrough()].
expect := [envelope_names_subset_of_section_7 == true, bake_envelopes == 1, rebake_envelopes == 1, corrected_pixel_unchanged == true].
```

### TEST-UI-1411 — Procedural images, materials and effects workspace
- **Verifies:** AC-UI-1411.1
- **Method:** ui-interaction

