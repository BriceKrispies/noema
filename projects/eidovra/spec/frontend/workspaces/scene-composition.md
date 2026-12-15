# ui:ws.scene_composition — Scene composition workspace

Area `UI`. Index: [index.md](index.md). Identifier blocks REQ-UI-740..749 (the first definition) and REQ-UI-1120..1128 (WG-6849 expansion). Mockups: [../mockups/scene-composition.svg](../mockups/scene-composition.svg) (the earlier drawing) and [../mockups/x-scene-composition.svg](../mockups/x-scene-composition.svg) (the tree of this document). Shared rules: [shared-rules.md](shared-rules.md). Domain: `environments/` (scene, tile layers, terrain rules, collision, overrides, playback), `architecture/derived-content.md`.

## 1. Purpose

Compose environments: place asset instances in a scene, define terrain and biomes, set scatter rules and manual scatter overrides, show the art direction's key light and atmosphere, and inspect the scene in depth bands and at LOD. The workspace is the surface for ENV (ADR-0700 to ADR-0707). Scatter members are derived and never stored; only overrides and explicit bakes are stored (ADR-0701), and the workspace shows that difference in the hierarchy.

## 2. Default panel arrangement

The default tree is `preset(scene_composition)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1; changed by WG-6849 phase B). Groups in tree order, in the notation of [shared-rules.md](shared-rules.md): the left dock `H[a=300, b=*]`, `V[a=460, b=*]`, holding `Tabs(0)[ui:panel.scene_hierarchy, ui:panel.scene_tile_layers, ui:panel.document_hierarchy]` above `Tabs(0)[ui:panel.asset_browser, ui:panel.tilesets, ui:panel.biomes]`; the centre column `V[a=*, b=240]` holding `DOC[ui:panel.viewport]` above `Tabs(0)[ui:panel.timeline, ui:panel.scene_tile_editor, ui:panel.scatter_rules, ui:panel.log]`; and the right dock `H[a=*, b=340]`, `V[a=420, b=*]`, holding `Tabs(0)[ui:panel.transform, ui:panel.properties, ui:panel.scene_instance_overrides]` above `Tabs(0)[ui:panel.scene_terrain_rules, ui:panel.scene_collision_editor, ui:panel.scene_align_snap, ui:panel.scene_settings, ui:panel.depth_layers, ui:panel.lights]`.

Primary panel: `ui:panel.viewport`. The Timeline panel shows its scene view here (`ui:control.timeline.scene_view`; the same panel as the animation workspace's timeline, one panel id). Performance is reached with Window › Panels (`ui:panel.performance`; LOD and member counts, tile timings). Diagnostics is `ui:panel.log`. The right lower group holds six tabs; the strip shows the first two and the rest are reached through the tab overflow list of `application-shell/docking.md` (the strip's `‹` and `›` buttons and the overflow list), or `cmd:panel.open`.

Shared panels and their sections here (CL-W-26): `ui:panel.properties` opens on Identity and Source; `ui:panel.transform` is the inspector of the selected object; `ui:panel.asset_browser` is the same panel as elsewhere and is the drag source of placement; the Lights tab shows the key light of the art direction and the scene's additional lights.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(scene_composition)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Scene hierarchy, tile layers and document hierarchy | 40, 56, 300, 460 | 40, 56, 300, 460 | 64, 56, 200, 560 |
| Asset browser, tilesets and biomes | 40, 521, 300, 535 | 40, 521, 300, 223 | rail: 40, 56, 24, 560 |
| DOC group | 345, 56, 1230, 755 | 345, 56, 676, 443 | 269, 56, 526, 435 |
| Viewport | 345, 80, 1230, 731 | 345, 80, 676, 419 | 269, 80, 526, 411 |
| Timeline, tile editor, scatter rules and log | 345, 816, 1230, 240 | 345, 504, 676, 240 | 269, 496, 526, 120 |
| Transform, properties and instance overrides | 1580, 56, 340, 420 | 1026, 56, 340, 420 | 800, 56, 200, 560 |
| Terrain rules, collision, snap, scene settings, depth layers and lights | 1580, 481, 340, 575 | 1026, 481, 340, 263 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 300 − 340 = 1230`; DOC height `995 − 240 = 755`; left groups 460 and `995 − 460 = 535`; right groups 420 and `995 − 420 = 575`.
- 1366×768: no collapse step. Centre width `1316 − 640 = 676`; DOC height `683 − 240 = 443` (viewport 419, above the floor); left groups 460 and `683 − 460 = 223`; right groups 420 and `683 − 420 = 263`. No clamp applies (each first group is at most `683 − 120 = 563`).
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `984 − 24 − 200 − 5 − 5 − 200 − 24 = 526`; DOC height `560 − 120 − 5 = 435`. Splitters: x 264 to 269, x 795 to 800, y 491 to 496. The viewport is 526 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Mode (segmented, session: Place, Tiles, Terrain, Scatter, Collision; it selects the active tool family and the panel that owns its options), Grid (`local:`; the grid of the active tile layer, read from `qry:tilelayer.get`; orthogonal, isometric or hexagonal), Active tile layer (`cmd:selection.set` with the layer), Snap (grid, terrain surface, none; `cmd:scene.snap_set`), Grid size, Duplicate (`cmd:scene.object_duplicate`), Delete (`cmd:scene.object_delete`), Depth view (`cmd:viewport.set_inspect` with the depth band selector), Isolate layer (`cmd:viewport.isolate`), LOD view (`cmd:viewport.set_overlays` shows LOD tier colours), Wind zones toggle, Bake scatter tile (`cmd:scatter.bake_tile`).
- **Tool strip:** Select, Move, Rotate, Scale (object transform gizmo; the same gizmo modes as geometry editing, session value), Brush scatter (paint an override, section 4), Tile brush, Tile fill, Tile rectangle, Tile eraser, Pin region and Collider vertex (the tile and collision tools are session tools whose strokes end in the commands of `panels/scene-tile-editor.md` and `panels/scene-collision-editor.md`), Pan, Zoom. Play scene (`local:` transport of the scene timeline, no command) and Render scene (`cmd:workspace.activate` for `ui:ws.export_compilation` with this scene as the export source, section 4) are tool-options items.
- **Status bar:** object count, instance and shared-instance counts (`qry:scene.resolved_stats`), scatter members computed (derived), active layer cell count, cell under the pointer (`qry:tilelayer.convert_coords`), nesting depth of the focused scene, LOD tier counts, scene extent in metres, playhead time.

