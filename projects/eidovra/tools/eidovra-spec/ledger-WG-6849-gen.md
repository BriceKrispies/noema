# Ledger WG-6849 gen: procedural creation, 3D-assisted pixel art, material channels and lighting

Slice: brief sections 3, 4 and 5 of `docs/briefs/expansion-2026-12-12.md`. Branch `wg-6849-gen`. ADR range 1400..1449; used ADR-1400 to ADR-1411. Requests to other owners: `requests-WG-6849-gen.md`.

## 1. What was added

| Area | New files | Content |
|---|---|---|
| SYN | `spec/synthesis/procedural/model.md`, `catalog-image.md`, `catalog-simulation.md`, `custom-nodes.md`, `bake.md`, `commands.md` | one graph model for images, materials, particles, fluids, terrain, vegetation and effects; evaluation environment; loops; probes; custom nodes, groups, shader nodes; baking with the three-way correction rule |
| PHY | `spec/physics/vfx-simulation.md` | stateless particles, checkpointed CPU grid fluid, limits |
| GEO | `spec/geometry/model-import.md` | glTF, GLB and OBJ import, re-import, modifiers |
| REN | `spec/rendering/pixel-3d.md`, `material-lighting.md` | isometric specs, perspective (pending), camera presets, directional sets, 2D and 3D depth composition, render references, material channels, lighting, light baking, channel export |
| UI | `spec/frontend/workspaces/gen-procedural.md`, `gen-3d.md`, `gen-material-lighting.md`; `spec/frontend/panels/gen-*.md` (11 panels) | workspaces and panels with layouts, bindings, states, keyboard and accessibility |
| ADR | `spec/decisions/ADR-1400.md` to `ADR-1411.md` | |

Identifiers used: REQ-SYN-1400..1406, 1410..1412, 1415..1417, 1420..1422, 1430..1433; INV-SYN-1400, 1401, 1420, 1421, 1430; REQ-PHY-1400..1403; REQ-GEO-1400..1404, INV-GEO-1400; REQ-REN-1400..1407, 1420..1429, INV-REN-1400, 1420..1422; REQ-UI-1400..1413. Commands: `generator.group_create`, `group_expand`, `node_def_create`, `node_def_update`, `node_def_delete`, `param_set_ui`, `output_set_loop`, `bake_raster`, `rebake`, `bake_unlink`; `model.import`, `reimport`, `modifier_add`, `modifier_update`, `modifier_remove`, `modifier_reorder`; `camera.preset_create`, `preset_update`, `preset_delete`, `preset_apply`; `render.directional_create`, `directional_update`, `directional_delete`, `directional_render`, `reference_create`, `reference_update`, `reference_delete`, `detach_range`; `channel.group_create`, `group_delete`, `add`, `remove`, `generate`, `set_sync`, `view_set`, `export`; `lighting.preset_create`, `preset_update`, `preset_delete`, `preview_set`, `bake`, `rebake`. Queries: `generator.environment`, `probe`, `loop_status`, `library_search`, `node_def_list`, `bake_plan`, `bake_links`, `bake_diff`; `model.import_preview`, `hierarchy`, `modifier_list`, `evaluated`; `camera.iso_projection`, `preset_list`; `render.directional_status`; `channel.list`, `inspect_pixel`, `export_plan`; `lighting.preset_list`, `preview_get`, `evaluate_pixel`.

## 2. Owner questions (hard to reverse; recommendation first; not decided)

