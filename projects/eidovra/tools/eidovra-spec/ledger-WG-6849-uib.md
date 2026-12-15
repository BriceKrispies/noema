# Ledger WG-6849, UI agent `uib` (material and lighting, scene composition, asset management, export, cross-workspace)

Task-ID: WG-6849. Brief: `docs/briefs/expansion-2026-12-12.md` sections 5, 6, 7, 9 (MCP activity view) and 11. This file is phase A: mockups, workspace inventory, decisions and owner questions. Phase B adds the frontend files, the checks against the conformance checklist of `uia` and the coverage table.

Mockups are drawn by a generator that uses only the thirteen chrome values of `mockups/index.md` section 1; artwork fills are sample content. Region edges equal the rectangle tables below (1920×1080). The 1366×768 and 1024×640 tables are phase B, derived with `index.md` section 11 and the collapse rules of `index.md` section 10.

## 1. Mockups drawn (phase A)

All files are in `spec/frontend/mockups/`, 1920×1080, callouts 1 to 10 with callout 10 on the status bar. The existing mockups are not replaced.

| File | Workspace | Replaces or extends | Left dock | Centre bottom | Right dock |
|---|---|---|---|---|---|
| `x-material-lighting.svg` | `ui:ws.material_lighting` (new) | new; `material-palette.svg` stays the palette and pattern workspace | 300; groups 460 and 535 | 240 | 340; groups 480 and 515 |
| `x-scene-composition.svg` | `ui:ws.scene_composition` | `scene-composition.svg` | 300; 460 and 535 | 240 | 340; 480 and 515 |
| `x-asset-management.svg` | `ui:ws.asset_management` (new) | new; `asset-variations.svg` stays the variation-set workspace | 380; 640 and 355 | 300 | 340; 500 and 495 |
| `x-export-compilation.svg` | `ui:ws.export_compilation` | `export-compilation.svg` | 300; 460 and 535 | 280 | 380; 520 and 475 |
| `x-mcp-activity.svg` | `ui:ws.mcp_activity` | `mcp-activity.svg` | 340; 480 and 515 | 320 | 360; 500 and 495 |
| `x-global-search-progress.svg` | cross-workspace overlays on the drawing workspace | new | n/a | n/a | n/a |

Rectangles (x, y, width, height at 1920×1080; the DOC group includes its 24-point strip, the viewport is the body):

| Region | material_lighting | scene_composition | asset_management | export_compilation | mcp_activity |
|---|---|---|---|---|---|
| Left top group | 40, 56, 300, 460 | 40, 56, 300, 460 | 40, 56, 380, 640 | 40, 56, 300, 460 | 40, 56, 340, 480 |
| Left bottom group | 40, 521, 300, 535 | 40, 521, 300, 535 | 40, 701, 380, 355 | 40, 521, 300, 535 | 40, 541, 340, 515 |
| DOC group | 345, 56, 1230, 755 | 345, 56, 1230, 755 | 425, 56, 1150, 695 | 345, 56, 1190, 715 | 385, 56, 1170, 675 |
| Viewport | 345, 80, 1230, 731 | 345, 80, 1230, 731 | 425, 80, 1150, 671 | 345, 80, 1190, 691 | 385, 80, 1170, 651 |
| Centre bottom group | 345, 816, 1230, 240 | 345, 816, 1230, 240 | 425, 756, 1150, 300 | 345, 776, 1190, 280 | 385, 736, 1170, 320 |
| Right top group | 1580, 56, 340, 480 | 1580, 56, 340, 480 | 1580, 56, 340, 500 | 1540, 56, 380, 520 | 1560, 56, 360, 500 |
| Right bottom group | 1580, 541, 340, 515 | 1580, 541, 340, 515 | 1580, 561, 340, 495 | 1540, 581, 380, 475 | 1560, 561, 360, 495 |

The scene and MCP rows keep the sizes of the existing workspaces, so their `preset()` trees change only in tab content. The export workspace changes shape (left dock gains a second group; right dock 380 wide) and so does a new tree.

### 1.1 Proposed dock trees (content of each group, in tree order; first tab active unless noted)