Placement is not a toolbar button: it is a drag from the asset browser (section 6) or the keyboard placement of section 9.

## 4. Task-specific tools

- **Scene hierarchy** (`ui:panel.scene_hierarchy`): the scene's objects in order, with groups for scatter rules, terrains and manual objects. Additional point and spot lights are scene objects of kind `SceneObjectKind::Light` and are listed in the manual objects group. The key light is the art direction's `LightConvention` and is not a scene object (ADR-0417; rulings-r1 R9.1, which supersedes ADR-0132 on lights). Scatter members appear as collapsed groups with a derived badge; their individual edits go through the override path, not the stored tree.
- **Scatter rules** (`ui:panel.scatter_rules`): rule list, density, spacing, environmental filters (slope, height, biome weights), exclusion radius and target. Each change is `cmd:scatter.rule_update`.
- **Scatter brush**: paints a `DerivationKey`-addressed override (a `DerivationKey` whose `root` is `ScatterRule(id)`, rulings-r1 R3.2; add, remove, or scale a member); one `cmd:scatter.override_set` per brush stroke on release.
- **Biomes** (`ui:panel.biomes`): biome definitions with their ramps and tags; `cmd:biome.update` on commit.
- **Depth inspection**: the viewport shows one depth band at a time (band selector in the tool bar); the depth partition is the scene's `LayerPartition` (ENV).

- **Tile layers** (`ui:panel.scene_tile_layers`): layers with their grid kind, size and rule kit; several layers may use different grid configurations in one scene (`cmd:tilelayer.create`, `cmd:tilelayer.convert`, `cmd:tilelayer.reorder`, `cmd:tilelayer.set_properties`). A layer stores terrain intent plus explicit tiles, never resolved tiles (S17 of the integration ledger).
- **Tile editor** (`ui:panel.scene_tile_editor`) and the tile tools: Tile brush, Fill, Rectangle, Eraser and Pin region edit cells of the active layer; each stroke is one `cmd:tilelayer.edit_cells`, one `cmd:tilelayer.fill` or one `cmd:tilelayer.pin_region` on release; the ghost cell is session. Adjacency is resolved by the rule kit after the edit; the viewport marks unresolved cells with a warning cue and the tile editor lists them.
- **Terrain and tile rules** (`ui:panel.scene_terrain_rules`): rule kits, the 3 × 3 neighbour matrix and weighted variants of a rule, preview of coverage (`qry:tilerule.preview`), validation (`qry:tilerule.validate`); commands `cmd:tilerule.kit_create`, `cmd:tilerule.kit_update`, `cmd:tilelayer.set_kit`. Variant weights are shown as numbers and bars.
- **Collision** (`ui:panel.scene_collision_editor`): shape list and vertex editing; vertex drags are `cmd:scene.collider_edit` on release.
- **Instance overrides** (`ui:panel.scene_instance_overrides`): the override list of the selected instance with the asset's value, the override and Reset; Promote to asset and Detach (`cmd:scene.override_set`, `cmd:scene.override_clear`, `cmd:scene.override_promote`, `cmd:scene.instance_detach`). A nested scene is an instance of a scene asset; its template slots are overrides.
- **Snap, align and distribute** (`ui:panel.scene_align_snap`): `cmd:scene.snap_set`, `cmd:scene.object_align`, `cmd:scene.object_distribute`.
- **Scene timeline and playback** (`ui:control.timeline.scene_view` of `ui:panel.timeline`): tracks bound to object properties or clips, camera cuts and keys, markers, loop, transport; scrubbing and playback are session and read `qry:scene.pose`; edits are `cmd:scene.track_add`, `cmd:scene.track_update`, `cmd:scene.camera_set`, `cmd:scene.marker_set`, `cmd:scene.timeline_set`.
- **Depth and parallax** (`ui:panel.depth_layers`): the band list, parallax factor and draw order of each depth band (`cmd:scene.set_layers`, read `qry:scene.layer_plan`); the viewport depth view shows one band and the occlusion order.
- **Render scene**: renders the scene into an image, a sequence or a sprite sheet through an export profile; the workspace hands off to `ui:ws.export_compilation` (`cmd:workspace.activate`) with the scene as source; it has no second render path.

