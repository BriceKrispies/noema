# Panel registry, status bar, toolbars and context menus

Owner: UI. Requirements `REQ-UI-120` to `REQ-UI-124`. This file defines the identifiers of the shell's surfaces that other frontend
directories fill in: every panel identifier, the status bar segments, the context-toolbar controls and the context menus. A panel
directory defines the panel's behaviour under the identifier given here and never defines the identifier itself.

## 1. Panels

### type:PanelDescriptor

- **Owner:** UI

```rust
pub struct PanelDescriptor {
    pub id: PanelId,
    pub title: &'static str,            // English title, the tab label
    pub default_side: DockSide,         // placement used by Restore when no slot is remembered (docking.md §4.6; type:DockSide, docking.md section 1)
    pub dockable: bool,                 // false: the panel is not placed in a dock group (viewport)
    pub singleton: bool,                // true: at most one open instance per workspace
    pub requires_document: bool,        // true: the panel shows an empty state without an active document
    pub owner_directory: &'static str,  // the frontend directory that defines the panel's behaviour
}

```

`default_side` is the shell's `DockSide` (docking.md section 1, rulings-r1 R8). The registry uses only its `Left`, `Right` and `Bottom`
values, and `Top` is not a default of any panel, so every row of the table below takes one of those three. The table's
default-side column names the same variants in lower case. `DefaultSide` is withdrawn (DEF-UI-R2-981).

