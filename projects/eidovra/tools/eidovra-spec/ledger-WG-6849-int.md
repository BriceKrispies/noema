# WG-6849 integration ledger

Owner: integrator. Branch `wg-6849-int`. Inputs: the seven slice ledgers and six request files of WG-6849. Checks at the end of the integration: `python -I tools/specval.py --check` reports 0 errors; `python -I tools/noema_forms.py --selftest` and `python translate.py selftest` pass.

## (a) Merges, deduplications, renumbers and decisions

### Id collisions

| What | Change |
|---|---|
| Architecture UI ids `REQ/AC/TEST/INV-UI-900..913` collided with the block reserved by the interface agents (900..1099) | renumbered to `2200..2213` in every file, ledger and request file; a script over all headings found 0 duplicate definitions among 11 841 ids afterwards |
| Scene reference aliases `R-ENV-7..18` collided with existing `R-ENV-7`, `R-ENV-8` (rows R34, R35) | renamed to rows `R42..R53`; `R-PER-1` became `R54` |
| ADR ranges | slices: 1300..1309 (animation), 1350..1368 (editing), 1400..1411 (generation), 1450..1482 (scene), 1500..1505 (architecture); integration ADRs 1506..1516 (below); ranges recorded in `traceability/identifiers.md` |

### One definition per thing

| Duplicates | Kept | Where recorded |
|---|---|---|
| `deps` (scene and persistence) and `dep` (architecture): queries, commands, errors, tools, CLI | `dep` (`qry:dep.graph` with direction, `qry:dep.impact`, `qry:dep.unused`, `qry:dep.missing`, `cmd:dep.repair`; `err:dep.*` defined once in `architecture/derived-content.md` §8); MCP `dep_*`; CLI `eidovra dep` | ADR-1508 |
| Panels `scene_dependency_inspector` and `dependencies` | `ui:panel.dependencies` (file `frontend/panels/dependencies.md`) | ADR-1508 |
| Panels `gen_graph_editor` and `generator_graph` | `ui:panel.generator_graph` | ADR-1509 |
| `anim_dopesheet`, `scene_timeline` as panels beside the existing Timeline | views of one timeline: `ui:control.timeline.dopesheet_view`, `ui:control.timeline.scene_view` | ADR-1509 |
| `anim_graph_tools`, `anim_state_graph` | `ui:control.animation_curves.tools`, `ui:control.animation_states.graph_view` | ADR-1509 |
| `gen_viewport_3d` | `ui:control.viewport.three_d_view` | ADR-1509 |
| Workspaces `gen_procedural` / `procedural_synthesis`; `gen_3d` / `three_d` / `three_d_assist`; `gen_material_lighting` / `material_lighting`; `anim_mesh_weights` / `skeletal_rigging`; `scene_environment` / `scene_composition` / `asset_management` | `procedural_synthesis`, `three_d`, `material_lighting`, `skeletal_rigging` (each extended by a slice file: `procedural-synthesis-images.md`, `three-d.md`, `material-lighting.md`, `skeletal-rigging-mesh-weights.md`); `asset_management` is the new project-wide workspace (`asset-management.md`); scene panels are split between `scene_composition` and `export_compilation` | ADR-1509 |
| Presets: twelve built-in | fifteen (`three_d`, `material_lighting`, `asset_management` added); `font_editor` not added | ADR-1509 |
| Bake and correction models restated by animation, generation, editing and scene files | `architecture/derived-content.md` §6 is the only model; the four files carry a "Shared model" paragraph and keep their domain rules (time map, generator link and anchor, effect rasterization, instance scope) | ADR-1513 |
| Generator `BakeLink` and the animation `accepted_sources` against `BakeStamp` | `BakeStamp` is the record on the cel; `BakeLink` is the generator's sprite-level link that holds it; `accepted_sources` is the per-frame acceptance behind `Applied(Drifted)` | ADR-1513 |
| Edit `FxParamPath` targets, anim `EffectParameter`, gen `GeneratorParam` | `ChannelTarget::EffectParameter { sprite, path: FxParamPath }`; `GeneratorParam` is the existing `GeneratorParameter`; `FxParamTarget::Transform` is `LayerTransform` | ADR-1511 |
| `atlas_sets` stored on `Document` (scene) and `Project` (export) | `Project.atlas_sets` | ADR-1507 |
| `qry:batch.preview` and `cmd:batch.run` (interface agent proposal) against `qry:project.batch_plan` and `cmd:project.batch_apply` (scene) | the scene pair | section (b) I9 |
| Interface agent panel ids proposed in mockups | map to existing panels: `material_channels` to `gen_material_channels`; `lighting_bake` to `gen_bake`; `light_animation` and `lighting_conditions` to `gen_lighting`; `tilemap_layers` to `scene_tile_layers`; `scene_playback` to the scene timeline view; `terrain_rules` to `scene_terrain_rules`; `collision_shapes` to `scene_collision_editor`; `asset_collections`, `asset_tags`, `asset_filters` to `scene_asset_catalog`; `asset_dependencies`, `asset_health` to `dependencies`; `asset_batch` to the dialog `scene_batch_plan`; `asset_variants` to `variations`; `export_pipelines`, `atlas_packing`, `export_naming`, `engine_sync` to `scene_pipelines`; `export_loss`, `export_validation` to `scene_loss_report`; `mcp_capabilities` to `mcp_operations`; node library to `generator_graph`; graph debugger to `gen_graph_inspector`; camera to `gen_camera_presets`; pixel render to `render_bindings`; direction sets to `gen_directional_sprites`; modifiers to `gen_modifiers` | ADR-1509; the mockup phase must use these ids |