## 5. Components

```
SceneCompositionWorkspace
├─ ToolOptionsBar: Mode, Grid, ActiveLayer, Snap, GridSize, Duplicate, Delete, DepthView, IsolateLayer, LodView, WindToggle, BakeTile, PlayScene, RenderScene
├─ ToolStrip (gizmo, scatter brush, select, pan, zoom)
├─ DockArea
│  ├─ SceneHierarchy / TileLayers / DocumentHierarchy
│  ├─ AssetBrowser / Tilesets / Biomes
│  ├─ Viewport (scene, grid, depth bands, LOD colours, placement ghost, camera frames, collision shapes)
│  ├─ Timeline (scene view) / TileEditor / ScatterRules / Log
│  ├─ Transform / Properties / InstanceOverrides
│  └─ TerrainRules / Collision / SnapAlign / SceneSettings / DepthLayers / Lights
└─ StatusBar
```

## 6. Interaction state diagram (main task: place an asset)

Pointer placement: `Idle` → (drag an asset from the asset browser over the viewport) `Dragging` (ghost instance at the snapped position; the ghost is session-only) → (release over the viewport) `Placed` (one `cmd:scene.object_add`) → `Idle`. Release outside the viewport or Escape returns to `Idle` with no command.

Keyboard placement (section 9) uses the same ghost and the same states: `Idle` → (P) `Dragging` with the ghost at the keyboard cursor → (Enter) `Placed` → `Idle`; (Escape) → `Idle`.

Snap: with Terrain surface snap, the ghost's height is the terrain height at the position (bilinear sample, ADR-0704); the value is computed by `qry:terrain.sample` on every move.

## 7. Operations

### 7.1 Placement and transform
- Object transform on release: `cmd:scene.object_update` with the new transform. The transform is a `Transform` (GEO); scale must be positive; a non-positive scale is refused in the field with `err:workspace.invalid_transform`, and no command is built.
- Duplicate: `cmd:scene.object_duplicate` with the offset of one grid cell in x.

### 7.2 Scatter overrides
- A brush stroke collects the `DerivationKey`s (root `ScatterRule`) of members under the brush; on release one `cmd:scatter.override_set` records the override set. Members are not stored: the override records only the changes (ADR-0701).
- Clear override: `cmd:scatter.override_clear` for the selected members.

### 7.3 Depth and LOD inspection
- Depth view changes only the viewport display (`cmd:viewport.set_inspect`); the canonical output is unchanged.
- LOD view shows the tier of each object (`LodMode::Approximate` in the viewport; exports always use exact LOD, ADR-0707). The status bar states the mode.