Every descriptor is a row of the table below. The table is the registry; `qry:panel.list` returns it with the open state.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.viewport` | Viewport | — (document region) | no | yes | `viewport/` |
| see `ui:panel.timeline` | Timeline | bottom | yes | yes | `panels/` (animation) |
| see `ui:panel.properties` | Properties | right | yes | no | `panels/` (inspector) |
| see `ui:panel.jobs` | Jobs | bottom | yes | no | `panels/` (diagnostics), shell progress rules in dialogs-notifications-progress.md §4 |
| see `ui:panel.log` | Log | bottom | yes | no | `panels/` (diagnostics) |
| `ui:panel.diagnostics` | Diagnostics | bottom | yes | no | `panels/` (diagnostics); a distinct panel from Log: query results and the pen capability rows (index.md rule 7). Its document is `frontend/panels/diagnostics.md` |
| see `ui:panel.asset_browser` | Asset browser | left | yes | no | `panels/` (project) |
| see `ui:panel.project_explorer` | Project explorer | left | yes | no | `panels/` (project) |
| see `ui:panel.document_hierarchy` | Document hierarchy | left | yes | yes | `panels/` (hierarchy) |
| see `ui:panel.layer_hierarchy` | Layer hierarchy | left | yes | yes | `panels/` (hierarchy) |
| see `ui:panel.scene_hierarchy` | Scene hierarchy | left | yes | yes | `panels/` (hierarchy) |
| see `ui:panel.generator_graph` | Generator graph | right | yes | yes | `panels/` (generation) |
| see `ui:panel.generation_params` | Generation parameters | right | yes | yes | `panels/` (generation) |
| see `ui:panel.transform` | Transform | right | yes | yes | `panels/` (inspector) |
| see `ui:panel.geometry` | Geometry | right | yes | yes | `panels/` (geometry) |
| see `ui:panel.skeleton` | Skeleton | left | yes | yes | `panels/` (rigging) |
| see `ui:panel.joint_constraints` | Joint constraints | right | yes | yes | `panels/` (rigging) |
| `ui:panel.preview` | Preview | right | yes | yes | `panels/` (animation): the playback window of a sprite or clip; its layout and zoom belong to UI (ASE timeline/playback.md) |
| see `ui:panel.ik_targets` | IK targets | right | yes | yes | `panels/` (rigging) |
| see `ui:panel.physics_params` | Physics parameters | right | yes | yes | `panels/` (physics) |
| see `ui:panel.selection_properties` | Selection properties | right | yes | yes | `panels/` (inspector) |
| see `ui:panel.materials` | Materials | left | yes | no | `panels/` (materials) |
| see `ui:panel.palettes` | Palettes | left | yes | no | `panels/` (materials) |
| see `ui:panel.brushes` | Brushes | right | yes | no | `panels/` (pixel) |
| `ui:panel.color` | Colour | right | yes | no | `panels/` (pixel) |
| see `ui:panel.animation_curves` | Animation curves | bottom | yes | yes | `panels/` (animation) |
| see `ui:panel.frames_cels` | Frames and cels | bottom | yes | yes | `panels/` (pixel) |
| see `ui:panel.tilesets` | Tilesets | left | yes | yes | `panels/` (pixel) |
| see `ui:panel.art_direction` | Art direction | left | yes | no | `panels/` (art direction) |
| see `ui:panel.export_settings` | Export settings | right | yes | no | `panels/` (export) |
| see `ui:panel.revision_history` | Revision history | right | yes | no | `panels/` (history) |
| see `ui:panel.performance` | Performance profiling | bottom | yes | no | `panels/` (diagnostics) |
| see `ui:panel.mcp_operations` | MCP operations | left | yes | no | `panels/` (agents) |
| see `ui:panel.agent_changes` | Agent-generated changes | right | yes | no | `panels/` (agents) |
| `ui:panel.tool_options` | Tool options | right | yes | no | `panels/` (pixel) |
| `ui:panel.animation_layers` | Animation layers | left | yes | yes | `panels/` (animation) |
| `ui:panel.animation_states` | Animation states | right | yes | yes | `panels/` (animation) |
| `ui:panel.art_metrics` | Art metrics | bottom | yes | no | `panels/` (art direction) |
| `ui:panel.document_overrides` | Document overrides | left | yes | yes | `panels/` (art direction) |
| `ui:panel.reference_scenes` | Reference scenes | left | yes | no | `panels/` (art direction) |
| `ui:panel.projection` | Projection | right | yes | no | `panels/` (art direction) |
| `ui:panel.ramps` | Colour ramps | left | yes | no | `panels/` (art direction) |
| `ui:panel.biomes` | Biomes | left | yes | yes | `panels/` (scene) |
| `ui:panel.scene_settings` | Scene settings | right | yes | yes | `panels/` (scene): the scene panel of the ENV scene commands (rename, extent, seed, climate, atmosphere, wind list, chunking and the delete action of `environments/commands-scene.md`), one section for each |
| `ui:panel.depth_layers` | Depth layers | right | yes | yes | `panels/` (scene): the depth panel of `cmd:scene.set_layers`, the band list editing, and the layer plan of `qry:scene.layer_plan` (`environments/depth-render.md`) |
| `ui:panel.scatter_rules` | Scatter rules | right | yes | yes | `panels/` (scene) |
| `ui:panel.lights` | Lights | right | yes | yes | `panels/` (scene) |
| `ui:panel.physics_bodies` | Physics bodies | left | yes | yes | `panels/` (physics) |
| `ui:panel.force_fields` | Force fields | right | yes | yes | `panels/` (physics) |
| `ui:panel.sim_timeline` | Simulation timeline | bottom | yes | yes | `panels/` (physics) |
| `ui:panel.sim_controls` | Simulation controls | bottom | yes | yes | `panels/` (physics) |
| `ui:panel.skin_weights` | Skin weights | right | yes | yes | `panels/` (rigging) |
| `ui:panel.surface_inspector` | Surface inspector | right | yes | yes | `panels/` (geometry) |
| `ui:panel.variations` | Variations | left | yes | yes | `panels/` (generation) |
| `ui:panel.variation_set` | Variation set | right | yes | yes | `panels/` (generation) |
| `ui:panel.generator_source` | Generator source | left | yes | yes | `panels/` (generation) |
| `ui:panel.palette_usage` | Palette usage | right | yes | no | `panels/` (materials) |
| `ui:panel.palette_remap` | Palette remap | right | yes | no | `panels/` (materials) |
| `ui:panel.pattern` | Patterns | left | yes | no | `panels/` (materials) |
| `ui:panel.pattern_editor` | Pattern editor | right | yes | no | `panels/` (materials) |
| `ui:panel.agent_sessions` | Agent sessions | left | yes | no | `panels/` (agents) |
| `ui:panel.agent_permissions` | Agent permissions | right | yes | no | `panels/` (agents) |
| see `ui:panel.render_bindings` | Render bindings | right | yes | yes | `panels/` (render bindings): the bindings of the active document, with the add, edit, delete and canonical controls; owner `frontend/panels/render-bindings.md` |
| `ui:panel.terrain` | Terrain | right | yes | yes | see `frontend/panels/terrain.md` (panel kind `Terrain`, layout, exact payloads, states, keyboard, REQ-UI-875 and REQ-UI-876): the terrain of the active scene, with the fields of `cmd:terrain.update`, the Delete control, and the sculpt mode that writes one `cmd:terrain.set_heights` per stroke. The control rows of §1.6 are the definitions of the terrain control identifiers (`ui:control.terrain.summary` to `ui:control.terrain.brush`); `terrain.md` defines none of them a second time |
| `ui:panel.recovery` | Recover files | left | yes | no | `panels/` (recovery): the list of projects with pending recovery (PER `qry:autosave.recoverable`), with the Recover and Discard controls of §1.3; owner `frontend/panels/recovery.md` |
| see `ui:panel.dependencies` | Dependencies | right | yes | no | `panels/dependencies.md` (uses, used-by, impact, unused and missing references of the selected object; `qry:dep.graph`, `qry:dep.impact`, `qry:dep.unused`, `qry:dep.missing`, `cmd:dep.repair`); one panel for the arch dependencies panel and the scene dependency inspector (ADR-1508) |
| `ui:panel.stage_inspector` | Stage inspector | bottom | yes | yes | `application-shell/arch-workspace-system.md` §3: the products of the evaluation stages of the selected host (`qry:dep.product`) |
| `ui:panel.overrides` | Overrides | right | yes | yes | `application-shell/arch-workspace-system.md` §3: property overrides and corrections of the selected holder (`qry:dep.overrides`) |
| see `ui:panel.anim_motion_paths` | Motion paths | right | yes | yes | `panels/anim-motion-paths.md` |
| see `ui:panel.anim_audio` | Audio tracks | bottom | yes | yes | `panels/anim-audio.md` |
| see `ui:panel.anim_constraints` | Bone constraints | left | yes | yes | `panels/anim-constraints.md` |
| see `ui:panel.anim_mesh` | Sprite mesh | right | yes | yes | `panels/anim-mesh.md` |
| see `ui:panel.anim_weight_paint` | Weight painting | right | yes | yes | `panels/anim-weight-paint.md` |
| see `ui:panel.anim_outfits` | Slots and skin sets | right | yes | yes | `panels/anim-outfits.md` |
| see `ui:panel.anim_bake` | Bake to pixels | right | yes | yes | `panels/anim-bake.md` |
| see `ui:panel.anim_paint` | Animation painting | right | yes | yes | `panels/anim-paint.md` |
| see `ui:panel.anim_timelapse` | Timelapse | bottom | yes | yes | `panels/anim-timelapse.md` |
| see `ui:panel.dither_tiles` | Dither tiles | left | yes | yes | `panels/edit-dither-tiles.md` |
| see `ui:panel.font_library` | Bitmap fonts | left | yes | yes | `panels/edit-font-panels.md` |
| see `ui:panel.font_glyph_editor` | Glyph editor | right | yes | yes | `panels/edit-font-panels.md` |
| see `ui:panel.font_metrics` | Font metrics | right | yes | yes | `panels/edit-font-panels.md` |
| see `ui:panel.font_kerning` | Kerning | right | yes | yes | `panels/edit-font-panels.md` |
| see `ui:panel.fx_masks` | Masks and clipping | right | yes | yes | `panels/edit-fx-masks.md` |
| see `ui:panel.fx_transform` | Layer transform | right | yes | yes | `panels/edit-fx-masks.md` |
| see `ui:panel.fx_smart` | Clones and smart objects | right | yes | yes | `panels/edit-fx-smart.md` |
| see `ui:panel.fx_corrections` | Corrections | right | yes | yes | `panels/edit-fx-smart.md` |
| see `ui:panel.fx_stack` | Effects | right | yes | yes | `panels/edit-fx-stack.md` |
| see `ui:panel.fx_params` | Effect parameters | right | yes | yes | `panels/edit-fx-stack.md` |
| see `ui:panel.hardware_profile` | Hardware profile | right | yes | yes | `panels/edit-hardware-profile.md` |
| see `ui:panel.input_settings` | Pen and touch | right | yes | no | `panels/edit-input-settings.md` |
| see `ui:panel.palette_tools` | Palette tools | left | yes | yes | `panels/edit-palette-tools.md` |
| see `ui:panel.palette_compliance` | Palette compliance | right | yes | yes | `panels/edit-palette-tools.md` |
| see `ui:panel.palette_cycling` | Colour cycling | right | yes | yes | `panels/edit-palette-tools.md` |
| see `ui:panel.reference_board` | Reference board | right | yes | no | `panels/edit-reference-board.md; opens floating from Window > Reference board and is in no default tree` (D-uia-04); several instances allowed |
| see `ui:panel.vector_inspector` | Vector and text | right | yes | yes | `panels/edit-vector.md` |
| see `ui:panel.gen_bake` | Bake and links | right | yes | yes | `panels/gen-bake.md` |
| see `ui:panel.gen_camera_presets` | Camera presets | right | yes | yes | `panels/gen-camera-presets.md` |
| see `ui:panel.gen_directional_sprites` | Directional sprites | right | yes | yes | `panels/gen-directional-sprites.md` |
| see `ui:panel.gen_graph_inspector` | Graph inspector and debugger | right | yes | yes | `panels/gen-graph-inspector.md` |
| see `ui:panel.gen_lighting` | Lighting | right | yes | yes | `panels/gen-lighting.md` |
| see `ui:panel.gen_material_channels` | Material channels | right | yes | yes | `panels/gen-material-channels.md` |
| see `ui:panel.gen_model_import` | Model import | right | yes | yes | `panels/gen-model-import.md` |
| see `ui:panel.gen_modifiers` | Modifiers | right | yes | yes | `panels/gen-modifiers.md` |
| see `ui:panel.gen_shader_editor` | Shader node editor | bottom | yes | yes | `panels/gen-shader-editor.md` |
| see `ui:panel.scene_align_snap` | Snap, align and distribute | right | yes | yes | `panels/scene-align-snap.md` |
| see `ui:panel.scene_asset_catalog` | Asset catalog | left | yes | no | `panels/scene-asset-catalog.md` (project-wide catalog; the per-document grid stays `ui:panel.asset_browser`) |
| see `ui:panel.scene_collision_editor` | Collision editor | right | yes | yes | `panels/scene-collision-editor.md` |
| see `ui:panel.scene_external_changes` | External files | left | yes | no | `panels/scene-external-changes.md` |
| see `ui:panel.scene_instance_overrides` | Instance overrides | right | yes | yes | `panels/scene-instance-overrides.md` |
| see `ui:panel.scene_loss_report` | Export loss report | bottom | yes | no | `panels/scene-loss-report.md` |
| see `ui:panel.scene_pipelines` | Export profiles, pipelines and sync | right | yes | no | `panels/scene-pipelines.md` |
| see `ui:panel.scene_revision_compare` | Asset history and compare | right | yes | no | `panels/scene-revision-compare.md` |
| see `ui:panel.scene_terrain_rules` | Terrain and tile rules | right | yes | yes | `panels/scene-terrain-rules.md` |
| see `ui:panel.scene_tile_editor` | Tile editor | bottom | yes | yes | `panels/scene-tile-editor.md` |
| see `ui:panel.scene_tile_layers` | Tile layers | left | yes | yes | `panels/scene-tile-layers.md` |

### 1.1 Rules

- The viewport is the body of the Document region (docking.md §3), not a dockable tab: `cmd:panel.open`, `cmd:panel.close` and `cmd:workspace.dock_move` with `TabRef::Panel(viewport)` as the source
  each return `err:panel.not_dockable` and leave the tree unchanged, so the Document group is never closed by a command (workspaces-presets.md §2.0, DEF-UI-R11-549). `cmd:workspace.group_move` moves the Document group whole and keeps the viewport in it.
- A `requires_document` panel with no active document shows its empty state (panels/ defines the text); it stays open.
- Every panel in the table is in at least one preset or is reachable through the Window › Panels menu (menus-tools-window-settings-help.md §2).
- The table has 115 rows, counted as the rows whose first cell is a `ui:panel.*` id (the two controls of §1.3 are not rows): `ui:panel.viewport`, which is not dockable, and 114 dockable panels, so `AC-UI-121.1` counts 114. The 114 dockable rows are the 114 `PanelKind` variants of panels/common.md §1 (`PanelKind::ALL` holds 114, including `Terrain` for `ui:panel.terrain`; DEF-UI-R7-925). WG-6849 added 3 rows (dependencies, stage inspector, overrides) and 47 more rows of the slices; the timeline views, the curve tools, the state graph view and the 3D view are controls of existing panels (§1.3), not rows (ADR-1509). The rows added in rounds 3 to 6 are `ui:panel.preview`
  (named by the sprite timeline document), `ui:panel.scene_settings` and `ui:panel.depth_layers` (the scene panel and the depth panel of the ENV scene commands, DEF-UI-R3-846),
  `ui:panel.render_bindings` and `ui:panel.recovery` (DEF-UI-R4-720, DEF-UI-R4-871) and `ui:panel.terrain` (DEF-UI-R5-541, ADR-0071). A workspace document names a panel only by its row here, and a name that is not a row is an error of the
  document that uses it (§1.2).
- A panel's `options` (types.md `PanelUiState`) are defined by its directory and stored by the shell.

### 1.2 The registry is the only written form

The rows of §1 are the only list of `ui:panel.*` ids (rulings-r1 R10.4). Workspaces, mockups, scenarios, menus and other areas write those ids exactly. The registry holds no alias row and no table of
retired spellings: a panel name that is not a row of §1 is an error of the document that writes it, and `specval` reports it as an undefined `ui:panel.*` reference. A panel that a workspace needs and
that has no row gets a row here and a panel document in `frontend/panels/`. `new_sprite` is not a panel: the surface of creating a sprite is the menu row `ui:menu.file.new_sprite`
(menus-file-edit-view-image-layer-select.md §1). The configure dialog of the timeline is the control `ui:control.timeline.configure` of `ui:panel.timeline`, which the timeline document defines once (panels/animation-timeline.md); `ui:panel.timeline.configure` is a withdrawn spelling that no document writes. Every sub-element of a panel is a `ui:control.<panel>.<name>` id of §1.4.

### 1.3 Controls of a panel that other areas name

A control of a panel that another area's command lists as its surface is defined here, so that the other area can reference it. The
panel's own directory defines the control's layout and states; it does not define a second identifier.

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:panel.tilesets.tile_edit_mode` | Tile edit mode, a two-state radio group of `ui:panel.tilesets` | `Draw Pixels` is `TileEditMode::DrawPixels`; `Draw Tiles` is `TileEditMode::DrawTiles` (editor/pixel-editor/tilemaps/tilesets.md §4.1) | the group takes focus in tab order; `ArrowLeft` and `ArrowUp` select the first state, `ArrowRight` and `ArrowDown` the second, `Enter` confirms the focused state | `cmd:tilemap.set_edit_mode { mode, tileset_mode: <current> }` |
| `ui:panel.tilesets.tileset_edit_mode` | Tileset edit mode, a three-state radio group of `ui:panel.tilesets` | `Manual` is `TilesetEditMode::Manual`; `Auto` is `TilesetEditMode::Auto` (default); `Stack` is `TilesetEditMode::Stack` (§4.2) | the group takes focus in tab order; `ArrowLeft` and `ArrowUp` move to the previous state, `ArrowRight` and `ArrowDown` to the next one (no wrap), `Enter` confirms the focused state | `cmd:tilemap.set_edit_mode { mode: <current>, tileset_mode }` |