### Applied requests

| Area | Applied |
|---|---|
| DATA | 20 prefixes; `Component` 16 to 19 variants (`Modifiers`, `SpriteMesh`, `Slots`); Libraries, Project and Document fields; reference rows R42..R65 (ADR-1506, ADR-1507) |
| Contracts | namespaces of §9.1 (catalog, external, model, dither, hw, fx, smart, vector, font, refboard, input, channel, lighting, tilelayer, tilerule); six job kinds (14 to 20); three owned events (ADR-1510) |
| Animation | `ChannelTarget` 8 to 14 variants; `PlaybackTarget::SceneTimeline`; `StepUnit` `Marker` and `Event`; `RenderBinding.time_map` and `accepted_sources`; `BindingSource::Asset.outfit`; `SceneObject.outfit` (ADR-1511, ADR-1516) |
| Editing | `cmd:bake.rebake`; `cmd:override.accept_drift`, `scope_change`, `property_rebind`, `property_discard`; six errors; `OverrideEntry` fields `base_region_hash`, `scope`, `target_stage`; `EntryState::Drifted`; precedence and reconciliation notes (ADR-1514) |
| Export | `ExportTarget` variants, loss policy and report fields; eleven loss categories (ADR-1512) |
| Frontend | 47 registry rows (115 rows, 114 dockable) and `PanelKind` variants; `SelectionTarget::TileLayer`, `TileCell`; keymap contexts `Workspace:<id>` and `Panel:<id>` (ADR-1515); `txn_execute` template note; SCN-07 in the scenario index; workload row for the scene workloads |
| Glossary | 21 terms in their owning files (dope sheet, graph editor, evaluation environment, probe, loop-safe, material group and channel, linked brush, lighting preset, directional set, camera preset, render reference, pixel preview, bake link, shader expression language, atlas set, sync target, export pipeline, bake stamp, pinned base, impact report) |

### Counts updated

Presets twelve to fifteen (workspaces index, criteria with `== 15`, errors, shared rules, application shell index, testing, types, frontend index, mockups index text, arch workspace system); registry 65 to 115 rows and `PanelKind::ALL` to 114; ANI channel targets 8 to 14 (model, AC-ANI-001.1); component variants 16 to 19; job kinds 14 to 20; requirement total 2229 to 2597; work packages 50 to 62.

### Work packages

`implementation/work-packages-4.md` adds WP-51 to WP-62 covering all 368 requirements that had no package: derived content and dependency graph (WP-51), expanded MCP and automation (WP-52), expanded performance workloads (WP-53), animation (WP-54), rigging (WP-55), non-destructive effects (WP-56), raster utilities (WP-57), procedural, model import, 3D, lighting and effects simulation (WP-58), scene composition and tiles (WP-59), persistence expansion (WP-60), export expansion (WP-61), workspaces and panels (WP-62). Each is in a gate of section 10 of `implementation/dependency-graph.md` no earlier than its dependencies.

### Integration ADRs