| Workspace | Left top | Left bottom | DOC | Centre bottom | Right top | Right bottom |
|---|---|---|---|---|---|---|
| `material_lighting` | `ui:panel.material_channels`, `ui:panel.materials` | `ui:panel.asset_browser`, `ui:panel.palettes` | `ui:panel.viewport` (split view: channel pane and lit pane) | `ui:panel.light_animation`, `ui:panel.lighting_conditions`, `ui:panel.log` | `ui:panel.lights`, `ui:panel.channel_brush`, `ui:panel.properties` | `ui:panel.lighting_bake`, `ui:panel.performance`, `ui:panel.revision_history` |
| `scene_composition` | `ui:panel.scene_hierarchy`, `ui:panel.tilemap_layers`, `ui:panel.document_hierarchy` | `ui:panel.asset_browser`, `ui:panel.tilesets`, `ui:panel.biomes` | `ui:panel.viewport` | `ui:panel.scene_playback`, `ui:panel.scatter_rules`, `ui:panel.log` | `ui:panel.transform`, `ui:panel.properties`, `ui:panel.scene_settings`, `ui:panel.lights` | `ui:panel.terrain_rules`, `ui:panel.collision_shapes`, `ui:panel.depth_layers` (Performance moves to Window > Panels and the overflow list) |
| `asset_management` | `ui:panel.asset_browser` | `ui:panel.asset_collections`, `ui:panel.asset_tags`, `ui:panel.asset_filters` | `ui:panel.viewport` (preview and revision compare) | `ui:panel.asset_dependencies`, `ui:panel.asset_batch`, `ui:panel.jobs`, `ui:panel.log` | `ui:panel.properties`, `ui:panel.asset_variants` | `ui:panel.revision_history`, `ui:panel.asset_health` |
| `export_compilation` | `ui:panel.export_profiles`, `ui:panel.export_pipelines` | `ui:panel.document_hierarchy`, `ui:panel.asset_browser` | `ui:panel.viewport` (atlas preview) | `ui:panel.export_loss`, `ui:panel.export_validation`, `ui:panel.jobs`, `ui:panel.performance` | `ui:panel.export_settings`, `ui:panel.atlas_packing`, `ui:panel.export_naming` | `ui:panel.engine_sync`, `ui:panel.log` |
| `mcp_activity` | `ui:panel.agent_sessions`, `ui:panel.mcp_operations` (shown active), `ui:panel.mcp_capabilities` | `ui:panel.jobs`, `ui:panel.log` | `ui:panel.viewport` (base against agent branch) | `ui:panel.agent_changes` | `ui:panel.revision_history`, `ui:panel.properties` | `ui:panel.agent_permissions`, `ui:panel.diagnostics` |

Existing registry rows are reused wherever one fits (asset browser, materials, palettes, lights, properties, revision history, jobs, log, performance, scene hierarchy, scatter rules, depth layers, tilesets, biomes, export settings, agent panels). The new panel ids above are proposals; each needs a registry row (`application-shell/panel-registry.md`, owned by the architecture agent: request R-2 below) and a panel file under `spec/frontend/panels/` (file names are settled in phase B).

