# Change requests of WG-6849 scene slice

Each request names the file, the change and the reason. None has been applied: the files belong to other owners. Slice ids are `CR-<area>-scene-N` unless the area-numbered ids (`CR-ENV-n`, `CR-PER-n`, `CR-EXP-n`) appear in the slice files.

## DATA (`spec/data-model/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-ENV-1 | `data-model/project-document.md`, `data-model/references.md`, `data-model/identifiers.md` | Add the stored additions of ledger Q-ENV-1 and Q-PER-1: `SceneObject.parent`, `props`; `SceneObjectKind` variants `Group` (2), `Nested` (3), `Camera` (4); `ObjectContent::Asset.overlay`; `Scene.{tile_layers, tile_layer_order, lineage, template, editing, timeline, active_camera}`; `Document.{catalog, asset_lineages, external_links, tile_kits, atlas_sets}`; `Project.{library_catalog, export_pipelines, export_naming, engine_sync_targets}`. Add the id prefixes `tly`, `tkt`, `ext`, `epl`, `ats`, `syn`; the entity kinds in `AnyId`; the reference rows R42 to R53 of `environments/composition.md` §9, `tile-layers.md` and `scene-playback.md`, and R54 (`ExternalLink` holders) | The spec files cite these as stored data; the schema owner defines their bytes |
| CR-ENV-2 | `data-model/` | State the overlay type (`PropPath`, `PropValue`, `OverlayEntry`, `Overlay`, `Lineage`) as a DATA-known type (ledger Q-ENV-2, recommendation: stays with ENV) | one type for three uses |

## ARCH (`spec/architecture/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-ARCH-scene-1 | `architecture/contracts.md` §9.1 and §16 | Add the command namespaces `tilelayer`, `tilerule`, `catalog`, `deps`, `external`, and the codes of `environments/errors.md` §5a, `deps`, `external`, `catalog`, `project` (`batch_invalid`, `batch_too_large`, `plan_stale`), `export` (pipelines, atlas sets, sync, loss), `revision` (`asset_absent`, `restore_blocked`) | the contracts file is the namespace registry |
| CR-PER-4 | `architecture/effects-jobs.md` | Add `JobKind::HashExternal` (cancelable, at most 2 concurrent, chunked reads) and the host request "observe files" used by `external.check`; add the domain events `external.modified`, `export.destination_modified`, `export.pipeline_finished` | `persistence/external-changes.md` §3 and §6, `export/engine-sync.md` §6 |

## PER (`spec/persistence/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-PER-1 | `architecture/contracts.md` §9.1 | as CR-ARCH-scene-1 for the `catalog`, `deps`, `external` namespaces | namespace registry |
| CR-PER-2 | `data-model/` | Document and project fields of CR-ENV-1 | stored additions |
| CR-PER-3 | `persistence/derived-kinds` (the file that lists `DerivedKind`) | add `DepEdges`, `Thumbnail`, `ResolvedPlacement`, `TileChunk` | derived data of `dependencies-cache-gc.md` §4 |
| CR-PER-5 | EDIT, ANI, 3D, UI owners | name the reload commands of `persistence/external-changes.md` §5 for smart objects, 3D models, audio and reference images | without them `Reload` refuses with `no_handler` |

## EXP (`spec/export/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-EXP-1 | `export/compile-pipeline.md` | Append `ExportTarget` variants `AtlasSet`, `SceneImage`, `SceneSequence`, `SceneSheet`, `SceneData`; add `ExportRequest.loss` and `ExportManifest.loss`; add the target labels and derived paths of `export/scene-export.md` §1 to §5 of the naming table; add `loss-report.json` as a fixed file | the slice files define these in their own files and the owner file must cite them |
| CR-EXP-2 | `data-model/` | `Project::export_pipelines`, `atlas_sets`, `engine_sync_targets`; prefixes `epl`, `ats`, `syn` | stored additions |
| CR-ASE-1 | `editor/pixel-editor/formats/ase-chunks.md` §6.1 | Take the `ase.` loss categories of `export/loss-reports.md` §3 as the categories of `ExportReport.dropped`; `allow_drop` becomes the `Report` policy accepting the `ase.` categories | one policy for every target |