### 7.4 Keyboard placement
1. In the asset browser the user selects an asset (arrow keys, Enter selects it).
2. P starts placement: the ghost appears at the viewport's keyboard cursor, which starts at the centre of the visible viewport, snapped by the current snap rule (terrain-surface snap samples the height with `qry:terrain.sample`).
3. Arrow keys move the ghost by one grid cell; Shift with an arrow moves it by ten cells. Each key press is a session update of the ghost only.
4. Enter commits one `cmd:scene.object_add` at the ghost position. Escape cancels with no command.
5. Placement reaches the scene hierarchy as a new object, selected.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Drag asset release, or keyboard placement Enter | `cmd:scene.object_add` | one entry |
| Transform release | `cmd:scene.object_update` | one entry |
| Arrow nudge burst (section 9) | `cmd:scene.object_update` once per burst | one entry |
| Duplicate | `cmd:scene.object_duplicate` | one entry |
| Delete | `cmd:scene.object_delete` | one entry |
| Scatter rule field commit | `cmd:scatter.rule_update` | one entry |
| New scatter rule | `cmd:scatter.rule_create` | one entry |
| Delete scatter rule | `cmd:scatter.rule_delete` | one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Scatter brush release | `cmd:scatter.override_set` | one entry |
| Clear scatter override | `cmd:scatter.override_clear` | one entry |
| Bake scatter tile | `cmd:scatter.bake_tile` | one entry |
| Biome field commit | `cmd:biome.update` | one entry |
| Key light edit (Lights panel) | `cmd:artdir.set_light` (ART, `_interfaces.md` §1; ADR-0417); the panel reads the key light with `qry:artdir.key_light` (ART, `rendering/art-direction/commands-artdir.md`, rulings-r1 R5.9) | one entry; the key light has no add or delete |
| Additional point or spot light add | `cmd:scene.object_add` with a `SceneObjectKind::Light` payload (ENV, `environments/commands-scene.md`; rulings-r1 R9.1) | one entry |
| Additional light move, edit or delete | `cmd:scene.object_move`, `cmd:scene.object_update` or `cmd:scene.object_delete` on the light object | one entry each |
| Select all lights of the active scene | `cmd:selection.set` with `SelectionScope::AllLights` (`SelectionTarget::SceneObject` per light) | none (session) |
| Depth band, isolate, LOD view, overlays | `cmd:viewport.set_inspect`, `cmd:viewport.isolate`, `cmd:viewport.set_overlays` | none (session) |
| Selection | `cmd:selection.set` | none (session) |
| Scene fields (name, extent, wind, chunking) | `cmd:scene.rename`, `cmd:scene.set_extent`, `cmd:scene.set_wind`, `cmd:scene.set_chunking` | one entry each |
| Tile layer create, convert, reorder, property edit | `cmd:tilelayer.create`, `cmd:tilelayer.convert`, `cmd:tilelayer.reorder`, `cmd:tilelayer.set_properties` | one entry each |
| Tile stroke, fill or pin release | `cmd:tilelayer.edit_cells`, `cmd:tilelayer.fill`, `cmd:tilelayer.pin_region` | one entry per stroke |
| Rule kit edit, kit choice for a layer | `cmd:tilerule.kit_update`, `cmd:tilerule.kit_create`, `cmd:tilelayer.set_kit` | one entry each |
| Collider vertex release | `cmd:scene.collider_edit` | one entry |
| Override set, reset, promote, detach | `cmd:scene.override_set`, `cmd:scene.override_clear`, `cmd:scene.override_promote`, `cmd:scene.instance_detach` | one entry each |
| Snap setting, align, distribute | `cmd:scene.snap_set`, `cmd:scene.object_align`, `cmd:scene.object_distribute` | one entry for align and distribute; snap is a setting entry |
| Track, key, camera, marker, duration edits | `cmd:scene.track_add`, `cmd:scene.track_update`, `cmd:scene.track_move`, `cmd:scene.track_remove`, `cmd:scene.camera_set`, `cmd:scene.marker_set`, `cmd:scene.timeline_set` | one entry each |
| Scrub, play, pause, loop toggle | `qry:scene.pose` (reads) | none (session) |
| Depth band edit | `cmd:scene.set_layers` | one entry |
| Group, ungroup | `cmd:scene.object_group`, `cmd:scene.object_ungroup` | one entry |
| Render scene | `cmd:workspace.activate` (hand-off to export) | none |
| Cancel a running job (scatter bake, rule resolve, render preview) | `cmd:job.cancel` | none |

## 9. Focus and keyboard

- Opening the workspace focuses the viewport. Q switches to Select; W, E and R set the gizmo mode to Move, Rotate and Scale (the gizmo key rule of `shared-rules.md`, ADR-0976).
- **Arrow nudges.** Arrow keys nudge the selected object by one grid cell. A burst of arrow presses is one nudge: it commits one `cmd:scene.object_update` when a non-arrow input arrives or when the burst's 500 ms timer ends with no further arrow press (index section 18, decision D-5). Each press sets the keyed timer `ui.nudge_burst` by `cmd:app.timer_set` in its own transaction (index section 18); the `Command::App(AppCommand::Tick { now })` that reaches the deadline moves the accumulated steps to `UiState.nudge_due`, and the boundary submits `cmd:scene.object_update` from them as its own envelope.
- **Placement.** P starts keyboard placement (section 7.4). Enter in placement commits; Escape cancels.
- Delete removes the selected objects through `cmd:scene.object_delete`.
- Tile tools while the viewport has focus and a tile layer is active: B Tile brush, F Fill, R Rectangle, E Eraser, I Pin region (pixel editor-style tool letters; they apply only while the Tiles mode is active, otherwise the letter keeps its meaning, as the gizmo key rule of `shared-rules.md` states). `[` and `]` change the brush size; X cycles the active tile variant.
- Keymap context `Workspace:scene_composition` holds the defaults of this workspace (rebindable with `cmd:prefs.keymap_bind`; conflict domain this context and `Global`): Ctrl+G group, Ctrl+Shift+G ungroup, Space play and pause the scene timeline when the Timeline has focus, Home and End move the playhead to the start and end, Alt+Left and Alt+Right step the playhead by one frame. Panel chords are in the panel files under `Panel:<id>`; no chord is added to `Global` or `Canvas` (`REQ-UI-2207`). The browser profile uses none of Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab and F5.
- Tab order: scene hierarchy, viewport, timeline group, right upper group, right lower group, left lower group, scatter rules fields, transform fields.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The asset browser, tilesets and biomes group of the left dock and the terrain, collision, snap, scene settings, depth and lights group of the right dock become 24-point rails at the window edges; their panels open as 200 × 560 overlays. The scene hierarchy group stays in the left dock at full height and the transform group stays in the right dock at full height.
- `H` minimal (640 to 719): step 3. The timeline, tile editor, scatter rules and log group is 120 high; the timeline then shows its ruler and 3 track rows and the tile editor shows its tools only; the group's panels open as overlays from the tab strip.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical. Large scenes are bounded by ENV's chunking; the browser uses the same chunk schedule. LOD approximations are viewport-only in both hosts (ADR-0707).