ADR-1506 (Component variants), ADR-1507 (Project, Document and Libraries fields), ADR-1508 (one dependency graph), ADR-1509 (fifteen workspaces and panel merges), ADR-1510 (namespaces, jobs and events), ADR-1511 (channel targets), ADR-1512 (export targets and loss), ADR-1513 (one bake and correction model), ADR-1514 (correction fields), ADR-1515 (keymap contexts), ADR-1516 (binding, outfit and marker fields).


## (b) Owner questions: 51 after deduplication, all owner-decided 2026-12-12

Each row states whether the choice is hard to reverse (saved bytes, a public id or interface, core state shape or security) or reversible. On 2026-12-12 the owner decided every row: each recommendation is taken as written, except S5 (changed, below) and R1 (allowed). Every row below is therefore owner-decided 2026-12-12; the "(taken)", "(pending ...)" and "(not applied ...)" notes of the Recommendation column are superseded by the Decision list that follows the tables. Requests that depend on a row marked `hard` are "pending" that question and revert by editing the files named in the ADR cited in the row.


### Saved format and schema (24)

| Id | Question | Options | Recommendation | Reversibility |
|---|---|---|---|---|
| S1 | BakeStamp and pinned base: how manual pixels of a baked cel are preserved (arch Q1, gen-1, edit bake) | A pin the baked pixels and diff against them; B store only the user's diff; C store the recipe | A (taken: `architecture/derived-content.md` §6.5, ADR-1514, `BakeLink` of ADR-1404) | hard |
| S2 | Correction scope `Definition` and `Instance(path)` as two stored scopes in one entry (arch Q4) | A two scopes; B instance-only corrections as a separate payload kind | A (taken: `OverrideEntry.scope`, ADR-1514) | hard |
| S3 | `RenderBinding.time_map` and `accepted_sources`, `BindingSource::Asset.outfit` (anim-1) | (a) fields on REN's `RenderBinding`; (b) a new ANI component `PixelBake` | (a) (taken: ADR-1516) | hard |
| S4 | Where saved custom easings live (anim-2) | (a) `Libraries.easings`; (b) per clip; (c) preferences only | (a) (taken) | hard |
| S5 | Audio formats stored in version 1 (anim-3) | (a) WAV PCM/float only; (b) also OGG, MP3; (c) any, transcoded | (a) (taken) | hard |
| S6 | Id prefixes and stored fields added to Project, Document, Libraries, Clip, Skeleton, Component (anim-4, Q-ENV-1, Q-PER-1; 20 prefixes, `Component` 16 to 19 variants, ADR-1506, ADR-1507) | additive fields omitted when default (as written) or a separate schema bump per feature | additive, omitted when empty (taken) | hard |
| S7 | Timelapse export formats (anim-5) | (a) GIF and PNG sequence; (b) add a video container | (a) (taken) | reversible |
| S8 | Whether a timelapse pins revisions forever (anim-6) | (a) pins until the recording is deleted; (b) store frames as images | (a) (taken) | hard |
| S9 | Where non-destructive layer state lives: `Sprite.fx` side table or fields on `Layer` (edit Q1, ADR-1350) | (a) side table; (b) fields on ASE `Layer` | (a) (taken, provisional) | hard |
| S10 | Saved additions `Sprite.cycles`, `palette_policy`, `hardware`, `fx` and the Project tables: one schema bump or one table per feature (edit Q5); when additive changes become minor bumps (Q-PER-2) | (a) omitted when empty, one bump, migration row; (b) one table per feature. Cut-over: (a) first released build; (b) first shared file | (a) and (a) (taken) | hard |
| S11 | Mask layers: a `Mask { owner }` kind outside the layer tree or ordinary hidden layers (edit Q6, ADR-1353) | (a) outside the tree; (b) ordinary hidden layers | (a) (taken) | hard |
| S12 | Pressure and touch preferences as one `Preferences.input` record (edit Q8, ADR-1368) | (a) one record; (b) scalar keys | (a) (taken) | hard |
| S13 | Saved form of the asset source yaw `yaw_turns` (gen-4) | (a) additive field default 0 omitted when 0; (b) wrapper source kind; (c) bake the yaw into the pose | (a) (taken) | hard |
| S14 | Saved form of `MaterialGroup` (gen-5) | (a) sprite-level record; (b) layer-level `channel_role` and `group_id`; (c) naming convention | (a) (taken) | hard |
| S15 | Where library values `CameraPreset`, `LightingPreset`, `NodeDef` live (gen-6) | (a) project records copied on import; (b) user-level library; (c) both | (a) (taken) | hard |
| S16 | Home of the `Overlay` and `Lineage` types (Q-ENV-2) | (a) ENV; (b) DATA | (a) (taken) | reversible |
| S17 | Tile layers store terrain intent plus explicit tiles, never resolved tiles (Q-ENV-3, ADR-1453) | (a) intent only; (b) intent and resolved; (c) resolved only | (a) (taken) | hard |
| S18 | Grid kinds: orthogonal, isometric, hexagonal (Q-ENV-4) | (a) exactly these; (b) add staggered isometric and affine grids | (a) (taken) | reversible |
| S19 | Documents of a newer minor version open view-only (Q-PER-5, ADR-1471) | (a) view-only; (b) refuse; (c) open for writing keeping unknown fields | (a) (taken) | hard |
| S20 | Where the Document viewport layout (1, 2-up, quad) is stored (uia-04) | (a) viewport group of `Preferences` or `UiState` keyed by workspace; (b) per document | (a) (taken in the checklist, no spec text yet) | hard |
| S21 | Where reference boards live (uia-07) | (a) document data; (b) project data with a per-document pin list; (c) session only | (b) (taken: `Project.reference_boards`) | hard |
| S22 | Timelapse derived from the history journal or a separate frame capture (uia-08) | (a) derived from history; (b) separate capture | (a) (taken) | hard |
| S23 | Persisted workspace preference shape (uib-4) | (a) keep schema 1, optional per-workspace fields in an `extras` map; (b) new schema | (a) (pending: not yet in `Preferences` text) | hard |
| S24 | Keymap contexts `Workspace:<id>` and `Panel:<id>` (uib-3) | (a) add both; (b) workspace only; (c) none | (a) (taken: ADR-1515) | hard |

