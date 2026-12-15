# Ledger WG-6849 scene slice

Task WG-6849, slice `scene`. Brief sections 6 and 7 in full; from section 12: richer-document export with explicit loss reports, import and export compatibility with the reference editor, versioned persistence and backward-compatible evolution, crash recovery. Owned paths: `spec/environments/`, `spec/persistence/`, `spec/export/`, `spec/automation/`; new frontend files `spec/frontend/panels/scene-*.md` and `spec/frontend/workspaces/scene-environment.md`. ADR range 1450 to 1499 (ADR-1450 to ADR-1482 used). REQ/TEST ids: REQ-ENV-130 to 174, REQ-PER-140 to 194, REQ-EXP-150 to 194, REQ-AUTO-030 to 033, REQ-UI-1450 to 1479.

## 1. Owner questions (hard to reverse)

Each question changes stored bytes, a public interface, core state shape or security. The recommendation is the one the text of the spec already assumes; changing it changes the cited files.

| Id | Question | Options | Recommendation |
|---|---|---|---|
| Q-ENV-1 | Stored additions to the scene: `SceneObject.parent` and `props`; appended `SceneObjectKind` variants `Group`, `Nested`, `Camera`; `ObjectContent::Asset.overlay`; `Scene.tile_layers`, `tile_layer_order`, `lineage`, `template`, `editing`, `timeline`, `active_camera` | (a) additive fields with defaults in schema version 1, before any release (the spec's assumption); (b) bump to schema 1.1 with the migration rows of `persistence/evolution.md` §2.1; (c) a separate `SceneExt` side table | (a) while no project file exists in the wild (`migration.md`: version 1 is the first native schema), (b) from the first release onward. `evolution.md` §2 point 4 states both |
| Q-ENV-2 | Where the unified `Overlay` and `Lineage` types live | (a) ENV (`environments/composition.md`), consumed by PER; (b) DATA as a foundational type | (a): ENV defines the property schema; DATA only needs the prefix and the type id. Move to DATA if a third owner needs it |
| Q-ENV-3 | Tile layers store terrain intent plus explicit tiles, never resolved tiles (ADR-1453) | (a) intent only; (b) resolved tiles stored with intent; (c) resolved only (as the Tiled format) | (a): rule edits then never rewrite layers and never lose intent; export writes resolved tiles (`export/scene-export.md`) |
| Q-ENV-4 | Grid kinds supported: orthogonal, isometric (diamond), hexagonal (pointy and flat, odd and even stagger) | (a) exactly these; (b) add staggered isometric and arbitrary affine grids | (a); (b) is an appended `GridKind` variant later |
| Q-PER-1 | Stored additions to `Document` and `Project`: `catalog`, `asset_lineages`, `external_links`, `tile_kits`, `atlas_sets`, `library_catalog`, `export_pipelines`, `export_naming`, `engine_sync_targets` | as Q-ENV-1 | as Q-ENV-1 |
| Q-PER-2 | The cut-over point at which additive changes become minor schema bumps | (a) first released build; (b) first project file shared outside the team | (a) |
| Q-PER-3 | A project operation needs the multi-document `txn.apply`. A batch above `MAX_APPEND_BATCH_BYTES` (256 MiB) or `limit.per_batch_documents_max` (1,024) is refused | (a) refuse with `err:project.batch_too_large` and let the user split; (b) split automatically into several revisions | (a): one revision and one undo step is the guarantee of ADR-1466 |
| Q-PER-4 | Library-class steps (library entries) inside a project operation are not undoable | (a) allow them and warn before Apply (spec); (b) refuse any batch that touches libraries; (c) make library changes undoable | (a); (c) contradicts ADR-0873 and is a core-state decision for DATA and PER |
| Q-PER-5 | Newer-minor documents open in view mode (read-only), not for writing (ADR-1471) | (a) view mode; (b) refuse; (c) open for writing and preserve unknown fields | (a): (c) would let an old reader rewrite data it does not understand |
| Q-EXP-1 | Appended `ExportTarget` variants (`AtlasSet`, `SceneImage`, `SceneSequence`, `SceneSheet`, `SceneData`), `ExportRequest.loss`, `ExportManifest.loss` and the `scene.json` schema `eidovra.scene/1` | (a) as written; (b) put scene structure into ERF itself | (a): ERF stays unchanged and engine loaders ignore `scene.json` unless they want it (ADR-1480) |
| Q-EXP-2 | Default loss policy | (a) `Refuse` (spec); (b) `Report` accepting everything | (a): the brief says loss must be explicit, never silent |
| Q-EXP-3 | Sync writes into a user folder and may overwrite external edits (security) | (a) `Ask` default, backup on `Overwrite` (spec); (b) never overwrite; (c) always overwrite | (a); the sync manifest keeps foreign files untouched under every policy |
| Q-EXP-4 | The sync run control reads the project store while an application instance has it open | (a) read committed heads only, never write the project (spec); (b) require exclusive access | (a) |
| Q-UI-1 | New `PanelKind` rows and `SelectionTarget` variants (`TileLayer`, `TileCell`) | see `requests-WG-6849-scene.md` CR-UI-scene-1 | as requested |

## 2. Reversible choices (recommendation taken)

| Id | Choice | Taken | File |
|---|---|---|---|
| D-1 | Composition by reference, never by copy (ADR-1451) | yes | `composition.md` |
| D-2 | Orphaned override entries are kept, never dropped (INV-ENV-030) | yes | `composition.md` §4.4 |
| D-3 | Nesting depth 8, 1,000,000 resolved objects | yes | `limits.md` §8 |
| D-4 | Terrain by vertex dominance with priorities; pattern rules before terrain sets | yes | `tile-rules.md` §3, §4 |
| D-5 | Variant draws keyed by cell and layer seed (ADR-1456) | yes | `tile-rules.md` §4.1 |
| D-6 | TileKit is a document value referenced project-wide (not a Libraries entry), so agents can edit it | yes | `tile-rules.md` §1 |
| D-7 | Snap is a pure function of stored settings; temporary override is an argument | yes | `scene-editing.md` §1 |
| D-8 | Scene timeline binds ANI clips and property tracks; no second animation model (ADR-1459) | yes, with ANI requests | `scene-playback.md` |
| D-9 | Catalog facts live in the document, library catalog in the project (ADR-1461) | yes | `asset-catalog.md` |
| D-10 | Search is exact token-substring, no fuzzy ranking (ADR-1462) | yes | `asset-catalog.md` §3 |
| D-11 | Thumbnails are derived data keyed by every input; at most 2 jobs | yes | `asset-catalog.md` §5 |
| D-12 | The dependency graph is derived per document and cached by content hash (ADR-1464) | yes | `dependency-graph.md` |
| D-13 | Missing-reference repair is an object-level rewrite validated by the decoder (ADR-1465) | yes | `dependency-graph.md` §4 |
| D-14 | Unused roots: export sources, render bindings, `keep` | yes | `dependency-graph.md` §3 |
| D-15 | Project operations compile to owner commands, applied as one `txn.apply` (ADR-1466); apply bound to the plan hash (ADR-1467) | yes | `project-operations.md` |
| D-16 | Asset history is the filtered revision history (ADR-1468); restore is a new revision | yes | `asset-history.md` |
| D-17 | External changes: host observes, job hashes, user resolves (ADR-1469, ADR-1470); touched files with equal bytes are not changes | yes | `external-changes.md` |
| D-18 | Atlas sets: one placement for all channels, trim on the union, per-channel extrusion without invented values (ADR-1477) | yes | `multi-atlas.md` |
| D-19 | Pipelines stage into a folder and move together (ADR-1475); naming conventions map derived paths (ADR-1476) | yes | `pipelines.md` |
| D-20 | Sync debounce 100 to 10,000 ms, default 500; sync reads the human's heads only | yes | `engine-sync.md` |
| D-21 | `eidovra sync` is a foreground run control (ADR-1482) | yes | `scene-automation.md` §2 |
| D-22 | Scene-level particle systems are generated objects evaluated at scene time; no scene effects mechanism of its own | yes | `scene-playback.md` §4 |

## 3. How source data is never silently destroyed

| Situation | Behaviour | Where |
|---|---|---|
| A source asset changes under an instance that overrides a property | the override stays; edits to other properties flow in | `composition.md` §6 |
| An override addresses a node that the source removed | the entry is kept and shown as orphaned; only Prune or Remove deletes it | `composition.md` §4.4, INV-ENV-030 |
| Manual pixel corrections (EDIT override layers) on an asset whose source regenerates | corrections reconcile onto the new source; one that no longer anchors is parked as a conflict with its pixels, never dropped | `composition.md` §7, `non-destructive/reconciliation.md` |
| A tile kit or rule edit | stored cell intent and explicit tiles are unchanged; only derived tiles change; pinned regions keep their drawing | `tile-layers.md` §5, `tile-rules.md` |
| Restore of an older asset revision | ids and references kept; overlay entries orphaned, corrections parked, hard references block the restore | `asset-history.md` §3 |
| An external file changes | detection changes nothing; reload replaces only the linked source, never overrides, corrections or effects | `external-changes.md` §3, §5 |
| An exported file was edited by someone else | never overwritten without a decision; backup before overwrite; foreign files untouched | `engine-sync.md` §3 |
| Export to a weaker format | refused, or accepted per category with a report that travels with the output | `loss-reports.md` |
| A newer document opened in an older reader | view mode, every write refused, unknown data shown opaque | `evolution.md` §2 |

## 4. Coverage table

Columns: brief bullet, spec ids, frontend behaviour id, MCP tool or query, acceptance criterion. MCP tool names are the `Surfaces` entries of the cited commands; where a bullet is covered by an existing file the file is named and nothing is restated.

### 4.1 Brief section 6

| Bullet | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Hierarchical scene objects | REQ-ENV-130 (`composition.md` §3) | `ui:panel.scene_hierarchy` (existing), `ui:menu.scene.group` | `scene_object_group`, `scene_object_ungroup`, `scene_object_reparent`, `scene_tree` | AC-ENV-130.1 to 130.3 |
| Independently editable scene assets | REQ-ENV-132 (edit propagation), existing asset isolation of `commands-asset.md` | `ui:panel.scene_asset_catalog` (isolate with the existing viewport isolate command) | `scene_containing`, `asset_get` | AC-ENV-132.1 |
| Shared asset instances | REQ-ENV-132, ADR-1451 | `ui:panel.scene_instance_overrides` | `scene_resolve_object`, `scene_instance_detach` | AC-ENV-132.1, 132.3 |
| Nested scenes | REQ-ENV-134 (`composition.md` §5) | `ui:menu.scene.nest_scene` | `scene_object_add`, `scene_resolved_stats`, `scene_containing` | AC-ENV-134.1, 134.2, 135.2 |
| Reusable scene templates | REQ-ENV-134 (`composition.md` §8) | `ui:menu.scene.new_from_template` (REQ-UI-1479) | `scene_template_set`, `scene_template_instantiate`, `scene_template_slots` | AC-ENV-134.1, AC-UI-1479.1 |
| Per-instance property overrides | REQ-ENV-131 (`composition.md` §2) | `ui:panel.scene_instance_overrides` (REQ-UI-1460) | `scene_override_set`, `scene_override_clear`, `scene_override_promote`, `scene_overrides` | AC-ENV-131.1 to 131.3, AC-UI-1460.1 |
| Orthogonal, isometric and hexagonal tilemaps | REQ-ENV-140 (`tile-layers.md` §1) | `ui:panel.scene_tile_layers` | `tilelayer_create`, `tilelayer_convert_coords` | AC-ENV-140.1 to 140.3, 143.2 |
| Multiple grid configurations | REQ-ENV-140, REQ-ENV-146 | `ui:panel.scene_tile_layers` (Convert) | `tilelayer_convert` | AC-ENV-140.3, 146.1 |
| Multiple tilemap layers | REQ-ENV-140 | `ui:panel.scene_tile_layers` | `tilelayer_reorder`, `tilelayer_set_properties` | AC-ENV-140.4, AC-UI-1450.1 |
| Automatic terrain transitions | REQ-ENV-151 (`tile-rules.md` §3) | `ui:panel.scene_terrain_rules`, `ui:panel.scene_tile_editor` | `tilerule_kit_update`, `tilerule_preview` | AC-ENV-151.1 to 151.3 |
| Rule-based tile placement | REQ-ENV-152 (`tile-rules.md` §4) | `ui:panel.scene_terrain_rules` | `tilerule_kit_update`, `tilerule_validate` | AC-ENV-152.1 to 152.4 |
| Automatic tile adjacency resolution | REQ-ENV-151, REQ-ENV-145 | `ui:panel.scene_tile_editor` readout | `tilelayer_cell_info`, `tilelayer_edit_cells` | AC-ENV-141.1, 145.1 |
| Weighted tile variants | REQ-ENV-153 | `ui:panel.scene_terrain_rules` | `tilerule_kit_update` | AC-ENV-153.1, 153.2 |
| Procedural object placement | existing scatter and biome rules (`requirements-scatter.md`); instances edited by REQ-ENV-131 | existing `ui:panel.scatter_rules` | existing `scatter_*` tools | existing AC-ENV-040 to 052 |
| Seeded asset scattering | existing REQ-ENV-040 to 052; seeds explicit (REQ-ENV-003); tile draws REQ-ENV-153 | existing scatter panels; `ui:panel.scene_tile_layers` seed field | existing `scatter_*` tools, `tilelayer_set_properties` | AC-ENV-153.2 |
| Vegetation and environmental decoration placement | existing scatter and biomes; tile decoration by kit rules (`tile-rules.md` §3 chance and pattern rules) | as above | as above | AC-ENV-152.2 |
| Collision shape editing | REQ-ENV-162 (`scene-editing.md` §3), REQ-ENV-155 (tile shapes) | `ui:panel.scene_collision_editor` (REQ-UI-1456) | `scene_collider_edit`, `scene_collider_info`, `tilelayer_colliders` | AC-ENV-162.1 to 162.3, AC-UI-1456.1 |
| Object metadata and custom properties | REQ-ENV-133 (`composition.md` §3), tile properties (`tile-rules.md` §1) | `ui:panel.scene_instance_overrides` (props rows) | `scene_property_set`, `scene_property_remove` | AC-ENV-133.1 |
| Parallax layers | existing depth bands (`depth-render.md` §3, ADR-0706); tile layers join bands (REQ-ENV-144); camera parallax REQ-ENV-170 | `ui:panel.scene_tile_layers` (band field) | `tilelayer_set_properties` | AC-ENV-170.1 |
| Configurable depth ordering | existing `RenderOrder`, band overrides, `TileOcclusion` (`tile-layers.md` §3) | `ui:panel.scene_tile_layers` | `tilelayer_set_properties` | AC-ENV-144.1 |
| Depth-aware occlusion | `TileOcclusion::PerCell` (REQ-ENV-144) plus existing depth rendering | `ui:panel.scene_tile_layers` (Occlusion field) | `tilelayer_set_properties` | AC-ENV-144.1 |
| Object alignment and distribution | REQ-ENV-161 (`scene-editing.md` §2) | `ui:panel.scene_align_snap` (REQ-UI-1458) | `scene_object_align`, `scene_object_distribute` | AC-ENV-161.1 to 161.3, AC-UI-1458.1 |
| Grid and object snapping | REQ-ENV-160 (`scene-editing.md` §1) | `ui:panel.scene_align_snap` | `scene_snap`, `scene_snap_set` | AC-ENV-160.1, 160.2 |
| Scene-level lighting | existing `SceneObjectKind::Light` (ADR-0717, `model-scene.md`) | existing lights panel | existing `scene_object_*` | existing AC-ENV-085 to 094 |
| Scene-level particle systems | `scene-playback.md` §4 (generated objects evaluated at scene time); `physics/vfx-simulation.md` | `ui:panel.scene_timeline` (clip and property tracks of the object) | `scene_pose`, `generator_instance_create` | AC-ENV-172.1, 172.3 |
| Scene-level animation | REQ-ENV-171, 172 (`scene-playback.md` §2) | `ui:panel.scene_timeline` (REQ-UI-1462) | `scene_timeline_set`, `scene_track_add`, `scene_track_update` | AC-ENV-171.1, 172.1 to 172.3 |
| Animated cameras | REQ-ENV-170 (`scene-playback.md` §1) | `ui:panel.scene_timeline` (camera drop-down) | `scene_camera_set`, `scene_pose` | AC-ENV-170.1, 170.2 |
| Independently animated scene objects | REQ-ENV-171 (tracks bound to ANI clips) | `ui:panel.scene_timeline` | `scene_track_add` | AC-ENV-171.1, 172.3 |
| Scene playback and preview | REQ-ENV-173 | `ui:panel.scene_timeline` transport | `scene_pose`, `scene_timeline_get` | AC-ENV-173.1, AC-UI-1462.2 |
| Rendering scenes to images, sequences and sheets | REQ-EXP-190 (`export/scene-export.md` §2), REQ-ENV-174 | `ui:panel.scene_pipelines` | `export_compile`, `export_pipeline_run` | AC-EXP-190.1, 190.2, AC-ENV-174.1 |
| Exporting structured scene data for engines | REQ-EXP-191, 192 (`scene-export.md` §3) | `ui:panel.scene_pipelines`, `ui:panel.scene_loss_report` | `export_compile` with the `SceneData` target | AC-EXP-191.1, 191.2, 192.1, 193.1 |
| Isolate any asset, edit it independently, see changes in containing scenes | REQ-ENV-132 (propagation), INV-ENV-031 | `ui:panel.scene_asset_catalog` Used in; viewport isolate (existing) | `scene_containing`, `deps_referrers` | AC-ENV-132.1, AC-ENV-135.1 |
| Assets remain reusable, never inseparable from a flattened scene | ADR-1451, REQ-ENV-134 (detach is explicit) | `ui:panel.scene_instance_overrides` Detach | `scene_instance_detach` | AC-ENV-132.3, 134.3 |

### 4.2 Brief section 7

| Bullet | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Project-level asset browsers | REQ-PER-141 (`asset-catalog.md`) | `ui:panel.scene_asset_catalog` (REQ-UI-1464) | `catalog_search`, `catalog_get` | AC-PER-141.1, AC-UI-1464.1 |
| Hierarchical asset organisation | REQ-PER-140 (folders), REQ-PER-143 | catalog folder tree | `catalog_info_set`, `catalog_folders` | AC-PER-140.1, 143.1 |
| Asset collections | REQ-PER-140, 143 | catalog collection chips | `catalog_info_set`, `catalog_search` | AC-PER-143.1 |
| Asset thumbnails and previews | REQ-PER-142 | catalog grid | `catalog_thumbnail` | AC-PER-142.1, 142.2, AC-UI-1465.3 |
| Asset tagging | REQ-PER-140, 143 | catalog inspector, bulk bar | `catalog_info_set`, `catalog_tags` | AC-PER-140.1, AC-UI-1464.2 |
| Asset search and filtering | REQ-PER-141 | catalog search field | `catalog_search` | AC-PER-141.1 to 141.3 |
| Cross-document asset references | existing DATA rows R17 and following; dependency queries REQ-PER-150 | `ui:panel.scene_dependency_inspector` | `deps_referrers`, `deps_dependencies` | AC-PER-150.1 |
| Shared asset definitions | REQ-PER-146 (`asset-catalog.md` §6), ADR-1451 | catalog Used in | `catalog_get`, `scene_containing` | AC-PER-146.1 |
| Global project palettes | existing `Libraries::palettes`; catalog kind `Palette` | catalog grid | `catalog_search` | AC-PER-141.1 |
| Shared brushes | existing `Libraries::brushes`; kind `Brush` | catalog | `catalog_search` | AC-PER-141.1 |
| Shared effect presets | `Project::fx_presets` (EDIT request); kind `FxPreset` | catalog | `catalog_search` | AC-PER-141.1 (gap G-3) |
| Shared procedural graphs | existing `Libraries::generators`; kind `Generator` | catalog | `catalog_search` | AC-PER-141.1 |
| Shared materials | existing `Libraries::materials`; kind `Material` | catalog | `catalog_search` | AC-PER-141.1 |
| Shared animation libraries | documents of clips; kind `Clip`, `Document` | catalog | `catalog_search` | AC-PER-141.1 |
| Shared character rigs | assets with a skeleton component; kind `Asset` | catalog | `catalog_search` | AC-PER-141.1 |
| Asset variants | REQ-PER-144 (`asset-catalog.md` §3), ADR-1463 | catalog Create variant | `catalog_variant_create`, `catalog_variant_override_set` | AC-PER-144.1 to 144.3 |
| Inherited asset properties | REQ-PER-144, REQ-ENV-131 (one model) | `ui:panel.scene_instance_overrides` | `catalog_variants`, `scene_overrides` | AC-PER-144.1, AC-ENV-131.1 |
| Reusable asset templates | REQ-PER-145 | catalog New from template | `catalog_template_instantiate` | AC-PER-145.1 |
| Dependency tracking | REQ-PER-150 (`dependency-graph.md`) | `ui:panel.scene_dependency_inspector` (REQ-UI-1466) | `deps_dependencies`, `deps_graph` | AC-PER-150.1, 150.2 |
| Reverse dependency inspection | REQ-PER-150, 151 | dependency inspector Referrers | `deps_referrers`, `deps_impact` | AC-PER-150.1, 151.1 |
| Identification of unused assets | REQ-PER-152 | dependency inspector Unused | `deps_unused` | AC-PER-152.1 |
| Missing-reference detection and repair | REQ-PER-153, 154 | dependency inspector Missing | `deps_missing`, `deps_repair` | AC-PER-153.1, 154.1, 154.2, AC-UI-1466.2 |
| Visual asset version history | REQ-PER-170 (`asset-history.md`) | `ui:panel.scene_revision_compare` (REQ-UI-1468) | `revision_asset_history` | AC-PER-170.1 |
| Visual comparison between asset revisions | REQ-PER-171 | revision compare panes | `revision_asset_compare` | AC-PER-171.1, AC-UI-1469.2 |
| Restoration of previous asset revisions | REQ-PER-172 | Restore this version | `revision_asset_restore` | AC-PER-172.1 to 172.4, AC-UI-1468.1 |
| Project-wide batch operations | REQ-PER-160 to 165 (`project-operations.md`) | `ui:dialog.scene_batch_plan` (REQ-UI-1476) | `project_batch_plan`, `project_batch_apply` | AC-PER-160.1 to 163.1, AC-UI-1476.1 |
| Persistent export profiles | existing `compile-pipeline.md`; REQ-EXP-160 for pipelines | `ui:panel.scene_pipelines` Profiles tab | `export_profile_create`, `export_profile_update` | existing AC-EXP-005, AC-EXP-160.1 |
| Automated export pipelines | REQ-EXP-160 to 165 (`pipelines.md`) | `ui:panel.scene_pipelines` (REQ-UI-1472) | `export_pipeline_run`, `export_pipeline_plan` | AC-EXP-161.1, 162.1 |
| Multi-document texture atlas generation | REQ-EXP-170, 171 (`multi-atlas.md`) | `ui:panel.scene_pipelines` Atlas sets | `export_atlas_set_create`, `export_atlas_set_plan` | AC-EXP-170.1, 171.1 |
| Sprite sheet packing, trimming, extrusion and padding | existing `atlas-sheet.md`; REQ-EXP-172 | atlas sets tab | `export_atlas_set_update` | AC-EXP-172.1 |
| Synchronized material-map atlas generation | REQ-EXP-171, 172, 173 | atlas sets tab | `export_atlas_set_plan` | AC-EXP-171.1, 173.1 |
| Export validation | REQ-EXP-164 (`pipelines.md` §4) | pipelines editor Validate stage | `export_pipeline_plan` | AC-EXP-164.1 |
| Configurable asset naming conventions | REQ-PER-165, REQ-EXP-163 | pipelines editor, batch plan dialog | `project_batch_plan`, `export_pipeline_update` | AC-PER-165.1, AC-EXP-163.1 |
| Live synchronization with external engines | REQ-EXP-180, 181, 184 (`engine-sync.md`), REQ-AUTO-032 | `ui:panel.scene_pipelines` Sync tab | `export_sync_start`, `export_sync_status` | AC-EXP-181.1 to 181.3, AC-AUTO-032.1 |
| Automatic detection of external modifications | REQ-PER-181 (`external-changes.md`), REQ-EXP-182 | `ui:panel.scene_external_changes` (REQ-UI-1470) | `external_links`, `external_check` | AC-PER-181.1, 181.2, AC-EXP-182.1 |
| Changes to shared assets propagate to referencing documents and scenes | REQ-ENV-132, REQ-PER-146 | catalog Used in | `scene_containing` | AC-ENV-132.1, AC-PER-146.1 |
| Project-wide operations transactional, undoable, with affected-asset preview | REQ-PER-160 to 163 | `ui:dialog.scene_batch_plan` | `project_batch_plan`, `project_batch_apply` | AC-PER-160.1, 161.1, 162.1, 163.1 |

### 4.3 Brief section 12 (slice items)

| Item | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Export of richer documents with explicit loss reports, never silent | REQ-EXP-150 to 154 (`loss-reports.md`), ADR-1473, ADR-1474 | `ui:panel.scene_loss_report` (REQ-UI-1474) | `export_loss_preview`, `export_loss_policy_set` | AC-EXP-150.1, 150.2, 151.1, 153.1 |
| Preservation of import and export compatibility with the reference editor | REQ-PER-193 (`evolution.md`), REQ-EXP-153 | none (no UI) | `sprite_encode` (existing) | AC-PER-193.1, AC-EXP-153.1 |
| Versioned persistence and backward-compatible document evolution | REQ-PER-190, 191 (`evolution.md` §1 to §2) | none (view-mode banner is a request, CR-UI-scene-1) | `project_open` (existing) | AC-PER-190.1, 191.1, 191.2, INV-PER-021, 022 |
| Crash recovery | REQ-PER-192, 194 (`evolution.md` §3), REQ-PER-162, REQ-EXP-165 | none | existing autosave tools | AC-PER-192.1, 194.1, AC-PER-162.1, AC-EXP-165.1 |

## 5. Gaps and open items

| Id | Item | State |
|---|---|---|
| G-1 | The implementation work packages and the requirement total (`implementation/`) do not list the new REQ ids; `specval --check` reports exactly these errors | request CR-IMPL-scene-1 lists the ids |
| G-2 | ANI scene targets (`ChannelTarget::SceneObject`, `PlaybackTarget::SceneTimeline`) are requested, not yet defined; `scene-playback.md` states the contract | request CR-ENV-5, CR-ENV-6 |
| G-3 | `FxPreset` and `Easing` catalog kinds depend on EDIT `Project::fx_presets` and ANI `Libraries::easings` landing; search over them is empty until then | stated in `asset-catalog.md` §3 |
| G-4 | Owners of `reload` commands for external kinds (smart object, 3D model, audio, reference image) are not yet named; `Reload` returns `err:external.reload_failed` with `reason = "no_handler"` for them | `external-changes.md` §5; request CR-PER-5 |
| G-5 | The plan dialog is a modal that confirms an operation; the UI conformance checklist (CL-W-15) asks that choices be inline. The dialog holds a confirmation of a transactional batch, not an error | for the UI agents to decide |
| G-6 | The decision tables and `Gating` and `Effects` forms of the strict checker were not used; behaviour is stated in prose with Formal and Test blocks | accepted; revisit when the owners require decision tables |
| G-7 | The scene-specific selection targets `SelectionTarget::TileLayer` and `TileCell` are requested | CR-UI-scene-1 |
