# Ledger WG-6849 uib, phase B

Branch `wg-6849-uib-b` from master 630b441. Spec only. Requests to other owners: `requests-WG-6849-uib-b.md`. Phase A ledger: `ledger-WG-6849-uib.md`.

## 1. What changed

- `application-shell/workspaces-presets.md`: new trees for `scene_composition` and `export_compilation` (delegated by the integrator). `material_lighting`, `asset_management` and `mcp_activity` trees are as the integrator left them.
- Workspace files with rectangle tables at three sizes and arithmetic, toolbars, event-to-command tables, `Workspace:<id>` keymap contexts, walkthroughs and REQ blocks: `material-lighting.md` (REQ-UI-1100 to 1105), `asset-management.md` (1110 to 1117, 1478, 1479), `scene-composition.md` (1120 to 1128), `export-compilation.md` (1130 to 1136), `mcp-activity.md` (1140 to 1144), new `cross-workspace-ui.md` (1150 to 1158).
- Panel files brought to the checklist (window sizes, six states with exact text, disabled reasons, virtualization, keymap, accessibility): 29 files, REQ-UI-1200 to 1205, 1220 to 1231, 1240 to 1250.
- Batch plan: the modal is now the Plan view of `ui:panel.dependencies` (`ui:control.dependencies.plan`), so CL-W-15 holds; the alias heading stays until request R-2 lands.
- Mockups regenerated to the new trees; `mockups/x-index-uib.md`.

## 2. Coverage table (brief sections 6, 7, 9, 11, 12 for uib workspaces)