### Public interfaces and ids (14)

| Id | Question | Options | Recommendation | Reversibility |
|---|---|---|---|---|
| I1 | A stroke over a product always makes a correction entry (arch Q2) | A always a correction; B a stroke edits the source if one exists | A (taken: REQ-UI-2200) | reversible |
| I2 | Namespace `dep` with `ImpactReport`, `ProductKey`, `ProductHost` public, and the merge of scene's `deps` into it (arch Q3, ADR-1508) | A as written; B fold into `asset` | A (taken) | hard |
| I3 | `qry:txn.plan` in front of `cmd:txn.apply` instead of placeholders in the command (arch Q5) | A `txn.plan`; B placeholders in `txn.apply` | A (taken) | hard |
| I4 | Output-hash keying for cut-off (arch Q6, ADR-1501) | A output-hash; B input-key | A (taken) | reversible |
| I5 | `ChannelTarget` enum grows from 8 to 14 variants (anim-7, ADR-1300, ADR-1511) | accept or express as component parameters of a new owner | accept (taken) | hard |
| I6 | Appended `ExportTarget` variants, `ExportRequest.loss`, `ExportManifest.loss` and `scene.json` schema `eidovra.scene/1` (Q-EXP-1, ADR-1512) | (a) as written; (b) scene structure in ERF | (a) (taken) | hard |
| I7 | New `PanelKind` rows and `SelectionTarget::TileLayer`, `TileCell` (Q-UI-1) | as requested | applied | reversible |
| I8 | One palette search with scope chips: `qry:ui.palette_search` gains `scope` (uib-2) | (a) one palette; (b) separate global search | (a) (not applied, see section c) | hard |
| I9 | Batch preview as a public contract (uib-5); merged with scene's `qry:project.batch_plan` and `cmd:project.batch_apply` | (a) `qry:batch.preview` and `cmd:batch.run`; (b) the scene pair | (b) (taken: uib's names are not defined) | hard |
| I10 | Identifier blocks across slices (uia-01); arch's `REQ-UI-900..913` moved to 2200..2213 | (a) blocks as in the uia plan; (b) next free number at merge | (a) (taken, with arch's block moved) | reversible |
| I11 | Freeze panel id spelling at merge (uia-03) | (a) freeze, rename with a layout migration; (b) allow renames while unreleased | (a) | hard |
| I12 | Menu name and position for the 3D menu (uia-05) | (a) '3D' between Geometry and Rig; (b) rows in Geometry and Scene | (a) (not applied, see section c) | hard |
| I13 | Default chords of the new commands are reviewed by the owner before merge (uia-06) | (a) reviewed; (b) merged as proposed | (a) | hard |
| I14 | Mechanical decision tables for the effects, smart, vector, dither, hardware, palette, font, reference-board and input commands (edit Q9) | (a) prose refusal rules now; (b) tables now | (a) (taken) | reversible |