| Id | Subject | Class | Options | Recommendation |
|---|---|---|---|---|
| WG-6849-gen-1 | Stored form of `BakeLink` and of the generated base pixels it keeps | saved format | (a) a sprite-level record keyed by layer and cel ids, base pixels as content-addressed project objects; (b) a per-cel extension chunk inside the cel data; (c) no stored base (corrections lost on a cleared derived store) | (a): matches the object store, deduplicates, keeps import and export with the reference editor free of foreign chunks |
| WG-6849-gen-2 | Raw WGSL in shader nodes | security, interface | (a) none, only the shader expression language (ADR-1402); (b) WGSL subset validated and transpiled; (c) raw WGSL for native hosts only | (a): the canonical path is CPU and a WGSL path would be a second semantics |
| WG-6849-gen-3 | Perspective projection in rendered pixels (contracts section 7.3 forbids it) | contract, interface | (a) keep: perspective is viewport inspection only; (b) amend contracts and add `ProjectionFamily::Perspective` with the integer pipeline of `rendering/pixel-3d.md` section 3.1; (c) a baked perspective pre-pass from the GPU renderer, marked non-canonical | (b): the brief asks for perspective cameras, and (b) keeps all output canonical and exact; the work is the integer perspective-correct interpolation of section 3.1 |
| WG-6849-gen-4 | Saved form of the asset source yaw (`yaw_turns: u16` on `RenderSource::Asset` and `BindingSource::Asset`) | saved format, hash input | (a) an additive field, default 0, omitted from the canonical encoding when 0; (b) a separate wrapper source kind; (c) bake the yaw into the pose value | (a): zero changes to existing request hashes and stored bindings |
| WG-6849-gen-5 | Saved form of `MaterialGroup` | saved format | (a) sprite-level record keyed by layer ids; (b) layer-level `channel_role` plus `group_id` fields; (c) a naming convention on layer names | (a); (b) is acceptable if the layer record is already extended for another slice |
| WG-6849-gen-6 | Where the library values (`CameraPreset`, `LightingPreset`, `NodeDef`) live and whether they are exchanged between projects | saved format, persisted state | (a) project library records with ids, copied on import; (b) user-level library shared across projects; (c) both with an export file | (a) now; (c) when the library exchange of the asset management slice exists |
| WG-6849-gen-7 | Fluid and particle coupling with the sandbox solver and ENV terrain | interface | (a) none in version 1; (b) one-way: a sandbox recording drives fluid sources; (c) two-way | (a): recorded here; a field handed to ENV terrain goes through an ENV import command |

## 3. Reversible decisions taken (recommended option recorded)

| Id | Decision | Where |
|---|---|---|
| R1 | One graph model (Eidos); three added value kinds; no second evaluator | ADR-1400 |
| R2 | `EvalEnvironment` has 7 fields and excludes platform, GPU, threads, clock, locale | `model.md` section 3 |
| R3 | Loop safety is a syntactic, conservative analysis refused at `check`; fluids loop only by reported crossfade | `model.md` section 6, `vfx-simulation.md` |
| R4 | Stateless particles by closed form; periodic emitters draw by index modulo the cycle | `vfx-simulation.md` sections 2 and 3 |
| R5 | Fluid: fixed step, fixed Jacobi iterations, CPU reference, checkpoints, GPU preview only | `vfx-simulation.md` sections 4 and 5 |
| R6 | Custom nodes are named, versioned pure scopes; groups equal their inlining | ADR-1401, `custom-nodes.md` |
| R7 | Shader nodes: expression language, CPU canonical, WGSL preview with exact and approximate subsets | ADR-1402 |
| R8 | Three-way pixel rule for corrections; base kept as project object | ADR-1404, `bake.md` |
| R9 | Imports convert to ordinary assets; unsupported formats refused; loss reported | ADR-1405 |
| R10 | Modifiers stored as an extension component until DATA promotes it | ADR-1406 |
| R11 | Presets are library values copied on apply | ADR-1407, ADR-1410 |
| R12 | Directional sets: bindings with integer yaw, tags per direction, opt-in exact mirroring | ADR-1408 |
| R13 | Channels are layers of a material group; sprite-space normals RGB `(n * 0.5 + 0.5) * 255` | ADR-1409, `material-lighting.md` section 2 |
| R14 | Lighting energy formula, ramp-step quantisation, binary shadows, at most 4 shadow casters | ADR-1411, `material-lighting.md` section 4 |
| R15 | Light preview is session state; lighting bake writes only new layers or frames and links with `BakeSource::Lighting` | ADR-1410 |
| R16 | Channel exports share the colour layout (one layout, many files) | `material-lighting.md` section 6.2 |
| R17 | The frontend panels reuse existing panels where they exist (`ui:panel.lights`, `render_bindings`, `timeline`, `export_settings`); new panels use the prefix `gen_` | `frontend/panels/gen-*.md` |

## 4. Coverage of the brief

Columns: authoritative spec; frontend behaviour id; MCP command or query; acceptance criterion. "existing" cites the definition that already satisfies the bullet.

### 4.1 Section 3, Procedural Asset Creation and Visual Effects