A mode change is session state: it records no history entry and changes no document data. Neither control uses a `Space` chord
(shortcuts/index.md §1 and §3).


The controls of `ui:panel.recovery` are defined here for the same reason (the panel document `frontend/panels/recovery.md` states layout and states and defines none of them a second time, DEF-UI-R5-662); the controls of `ui:panel.render_bindings` are the table of panels/render-bindings.md.

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.recovery.list` | List of recoverable projects, one row each: project name, time of the last autosave marker, number of dirty documents | read from `qry:autosave.recoverable`; empty text `No projects to recover.` | `ArrowUp`, `ArrowDown` move the row; `Enter` is Recover | `qry:autosave.recoverable` |
| `ui:control.recovery.refresh` | Button `Refresh` | probes the recent-project locations again | `Enter` on the focused button | `cmd:autosave.probe` |
| `ui:control.recovery.recover` | Button `Recover`, also double-click on a row | opens the project at the last committed batch with the Keep action (REQ-ASE-804, REQ-PER-072) | `Enter` on the row | `cmd:autosave.recover { location, wait_lock_ms: 0 }` |
| `ui:control.recovery.discard` | Button `Discard`, behind a `Confirm` modal (destructive, non-default) | recovers the entry, then discards its unsaved recovered work; an entry that is already open is discarded directly | `Delete` on the row, then the modal | `cmd:autosave.recover` (entry not yet open), then `cmd:project.discard_recovery { project, confirmed: true }` |

The two text lines of the golden section of `ui:panel.art_direction` are read-only controls, defined here so that the text tables of panels/art-direction.md can name them: `ui:control.art_direction.golden` (the golden line, read from `qry:artdir.golden_status`) and `ui:control.art_direction.mismatch` (the mismatch line below it, read from the same answer). They have no keyboard operation and no command.

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.art_direction.golden` | Golden line of `ui:panel.art_direction` | text table of panels/art-direction.md: the unavailable line with its code, or the count of matching golden images | none (read-only text) | `qry:artdir.golden_status` |
| `ui:control.art_direction.mismatch` | Mismatch line below the golden line | text table of panels/art-direction.md: the count of differing golden images, or no text | none (read-only text) | `qry:artdir.golden_status` |