### Workspaces and UI (1)

| Id | Question | Options | Recommendation | Reversibility |
|---|---|---|---|---|
| W1 | New built-in workspaces (uia-02, uib-1): resolved to `three_d`, `material_lighting`, `asset_management` (fifteen presets); `font_editor` not added | (a) three new ids; (b) fold into existing workspaces | (a) (taken, ADR-1509; ids persist in `builtin_layouts`) | hard |

### Rendering and perspective (1)

| Id | Question | Options | Recommendation | Reversibility |
|---|---|---|---|---|
| R1 | Perspective projection in rendered pixels, forbidden by contracts §7.3 (gen-3) | (a) keep: perspective is viewport inspection only; (b) amend contracts and add `ProjectionFamily::Perspective` with an integer pipeline; (c) other | (b) (the text assumes it; contracts §7.3 is not amended here) | hard |

### Scripting, assets and export policy (11)

| Id | Question | Options | Recommendation | Reversibility |
|---|---|---|---|---|
| P1 | Raw WGSL in shader nodes (gen-2) | (a) none; (b) validated subset; (c) native only | (a) (taken) | hard |
| P2 | Fluid and particle coupling with the sandbox solver and terrain (gen-7) | (a) none in version 1; (b) one-way; (c) two-way | (a) (taken) | reversible |
| P3 | What `.pixel-editor` export does with effects, masks, clones, smart objects, vector and text layers (edit Q2) | (a) flatten and report loss; (b) extension chunk | (a) (taken) | reversible |
| P4 | Text layer fonts (edit Q3) | (a) bundled and embedded TrueType; (b) also system fonts | (a) (taken) | hard |
| P5 | Linked smart objects: locators and who reads files (edit Q4, ADR-1356) | (a) project-relative and https, read by the boundary adapter; (b) any path | (a) (taken) | hard |
| P6 | Console palette data bundled in the spec (edit Q7) | (a) bundled with a source note per value; (b) user files | (a); the owner verifies the values | reversible |
| P7 | Default export loss policy (Q-EXP-2) | (a) `Refuse`; (b) `Report` | (a) (taken) | reversible |
| P8 | Engine sync overwrite policy (Q-EXP-3) | (a) `Ask` with backup on `Overwrite`; (b) never; (c) always | (a) (taken) | hard |
| P9 | Sync run reads committed heads only (Q-EXP-4) | (a) committed heads; (b) exclusive access | (a) (taken) | reversible |
| P10 | Oversize project batch (Q-PER-3) | (a) refuse with `err:project.batch_too_large`; (b) split automatically | (a) (taken) | reversible |
| P11 | Library steps inside a batch are not undoable, with a warning (Q-PER-4) | (a) allow and warn; (b) refuse; (c) make undoable | (a) (taken) | hard |

Totals: 51 questions, 37 hard to reverse, 14 reversible. By theme: Saved format and schema 24, Public interfaces and ids 14, Workspaces and UI 1, Rendering and perspective 1, Scripting, assets and export policy 11.

### Decisions of 2026-12-12 (owner-decided 2026-12-12)