## 12. End-to-end walkthrough (forest, steps 1 to 5)

1. The user activates the workspace (`cmd:workspace.activate`). The hierarchy shows the forest scene with a terrain and two scatter rules.
2. The user drags a rock asset from the browser onto the viewport: the ghost follows the terrain height; release emits `cmd:scene.object_add`. Alternatively the user selects the rock in the browser, presses P, moves the ghost with the arrow keys and presses Enter (section 7.4).
3. The user raises the tree density in the scatter rules panel: `cmd:scatter.rule_update` on commit; members are recomputed as derived data.
4. The user paints a clearing with the scatter brush: `cmd:scatter.override_set` on release; the cleared members are shown as overridden.
5. The user switches Depth view to the far band to inspect; the canonical export is unchanged.

## 13. Requirements and acceptance criteria

### REQ-UI-740 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-740.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("scene_composition")].
do := [open_workspace("ws.scene_composition")].
expect := [region_rect("scene_hierarchy_tile_layers_document", 1920, 1080) == rect(40, 56, 300, 460), region_rect("scene_hierarchy_tile_layers_document", 1366, 768) == rect(40, 56, 300, 460), region_rect("scene_hierarchy_tile_layers_document", 1024, 640) == rect(64, 56, 200, 560), region_rect("asset_browser_tilesets_biomes", 1920, 1080) == rect(40, 521, 300, 535), region_rect("asset_browser_tilesets_biomes", 1366, 768) == rect(40, 521, 300, 223), region_rect("asset_browser_tilesets_biomes", 1024, 640) == rect(40, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(345, 56, 1230, 755), region_rect("doc_group", 1366, 768) == rect(345, 56, 676, 443), region_rect("doc_group", 1024, 640) == rect(269, 56, 526, 435), region_rect("viewport", 1920, 1080) == rect(345, 80, 1230, 731), region_rect("viewport", 1366, 768) == rect(345, 80, 676, 419), region_rect("viewport", 1024, 640) == rect(269, 80, 526, 411), region_rect("timeline_tile_editor_scatter_log", 1920, 1080) == rect(345, 816, 1230, 240), region_rect("timeline_tile_editor_scatter_log", 1366, 768) == rect(345, 504, 676, 240), region_rect("timeline_tile_editor_scatter_log", 1024, 640) == rect(269, 496, 526, 120), region_rect("transform_properties_overrides", 1920, 1080) == rect(1580, 56, 340, 420), region_rect("transform_properties_overrides", 1366, 768) == rect(1026, 56, 340, 420), region_rect("transform_properties_overrides", 1024, 640) == rect(800, 56, 200, 560), region_rect("terrain_collision_snap_settings_depth_lights", 1920, 1080) == rect(1580, 481, 340, 575), region_rect("terrain_collision_snap_settings_depth_lights", 1366, 768) == rect(1026, 481, 340, 263), region_rect("terrain_collision_snap_settings_depth_lights", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-740.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/x-scene-composition.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a); the golden file is `goldens/ui/workspace/scene_composition.<width>x<height>.png`.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("scene_composition", Size)].
golden := stored_golden_image(workspace("scene_composition"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.scene_composition", Size)].
```

### REQ-UI-741 — Placement is one command on release

- **Statement:** A drag from the asset browser emits no command until release, then exactly one `cmd:scene.object_add`.
- **Priority:** must

#### AC-UI-741.1 — One add

- **Criterion:** A drag over the viewport emits 0 commands before release and 1 on release, and the new object's position is the snapped ghost position.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.scene_composition"), asset_selected("asset_browser"), ghost_snapped()].
do := [drag_over_viewport(), release()].
expect := [commands_before_release == 0, commands_on_release == 1, added_object_position == ghost_snapped_position()].
```

### REQ-UI-742 — Terrain snap uses bilinear height

- **Statement:** With terrain surface snap, the ghost height equals the bilinear terrain sample at the ghost's position.
- **Priority:** must

#### AC-UI-742.1 — Height

- **Criterion:** For a terrain with known heights, the ghost height equals the bilinear value computed by `qry:terrain.sample` to within 1e-9 m at 20 sampled positions.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(C, ws.scene.terrain_position_case,
        holds(f64.abs(ws.scene.ghost_height(C) - ws.scene.sample_height(qry:terrain.sample(state(C), document(C), scene(C), terrain(C), x(C), z(C)))) =< 1.0e-9)).
evidence := sampled(gen.TerrainPositionCase, 20).
```

### REQ-UI-743 — Scatter members are never stored by the workspace

- **Statement:** Scatter rule edits and brush strokes store only rules and overrides; the stored object list is unchanged by them.
- **Priority:** must

#### AC-UI-743.1 — Stored list

- **Criterion:** After 20 rule edits and 5 brush strokes, the count of stored scene objects equals its count before, and the canonical encoding changes only in the rules and override sets.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.scene_composition"), stored_scene_objects(), scatter_rules(), scatter_overrides()].
do := [edit_scatter_rule(20), brush_scatter_stroke(5)].
expect := [stored_object_count_after == stored_object_count_before, canonical_changes_outside(["rules", "override_sets"]) == 0].
```

### REQ-UI-744 — Non-positive scale refused

- **Statement:** A scale component of zero or below is refused before a command is built.
- **Priority:** must

#### AC-UI-744.1 — Refusal

- **Criterion:** Entering 0 for a scale component emits 0 commands and shows `err:workspace.invalid_transform`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.scene.scale_commit_count(0.0) == 0 and ws.scene.scale_field_error(0.0) == Err("workspace.invalid_transform")).
evidence := concrete.
```

### REQ-UI-745 — Depth and LOD views leave output unchanged

- **Statement:** Depth band and LOD view settings change the viewport display only; canonical output is byte-identical with the view on and off.
- **Priority:** must

#### AC-UI-745.1 — Byte identity

- **Criterion:** An export or canonical render request for the scene is built and rendered once before and once after setting the depth band to the far band and the LOD view on. The two request hashes are equal, and the two output byte sequences are equal byte for byte.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scene"), requests(["export_request", "canonical_render_request"]), settings(depth_band("far"), lod_view(true))].
do := [build_and_render_request(Request), set_depth_band("far"), set_lod_view(true), build_and_render_request(Request)].
golden := output_bytes_before_setting(Request).
tolerance := exact.
expect := [request_hash_after == request_hash_before, output_bytes_after == output_bytes_before].
```

### REQ-UI-746 — Duplicate offset

- **Statement:** Duplicate places the copy offset by exactly one grid cell in x.
- **Priority:** must

#### AC-UI-746.1 — Offset

- **Criterion:** Duplicating an object at x = 2.0 m with grid cell 0.5 m yields a copy at x = 2.5 m.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.scene.duplicate_x(2.0, 0.5) == 2.5).
evidence := concrete.
```

### REQ-UI-747 — Keyboard reach

- **Statement:** Placement, transform, delete and rule edits are reachable by keyboard.
- **Priority:** must

#### AC-UI-747.1 — Keyboard only

- **Criterion:** A keyboard-only script selects an asset, places it with P, arrow keys and Enter, selects the new object, nudges it, duplicates it and deletes the copy, with zero pointer events. Each step emits the command named in section 8.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.scene_composition"), keyboard_only(true), asset_in_browser("rock")].
do := [select_asset_by_keyboard(), key("P"), arrow_keys(), key("Enter"), select_new_object(), nudge_by_arrow_burst(), duplicate_selected(), delete_copy()].
expect := [pointer_events == 0, commands_issued == [cmd:selection.set(), cmd:scene.object_add(), cmd:selection.set(), cmd:scene.object_update(), cmd:scene.object_duplicate(), cmd:scene.object_delete()]].
```

#### AC-UI-747.2 — Keyboard placement cancel

- **Criterion:** P, four arrow presses and Escape emit no command and leave the object count unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.scene_composition"), object_count(), keyboard_only(true)].
do := [key("P"), arrow_presses(4), key("Escape")].
expect := [commands_emitted == 0, object_count_after == object_count_before].
```

#### AC-UI-747.3 — Arrow burst

- **Criterion:** Ten arrow presses in one burst with a selected object emit exactly one `cmd:scene.object_update` after the burst ends.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.scene_composition"), object_selected()].
do := [arrow_burst(10), end_burst_by_timer()].
expect := [object_update_commands_after_burst == 1].
```

### REQ-UI-748 — Undo of placement

- **Statement:** Undo of a placement removes the object and restores the hierarchy exactly.
- **Priority:** must

#### AC-UI-748.1 — Restore

- **Criterion:** After placement and one undo, the object count and canonical encoding equal the values before placement.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.scene_composition"), object_count(), canonical_encoding_before_placement()].
do := [place_asset(), undo()].
expect := [object_count_after_undo == object_count_before_placement, canonical_encoding_after_undo == canonical_encoding_before_placement].
```

### REQ-UI-749 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-749.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.scene_composition")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

### REQ-UI-1120 — A tile stroke is one command and Escape sends none
- **Statement:** A Tile brush, Fill, Rectangle, Eraser or Pin stroke previews in the viewport as session state and commits exactly one command on release; Escape during the stroke restores the layer and sends nothing.
- **Priority:** must

#### AC-UI-1120.1 — One envelope per stroke
- **Criterion:** A brush stroke over 60 cells sends 1 `tilelayer.edit_cells` envelope on release and adds 1 history entry; the same stroke cancelled with Escape sends 0 envelopes and the layer's canonical encoding equals its value before; a Fill sends 1 `tilelayer.fill` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scene with an isometric tile layer"), tool("tile_brush")].
do := [stroke_cells(60), release(), stroke_cells(60), press_escape(), fill_region()].
expect := [envelopes_named_edit_cells == 1, history_entries_added_by_first_stroke == 1, layer_encoding_after_escape == layer_encoding_before, envelopes_named_fill == 1].
```

### REQ-UI-1121 — Grids of different kinds coexist and convert exactly
- **Statement:** A scene with an isometric layer and an orthogonal layer shows each layer on its own grid; the cell under the pointer and the status bar coordinates come from `qry:tilelayer.convert_coords` for the active layer.
- **Priority:** must

#### AC-UI-1121.1 — Coordinates
- **Criterion:** For 200 pointer positions over a scene with an isometric layer and a hexagonal layer, the status bar cell equals `qry:tilelayer.convert_coords` of the active layer in 200 of 200 cases and switching the active layer changes the grid overlay without sending any command other than `cmd:selection.set`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scene with isometric and hexagonal layers"), pointer_positions(200)].
do := [for_each(Position, hover_and_read_status(Position)), switch_active_layer()].
expect := [status_cell_equals_convert_coords == 200, envelope_names_during_switch == ["selection.set"]].
```

### REQ-UI-1122 — Terrain rule preview equals the resolved result
- **Statement:** The rule preview of a kit and the resolved cells of a layer painted with that kit are equal for the same seed; weighted variants are chosen deterministically by seed.
- **Priority:** must

#### AC-UI-1122.1 — Preview equals result
- **Criterion:** For a kit with variants of weights 60, 30 and 10 and seed 4821, the preview of 400 cells equals the resolved tiles after painting the same 400 cells (0 differences), and painting twice with the same seed gives byte-equal canonical encodings.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("kit with variant weights 60, 30, 10"), seed(4821), cells(400)].
do := [read_preview(), paint_cells(), resolve(), paint_again_in_fresh_copy()].
expect := [preview_differences == 0, encodings_equal_for_two_runs == true].
```

### REQ-UI-1123 — Collision edits commit on release
- **Statement:** A collider vertex drag is session until release and commits one `cmd:scene.collider_edit`; Escape restores.
- **Priority:** must

#### AC-UI-1123.1 — One command
- **Criterion:** A vertex drag over 30 pointer moves sends 1 `scene.collider_edit` envelope on release and 0 during the drag; Escape sends 0 and the collider equals its value before.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("object with a polygon collider")].
do := [drag_vertex(30), release(), drag_vertex(30), press_escape()].
expect := [envelopes_during_drag == 0, envelopes_named_collider_edit == 1, collider_after_escape == collider_before].
```

### REQ-UI-1124 — Instance overrides survive changes of the shared asset
- **Statement:** A per-instance override stays on its instance when the shared asset changes; Reset removes it; the Overrides count of the inspector equals `qry:scene.overrides`.
- **Priority:** must

#### AC-UI-1124.1 — Override kept
- **Criterion:** After changing the tint of the shared asset `Hero`, an instance with the override Tint `#8A5A3B` still resolves Tint `#8A5A3B`, 17 instances without it resolve the new tint, the count shown equals 3 for an instance with 3 overrides, and Reset sends 1 `scene.override_clear` envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scene with 18 instances of Hero, one with 3 overrides")].
do := [change_asset_tint(), read_resolved_tints(), read_overrides_count(), press_reset(1)].
expect := [overridden_instance_tint == "#8A5A3B", other_instances_new_tint == 17, count_shown == 3, envelopes_named_override_clear == 1].
```

### REQ-UI-1125 — Scene playback is session state
- **Statement:** Scrubbing, playing, pausing and looping the scene timeline change no document value and append no history entry; the pose shown equals `qry:scene.pose` at the playhead time.
- **Priority:** must

#### AC-UI-1125.1 — No history
- **Criterion:** After 100 scrubs, 10 play and pause cycles and 5 loop toggles, the history head and the canonical document encoding equal their values before; the pose at 3.200 s equals `qry:scene.pose` at 3 200 000 microseconds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scene with a camera track and a clip track")].
do := [scrub(100), play_pause(10), toggle_loop(5)].
expect := [history_head_after == history_head_before, canonical_encoding_equal == true, pose_equals_query_at_us == 3200000].
```