The recovery panel is opened by `cmd:panel.open { panel: recovery, placement: Restore }` from Window › Panels, and the shell posts one `Warning` notification, `Projects with unsaved work can be recovered.`, with the action
`cmd:panel.open { panel: recovery }` when the list of `qry:autosave.recoverable` is not empty after the start-up probe (REQ-ASE-803). A project leaves the list when it is saved, discarded or no longer pending (persistence/autosave-recovery.md §4.2).

The controls that run the commands of `editor/non-destructive/` (the Override layers group of `ui:panel.document_hierarchy`, the detach control of `ui:panel.render_bindings` and the Conflicts section of `ui:panel.generation_params`) are defined in [panel-registry-edit-controls.md](panel-registry-edit-controls.md) (REQ-UI-148, DEF-UI-R7-870).

### 1.4 Where each id is defined

A row of §1 whose first cell begins `see` is a registry row and not a second definition: it lists the panel in the registry, and the heading `ui:panel.<name>` in the panel document named in its last column is the one definition of the id and of the panel's behaviour (identifiers.md §3.1). A row whose first cell is exactly the identifier in backticks is the definition. The sub-element and control ids of a panel (`ui:control.<panel>.<name>`) are defined once, in the table of the panel's own document (panels/common.md), for example the controls of `ui:panel.export_settings` in panels/export-settings.md that the scenarios SCN-01 and SCN-02 cite, and the controls of `ui:panel.render_bindings` in panels/render-bindings.md. The registry lists no sub-element, and every id of the reference scenarios appears as a defined id exactly once.