| Bullet | Authoritative spec | Frontend | MCP | Acceptance |
|---|---|---|---|---|
| Image-processing graphs | `synthesis/procedural/model.md` s1, s2; `catalog-image.md` | `ui:panel.gen_graph_editor`, `ui:ws.gen_procedural` | `generator_graph_edit`, `generator_check` | AC-SYN-1410.1, AC-UI-1400.1 |
| Procedural texture generation | `catalog-image.md` s1 to s4 | `ui:panel.gen_graph_editor` | `generator_evaluate` | AC-SYN-1410.1, AC-SYN-1411.1 |
| Procedural material generation | `catalog-image.md` s5; `rendering/material-lighting.md` s3.3 | `ui:panel.gen_graph_editor`, `ui:panel.gen_material_channels` | `channel_generate`, `generator_evaluate` | AC-SYN-1411.1, AC-REN-1422.1 |
| Noise generation | `catalog-image.md` s1 (`field_noise`, `field_noise_kind`, `noise_loop`); `nodes/noise-pattern-material.md` s1 | node library | `generator_graph_edit` | AC-SYN-1403.1, AC-SYN-1410.1 |
| Mathematical and logical operations | `catalog-image.md` s2 | node library | `generator_graph_edit` | AC-SYN-1410.1 |
| Color and palette operations | `catalog-image.md` s3 | node library | `generator_graph_edit` | AC-SYN-1411.1 |
| Geometric shape generation | `catalog-image.md` s1 (`shape_field`), `catalog-simulation.md` (3D shapes existing `nodes/shape-and-topology.md`) | node library | `generator_graph_edit` | AC-SYN-1412.1 |
| Image sampling and transformation | `catalog-image.md` s4 | node library | `generator_graph_edit` | AC-SYN-1410.1 |
| Particle systems | `catalog-simulation.md` s1; `physics/vfx-simulation.md` s2, s3 | node library, `vfx.*` presets | `generator_graph_edit`, `generator_instance_create` | AC-PHY-1400.1, AC-PHY-1401.1 |
| Fluid simulation | `catalog-simulation.md` s2; `physics/vfx-simulation.md` s4, s5 | node library, Simulating state | `generator_evaluate` | AC-PHY-1402.1, AC-PHY-1403.1 |
| Procedural terrain generation | `catalog-simulation.md` s3 | node library | `generator_graph_edit` | AC-SYN-1417.1 |
| Procedural vegetation generation | `catalog-simulation.md` s4 (library plants, raster scatter) | node library | `generator_graph_edit` | AC-SYN-1415.1 |
| Fire, smoke, explosions, sparks, weather, water, magic effects | `catalog-simulation.md` s5 | `ui:ws.gen_procedural` library, New from preset | `generator_instance_create`, `generator_library_search` | AC-SYN-1415.1, AC-SYN-1416.1 |
| Parameterized asset generation | `model.md` s5; existing `instances-and-versioning.md` | `ui:panel.generation_params`, `ui:panel.gen_graph_inspector` | `generator_instance_set_params` | AC-SYN-1402.1 |
| Exposed user-configurable graph parameters | `model.md` s5 (`ParamUi`) | `ui:panel.gen_graph_inspector` Parameters tab | `generator_param_set_ui` | AC-SYN-1402.1 |
| Deterministic, seeded randomization | `model.md` s3, s4; existing `semantics/seeds-and-keys.md` | seed field and dice (`workspaces/procedural-synthesis.md` s8.1) | `generator_instance_set_seed`, `generator_environment` | AC-SYN-1400.1, AC-SYN-1400.2, INV-SYN-1400 |
| Controlled generation of asset variations | existing `variation.md`; image-domain streams `model.md` s4 | `ui:ws.asset_variations` (existing) | `variation_generate`, `variation_materialize` | AC-SYN-1400.1 (determinism), existing variation criteria |
| Custom shader nodes | `custom-nodes.md` s3 to s5 | `ui:panel.gen_shader_editor` | `generator_node_def_create`, `generator_node_def_update` | AC-SYN-1421.1, AC-SYN-1422.1, AC-UI-1402.1 |
| Custom reusable procedural nodes | `custom-nodes.md` s2 | `ui:panel.gen_graph_editor` Make node | `generator_node_def_create`, `generator_node_def_list` | AC-SYN-1420.1, AC-SYN-1420.2 |
| Nested graphs and reusable node groups | `custom-nodes.md` s1 | Group, Expand | `generator_group_create`, `generator_group_expand` | INV-SYN-1420, AC-UI-1400.1 |
| Procedural animation | `model.md` s6 | `ui:ws.gen_procedural` frame scrubber | `generator_probe` (frame), `generator_evaluate` | AC-SYN-1404.1 |
| Seamless animation loops | `model.md` s6; `physics/vfx-simulation.md` s3 | Loop field in inspector Output tab | `generator_output_set_loop`, `generator_loop_status` | AC-SYN-1403.1, AC-SYN-1403.2, AC-PHY-1401.1 |
| Animation of individual graph parameters | `model.md` s6 (ANI track targets, request to ANI) | Parameters tab animate marker | `generator_instance_set_params`, `clip_add_channel` | AC-SYN-1404.1 |
| Live graph previews | `model.md` s7 | viewport, inspector image view | `generator_evaluate`, `generator_probe` | AC-SYN-1405.1 |
| Graph debugging and intermediate-output inspection | `model.md` s7 | inspector Probes tab, node thumbnails | `generator_probe`, `generator_check` | AC-SYN-1405.1, INV-SYN-1401, AC-UI-1401.1 |
| Reusable procedural asset and effect libraries | `model.md` s8; existing `libraries-and-mounts.md` | `ui:ws.gen_procedural` library | `generator_library_search` | AC-SYN-1406.1, AC-SYN-1415.1 |
| Baking into editable layers, sprites, tilesets and animation frames | `bake.md` s1 to s3 | `ui:panel.gen_bake` | `generator_bake_raster`, `generator_bake_plan` | AC-SYN-1430.1, AC-SYN-1433.1, AC-UI-1403.1 |
| Retain generation definitions while permitting manual modification | `bake.md` s2, s3; `model.md` REQ-SYN-1406 | `ui:panel.gen_bake` links, Rebake | `generator_rebake`, `generator_bake_diff`, `generator_bake_unlink` | AC-SYN-1406.1, AC-SYN-1431.1, AC-SYN-1431.2, INV-SYN-1430 |
| Deterministic given identical inputs, seeds, parameters, environments | `model.md` s3 | Environment tab | `generator_environment` | AC-SYN-1400.1, AC-SYN-1400.2 |

