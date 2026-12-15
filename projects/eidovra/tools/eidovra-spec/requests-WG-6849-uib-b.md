# Requests from uib (phase B) to other owners, WG-6849

Each item names the file, the change and the reason. None was made by uib.

| Id | Owner | File | Request |
|---|---|---|---|
| R-1 | integrator | `implementation/dependency-graph.md` and the work-package Requirements fields | Assign the new requirements to work packages and correct the requirement total (specval AC-VER-023.5 reports them): REQ-UI-1100 to 1105, 1110 to 1117, 1120 to 1128, 1130 to 1136, 1140 to 1144, 1150 to 1158 (workspace files), REQ-UI-1200 to 1205, 1220 to 1231, 1240 to 1250 (panel files). Unassigned work-package mapping is the only class of specval error left in uib files. |
| R-2 | persistence owner | `persistence/project-operations.md`, `traceability/commands.md` | Replace the references to `ui:dialog.scene_batch_plan` with `ui:control.dependencies.plan`; then uib removes the alias heading in `panels/scene-batch-plan.md`. The batch plan is no longer a modal (checklist CL-W-15). |
| R-3 | uia | `mockups/x-index.md`, `mockups/index.md` | Add the six `x-` files; uib's callout and change list is `mockups/x-index-uib.md`. |
| R-4 | wg-6849-dec | `qry:ui.palette_search`, `qry:ui.global_search` | The decision says `qry:ui.palette_search` gains `scope`; `qry:ui.global_search` already has `kinds` and `scope` and its Command rows equal the palette rows. The UI uses `qry:ui.global_search` for every chip. Please confirm that the palette query keeps its signature and that `scope` lives on the global query only. |
| R-5 | shell owner (panel registry) | `application-shell/panel-registry.md` | Default sides changed by the panel upgrades: `gen_material_channels` is left (top group of material_lighting), `gen_lighting` is centre bottom. Add the registry row note for `ui:control.dependencies.plan` (Plan view of Dependencies). |
| R-6 | shell owner (menus) | menu tables | Rows of `workspaces/asset-management.md` section 14: `ui:menu.scene.new_from_template`, `ui:menu.scene.new_tile_layer`, `ui:menu.scene.group`, `ui:menu.scene.ungroup`, `ui:menu.scene.nest_scene`, `ui:menu.project.batch_operation`. |
| R-7 | Preferences owner | Keyboard Shortcuts section | List `Workspace:<id>` and `Panel:<id>` contexts, refuse chords shadowing `Canvas` drawing keys with the reason "Shadows a drawing key" (REQ-UI-1154), show browser-reserved chords with their reason. |
| R-8 | shell owner (command catalogue) | commands | `cmd:asset.reveal` does not exist; reveal in the browser is a UI action (`cmd:workspace.activate`, `cmd:selection.set`). |
| R-9 | browser host owner | `platforms/browser-host.md` | Firefox reserves Ctrl+B; the Bake chord of `gen_bake` needs a browser-profile alternative. |