### 1.5 The recovery list

#### REQ-UI-145 — The recovery panel lists and recovers crashed projects

- **Statement:** `ui:panel.recovery` lists the entries of `qry:autosave.recoverable` and offers Refresh, Recover and Discard as §1.3 states, and the start-up notification opens it.
- **Priority:** must

##### AC-UI-145.1 — Recover and discard

- **Criterion:** With 3 generated entries, Recover on an entry issues exactly 1 `cmd:autosave.recover` with that entry's location, Discard on an open entry issues exactly 1 `cmd:project.discard_recovery` with `confirmed: true` after the confirmation and none without it, an empty list shows `No projects to recover.`, and a non-empty list after the start-up probe posts exactly 1 `Warning` notification whose action opens the panel, with 0 differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [autosave_entries(3), empty_list(), startup_probe(), repeated_runs(20)].
do := [click(recover(entry)), click(discard(entry)), confirm(discard_confirmation), cancel(discard_confirmation), show(empty_list), run(startup_probe), click(warning_action)].
expect := [autosave_recover_commands == 1, recover_location == entry_location, discard_commands_after_confirmation == 1, discard_confirmed == true, discard_commands_without_confirmation == 0, empty_list_text == "No projects to recover.", startup_warning_notifications == 1, warning_action_opens_panel == true, differences == 0].
```

### 1.6 The terrain panel

#### REQ-UI-146 — Terrain has an editing surface

- **Statement:** `ui:panel.terrain` shows the terrain of the active scene and gives `cmd:terrain.update`, `cmd:terrain.delete` and `cmd:terrain.set_heights` the controls below (ADR-0071). The control rows below remain the definitions of the terrain control identifiers; `frontend/panels/terrain.md` states the panel's layout, payloads, states and keyboard operation and defines none of the identifiers a second time (DEF-UI-R7-930).
- **Priority:** must

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.terrain.summary` | Read-only summary line: name, source (`Authored` or `Generated`), grid `nx × nz`, `cell_m` | read from `qry:scene.get`; with no terrain the empty text `No terrain. Use Scene > New terrain.` and every other control is absent | none | `qry:scene.get` |
| `ui:control.terrain.elevation` | Fields `base_m` and `height_scale` of `ElevationSpec` | one edit sends the whole `TerrainValue` with that one field changed; a refusal shows the error text and leaves the field at the committed value | `Tab` between fields, `Enter` commits | `cmd:terrain.update` |
| `ui:control.terrain.cliffs` | Cliff rule fields of `CliffRule` | as above | as above | `cmd:terrain.update` |
| `ui:control.terrain.layers` | List of `TerrainLayer` with add, remove and move controls | one edit sends the whole `TerrainValue` | `ArrowUp`, `ArrowDown` move the row, `Delete` removes it | `cmd:terrain.update` |
| `ui:control.terrain.water_level` | Field `water_level_m` with a checkbox for none | as above | as above | `cmd:terrain.update` |
| `ui:control.terrain.delete` | Button `Delete terrain`, behind a `Confirm` modal (destructive, non-default) | enabled when a terrain exists | `Enter` on the focused button, then the modal | `cmd:terrain.delete` |
| `ui:control.terrain.sculpt` | Toggle `Sculpt`, session state `PanelUiState.options["sculpt"]`; disabled with the text `Generated terrain is read-only.` when the source is `Generated` | on: a primary-pointer drag over the viewport is a sculpt stroke | `S` while the panel has focus | none (session state) |
| `ui:control.terrain.brush` | Brush radius in samples (1 to 32, default 4), strength (1 to 100 %, default 25) and mode (`Raise`, `Lower`, `Smooth`, `Flatten`, default `Raise`) | `PanelUiState.options` keys `radius`, `strength`, `mode`; no history entry | `Tab` between fields | none (session state) |

**Text table: ui:control.terrain.summary.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `\+ terrain_present(State)` | `"No terrain. Use Scene > New terrain."` | `-` | `REQ-UI-146` |
| 2 | `true` | `"{name}, {source}, grid {nx} × {nz}, cell {cell_m} m"` | `-` | `REQ-UI-146` |

`terrain_present(State)` holds when the active scene has a terrain (`MAX_TERRAINS_PER_SCENE = 1`). The values of the template are the fields of the terrain returned by `qry:scene.get`: `{source}` is `Authored` or `Generated`, and `{cell_m}` is the cell size of the field `cell_m`, in metres. With no terrain every other control of the terrain panel is absent.

A sculpt stroke is the panel gesture `PanelGesture::TerrainStroke` (view-models.md §6). Each pointer sample moves the brush centre to the nearest sample index and changes the heights of
the samples within the radius, with a linear falloff weight `w = 1 - d / (radius + 1)` for distance `d`: `Raise` adds `strength × 0.01 × w` metres, `Lower` subtracts it,
`Smooth` moves the height toward the mean of its four neighbours by `strength × 0.01 × w`, and `Flatten` moves it toward the height at the press point by the same amount. The preview is drawn from the gesture's `heights`. On release the shell issues
exactly one `cmd:terrain.set_heights` whose `rect` is the bounding rectangle of the touched samples and whose `heights` are the final values of that rectangle; a stroke that touches no sample issues nothing,
and Escape or a lost pointer capture issues nothing. When the bounding rectangle would exceed `MAX_SCULPT_CELLS` (65 536 cells, ENV) the stroke is committed at that sample and the drag continues as a new stroke. Heights are clamped to ±4096 (`err:terrain.height_out_of_range`). The panel opens from Window › Panels
or with `cmd:panel.open { panel: terrain, placement: Restore }`.

##### AC-UI-146.1 — One stroke, one command

