# Requests of slice gen (WG-6849) to other owners

Each row: file, what, why. Owner questions are in `ledger-WG-6849-gen.md`.

## Coordinator (implementation, registries, shell)

| File | Change | Why |
|---|---|---|
| `spec/implementation/work-packages*.md` | List the 61 new requirements in work packages: REQ-SYN-1400..1406, 1410..1412, 1415..1417, 1420..1422, 1430..1433 (SYN work package of the generator); REQ-PHY-1400..1403 (new package `vfx-simulation`); REQ-GEO-1400..1404 (new package `model-import`); REQ-REN-1400..1407 and REQ-REN-1420..1429 (REN packages); REQ-UI-1400..1413 (UI workspace packages) | `specval` step 1 of AC-VER-023.5 (the only remaining errors) |
| `spec/implementation/dependency-graph.md` | Requirement total from 2228 to 2289 (+61), after the lists above | `specval` step 7 |
| `spec/decisions/README.md` | Index rows for ADR-1400 to ADR-1411 | the ADR index |
| `spec/frontend/application-shell/panel-registry.md` section 1 | Registry rows for `ui:panel.gen_graph_editor` (bottom), `gen_graph_inspector` (right), `gen_shader_editor` (bottom), `gen_bake` (right), `gen_model_import` (right), `gen_modifiers` (right), `gen_viewport_3d` (left, document region), `gen_camera_presets` (right), `gen_directional_sprites` (right), `gen_material_channels` (right), `gen_lighting` (right), each `requires_document` as stated in its panel file; then replace the proposed-row tables at the top of each `panels/gen-*.md` by the registry rows (they are the same ids and would be defined twice) | single registry rule |
| `spec/frontend/application-shell/workspaces-presets.md` section 2 | Three presets: `gen_procedural` (`ui:ws.gen_procedural`), `gen_3d` (`ui:ws.gen_3d`), `gen_material_lighting` (`ui:ws.gen_material_lighting`) as described in section 2 of each workspace file, with menu rows (Generate menu rows, Geometry menu Import model and Add primitive and Modifiers, Scene menu Cameras and Directional sprites, Layer menu Material channels, Sprite menu Lighting preview and Bake lighting, File menu Export channels) | presets are the single authority |
| `spec/frontend/workspaces/gen-procedural.md` vs `procedural-synthesis.md` | Decide whether `ui:ws.gen_procedural` merges into `ui:ws.procedural_synthesis` (one workspace, the image-domain panels added) | both edit generator graphs; kept separate here because existing frontend files are not owned by this slice |
| `spec/traceability/*` | Regenerate registries (`python tools/specval.py`) | generated |
| `spec/architecture` (jobs) | `JobKind::VfxSim`, `JobKind::ModelImport`, `JobKind::LightBake` and the derived-store keys `(sim_node_key, frame)` and checkpoints | new job kinds of `physics/vfx-simulation.md`, `model-import.md`, `material-lighting.md` |
| `spec/mcp/*` | Nothing hand-written: tools are generated from the registry; check the namespaces `model`, `channel`, `lighting` are accepted by the tool generator | MCP surface |
| `spec/glossary.md` | Terms: evaluation environment, probe, loop-safe, material group, material channel, linked brush, lighting preset, directional set, render reference, camera preset, bake link, correction, shader expression language | one definition each, pointing at the files of this slice |

## DATA (`data-model/`)

| File | Change | Why |
|---|---|---|
| `components.md` | Promote the extension component `eidovra.modifiers.v1` to `ComponentKey::Modifiers` (appended after `PhysicsDefaults`) | ADR-1406 |
| `identity.md` prefix table | Prefixes `bkl_` (BakeLink), `cpr_` (CameraPreset), `lpr_` (LightingPreset), `dst_` (DirectionalSet), `rrf_` (RenderReference), `mgr_` (MaterialGroup) | new authored ids |
| document model | Fields for the project library values (`CameraPreset`, `LightingPreset`, `NodeDef`), `BakeLink`, `MaterialGroup`, `DirectionalSet`, `RenderReference`; saved forms per owner questions 1, 4, 5, 6 | persistence |
| `references.md` | Reference rows: `BakeLink.source` to generator instance (Reject on delete, REQ-SYN-1406), to lighting preset (Reject), `DirectionalSet.asset`, `.sprite`, `.clip` (Reject like bindings), `RenderReference.sprite` (cascade), `MaterialGroup` layers (cascade with the sprite; a deleted channel layer removes it from the group) | integrity |

## ASE (`editor/pixel-editor`) and EDIT (`editor/non-destructive`)

| File | Change | Why |
|---|---|---|
| ASE layer record | A `channel_role` for material channel layers and the synchronization hook of `material-lighting.md` section 3.1: cel move, resize, trim, frame insert, remove, duplicate, reorder, link and unlink, flips and rotations apply to every layer of the group in one history entry | INV-REN-1420 |
| ASE export, flatten, `qry:sprite.encode` | Exclude render references; keep channel layers out of the colour flatten when their group is flagged channels-only | REQ-REN-1406 and channel export |
| ASE tilemap | Accept baked tiles as tileset tiles with a `BakeLink` per tile | `bake.md` section 1 |
| EDIT `bake.md` | Cross reference: raster bake of generator output is `synthesis/procedural/bake.md`; `cmd:bake.raster_detach` of a frame with a `BakeLink`-owned cel is refused or unlinks first (choose) | one rule per cel |
| EDIT overrides | Nothing: tier-4 overlays already cover render corrections; note that directional sets use one binding per direction | `pixel-3d.md` section 5 |

## ANI, ART, ENV, RIG, EXP, UI shell

| Owner | Change | Why |
|---|---|---|
| ANI (`animation/model.md`, `drivers.md`) | New `ChannelTarget` kinds: `GeneratorParam { instance, param }` and `Lighting { preset, path }`; the evaluator passes the value at `frame_time` | REQ-SYN-1404, REQ-REN-1425 |
| ART | `Material.texture: Option<TextureBinding>` (and per-channel bindings) with `Nearest` sampling and palette quantisation as in `material-lighting.md` section 7 | texture assignment |
| ENV | Scene object content kind `Sprite2d { sprite, plane_depth_m, depth_range_m }`; `LightSpec` unchanged (presets are separate); optional `Directional` light kind not needed | `pixel-3d.md` section 6 |
| RIG | None: imported skins become skeletons through the existing import path | `model-import.md` |
| EXP | Export targets for channels with the colour layout (`cmd:channel.export` calls EXP encoders); manifest key `space = "sprite"` for sprite-space normals; an atlas request that carries several output images sharing one layout | `material-lighting.md` section 6.2 |
| REN (own) `camera.md` section 5.4 | The new disjoint-frame-range rule for bindings of one sprite (`err:render.binding_overlap`) and `yaw_turns` in the view identity inputs (section 5.3) | applies only when the owner decides WG-6849-gen-4; text is in `pixel-3d.md` section 5 |
| UI shell `docking.md` | Allow `ui:panel.gen_viewport_3d` as a document-region panel with a split (free and pixel) of its own | the viewport panel has an internal split |
| UI `panels/lights.md` | Add a pointer to `ui:panel.gen_lighting` for presets (key light and scene lights stay there) | one place per light kind |