## ANI (`spec/animation/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-ENV-5 | `animation/model.md` | Add `ChannelTarget::SceneObject { object, path }` (scene object transform, visibility, tint, camera parameters) | scene tracks bind clips to scene properties (ADR-1459) |
| CR-ENV-6 | `animation/model.md`, playback | Add `PlaybackTarget::SceneTimeline { scene }` | scene playback |

## ENV, REN, PHY

| Id | File | Change | Why |
|---|---|---|---|
| CR-ENV-3 | `rendering/pipeline.md` | confirm `RenderSource::Scene { scene, time }` renders tile layers through their band, occlusion and render order, and nested scenes by resolved objects | `scene-export.md` §2 relies on it |
| CR-ENV-4 | `physics/colliders.md` | name the tile collision shape type used by `qry:tilelayer.colliders` (merged polygons) as a PHY `ColliderShape` kind or document that ENV passes a convex set | `tile-layers.md` §6 |

## UI (`spec/frontend/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-UI-scene-1 | `frontend/panels/common.md` `PanelKind`; `application-shell/panel-registry.md`; `frontend/interactions/selection-commands.md`; `application-shell/workspaces-presets.md` | Add `PanelKind` rows and registry rows for `scene_tile_layers`, `scene_tile_editor`, `scene_terrain_rules`, `scene_collision_editor`, `scene_align_snap`, `scene_instance_overrides`, `scene_timeline`, `scene_asset_catalog`, `scene_dependency_inspector`, `scene_revision_compare`, `scene_external_changes`, `scene_pipelines`, `scene_loss_report` (documents `panels/scene-*.md`); add `SelectionTarget::TileLayer(Id<TileLayer>)` and `TileCell`; register `preset(scene_environment)` and the workspace row of `workspaces/scene-environment.md`; add menu rows `ui:menu.scene.*` and `ui:menu.project.batch_operation` of `workspaces/scene-environment.md` §4 to the Scene and Project menus; add a view-mode banner for newer-minor projects (`persistence/evolution.md` §2) | `PanelKind` is a closed enum owned by UI |
| CR-UI-scene-2 | `frontend/panels/asset-browser.md` | point to `panels/scene-asset-catalog.md` as the project-wide catalog and keep the per-document grid | one concept, two scopes |
| CR-UI-scene-3 | `frontend/panels/revision-history.md` | point to `panels/scene-revision-compare.md` for per-asset history and restore | one concept |

## PERF (`spec/performance/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-PERF-scene-1 | `performance/workloads.md` | Adopt `WL-TILE-L`, `WL-CAT-L`, `WL-DEP-L`, `WL-HIST-L`, `WL-EXT-L` as defined in `environments/performance.md` §6, and own their budgets (current values are in the AC blocks of the cited files) | PERF owns workloads |

## IMPL (`spec/implementation/`)

| Id | File | Change | Why |
|---|---|---|---|
| CR-IMPL-scene-1 | `implementation/` work packages and `implementation/dependency-graph.md` | List every REQ of the slice in the Requirements field of a work package and raise the requirement total from 2,228 by the number of added requirements (`specval --check` reports exactly this difference). Suggested grouping: ENV composition and tile files (REQ-ENV-130 to 174) with the ENV work packages; PER catalog, graph, operations, history, external and evolution (REQ-PER-140 to 194) with the PER work packages; EXP loss, pipelines, atlas sets, sync and scene export (REQ-EXP-150 to 194); AUTO (REQ-AUTO-030 to 033); UI (REQ-UI-1450 to 1479) with the UI panel work packages | the validator ties every requirement to a work package |

## Decisions and glossary

| Id | File | Change | Why |
|---|---|---|---|
| CR-DEC-scene-1 | `decisions/README.md` | list ADR-1450 to ADR-1482 | the README is the listing |
| CR-GLOSS-scene-1 | `glossary.md` | add the terms `overlay`, `lineage`, `instance`, `scene template`, `tile layer`, `grid configuration`, `tile kit`, `terrain type`, `terrain set`, `pattern rule`, `terrain intent`, `explicit tile`, `catalog`, `asset variant`, `asset template`, `external link`, `link state`, `loss category`, `loss policy`, `atlas set`, `sync target`, `export pipeline` | defined in the slice files |