- **Criterion:** For 20 generated sculpt strokes of 3 to 400 pointer samples on a 64 × 64 authored terrain, each release issues exactly 1 `cmd:terrain.set_heights` whose `heights` length equals the rectangle area and whose values equal a reference evaluation of the brush rules within 1e-9 metres, an Escape during a stroke issues 0 commands, a `Generated` terrain disables the Sculpt toggle, and each of `cmd:terrain.update` and `cmd:terrain.delete` is issued exactly once by its control (delete only after the confirmation), with 0 differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sculpt_strokes(20, samples(3, 400)), authored_terrain(64, 64), generated_terrain(), repeated_runs(20)].
do := [stroke_and_release(each_stroke), press_during_stroke("Escape"), click(terrain_update), click(terrain_delete), confirm(terrain_delete_confirmation)].
expect := [set_heights_commands_per_release == 1, heights_length == rectangle_area, heights_max_error_m =< 1.0e-9, escape_commands == 0, generated_sculpt_toggle_disabled == true, terrain_update_commands == 1, terrain_delete_commands_after_confirmation == 1, differences == 0].
```

## 2. Status bar

`StatusBarModel` (types.md §7) has three groups. Segment identifiers and contents:

| ID | Group | Content (text) | Activation |
|---|---|---|---|
| `ui:statusbar.app` | left | Application state summary: `Ready`, `Unsaved changes`, `Saving…`, or `Quitting…`, from `qry:app.status` and the project's dirty flag | none |
| `ui:statusbar.tool` | left | Active tool name, then a hint for the modifier keys of the tool | `cmd:ui.modal_open { kind: KeyboardShortcuts }` |
| `ui:statusbar.document` | centre | `<document name> · <width> × <height> · frame <n> of <m> · <zoom>×` when a sprite is active; the document name only otherwise. `<n>` is the 1-based index of `view.active_frame` in `Sprite.frame_order` and `<m>` the length of `frame_order`; the `frame <n> of <m>` part is omitted when `view.active_frame` is `None` (WG-6751 follow-up Q3) | `cmd:panel.open { panel: properties, placement: Restore }` |
| `ui:statusbar.cursor` | right | Raster position `x, y` of the pointer over the canvas, or empty outside it | none |
| `ui:statusbar.selection` | right | Selection size `w × h` and bounds when a mask is active; `No selection` otherwise | `cmd:mask.deselect` |
| `ui:statusbar.jobs` | right | `Jobs: <n> running` and, for one job with a known total, a 96 × 6 point bar with the percentage | `cmd:panel.open { panel: jobs, placement: Restore }` |
| `ui:statusbar.mcp` | right | `MCP: <n> sessions` when agent sessions are connected, otherwise `MCP: off` | `cmd:panel.open { panel: mcp_operations, placement: Restore }` |

Text values are truncated at 128 bytes. A segment with no content is omitted, and the group's separators collapse.

**Text table: ui:statusbar.app.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `quit_requested(Status)` | `"Quitting…"` | `-` | `REQ-UI-122` |
| 2 | `saving(State)` | `"Saving…"` | `-` | `REQ-UI-122` |
| 3 | `project_dirty(Ctx)` | `"Unsaved changes"` | `-` | `REQ-UI-122` |
| 4 | `true` | `"Ready"` | `-` | `REQ-UI-122` |

`Status` is the result of `qry:app.status`, `Ctx` is `derive_menu_context(State)` (`view-models.md` §3.2, whose field `project_dirty` is "the revision differs from the last saved revision"), and `State` is the `AppState` the view function reads.
The row order is the precedence: the first row whose condition holds gives the segment text, so Quitting outranks Saving, Saving outranks Unsaved changes, and Ready is the text when none holds.

```noema ui.statusbar.saving
def is_store_effect :: in_flight_effect -> bool.
is_store_effect(E) := kind(E) == Store().

def saving :: app_state -> bool.
saving(State) := array.any(is_store_effect, map.values(effects_in_flight(session(State)))).
```

`saving(State)` holds when an effect of kind `Store` is in flight (`state-model.md` §2.4, `InFlightEffect.kind`). `InFlightEffect` records the kind and not the purpose of the request, so any store write in flight, an autosave append included, shows `Saving…`.

**Text table: ui:statusbar.tool.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `has_modifier_hint(State)` | `"{tool} · {modifier_hint}"` | `-` | `REQ-UI-122` |
| 2 | `true` | `"{tool}"` | `-` | `REQ-UI-122` |

`{tool}` is the name of the active tool (`active_tool` of `view-models.md`, the tool state). `{modifier_hint}` is the hint for the modifier keys of that tool, stated in the document of that tool; the separator is ` · `, as in the document segment. `has_modifier_hint(State)` holds when the active tool states a hint; a tool with no hint shows its name alone (row 2).

**Text table: ui:statusbar.document.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `sprite_active(State)` | `"{name} · {width} × {height} · frame {frame} of {frames} · {zoom}×"` | `-` | `REQ-UI-122` |
| 2 | `true` | `"{name}"` | `-` | `REQ-UI-122` |

`sprite_active(State)` is the view-model predicate of that name (the active document is a sprite). `{name}` is the document name; `{width}`, `{height}`, `{frame}`, `{frames}` and `{zoom}` are the sprite size, the frame number of the active frame, the frame count and the zoom factor. With no active document the segment has no content and is omitted (the rule after the table of §2).

**Text table: ui:statusbar.cursor.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `pointer_on_canvas(State)` | `"{x}, {y}"` | `-` | `REQ-UI-122` |
| 2 | `true` | `""` | `-` | `REQ-UI-122` |

`pointer_on_canvas(State)` holds when the pointer is over the canvas of the active document. `{x}` and `{y}` are the raster position of the pointer, in whole pixels. The empty template of row 2 is the empty text, so the segment is omitted.

**Text table: ui:statusbar.selection.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `mask_active(State)` | `"{w} × {h}, bounds {x0}, {y0} to {x1}, {y1}"` | `-` | `REQ-UI-122` |
| 2 | `true` | `"No selection"` | `-` | `REQ-UI-122` |

`mask_active(State)` is the view-model predicate of that name. `{w}` and `{h}` are the size of the mask in pixels. `{x0}, {y0}` and `{x1}, {y1}` are the top-left and the bottom-right pixel of the mask's bounding box, in whole pixels, as `x0, y0 to x1, y1`.

**Text table: ui:statusbar.jobs.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `true` | `"Jobs: {count} running"` | `-` | `REQ-UI-122` |

`{count}` is the number of jobs of `qry:job.list` whose status is `Running`. The percentage of a single job with a known total is drawn in the 96 × 6 point bar of §2 and is not part of this text.

**Text table: ui:statusbar.mcp.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `is_mcp_session_connected(State)` | `"MCP: {count} {count, plural, one {session} other {sessions}}"` | `count (en-1)` | `REQ-UI-122` |
| 2 | `true` | `"MCP: off"` | `-` | `REQ-UI-122` |

`is_mcp_session_connected(State)` is the view-model predicate of that name (the MCP session list holds a connected session). `{count}` is the number of connected agent sessions.

**The segments the state answers (WG-6729).** `ui.statusbar.app_text(State)` is the text table `ui:statusbar.app` with the rows 1 and 4 only: `Quitting…` when `quit_requested(session(State))`, else `Ready`. Rows 2 and 3
(`Saving…`, `Unsaved changes`) need `saving(State)`, which is `array.any` over the effects in flight, and `project_dirty(Ctx)`, which no block defines yet; until they are stated, a state that is
saving or has unsaved changes shows `Ready` (ledger of WG-6729). `ui.statusbar.mcp_text(State)` is the text table `ui:statusbar.mcp` with `count` the number of agent sessions (`is_mcp_session_connected` holds when
the list is not empty, and `AGENT_SESSIONS_MAX` is 64, so a count is at most two digits).

```noema ui.statusbar.text
def ui.statusbar.app_text :: app_state -> str.
ui.statusbar.app_text(State) := ( quit_requested(session(State)) -> "Quitting…" ; "Ready" ).