- **All S1 to S24, I1 to I14, W1, P1 to P11:** owner-decided 2026-12-12, recommendation as written. ADR-1519 (saved format, one schema bump 1.0 to 1.1 with migration rows, S10) and ADR-1520 (preference `extras` map, schema 1, S23; viewport layouts keyed by workspace, S20).
- **S5 (audio formats):** CHANGED by the owner to (b): WAV (PCM and float), OGG Vorbis and MP3 are accepted in version 1, decoded by vendored pinned pure-Rust decoders; the canonical stored derived form is `AudioPcm` ("EAP1", little-endian i16) and `AudioAsset.pcm` is its BLAKE3-256. ADR-1518, `animation/markers-audio.md` section 2.1, `security/supply-chain-and-wasm.md` section 1.4, fuzz target `fuzz_audio_decode` (U22).
- **R1 (perspective):** owner-decided 2026-12-12 as (b): `ProjectionFamily::Perspective` with the integer pipeline of `rendering/pixel-3d.md` section 3.1, `architecture/contracts.md` section 7.3 amended, ADR-1517, REQ-REN-1430 to 1433 with bit-exact criteria. Files that said perspective is viewport-only were updated; three files outside this change are requests RQ-1 to RQ-3.
- **I8:** one palette (ADR-1521): `qry:ui.palette_search` has `scope` and typed `PaletteHit` rows; `qry:ui.global_search` withdrawn.
- **I12:** the 3D menu between Geometry and Rig; 18 menus, Entry ids stable through `menu.number` (ADR-1521).
- **I13:** no owner review gate. Default chords assigned in `editor/pixel-editor/shortcuts/index.md` section 5: `Mod+Shift+M` (`cmd:model.import`), `F4` (`cmd:render.canonical`), `Shift+F4` (`cmd:render.directional_render`), `Mod+Shift+B` (`cmd:bake.rebake`); all other new commands stay unbound. The owner may rebind later.
- **P6:** values bundled with a source note per value in `raster/hardware-profiles.md` section 4.1, flagged `unverified`: the owner must verify the PICO-8, C64 (Pepto), ZX Spectrum (0xD7 and 0xFF), Game Boy DMG green and NES 2C02 values, and whether "54 usable colours" is the 54 non-black entries (ADR-1522).
- **W1 `font_editor`:** needed (the four font panels form one tree) and requested as RQ-5 because the workspace files are off limits; recorded in ADR-1522.


## Pending questions (written as the decisions assume)

None remain open. Every question of section (b) is owner-decided 2026-12-12. The hard-to-reverse choices are in ADR-1514, ADR-1516, ADR-1519 and ADR-1520; the status line of ADR-1350 to 1368, 1400 to 1411, 1471, 1472 and 1500 to 1516 now records the decision. P6 values await the owner verification flagged in ADR-1522.

## (c) Requests: applied 2026-12-12 or still open

| Request (file, id) | Why not applied |
|---|---|
| Menus: "3D" menu between Geometry and Rig (uia R-uia-05), Window rows Reference board and Timelapse and Workspace rows (R-uia-06), Layer, Edit, File, Sprite, View and Settings rows (edit), `ui:menu.scene.*` and `ui:menu.project.batch_operation` (scene), Material, Asset and Export entries (uib R-4) | A new top-level menu changes `MenuId` (17 variants), the menu header table, the `menu.title` formal block indexed `0..16`, the menu-bar order criterion with its literal list and the keyboard test over 17 menus. These need one coordinated rewrite of `window-and-chrome.md`, `menus-*.md`, `types.md` and `testing-coverage.md`; the choice also waits for I12. |
| Command palette scopes and typed result rows (uib R-6, I8) | Depends on I8; changes `qry:ui.palette_search`, which is a public contract. |
| Changed trees of `procedural_synthesis`, `skeletal_rigging`, `scene_composition`, `export_compilation`, `mcp_activity` (uia R-uia-03, uib R-1) | Each tree change needs recomputed rectangles, goldens and the formal `ui.table_rects` blocks; left for the interface phase B together with the `x-*.svg` mockups. The new presets `three_d`, `material_lighting`, `asset_management` are in. |
| `font_editor` preset | Needs the workspace template and document pairing of REQ-UI-651. |
| Mockups index entries and `x-` files (uia R-uia-07, uib R-3) | Phase B. |
| Viewport layout of 1, 2 or 4 views and its stored field (uia R-uia-08) | Waits on S20. |
| Icons for the new tools and badges (edit R16, uia R-uia-10) | New rows in `design-system/icons.md` need drawn geometry per icon and the atlas order; no artwork exists. |
| ASE-owned requests under `spec/editor/pixel-editor/`: `Sprite.fx`, `LayerKind` markers, `DrawTarget::Mask`, text tool options, `ToolSettings.dither`, `Sprite.hardware`, `Sprite.cycles`, `Sprite.palette_policy`, `channel_role`, tilemap `BakeLink`, `StepUnit` | The task keeps `spec/editor/pixel-editor/` unchanged unless a request requires it. Exception made: `editor/pixel-editor/shortcuts/index.md` gained the two keymap contexts (ADR-1515). The fields depend on S9 and S10. |
| Persistence schema bump and migration row 8 (edit Q5, scene), pin table rows for timelapse (anim), `SessionState` fields (anim C-3), `DerivedKind` additions `DepEdges`, `Thumbnail`, `ResolvedPlacement`, `TileChunk` (scene CR-PER-3), pinned bases kept by compaction (arch R-17) | Depend on S6 and S10; the migration table is generated by the schema owner. |
| Animation notes R-3, R-5, A-2, A-3, C-2, C-4 and the SceneObject outfit per-slot override text | Notes without a new id; the stored fields they depend on (R-1, R-2, R-4, N-1, A-1) are applied. |
| Architecture R-5 to R-9, R-11, R-16: content-class annotation of every stored field, per-slice class and stage tables, per-node graph products read through `qry:dep.product`, security confirmation of the `dep` namespace, loss report for unbaked products | The loss categories (`derived.*`) are applied; the per-field annotation is a sweep of every data-model file and is left to the owner of each file once S1 and S2 are decided. |
| Platform `TouchEvent.radius_px` (edit) | A PLAT interface change with no spec text in the slice. |
| `cmd:asset.reveal` (uib proposal) | No equivalent command exists; a reveal is a UI action of `ui:panel.asset_browser`; to be added with the phase B panel text. |
| Edit, generation and scene request files beyond the rows above | Their data-model, namespace, job, event, export and registry rows are applied. Items with no counterpart in the files above were not separately itemized by the slice and are covered by the open questions. |