### REQ-UI-1126 — An asset is edited in isolation and the scene follows
- **Statement:** Open asset (isolate) activates the editing workspace of the asset with the asset selected; the scene document is not changed by the edit and shows the new asset content after the dependency graph propagates it.
- **Priority:** must

#### AC-UI-1126.1 — Propagation
- **Criterion:** Pressing Open asset on `Oak` sends `cmd:workspace.activate` only; after one pixel edit of `Oak` in the drawing workspace the scene document's canonical encoding is byte-equal to its value before and the scene viewport shows the edited pixel in all 14 instances in 14 of 14 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scene with 14 instances of Oak")].
do := [press_open_asset(), edit_one_pixel_of_oak(), read_scene_viewport_instances()].
expect := [envelope_names_for_open == ["workspace.activate"], scene_encoding_equal == true, instances_showing_edit == 14].
```

### REQ-UI-1127 — Keyboard reach of the tile and scene surfaces
- **Statement:** Placement, tile painting, rule editing, collider editing, override editing and timeline editing are reachable without a pointer.
- **Priority:** must

#### AC-UI-1127.1 — Keyboard only
- **Criterion:** A keyboard-only script creates a tile layer, paints 5 cells with the keyboard cursor, assigns a kit, sets one override and adds one camera key with zero pointer events and sends the envelopes of section 8 only.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scene with an asset and a rule kit"), keyboard_only(true)].
do := [create_layer_by_keyboard(), paint_cells_by_keyboard(5), assign_kit_by_keyboard(), set_override_by_keyboard(), add_camera_key_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:tilelayer.create", "cmd:tilelayer.edit_cells", "cmd:tilelayer.set_kit", "cmd:scene.override_set", "cmd:scene.camera_set"]].
```