### 4.2 Section 4, 3D-Assisted Pixel Art

| Bullet | Authoritative spec | Frontend | MCP | Acceptance |
|---|---|---|---|---|
| Importing existing 3D models | `geometry/model-import.md` s1 | `ui:panel.gen_model_import` | `model_import`, `model_import_preview`, `model_reimport` | AC-GEO-1400.1, AC-GEO-1401.1, AC-GEO-1403.1, AC-UI-1404.1 |
| Basic 3D geometry creation and editing | existing `geometry/commands.md` (`geometry.shape_set`, mesh edits), `cmd:node.create` | `ui:ws.gen_3d` Add primitive | `node_create`, `geometry_shape_set` | existing GEO criteria |
| Object hierarchies | `geometry/model-import.md` s2; existing `data-model/asset-node.md` | `ui:panel.gen_viewport_3d`, `ui:panel.scene_hierarchy` | `node_reparent`, `model_hierarchy` | AC-UI-1406.1 |
| Object transformations | existing `node.set_transform` | gizmo in `ui:panel.gen_viewport_3d` | `node_set_transform` | AC-UI-1406.1 |
| Geometry modifiers | `geometry/model-import.md` s3 | `ui:panel.gen_modifiers` | `model_modifier_add`, `_update`, `_remove`, `_reorder`, `model_modifier_list`, `model_evaluated` | AC-GEO-1404.1, AC-GEO-1404.2, INV-GEO-1400, AC-UI-1405.1 |
| Material creation and editing | existing `material.*` (ART) | `ui:panel.materials` | `material_create`, `material_update` | existing ART criteria |
| Texture assignment | `rendering/material-lighting.md` s7; request to ART | `ui:panel.materials` | `material_update` (field requested) | AC-GEO-1400.1 (import maps textures) |
| 3D skeletal animation | existing RIG and ANI; import maps skins and clips (`model-import.md` s1) | `ui:ws.skeletal_rigging`, timeline | `clip_*`, `anim_key_pose` | AC-GEO-1400.1 |
| Orthographic cameras | existing `Projection` | `ui:panel.gen_viewport_3d` | `camera_set` | existing REN criteria |
| Perspective cameras | `rendering/pixel-3d.md` s3 (viewport now; pixels pending WG-6849-gen-3) | free view perspective toggle | none until decided | owner question WG-6849-gen-3 |
| Configurable isometric projections | `pixel-3d.md` s2 | `ui:panel.gen_camera_presets` | `camera_iso_projection`, `camera_set` | AC-REN-1400.1 |
| Reusable camera presets | `pixel-3d.md` s4 | `ui:panel.gen_camera_presets` | `camera_preset_*` | AC-REN-1401.1, AC-UI-1407.1 |
| Pixel-art-specific rendering | `pixel-3d.md` s1 (existing canonical pipeline) | pixel view | `render_canonical` | existing REN criteria, INV-REN-1400 |
| Palette-constrained rendering | existing `output-outlines-transparency.md` s1 | pixel view | `render_canonical` | existing AC-REN-040.1 |
| Configurable pixel resolution independent of viewport | `pixel-3d.md` s1; existing INV-REN-051 | view size fields, display zoom | `camera_set`, `camera_set_zoom` | AC-UI-1406.1, INV-REN-1400 |
| Pixel-aware lighting and shading | `material-lighting.md` s4.3; existing ART band rules | `ui:panel.gen_lighting` | `lighting_preview_set` | AC-REN-1424.1 |
| Pixel-aware outlines | existing `output-outlines-transparency.md` s3, INV-REN-042 | art direction panel | `artdir_set_outline` | existing AC-REN-042.1 |
| Dithering | existing ART dither, `catalog-image.md` s3 (`field_to_ramp`, `palette_quantise`), `material-lighting.md` s4.3 | art direction panel | `artdir_set_dither` | existing AC-REN-041.1, AC-REN-1424.1 |
| 3D reference layers for drawing and tracing | `pixel-3d.md` s7 | Show as reference in `ui:panel.gen_viewport_3d` | `render_reference_create`, `_update`, `_delete` | AC-REN-1406.1 |
| Baking rendered geometry into editable pixel-art layers | `pixel-3d.md` s8; existing EDIT tier 4 | Bake to pixels | `render_detach_range`, `bake_raster_detach` | AC-REN-1407.1 |
| Baking 3D animations into sprite sheets | `pixel-3d.md` s8 | `ui:panel.gen_directional_sprites` Export sheet | `render_canonical`, EXP sheet export | AC-REN-1403.1 |
| Automatic generation of directional sprites, 4 and 8 directions | `pixel-3d.md` s5 | `ui:panel.gen_directional_sprites` | `render_directional_create`, `render_directional_render` | AC-REN-1402.1, AC-REN-1403.1, AC-UI-1408.1 |
| Arbitrary configurable directional rendering | `pixel-3d.md` s5 (`Custom`, mirror pairs) | custom count field | `render_directional_create`, `render_directional_status` | AC-REN-1402.1, AC-REN-1404.1 |
| Mixed 2D and 3D scene composition | `pixel-3d.md` s6 | `ui:ws.gen_3d`, scene panels | existing `scene_*`, `render_canonical` | AC-REN-1405.1 |
| Depth-aware compositing and object occlusion | `pixel-3d.md` s6 | pixel view | `render_canonical` | AC-REN-1405.1 |
| Manual correction of rendered output | existing EDIT tier 4; `pixel-3d.md` s8 | sprite tab of `ui:ws.gen_3d` | `override_pixel_paint` (EDIT) | AC-REN-1407.1, AC-UI-1412.1 |
| Complement the pixel-art editor (one document) | `ui:ws.gen_3d` shares sprites, layers, timeline | `ui:ws.gen_3d` | all above | AC-UI-1412.1 |
| Retain editable 3D source, regenerate, preserve corrections | `pixel-3d.md` s5, s8; `model-import.md` REQ-GEO-1403 | directional sets, import re-import | `model_reimport`, `render_directional_render` | AC-GEO-1403.1, AC-REN-1403.1 |