| Concept | Authoritative spec | Frontend id | MCP or command | Acceptance criterion |
|---|---|---|---|---|
| Channel inspector, painting, view modes | rendering/material-lighting.md | `ui:panel.gen_material_channels` | `cmd:channel.*`, `qry:channel.*` | AC-UI-1200.1, AC-UI-1100.* |
| Light controls, presets, preview | rendering/material-lighting.md | `ui:panel.gen_lighting`, `ui:panel.lights` | `cmd:lighting.*`, `qry:lighting.*` | AC-UI-1201.1, 1203.1 |
| Bake and links | rendering/material-lighting.md | `ui:panel.gen_bake` | `cmd:lighting.bake`, `cmd:lighting.rebake` | AC-UI-1202.1 |
| Scene hierarchy, nesting, instances | environments/ | `ui:panel.scene_hierarchy`, `ui:panel.scene_instance_overrides` | `cmd:scene.*` | AC-UI-1220.1, 1226.1, 1124.1 |
| Tilemaps ortho, iso, hex | environments/ | `ui:panel.scene_tile_layers`, `ui:panel.scene_tile_editor` | `cmd:tilelayer.*` | AC-UI-1221.1, 1222.1, 1120.1, 1121.1 |
| Terrain and tile rules, variants | environments/ | `ui:panel.scene_terrain_rules` | `cmd:tilerule.*` | AC-UI-1223.1, 1122.1 |
| Scatter, biomes | environments/ | `ui:panel.scatter_rules`, `ui:panel.biomes` | `cmd:scatter.*`, `cmd:biome.update` | AC-UI-1229.1, 1230.1 |
| Collision shapes | environments/ | `ui:panel.scene_collision_editor` | `cmd:scene.collider_edit` | AC-UI-1224.1, 1123.1 |
| Parallax and depth | environments/ | `ui:panel.depth_layers` | `cmd:scene.set_layers` | AC-UI-1231.1 |
| Scene playback, cameras | environments/scene-playback.md | `ui:control.timeline.scene_view` | `cmd:scene.track_*`, `cmd:scene.camera_set`, `qry:scene.pose` | AC-UI-1228.1, 1125.1 |
| Asset browser, collections, tags, search | persistence/catalog | `ui:panel.asset_browser`, `ui:panel.scene_asset_catalog` | `qry:catalog.*`, `cmd:catalog.info_set` | AC-UI-1246.1, 1240.1, 1112.1 |
| Dependencies and reverse dependencies | architecture/derived-content.md | `ui:panel.dependencies` | `qry:dep.*`, `cmd:dep.repair` | AC-UI-1242.1, 1113.1 |
| Revision history, compare, restore | persistence/ | `ui:panel.scene_revision_compare`, `ui:panel.revision_history` | `cmd:revision.asset_*` | AC-UI-1243.1, 1247.1, 1114.1 |
| Batch operations with affected preview | persistence/project-operations.md | `ui:control.dependencies.plan` | `qry:project.batch_plan`, `cmd:project.batch_apply` | AC-UI-1110.1, 1111.1 |
| External file changes | persistence/ | `ui:panel.scene_external_changes` | `cmd:external.*` | AC-UI-1241.1, 1115.1 |
| Export profiles, targets, validation | export/ | `ui:panel.export_settings` | `cmd:export.profile_*`, `cmd:export.compile`, `cmd:export.write` | AC-UI-1248.1, 760.* |
| Pipelines, atlas packing, naming, engine sync | export/ | `ui:panel.scene_pipelines` | `cmd:export.pipeline_*`, `cmd:export.atlas_set_*`, `cmd:export.sync_*` | AC-UI-1244.1, 1131.1, 1132.1, 1133.1, 1135.1 |
| Loss report and policy | export/ | `ui:panel.scene_loss_report` | `qry:export.loss_preview`, `cmd:export.loss_policy_set` | AC-UI-1245.1, 1130.1 |
| MCP activity, capabilities, pending transaction | mcp/ | `ui:panel.mcp_operations`, `ui:panel.agent_changes` | `qry:agent.*`, `cmd:job.cancel` | AC-UI-1249.1, 1250.1, 1140.1 to 1144.1 |
| Global search and palette | architecture (arch-workspace-system) | palette | `qry:ui.global_search`, `cmd:ui.palette_open` | AC-UI-1150.1 to 1152.1, REQ-UI-2206 |
| Workspace switching, shortcuts | arch-workspace-system, keymap | workspace tabs | `cmd:workspace.activate`, `cmd:prefs.keymap_bind` | AC-UI-1153.1, 1154.1 |
| Progress and cancellation, diagnostics | arch-workspace-system | `ui:panel.jobs`, `ui:panel.log` | `cmd:job.cancel`, `qry:diag.records` | AC-UI-1155.1, 1156.1 |

## 3. Checklist answers

| Check | Answer |
|---|---|
| CL-W-15 no modal | The batch plan is inline (Plan view); errors are inline; no uib surface uses a modal. |
| Three-size rectangle tables | Present in all six workspace documents or inherited unchanged for `mcp_activity`. |
| One panel id per concept | Table in section 2; batch plan is a view of Dependencies, capabilities a view of MCP operations. |
| Controls bound to existing ids | specval reports no undefined cmd, qry, ui or err id in uib files. |

## 4. Open owner questions

| OQ | Question | Recommendation |
|---|---|---|
| OQ-uib-b-1 | The Dependencies tab names the views Referrers, Uses, Unused, Missing; the workspace says Used by. Rename the tab id label or keep the mapping. | Keep the mapping; rename the visible label to "Used by" (ids unchanged). |
| OQ-uib-b-2 | `scene-asset-catalog.md` AC-UI-1465.2 states 2, 3 and 6 columns, arithmetic gives 1, 2 and 5. | Fix the pitch or tree width in that file's owner pass; the arithmetic is the reference. |
| OQ-uib-b-3 | Materials pattern rows have no per-material limit, so are not virtualized. | Add a limit with the materials owner. |
| OQ-uib-b-4 | The six-tab right lower group of scene composition relies on tab overflow. | Accept; the alternative is splitting the group, which breaks the viewport floor at 1024. |

## 5. Checks

specval --check: only AC-VER-023.5 work-package mapping errors remain (request R-1). noema_forms selftest and translate selftest: see the report.