### REQ-UI-1128 — Every panel of the lower right group is reachable
- **Statement:** The six panels of the right lower group are reachable by the tab strip, the overflow list and `cmd:panel.open`, at all three sizes.
- **Priority:** must

#### AC-UI-1128.1 — Overflow
- **Criterion:** At 1920×1080 the strip shows the first two tabs and the overflow list holds the other 4 in tree order; at 1024×640 all 6 are listed in the overlay of the rail; activating entry k makes tab k active for every k from 0 to 5.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1024, 640), workspace("ui:ws.scene_composition")].
do := [read_overflow_list(), activate_overflow_entry(0), activate_overflow_entry(1), activate_overflow_entry(2), activate_overflow_entry(3), activate_overflow_entry(4), activate_overflow_entry(5)].
expect := [visible_tabs_at_1920 == 2, overflow_entries_at_1920 == 4, tabs_listed_at_1024 == 6, activation_makes_tab_active == true].
```

## 14. Errors

`err:workspace.invalid_transform` (workspace pre-check, inline on the scale field) and the errors of the ENV commands of section 8 (scene, scatter, biome, tile layer, tile rule and override commands), shown inline on the field or row that raised them. A cell the rule kit cannot resolve is a warning row in the Tile editor and a warning cue on the cell in the viewport, never a modal dialog. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Object placement is announced with the asset name and the ghost position in metres; each arrow step announces the new position.
- Keyboard placement and nudging are complete (REQ-UI-747).
- Reduced motion removes the ghost fade; the ghost appears at its position at once, and the scene playback jumps frame to frame without interpolation of the camera glide.
- Tile cells under the keyboard cursor are announced with the cell coordinates and the tile name; unresolved cells have a text label and glyph as well as the warning colour; the Overrides count is text.

## 16. Test identifiers

### TEST-UI-740 — Layout, placement and keyboard reach

- **Verifies:** AC-UI-740.1, AC-UI-741.1, AC-UI-747.1, AC-UI-747.2, AC-UI-747.3, AC-UI-749.1
- **Method:** ui-interaction

### TEST-UI-741 — Stored list and undo of placement

- **Verifies:** AC-UI-743.1, AC-UI-748.1
- **Method:** integration

### TEST-UI-742 — Terrain snap, scale refusal and duplicate offset

- **Verifies:** AC-UI-742.1, AC-UI-744.1, AC-UI-746.1
- **Method:** unit

### TEST-UI-743 — Golden screenshots and canonical output identity

- **Verifies:** AC-UI-740.2, AC-UI-745.1
- **Method:** golden-image

### TEST-UI-1120 — Tile strokes, grids and rule preview
- **Verifies:** AC-UI-1120.1, AC-UI-1121.1, AC-UI-1122.1
- **Method:** ui-interaction

### TEST-UI-1123 — Collision, overrides, playback and isolation
- **Verifies:** AC-UI-1123.1, AC-UI-1124.1, AC-UI-1125.1, AC-UI-1126.1
- **Method:** integration

### TEST-UI-1127 — Keyboard reach and tab overflow
- **Verifies:** AC-UI-1127.1, AC-UI-1128.1
- **Method:** ui-interaction