def ui.statusbar.mcp_text :: app_state -> str.
ui.statusbar.mcp_text(State) :=
    N is map.size(agent_sessions(session(State))),
    ( N == 0 -> "MCP: off"
    ; N == 1 -> "MCP: 1 session"
    ; str.concat("MCP: ", str.concat(int.to_text(N), " sessions")) ).
```

## 3. Toolbars

| ID | Surface | Position |
|---|---|---|
| `ui:toolbar.tools` | Tool strip: one button per tool | left edge, below the context bar (window-and-chrome.md §1) |
| `ui:toolbar.context` | Context bar: option row of the active tool and selection controls | below the menu bar |

### 3.1 Tool strip

One button per tool of `qry:tool.list` (ASE), in the order the list returns. Activating a button issues `cmd:tool.select`. Tooltip: tool name and
its chord (ADR-0497 tool keys). The strip is `TOOL_STRIP_W = 40` points wide (window-and-chrome.md §7).

### 3.2 Context bar (`ui:toolbar.context`)

Content is the option row of the active tool followed by the controls of the selection kind. Controls, with their owner command. A command cell names the command and the fields of its registry payload (`cmd:` `Payload` field) only; it restates no argument shape and no range of its own (`tools/specval_checks.py`, review WG-6849):

| ID | Control | Shown when | Command |
|---|---|---|---|
| `ui:toolbar.context.brush_size` | Brush size field (the range `limit.brush_dim_min` to `limit.brush_dim_max` of `editor/pixel-editor/brushes.md`; not restated here) | the active tool uses a brush | `cmd:tool.set_settings { settings: ToolSettings.brush }` (the `diameter` of the `BuiltIn` brush) |
| `ui:toolbar.context.brush_shape` | Brush shape select (the shapes of `BuiltInBrush`, `editor/pixel-editor/brushes.md`) | the active tool uses a brush | `cmd:tool.set_settings { settings: ToolSettings.brush }` (the `shape` of the `BuiltIn` brush) |
| `ui:toolbar.context.ink_mode` | Ink mode select | the active tool paints | `cmd:tool.set_settings { settings: ToolSettings.ink }` |
| `ui:toolbar.context.fill_tolerance` | Tolerance field (the range of `ToolSettings.fill_tolerance`) | the active tool is fill or magic wand | `cmd:tool.set_settings { settings: ToolSettings.fill_tolerance }` |
| `ui:toolbar.context.fill_contiguous` | Contiguous toggle | the active tool is fill or magic wand | `cmd:tool.set_settings { settings: ToolSettings.fill_contiguous }` |
| `ui:toolbar.context.selection_mode` | Selection mode (replace, add, subtract, intersect) | the active tool selects | the `combine: MaskCombine` field of the next `cmd:mask.select_rect` (and of the other selection commands of `editor/pixel-editor/selection/commands.md`); the control holds a session value, not a stored tool setting |
| `ui:toolbar.context.snap` | Snap toggle | a transform or geometry tool is active | `cmd:grid.set { snap }` |
| `ui:toolbar.context.dither` | Dither pattern select | the active tool paints with dithering | `cmd:tool.set_settings { settings: ToolSettings.gradient_dither }` |
| `ui:toolbar.context.slice_transform` | Transform checkbox (move slices with their content) | the active tool is slice | `cmd:prefs.set { change: ToolDefault }` with the key `slices.transform` (`editor/pixel-editor/parity-gaps/slice-ops.md` §6) |

Controls are ordered as listed. A control whose owner command is refused shows its error as a notification, not as a disabled control.

## 4. Context menus

Each context menu is a list of existing menu rows (window-and-chrome.md §9, REQ-UI-016).

| ID | Opened on | Rows (menu ids, in order) |
|---|---|---|
| `ui:context.viewport` | secondary press on the canvas | `ui:menu.edit.cut`, `ui:menu.edit.copy`, `ui:menu.edit.paste`, `ui:menu.select.all`, `ui:menu.select.none`, `ui:menu.edit.transform`, `ui:menu.view.zoom_fit` |
| `ui:context.tab` | secondary press on a tab | `ui:menu.file.close_document` (documents), `ui:menu.window.panels` (panels) |
| `ui:context.layer` | secondary press on a layer row | `ui:menu.layer.new`, `ui:menu.layer.duplicate`, `ui:menu.layer.move_up`, `ui:menu.layer.move_down`, `ui:menu.layer.merge_down`, `ui:menu.layer.properties`, `ui:menu.layer.delete`, `ui:menu.select.layer_content` |
| `ui:context.frame` | secondary press on a frame | `ui:menu.sprite.new_frame`, `ui:menu.sprite.duplicate_frame`, `ui:menu.sprite.reverse_frames`, `ui:menu.sprite.frame_duration`, `ui:menu.sprite.new_tag`, `ui:menu.sprite.delete_frame` |
| `ui:context.node` | secondary press on a scene or asset node | `ui:menu.scene.duplicate_object`, `ui:menu.scene.delete_object`, `ui:menu.geometry.set_shape`, `ui:menu.physics.body`, `ui:menu.generate.new_instance` |
| `ui:context.bone` | secondary press on a bone | `ui:menu.rig.add_bone`, `ui:menu.rig.remove_bone`, `ui:menu.rig.ik_chain`, `ui:menu.rig.socket`, `ui:menu.rig.set_weights` |
| `ui:context.clip` | secondary press on a clip | `ui:menu.animation.duplicate_clip`, `ui:menu.animation.clip_properties`, `ui:menu.animation.add_track`, `ui:menu.animation.delete_clip` |

## 5. Requirements

### REQ-UI-120 — The panel registry is the only source of panel identifiers

- **Statement:** Every panel identifier used in the frontend, in workspace presets, in menus and in status-bar and command actions is a row of §1, and no other panel identifier exists.
- **Priority:** must

#### AC-UI-120.1 — Closed set

- **Criterion:** A static scan of all frontend documents finds 0 `ui:panel.*` identifiers absent from §1, and every row of §1 is referenced by at least one preset, menu row or other document, with 0 exceptions.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, panel_identifier_in_frontend_documents, holds(ui.panel_registry_row(P))) & all(R, panel_registry_row, holds(ui.referenced_by_preset_menu_or_document(R))).
evidence := [static("static scan of all frontend documents"), static("static scan of all frontend documents")].
```