### Status after the decisions of 2026-12-12

| Request group | Result |
|---|---|
| 3D menu, Layer, File, Edit, View, Sprite, Settings and Window (Reference board, Timelapse) rows | Applied (ADR-1521; `application-shell/menus-*.md`). Not applied: Window Workspaces rows of new presets (RQ-4), `ui:menu.scene.*`, `ui:menu.project.batch_operation`, Material, Asset and Export entries (their command homes live in files this task keeps; still open) |
| Palette scopes and typed rows (I8) | Applied (ADR-1521); panel UI is RQ-7 |
| `font_editor` preset | Decided: needed, requested as RQ-5 (ADR-1522) |
| Viewport layout stored field (S20) | Applied (ADR-1520, `viewport/state.md`); per-workspace defaults are RQ-6 |
| Changed trees of five presets, mockups, icons | Still open (UI agents; icons need artwork) |
| ASE-owned fields (`Sprite.fx`, `cycles`, `palette_policy`, `hardware`, `material_groups`, `bake_links`, `LayerKind` markers) | Applied in `editor/pixel-editor/structure/types.md`; `channel_role` is not a field (S14, a sprite-level `MaterialGroup`); `DrawTarget::Mask`, text tool options, `ToolSettings.dither`, `StepUnit` remain with their owning slice files |
| Schema bump and migration, timelapse pin (a retention root derived from `Document.timelapses`), `SessionState` fields, `DerivedKind` values, pinned bases | Applied (ADR-1519; `persistence/evolution.md`, `dependencies-cache-gc.md`, `state-model.md`, `incremental-computation.md`) |
| Animation notes R-3, R-5, A-2, A-3, C-2, C-4, SceneObject per-slot outfit | Applied (pipeline, rasterization, timeline, stroke-model, effects-jobs, contracts, composition, camera) |
| Content-class annotations | Applied for the stored additions (`data-model/annotations.md` section 4); the per-field sweep of every older field is not done |
| Platform `TouchEvent.radius_px` | Applied (`platforms/types.md` `ContactInfo`, ADR-1522) |
| `cmd:asset.reveal` | Mapped to `cmd:selection.set` plus `cmd:panel.open`; no command defined (ADR-1521) |

## (d) Traceability of brief sections 1 to 12

Method: the brief has 275 bullets in sections 1 to 12 (including sub-bullets). The seven slice ledgers hold 366 coverage rows (bullet, spec ids, interface id, MCP command or query, acceptance criterion). A script matched every bullet to a coverage row by text, then checked that every REQ, AC, TEST, INV, ADR, `ui:`, `cmd:` and `qry:` id in the ledgers resolves in the spec after the renames of section (a). Result: 273 bullets matched directly; the two remaining ones (section 12, "Efficient GPU resource utilization" and "Bounded memory consumption") are covered by one row of the architecture ledger (REQ-PERF-106, AC-PERF-106.1). Unresolved ids: none for the animation, editing, generation, scene, architecture and uia ledgers after renaming; the uib ledger proposes 28 ids that were merged into existing ids (table in section (a)) and `cmd:asset.reveal`, which does not exist (section (c)). Untraced bullets: none.