Tab counts. A group of four tabs of 12-point text needs about 340 points at 1920×1080 and fits the 340-point docks; a fifth tab goes to the overflow list of the group (the shell's tab overflow, `application-shell/docking.md`). This is why Performance leaves the scene right-bottom group in the drawing.

### 1.2 Callouts

`x-material-lighting.svg`: 1 channel, view and condition selectors with sync and auto-generate toggles and the Bake lighting action. 2 Material channels tab (channel inspector: visibility, thumbnail, sync, origin painted, generated, colour or custom). 3 Channel view pane (normal channel with the brush cursor and its tilt readout). 4 Lit preview pane (session only; the artwork is unchanged). 5 Light handle with its attenuation radius in the viewport. 6 Light animation tab (tracks, keys, playhead). 7 Lights list (key light of the art direction, point, spot, ambient). 8 Light controls (colour, intensity, radius, falloff, shadows, banded shading). 9 Lighting bake tab (target layer, palette, dither, ramp steps; "source channels and lights are not changed"). 10 Status bar with channel count, light count, preview cost and the unchanged-artwork note.

`x-scene-composition.svg`: 1 Mode chips (Place, Tiles, Terrain, Scatter, Collision), grid, snap, layer and rule selectors, Play scene and Render scene. 2 Scene hierarchy with badges (animated, depth, grid A and B, shared, overrides, template, derived). 3 Tilemap layers (isometric grid A and orthogonal grid B on different layers). 4 Tile brush ghost cell on the isometric grid. 5 Camera frame with its animated range. 6 Scene playback tab (transport and tracks for camera, clip, emitter, light). 7 Terrain rules tab (3 × 3 neighbour matrix and weighted variants). 8 Collision shape drawn in the viewport. 9 Depth layers tab (parallax). 10 Status bar with instance, shared and member counts and the playhead.

`x-asset-management.svg`: 1 Search field with filter chips, sort, view and thumbnail size, Compare, Batch and New asset. 2 Asset grid with state badges (shared, variant, unused, missing). 3 Collections tab with smart collections (Unused, Missing references, Changed externally). 4 Viewport in compare mode (revision 12 against revision 14, difference readout). 5 Dependencies tab (Uses and Used by, missing reference in the error colour). 6 Batch operations tab (the affected-asset preview is shown before any run). 7 Properties with inherited values marked. 8 Revision history with Compare, Restore and Pin. 9 Asset health tab (unused and missing references with Repair). 10 Status bar with counts.

`x-export-compilation.svg`: 1 Profile and pipeline selectors, dry-run toggle and Validate. 2 Export profiles tab (and the Export pipelines tab with its three steps). 3 Atlas preview in the viewport with trim bounds, selected sprite and the packing summary. 4 Atlas packing tab. 5 Loss report table (feature, target, outcome, affected). 6 Validation tab with its count. 7 Targets, sources and destination of Export settings with the conflict line. 8 Engine sync tab (external change flagged, never overwritten silently). 9 Export action. 10 Status bar with job, profile and validation state.

`x-mcp-activity.svg`: 1 Cancel call, Pair browser, Close session and Promote in the tool-options bar. 2 Capabilities tab (the discoverable tool and schema list of one session). 3 Operations table and open transactions. 4 Preview of an open transaction (operations, targets, effect, reversibility, affected assets). 5 Comparison viewport (base against agent branch). 6 Accept and Reject of a transaction. 7 Revision history of the branch. 8 Agent permissions (read only). 9 Promote. 10 Status bar with host, sessions, running calls and open transactions.

`x-global-search-progress.svg`: 1 Workspace switcher strip (Draw, Animate, Rig, Graph, 3D, Material, Scene, Assets, More). 2 Palette query field. 3 Scope chips (All, Commands, Assets, Objects, Settings, Help). 4 Grouped results (Commands, Assets, Scene objects, Settings). 5 Error toast with code and Show in Log. 6 Progress toast with percentage and Cancel. 7 Warning toast with Open. 8 Information toast. 9 Status bar job item. 10 Status bar.

### 1.3 Differences from the existing mockups

| Existing | Difference in the `x-` drawing |
|---|---|
| `scene-composition.svg` | Tool-options bar gains mode chips and grid selector; hierarchy shows tilemap layers with their grid and shared, override, nested and derived badges; viewport shows an isometric tile grid, camera frame and collision shape; centre-bottom group opens on Scene playback; right-bottom group opens on Terrain rules and gains Collision; Lights moves to the right-top group. |
| `export-compilation.svg` | Left dock splits into profiles and pipelines above the document and asset trees; the lower centre group holds Loss report and Validation before Jobs; right dock is 380 wide and gains Atlas packing and Naming; right-bottom group holds Engine sync. |
| `mcp-activity.svg` | Left group gains a Capabilities tab and open transactions; Agent changes shows a preview of an open transaction with Accept and Reject; the tool-options bar gains Cancel call. |
| `material-palette.svg` | Not replaced. `x-material-lighting.svg` is a separate workspace. |
| `asset-variations.svg` | Not replaced. `x-asset-management.svg` is a separate workspace. |

## 2. Owner questions (hard to reverse)

| OQ | Subject | Why hard to reverse | Options | Recommendation |
|---|---|---|---|---|
| OQ-6849-uib-1 | Two new built-in workspace ids, `material_lighting` and `asset_management` | `WorkspaceId` strings are keys of the persisted `Preferences::builtin_layouts` and of user presets (ADR-0994); renaming after release orphans stored layouts. | (a) two new ids and keep `material_palette` for palettes and patterns; (b) fold lighting into `material_palette` and asset management into `asset_variations`; (c) fold both into `scene_composition` and `export_compilation`. | (a). A palette task and a lighting task need different panels and different default sizes; folding overloads one workspace, which the brief section 11 forbids. The cost is two ids and two presets. |
| OQ-6849-uib-2 | Global search scope and result kinds | `qry:ui.palette_search` is public (MCP). Adding scopes changes its request and response. | (a) one palette, scope chips, `qry:ui.palette_search` gains `scope` and returns typed rows (command, asset, scene object, setting, panel, help); (b) a second query `qry:ui.search` for non-command rows and a second overlay. | (a). One overlay and one query keep a single matching function (ADR-0971, one scoring rule). A non-command row is a `CommandRef` of an existing navigation command (`cmd:asset.reveal`, `cmd:selection.set`, `cmd:workspace.activate`) so the palette still only dispatches commands. |
| OQ-6849-uib-3 | Keymap context for a workspace | The stored keymap record sorts by (context, chord, command) and the contexts today are `Global`, `Canvas`, `Timeline`, `Timeline:<kind>`, `Hold`. A new context value is a saved-format addition. | (a) add `Workspace:<id>` and `Panel:<id>` contexts, resolved most specific first, below the modal and tool levels; (b) no workspace contexts, workspaces reuse `Global`, so two workspaces cannot bind one chord to different commands. | (a). Specialised workspaces need local chords (for example `K` for keyframe in animation and for a light key in lighting) without taking them from drawing. The record keeps its fold and sort rule; only the context vocabulary grows, and readers of an older record ignore unknown contexts. |
| OQ-6849-uib-4 | Persisted workspace preference shape | The brief asks for configurable layouts and persistent preferences; the persisted `builtin_layouts` and `user_workspaces` records carry a schema number. | (a) keep schema 1 and add optional per-workspace fields (viewport split mode, last active tab group, panel-local sort and filter state) as an `extras` map ignored by older readers; (b) bump to schema 2 with a migration. | (a). Optional fields with defaults keep every stored record valid and need no migration; the stored layout still holds only the dock tree. Panel-local state that is not layout (search text, selection) stays out of the record. |
| OQ-6849-uib-5 | Batch operation affected-asset preview as a public contract | The preview is the one gate for project-wide operations and is a command and query pair for MCP. Its payload shape is public. | (a) `qry:batch.preview` returns a list of `(asset, change kind, reversible, referrer count)` and a digest; `cmd:batch.run` takes the digest and is refused with `err:batch.stale_preview` if the project changed; (b) the preview is inside `cmd:batch.run` as a dry run only. | (a). A digest makes "what you saw is what runs" checkable by the UI and by an agent and matches the transactional rule of brief section 7. The owner of batch commands is the asset-management slice; I record the UI requirement and send the contract as a request. |

## 3. Reversible decisions taken

| # | Decision | Reason |
|---|---|---|
| D-uib-1 | The default drawing workspace (`pixel_edit`) gets no new panels; every new capability opens in a workspace or an overlay. The only change the drawing workspace gets is the workspace switcher strip and the global search scope chips. | Brief section 11: drawing must not become more cumbersome. |
| D-uib-2 | The workspace switcher strip shows eight built-in workspaces by short names; `More` opens the full list (all built-in and user workspaces). It is the same list as Window > Workspaces; no second source. | One list, two entry points; keeps the strip short at 1366×768. |
| D-uib-3 | Channel view and lit preview share one viewport panel as a split view (session setting), not two panels. | Matches the shell's single `ui:panel.viewport` per document and the existing compare split; sync of zoom and pan already exists (`cmd:viewport.sync_set`). |
| D-uib-4 | Lighting preview conditions are session state; baking is the only write, and writes a new layer. | The artist can preview without changing artwork (brief section 5). |
| D-uib-5 | Every progress toast carries Cancel and uses `cmd:job.cancel`; a toast for a job that cannot be cancelled shows no Cancel and says why in its tooltip. | Brief section 11 (progress and cancellation) and `dialogs-notifications-progress.md` section 4. |
| D-uib-6 | Diagnostics toasts show the error code as monospaced text and never rely on colour alone (code and icon text are always present). | `accessibility/colour-blind.md`. |
| D-uib-7 | The export loss report is a panel, shown before the export runs and kept with the export result; the Export action stays enabled and the report is the gate only when the profile says "Require acknowledging dropped features". | Loss is never silent; blocking by default would stop routine export. |
| D-uib-8 | An external file change in Engine sync is a row with Review change, Overwrite and Import back; nothing is written until one is chosen. | Source data never silently destroyed. |

## 4. Requests to other owners

| # | File and owner | Change | Why |
|---|---|---|---|
| R-1 | `spec/frontend/application-shell/workspaces-presets.md` (architecture agent) | Add `material_lighting` and `asset_management` to the table of section 2 and the trees of section 1.1 above; change `export_compilation`, `scene_composition` and `mcp_activity` trees per section 1.1; update "twelve" to the new count in the index and shell documents. | New workspaces and changed groups. |
| R-2 | `spec/frontend/application-shell/panel-registry.md` | Add registry rows for the proposed panel ids of section 1.1, with titles that fit a tab (`Channels`, `Light animation`, `Conditions`, `Bake`, `Tilemaps`, `Playback`, `Terrain rules`, `Collision`, `Collections`, `Tags`, `Filters`, `Dependencies`, `Batch`, `Variants`, `Health`, `Profiles`, `Pipelines`, `Loss report`, `Validation`, `Atlas packing`, `Naming`, `Engine sync`, `Capabilities`). | Tab fitting at 340 points. |
| R-3 | `spec/frontend/mockups/index.md` | Add section 3 entries for the six `x-` files from section 1.2 and extend REQ-UI-780 to "one `x-` file per new workspace" without renaming the twelve. | The index lists callouts. |
| R-4 | `spec/frontend/application-shell/menus-*.md` | Add Material, Asset and Export entries (or rows under Tools and File) that open the new workspaces; add the switcher strip to `window-and-chrome.md`. | Reachability. |
| R-5 | `spec/editor/pixel-editor/shortcuts/index.md` | Add the `Workspace:<id>` and `Panel:<id>` contexts (OQ-6849-uib-3). | Keymap vocabulary. |
| R-6 | `spec/frontend/application-shell/command-palette.md` | Add scopes and typed result rows (OQ-6849-uib-2). | Global search. |

## 5. Suggestions for the conformance checklist (to `uia`)

1. Every workspace file states, besides rectangles at the three sizes, the tab count per group and the overflow rule, because 340-point docks hold four tabs of average title length.
2. Every panel file lists the six states (empty, loading, error, disabled, stale, partial) with the exact text of each, not only empty and error.
3. Every destructive or project-wide action names its preview (what changes, how many assets) and its undo.
4. Every panel control row names its command or query, and the checklist test confirms that the command exists in `commands.md` or the owner's file (MCP parity).
5. Every new panel needs a keyboard section with the tab order and the context for keymap binding (see OQ-6849-uib-3).
6. A cross-workspace consistency table: where a concept appears in several workspaces (the light list, the asset browser, the timeline) it is one panel id, not a copy.
7. Mockup rule: file name `x-<workspace>.svg`, callout 1 primary action, callout 10 status bar, closed palette of thirteen chrome values.

## 6. Phase B plan (not yet done)

Phase B writes `spec/frontend/workspaces/` files for `material_lighting` and `asset_management`, the updated sections of `scene_composition`, `export_compilation` and `mcp_activity` (as the owner of those new sections), the panel files named in section 1.1, and the cross-workspace documents (global search extension, shortcuts, workspace switching, progress and cancellation, diagnostics presentation); then fills the coverage table (brief section 11 bullet, authoritative id, frontend id, MCP command or query, acceptance criterion) and binds every control to an existing command or query.