### REQ-UI-121 — Panel open, close and restore

- **Statement:** `cmd:panel.open` and `cmd:panel.close` change only the layout, and `Restore` places a panel where it was when the place still exists, else at its default side.
- **Priority:** must

#### AC-UI-121.1 — Default side

- **Criterion:** For each panel of §1 with no remembered slot and in a layout with groups on the left, right and bottom, the panel is placed on its `default_side`, with 0 exceptions over the 64 dockable panels (the 65 rows less the viewport).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, panel_id, holds(ui.is_dockable(P) and ui.has_no_remembered_slot(P)) => holds(ui.placed_side(P, layout_with_groups_left_right_bottom()) == ui.default_side(P))).
evidence := exhaustive.
```

#### AC-UI-121.2 — Viewport is not dockable

- **Criterion:** `cmd:panel.open { panel: viewport }`, `cmd:panel.close { panel: viewport }` and `cmd:workspace.dock_move { source: Panel(viewport), target }` for each of 10 generated targets return `err:panel.not_dockable` and leave the tree and `closed` unchanged, in 100 % of attempts, in each of the 12 presets.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(W, workspace_id, all(T, dock.drop_target, holds(cmd:panel.open(ui.workspace_state(W), Viewport()) == Err("panel.not_dockable") and cmd:panel.close(ui.workspace_state(W), Viewport()) == Err("panel.not_dockable") and cmd:workspace.dock_move(ui.workspace_state(W), Panel(Viewport()), T) == Err("panel.not_dockable") and ui.live_tree(ui.state_after_command(ui.workspace_state(W), Viewport(), T)) == ui.live_tree(ui.workspace_state(W)) and ui.closed_after_command(ui.workspace_state(W), Viewport(), T) == ui.closed_of(ui.workspace_state(W))))).
evidence := sampled_each(gen.DropTargetOfWorkspace, 10).
```

### REQ-UI-122 — Status bar segments are fixed and sourced

- **Statement:** The status bar has the seven segments of §2 in the stated groups, and each segment's text comes only from `StatusBarModel`.
- **Priority:** must

#### AC-UI-122.1 — Segment set

- **Criterion:** `qry:ui.status_bar` returns exactly the segments of §2 for every state in a 500-state corpus, with segments omitted only when their content is empty, and 0 unexpected segments.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, holds(ui.status_bar_segments(S) == ui.expected_segments(S)) & all(Seg, status_segment, holds(ui.segment_omitted(Seg, S)) => holds(ui.segment_text(Seg, S) == ""))).
evidence := sampled(gen.StatusBarState, 500).
```

### REQ-UI-123 — Toolbar controls are commands

- **Statement:** Every context-toolbar control issues only its owner command of §3.2, with the key it names.
- **Priority:** must

#### AC-UI-123.1 — Command mapping

- **Criterion:** For each control, activating it with 10 values produces the command and payload named in §3.2 with the same value, in 100 % of 80 activations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [each_toolbar_control_of_section_3_2(), values(10)].
do := [for_each_control_and_value(activate(control, value))].
expect := [activations == 80, command_and_payload_as_named_in_3_2 == true, same_value_in_payload == true, share_of_activations_passing == 100].
```

### REQ-UI-124 — Context menus reference menu rows

- **Statement:** Every row of every context menu of §4 is a row of the menu table, and a context menu opens for the region named in §4.
- **Priority:** must

#### AC-UI-124.1 — Rows exist

- **Criterion:** All 37 row references of §4 resolve to rows of the menu table, with 0 unresolved references.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.context_row_references()) == 37) & all(R, context_row_reference, holds(ui.resolves_to_menu_row(R))).
evidence := [concrete, exhaustive].
```