| Brief section | Coverage table | Spec | Interface | MCP | Acceptance |
|---|---|---|---|---|---|
| 1 Advanced animation | anim ledger §3 | `animation/` (REQ-ANI-100..147), `rigging/` (REQ-RIG-100..123) | `ui:ws.skeletal_rigging`, `ui:control.timeline.dopesheet_view`, anim panels (REQ-UI-1300..1361) | `cmd:anim.*`, `cmd:bone.constraint_*`, `cmd:skin.*`, `cmd:rig.*` | AC-ANI-1xx, AC-RIG-1xx, AC-UI-13xx |
| 2 Non-destructive editing | edit ledger §4 | `editor/non-destructive/` (REQ-EDIT-101..194), architecture REQ-ARCH-200..211 | edit panels (REQ-UI-2100..2120) | `cmd:fx.*`, `cmd:smart.*`, `cmd:bake.rebake`, `cmd:override.*` | AC-EDIT-1xx, AC-UI-21xx |
| 3 Procedural assets and effects | gen ledger §4 | `synthesis/procedural/` (REQ-SYN-1400..1433), `physics/vfx-simulation.md` | `ui:ws.procedural_synthesis`, `ui:panel.generator_graph`, REQ-UI-1400..1413 | `cmd:generator.*`, `cmd:node.*`, the effect-simulation commands of `physics/vfx-simulation.md` | AC-SYN-14xx, AC-PHY-14xx |
| 4 3D-assisted pixel art | gen ledger §4 | `geometry/model-import.md`, `rendering/pixel-3d.md` (REQ-GEO-1400..1404, REQ-REN-1400..1419) | `ui:ws.three_d`, `ui:control.viewport.three_d_view` | `cmd:model.*`, `cmd:camera.preset_*`, `cmd:render.directional_*` | AC-GEO-14xx, AC-REN-14xx |
| 5 Lighting and material maps | gen ledger §4 | `rendering/material-lighting.md` | `ui:ws.material_lighting` | `cmd:channel.*`, `cmd:lighting.*` | AC-REN-14xx |
| 6 Scene composition | scene ledger §4 | `environments/` (REQ-ENV-130..174) | `ui:ws.scene_composition`, scene panels (REQ-UI-1450..1479) | `cmd:scene.*`, `cmd:tilelayer.*`, `cmd:tilerule.*` | AC-ENV-1xx |
| 7 Project-wide asset management | scene ledger §4 | `persistence/` (REQ-PER-140..194), `export/` (REQ-EXP-150..194) | `ui:ws.asset_management`, `ui:panel.dependencies`, `ui:panel.scene_asset_catalog`, `ui:panel.scene_pipelines` | `cmd:catalog.*`, `qry:dep.*`, `cmd:export.pipeline_*`, `cmd:project.batch_apply` | AC-PER-1xx, AC-EXP-1xx |
| 8 Professional pixel-art utilities | anim ledger §4, edit ledger §4 | `raster/` (REQ-RAS-100..124), `editor/non-destructive/pt-*.md`, `animation/paint-timelapse.md` | palette, dither, font, reference board, input panels | `cmd:dither.*`, `cmd:hw.*`, `cmd:palette.*`, `cmd:font.*`, `cmd:refboard.*`, `cmd:input.*` | AC-RAS-1xx, AC-EDIT-1xx |
| 9 Programmatic access and MCP | arch ledger §4 | `mcp/expanded-surface.md` (REQ-MCP-100..104), `automation/scene-automation.md` (REQ-AUTO-030..033) | `ui:ws.mcp_activity` | generated tools of every new namespace, `txn_plan` | AC-MCP-10x, AC-AUTO-03x |
| 10 Unified application semantics | arch ledger §4 | `architecture/derived-content.md`, `architecture/bulk-operations.md` (REQ-ARCH-200..222), SCN-07 | REQ-UI-2200..2213 | `qry:dep.*`, `qry:txn.plan` | AC-ARCH-2xx |
| 11 Professional frontend | uia ledger §5 | `frontend/application-shell/arch-workspace-system.md`, fifteen presets, 115 registry rows | workspaces, panels, menus (menus pending, section c) | generated `ui` tools | AC-UI-2200.x, checklist `spec/frontend/conformance-WG-6849.md` |
| 12 Architectural requirements | arch ledger §4 | `architecture/`, `performance/expanded-workloads.md` (REQ-PERF-100..108) | progress and cancel controls of REQ-UI-2200..2213 | `qry:job.*` and the job cancel command | AC-PERF-10x, AC-ARCH-2xx |