### 4.3 Section 5, Lighting and Material Maps

| Bullet | Authoritative spec | Frontend | MCP | Acceptance |
|---|---|---|---|---|
| Normal map painting and editing | `material-lighting.md` s2.2, s3.4 | normal brush, `ui:panel.gen_material_channels` | `channel_group_create`, `channel_inspect_pixel` | AC-REN-1420.1, AC-REN-1421.1 |
| Height map painting and editing | `material-lighting.md` s2, s3.4 (bevel, dome) | same | `channel_add` | AC-REN-1420.1 |
| Depth maps | `material-lighting.md` s2.3 | same | `channel_add` | AC-REN-1420.1, AC-REN-1405.1 |
| Emission maps | `material-lighting.md` s2, s4.2 | same | `channel_add` | AC-REN-1425.1 |
| Roughness maps | `material-lighting.md` s2, s4.2 | same | `channel_add` | AC-REN-1425.1 |
| Metallic maps | `material-lighting.md` s2, s4.2 | same | `channel_add` | AC-REN-1425.1 |
| Ambient occlusion maps | `material-lighting.md` s2, s4.2 | same | `channel_add` | AC-REN-1425.1 |
| Custom material channels | `material-lighting.md` s2 (`Custom`) | + button | `channel_add` | AC-REN-1420.1 |
| Automatic generation of supporting maps | `material-lighting.md` s3.3; `catalog-image.md` s5 | Generate menu | `channel_generate` | AC-REN-1422.1 |
| Synchronized editing of related channels | `material-lighting.md` s3.1, s3.2 | sync selector, linked brush | `channel_set_sync` | INV-REN-1420, AC-REN-1423.1, AC-UI-1409.1 |
| Channel-specific drawing and visualization modes | `material-lighting.md` s3.4 | view strip | `channel_view_set` | AC-UI-1409.1 |
| Real-time lighting previews | `material-lighting.md` s4.7 | `ui:panel.gen_lighting` Preview | `lighting_preview_set`, `lighting_evaluate_pixel` | INV-REN-1421, AC-UI-1410.1 |
| Point, directional, spot, ambient lights | `material-lighting.md` s4.1, s4.2 | light rows | `lighting_preset_create`, `_update` | AC-REN-1425.1 |
| Configurable light colours and intensities | `material-lighting.md` s4.1 | light rows | `lighting_preset_update` | AC-REN-1425.1 |
| Light attenuation | `material-lighting.md` s4.2 | attenuation field | `lighting_preset_update` | AC-REN-1425.1 |
| Dynamic shadow casting | `material-lighting.md` s4.5 | Shadows selector | `lighting_preset_update` | AC-REN-1426.1 |
| Animated lighting properties | `material-lighting.md` s4.6 | Animate this field | `clip_add_channel` | AC-REN-1425.1 |
| Interactions between independent scene objects | `material-lighting.md` s5 | scene lights in `ui:panel.lights` | `scene_object_add`, `lighting_preset_update` | AC-REN-1427.1 |
| Interactions between 2D and 3D assets | `material-lighting.md` s5; `pixel-3d.md` s6 | `ui:ws.gen_3d` | `render_canonical` | AC-REN-1427.1, AC-REN-1405.1 |
| Baking lighting and shadows into pixel art | `material-lighting.md` s6.1 | Bake lit layer | `lighting_bake`, `lighting_rebake` | AC-REN-1428.1 |
| Exporting individual material channels | `material-lighting.md` s6.2 | Export channels | `channel_export`, `channel_export_plan` | AC-REN-1429.1 |
| Exporting synchronized sprite sheets and material-map atlases | `material-lighting.md` s6.2; INV-REN-1422 | Export channels, sheet | `channel_export` | AC-REN-1429.1, INV-REN-1422 |
| Preview under different lighting without changing artwork | `material-lighting.md` s4.7 | Preview toggle | `lighting_preview_set` | INV-REN-1421, AC-UI-1410.1, AC-UI-1413.1 |
| Pixel-art aesthetics, not smooth shading | `material-lighting.md` s4.3 (ADR-1411) | style row | `lighting_preset_update` | AC-REN-1424.1 |

## 5. Known limits of this slice

- The work-package and dependency-graph checks of `specval` (AC-VER-023.5) report every new requirement as unlisted in a work package and the requirement total as changed. Both files are outside this slice; the exact requirement lists are in the requests file.
- The formal blocks use function names that no `noema` block defines yet (`syn.*`, `phy.*`, `geo.*`, `ren.*`); `translate.py` reports them as holes by design (formalise guide section 6).
- Perspective in rendered pixels, the saved forms and the library location wait on the owner questions above.
