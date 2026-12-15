# Ledger WG-6849, slice `arch` (brief sections 9 to 12)

Worktree branch `wg-6849-arch`. Files added: `spec/architecture/derived-content.md`, `spec/architecture/bulk-operations.md`, `spec/mcp/expanded-surface.md`, `spec/performance/expanded-workloads.md`, `spec/frontend/application-shell/arch-workspace-system.md`, `spec/reference-scenarios/SCN-07-character-workflow.md`, `spec/requirements/product-expansion-unified.md`, `spec/decisions/ADR-1500.md` to `ADR-1505.md`. Files changed: `architecture/contracts.md` (namespace `dep`, type list, pointer), `architecture/index.md`, `frontend/viewport/commands.md` (`qry:viewport.capture`), `frontend/application-shell/panel-registry.md` (3 rows), `frontend/panels/common.md` (3 `PanelKind` variants), `frontend/application-shell/workspaces-presets.md` and `application-shell/index.md` (pointers), `mcp/index.md`, `performance/index.md`, `decisions/README.md`.

Checks: `specval --check` reports only AC-VER-023.5 errors (requirements not yet in a work package; see request R-14) and no other error; `noema_forms --selftest` ok; `translate.py selftest` ok.

## 1. Owner questions (hard to reverse), with a recommendation

| Id | Question | Options | Recommendation (taken in the text) |
|---|---|---|---|
| Q1 | How are the manual pixels of a baked cel preserved on re-bake? This fixes the saved bytes of `BakeStamp` and the pinned base. | A: pin the baked pixels (the base) and diff against it. B: store only the diff of the user's edits. C: store the recipe and regenerate the old output on demand. | A. B cannot recover the old output for a three-way merge when the source changed; C needs the old source, which a change has already removed. The cost is memory, bounded in `performance/expanded-workloads.md` §4 and shared by content hash. |
| Q2 | Where does the "is this a correction or an edit of the source" boundary sit when a user paints on a product? | A: a stroke over a product always makes a correction entry; the user opens the source to change it. B: a stroke edits the product's source if one exists. | A (REQ-UI-2200, derived-content.md §1.2 rule 3). B would make paint silently change generator data. |
| Q3 | Namespace `dep` and the result shapes `ImpactReport`, `ProductKey`, `ProductHost` are public interfaces (tools, resources). Accept the names and the field sets? | A: as written. B: fold into `asset` (DATA). | A. The graph covers more than assets (stages, overrides, stamps); `asset` is DATA's and stored-tree-focused. |
| Q4 | Correction scope `Definition` vs `Instance` as two stored scopes in an entry. | A: two scopes (written). B: instance-only corrections are a separate payload kind. | A. One entry shape; EDIT owner confirms the field (request R-3). |
| Q5 | Placeholders in transactions (`ResultRef`, `ForEach`): a pure planning query in front of `cmd:txn.apply`, not a change of the command payload. | A: `qry:txn.plan` (written). B: allow placeholders in `cmd:txn.apply` itself. | A. History, replay and merge stay flat and unchanged; B changes the command JSON shape and every formal block on `txn.apply`. |
| Q6 | Cut-off keying (ADR-1501) makes a downstream key depend on the upstream output hash. | A: output-hash keying. B: input-key keying (simpler, recomputes more). | A (reversible; recorded because it fixes what a `ProductKey` input list holds). |

## 2. Reversible decisions taken

| Id | Decision | Where |
|---|---|---|
| D1 | Nine content classes; field class defaults to `Authored`. | derived-content.md §1 |
| D2 | Ten evaluation stages; corrections target `Shade`, `Stack` or `Constrain` only. | §3 |
| D3 | Frame identity of an animated correction is source time (exact, else nearest within half an interval, tie to the earlier, else parked). | §6.2 |
| D4 | Drifted corrections stay applied and are flagged, never auto-rebased. | §6.3 |
| D5 | Re-bake policy default `PreserveCorrections`; `Replace` needs the dry-run pixel count as confirmation. | §6.5 |
| D6 | Reference-resolution rank list (corrections, instance overrides, animated values, own values, variant chain, defaults). | §5.2 |
| D7 | Drawing workspace frozen at its seven panels; the new panels default closed. | arch-workspace-system.md §2 |
| D8 | Capability discovery is one query by domain; contract generated from the registry. | mcp/expanded-surface.md §2, §3 |
| D9 | Viewport capture returns the displayed product plus structured overlays, never window pixels. | viewport/commands.md |
| D10 | Budgets as stated per workload, `HW-A` reference. | performance/expanded-workloads.md |
| D11 | Panel kinds `Dependencies`, `StageInspector`, `Overrides` added; presets for 3D and asset management reserved by name. | arch-workspace-system.md §1, §3 |

## 3. Open items

| Id | Item |
|---|---|
| OQ-7-1 | Rows of SCN-07 that name a role (`3d.object_import`, `3d.render_pixel_art`, `rig.skin_set`, `layer.effect_add`) become exact commands when the slices that own them merge; replace the role text with `cmd:` ids and re-run specval. |
| OQ-7-2 | `three_d_assist` and `asset_management` preset ids are reserved in text only; the slices must add the presets and update the preset count of REQ-UI-050 and the panel counts (request R-12). |

## 4. Coverage of the brief (every bullet)

Columns: authoritative spec id(s); frontend behaviour id; MCP command or query; acceptance criterion.

### 4.1 Section 9 — programmatic access and MCP

| Bullet | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Discover capabilities and contracts | REQ-MCP-101, REQ-MCP-102 | `ui:panel.mcp_operations` | `qry:agent.capabilities`, `qry:agent.contract` | AC-MCP-101.1, AC-MCP-102.1 |
| Inspect application state | REQ-ARCH-050 (existing), REQ-ARCH-209 | `ui:panel.diagnostics` | `qry:app.status`, `qry:job.list`, `qry:diag.records`, `qry:workspace.current` | AC-MCP-101.1 |
| Inspect project structure | REQ-ARCH-209 | `ui:panel.project_explorer`, `ui:panel.dependencies` | `qry:project.get`, `qry:document.list`, `qry:dep.graph` | AC-ARCH-209.2 |
| Query asset definitions and dependencies | REQ-ARCH-209 | `ui:panel.dependencies` | `qry:asset.get`, `qry:dep.graph`, `qry:dep.impact`, `qry:dep.overrides` | AC-ARCH-209.2 |
| Query document contents | REQ-MCP-103 | viewport, layer panel | `qry:sprite.info`, `qry:layer.tree`, `qry:cel.get`, `qry:frame.list` | AC-MCP-103.1 |
| Create and modify documents | REQ-MCP-100 | File menu | `cmd:document.create`, `cmd:sprite.create` | AC-MCP-100.1, AC-MCP-100.2 |
| Pixel-level drawing | REQ-MCP-100 | `pixel_edit` | `cmd:draw.stroke`, `cmd:draw.fill`, `cmd:cel.write_image` | AC-MCP-100.2 |
| Selections and transformations | REQ-MCP-103 | `ui:panel.selection_properties` | `cmd:selection.set`, `cmd:mask.*`, `cmd:transform.*` | AC-MCP-103.1 |
| Layers, masks, effects | REQ-MCP-103, REQ-ARCH-206 | `ui:panel.layer_hierarchy`, `ui:panel.overrides` | `cmd:layer.create`, `cmd:override.layer_create`, `cmd:bake.node` | AC-MCP-103.1 |
| Palettes | REQ-MCP-103 | `ui:panel.palettes` | `cmd:palette.*` | AC-MCP-103.1 |
| Animation timelines | REQ-MCP-103 | `ui:panel.timeline` | `cmd:clip.create`, `cmd:key.insert`, `cmd:anim.bake` | AC-MCP-103.1 |
| Skeletal rigs | REQ-MCP-103 | `ui:panel.skeleton` | `cmd:bone.create`, `cmd:skin.auto_weights`, `cmd:ik.chain_create` | AC-MCP-103.1 |
| Procedural graphs | REQ-MCP-103 | `ui:panel.generator_graph` | `cmd:generator.graph_edit`, `cmd:generator.evaluate` | AC-MCP-103.1 |
| 3D assets | REQ-MCP-103 (3D slice) | 3D workspace | `cmd:geometry.*`, `cmd:camera.set` | AC-MCP-103.1 |
| Lighting and material maps | REQ-MCP-103 (lighting slice) | `ui:panel.materials`, `ui:panel.lights` | `cmd:material.*`, `cmd:artdir.set_light` | AC-MCP-103.1 |
| Complete scenes | REQ-MCP-103 | `ui:panel.scene_hierarchy` | `cmd:scene.*` | AC-MCP-103.1 |
| Inspect and modify project assets | REQ-ARCH-209, REQ-ARCH-220 | `ui:panel.asset_browser` | `cmd:asset.*`, `qry:txn.plan`, `txn_execute` | AC-ARCH-220.1 |
| Render previews | REQ-MCP-103 | `ui:panel.preview` | `render_preview`, `cmd:render.request_preview` | AC-MCP-103.1 |
| Capture viewport output | REQ-UI-2211 | viewport context menu | `qry:viewport.capture` | AC-UI-2211.1 |
| Inspect intermediate rendering results | REQ-ARCH-211 | `ui:panel.stage_inspector` | `qry:dep.product`, `qry:render.inspect_pixel` | AC-ARCH-211.1 |
| Validate against explicit constraints | REQ-MCP-103 | `ui:panel.diagnostics` | `qry:validate.*`, `qry:sprite.validate` | AC-MCP-103.1 |
| Batch operations | REQ-ARCH-220, REQ-ARCH-221, REQ-ARCH-222 | none (agents) | `qry:txn.plan`, `txn_execute`, `batch` | AC-ARCH-220.1, AC-ARCH-222.1 |
| Exports | REQ-MCP-103 | `ui:panel.export_settings` | `cmd:export.compile`, `cmd:export.write`, `export` | AC-MCP-103.1 |
| Operation errors and diagnostics | REQ-UI-2205 | `ui:panel.diagnostics` | `qry:diag.records`, outcome error details | AC-UI-2205.1 |
| Undo and redo | REQ-ARCH-208 | Edit menu | `cmd:history.*` | AC-ARCH-208.1 |
| Atomic transactions | REQ-ARCH-220 | none | `cmd:txn.apply`, `txn_execute` | AC-ARCH-220.1 |
| Structured access, not clicks or screenshots | REQ-MCP-100 | none | all generated tools | AC-MCP-100.1 |
| GUI has no privileged operation | REQ-MCP-100, REQ-UI-2209 | every `ui:` element | all generated tools | AC-MCP-100.1, AC-MCP-100.2, AC-UI-2209.1 |
| Discovery, schemas, preconditions, postconditions, transactions, permissions, validation, diagnostics, bulk | REQ-MCP-101, 102, 104, REQ-ARCH-220 | `ui:panel.mcp_operations` | `qry:agent.capabilities`, `qry:agent.contract` | AC-MCP-101.1, AC-MCP-102.1, AC-MCP-104.1 |

### 4.2 Section 10 — unified semantics

| Bullet | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Step 1 create (drawing, procedural, 3D) | SCN-07 step 1 | `pixel_edit`, `procedural_synthesis`, 3D | `cmd:sprite.create`, `cmd:generator.instance_create` | AC-SCN-650.1 |
| Step 2 rig | SCN-07 step 2 | `skeletal_rigging` | `cmd:bone.create`, `cmd:skin.auto_weights` | AC-SCN-650.1 |
| Step 3 skeletal and frame-by-frame animations | derived-content.md §3 rule 5, SCN-07 step 3 | `animation` | `cmd:clip.create`, `cmd:frame.create` | AC-SCN-650.1 |
| Step 4 interchangeable equipment | derived-content.md §5.1 (Variant, Library), SCN-07 step 4 | rigging sockets, asset browser | `cmd:socket.create`, `cmd:variation.create` | AC-SCN-650.1 |
| Step 5 effects and material maps | SCN-07 step 5 | `material_palette` | `cmd:material.create` | AC-SCN-650.1 |
| Step 6 directional sprite sets | derived-content.md §7, SCN-07 step 6 | render bindings panel | `cmd:render.binding_create`, `cmd:anim.bake` | AC-SCN-650.1 |
| Step 7 instantiate in scenes | derived-content.md §5.1 (Instance) | `scene_composition` | `cmd:scene.object_add` | AC-SCN-650.1 |
| Step 8 propagation | REQ-ARCH-204, REQ-SCN-652 | `ui:panel.dependencies` | `qry:dep.impact` | AC-ARCH-204.1, AC-SCN-652.1 |
| Step 9 per-instance and per-frame overrides | REQ-ARCH-205, REQ-ARCH-206, REQ-UI-2201 | `ui:panel.overrides`, tool options | `cmd:override.pixel_paint`, `qry:dep.overrides` | AC-ARCH-205.1, AC-ARCH-206.1, AC-UI-2201.1 |
| Step 10 preview under scene lighting | SCN-07 step 10 | lights panel | `cmd:render.request_preview` | AC-SCN-650.1 |
| Step 11 export through a profile | SCN-07 step 11 | `export_compilation` | `cmd:export.compile` | AC-SCN-650.1 |
| Step 12 GUI or MCP | REQ-SCN-650, REQ-MCP-100 | all | all | AC-SCN-650.1 |
| Authoritative source data | REQ-ARCH-200, REQ-ARCH-201 | product badge (REQ-UI-2200) | `qry:dep.explain` | AC-ARCH-200.1, AC-ARCH-201.1 |
| Derived data | REQ-ARCH-200, REQ-ARCH-203 | stale marker | `qry:dep.product` | AC-ARCH-203.1 |
| References | derived-content.md §5.1; DATA REQ-DATA-020 | Source section of the inspector | `qry:dep.graph` | AC-ARCH-209.1 |
| Inheritance | derived-content.md §5.2 | inspector Source section | `qry:dep.overrides` | AC-ARCH-205.1 |
| Overrides | REQ-ARCH-205, 206 | `ui:panel.overrides` | `qry:dep.overrides` | AC-ARCH-205.1, AC-ARCH-205.2 |
| Evaluation order | REQ-ARCH-202 | `ui:panel.stage_inspector` | `qry:dep.product` | AC-ARCH-202.1 |
| Invalidation and dependency propagation | REQ-ARCH-203, REQ-ARCH-204 | `ui:panel.dependencies` | `qry:dep.impact`, `qry:dep.explain` | AC-ARCH-203.1, AC-ARCH-204.1 |
| Caching | REQ-ARCH-203, REQ-ARCH-210, PERF REQ-PERF-106 | stale marker | `qry:dep.explain` | AC-ARCH-210.1 |
| Baking | derived-content.md §6.5, §7; REQ-ARCH-207 | inspector Source section for baked cels | `bake.rebake` (request R-1) | AC-ARCH-207.1, AC-ARCH-207.2 |
| Serialization | REQ-ARCH-201, derived-content.md §9 | none | none | AC-ARCH-201.1 |
| Undo | REQ-ARCH-208 | Edit menu | `cmd:history.*` | AC-ARCH-208.1 |
| Manual corrections vs changed sources never destroyed | REQ-ARCH-206, REQ-ARCH-207, INV-ARCH-021 | drift and parked markers, `ui:panel.overrides` | `qry:dep.overrides`, `cmd:conflict.*` | AC-ARCH-206.1 to 206.5, AC-ARCH-207.1 |

### 4.3 Section 11 — frontend (the shell, shared components, workspace system)

| Bullet | Spec | Frontend id | MCP | AC |
|---|---|---|---|---|
| Dedicated workspaces (drawing, animation, rigging, procedural, 3D, material, scene, asset) | arch-workspace-system.md §1 | `ui:ws.*` presets; other slices add `three_d_assist`, `asset_management` | `cmd:workspace.activate` | AC-UI-2203.1 (drawing); others by slices |
| Dockable and resizable panels | REQ-UI-050 (existing), docking.md | `cmd:workspace.dock_move`, `cmd:workspace.resize_split` | same | AC-UI-050.1 (existing) |
| Multiple simultaneous viewport types | `frontend/viewport/` (existing); capture REQ-UI-2211 | `ui:panel.viewport` | `qry:viewport.capture` | AC-UI-2211.1 |
| Tabbed documents | documents-and-fullscreen.md (existing) | document tabs | `cmd:document.activate` | existing |
| Context-sensitive property inspectors | arch-workspace-system.md §4, REQ-UI-2203 | `ui:panel.properties` | `qry:asset.get` | AC-UI-2203.3 |
| Hierarchical object and layer browsers | panels/document-hierarchy.md, layer-hierarchy.md (existing) | `ui:panel.document_hierarchy` | `qry:layer.tree` | existing |
| Advanced timelines; curve editors; node graph editors | panels/animation-timeline.md, animation-curves.md, generator-graph.md (existing; extended by slices) | `ui:panel.timeline`, `ui:panel.animation_curves`, `ui:panel.generator_graph` | `cmd:key.*`, `cmd:generator.graph_edit` | existing and slices |
| Asset browsers | panels/asset-browser.md (existing; asset slice) | `ui:panel.asset_browser` | `qry:asset.list` | existing |
| Material channel inspectors; lighting controls | lighting slice | `ui:panel.materials`, `ui:panel.lights` | `cmd:material.*` | lighting slice |
| Global search and command palette | REQ-UI-2206 | `qry:ui.global_search`, palette | `ui_global_search` | AC-UI-2206.1 |
| Customizable keyboard shortcuts | REQ-UI-2207, shortcuts/ (existing) | shortcut editor | `cmd:prefs.*` | AC-UI-2207.1 |
| Configurable workspace layouts; persistent preferences | workspaces-presets.md §4, §5 (existing) | `cmd:workspace.save_preset` | same | AC-UI-052.1 (existing) |
| Context menus | REQ-UI-2202 | context menus | local actions, `qry:dep.*` | AC-UI-2202.1 |
| Tool settings | REQ-UI-2201 | `ui:panel.tool_options` | `cmd:tool.*` | AC-UI-2201.1 |
| Visual operation feedback | REQ-UI-2200, REQ-ARCH-210 | badge, stale, drift, parked markers | `qry:dep.explain` | AC-UI-2200.1, AC-ARCH-210.1 |
| Progress and cancellation | REQ-UI-2204 | status bar, `ui:panel.jobs` | `cmd:job.cancel` | AC-UI-2204.1 |
| Accessible diagnostics and errors | REQ-UI-2205 | `ui:panel.diagnostics` | `qry:diag.records` | AC-UI-2205.1 |
| Restrained consistent aesthetic; drawing uncluttered | REQ-UI-2203, design system (existing) | `preset(pixel_edit)` | none | AC-UI-2203.1 to 903.3 |
| Traditional drawing not more cumbersome | REQ-UI-2203 | `pixel_edit` | none | AC-UI-2203.2 |
| Desktop and browser | REQ-UI-2208 | capability rows | none | AC-UI-2208.1 |

### 4.4 Section 12 — architecture (persistence, export loss and recovery belong to slice `scenes`)

| Bullet | Spec | Frontend | MCP | AC |
|---|---|---|---|---|
| Rust and purely functional core | REQ-ARCH-001 (existing), REQ-PRD-155 | none | none | AC-PRD-155.1 |
| Explicit data models, transitions, contracts, deterministic evaluation | REQ-ARCH-200 to 202 | none | `qry:agent.contract` | AC-ARCH-202.1, AC-MCP-102.1 |
| Effects at boundaries | REQ-ARCH-062 (existing), REQ-ARCH-210 | none | none | AC-ARCH-210.1 |
| Shared foundational representations, no per-workspace duplicates | REQ-ARCH-200, REQ-UI-2209 | one inspector, one dispatcher | none | AC-ARCH-200.1, AC-UI-2209.1 |
| Deterministic operation evaluation | REQ-ARCH-202 | none | none | AC-ARCH-202.1 |
| Transactional modifications | REQ-ARCH-031 (existing), REQ-ARCH-220 | none | `cmd:txn.apply`, `txn_execute` | AC-ARCH-220.1 |
| Consistent undo and redo | REQ-ARCH-208 | Edit menu | `cmd:history.*` | AC-ARCH-208.1 |
| Incremental computation; dependency-aware invalidation; efficient caching | REQ-ARCH-203, REQ-PERF-106 | stale marker | `qry:dep.explain` | AC-ARCH-203.1 |
| Background computation; operation cancellation | REQ-PERF-108, REQ-ARCH-210 | REQ-UI-2204 | `cmd:job.cancel` | AC-PERF-108.1, AC-UI-2204.1 |
| Large projects; large timelines | REQ-PERF-101, 102, 103 | REQ-UI-2210 | none | AC-PERF-101.1, AC-PERF-102.1 |
| Efficient GPU use; bounded memory | REQ-PERF-106 | none | none | AC-PERF-106.1 |
| Crash recovery; versioned persistence; backward-compatible evolution; export loss reporting | slice `scenes` (not mine); derived-content.md §9 states what is saved | | | REQ-ARCH-201 states the saved set |
| Import and export compatibility with the reference editor preserved | REQ-UI-2203, REQ-PRD-153 | `pixel_edit` | none | AC-UI-2203.2 |
| Measurable performance, workload assumptions, budgets | performance/expanded-workloads.md §1 to §3 | none | none | AC-PERF-100.1 to AC-PERF-108.1 |

## 5. Brief-wide traceability seed (capability to authoritative spec)

For `spec/traceability`, owned by the coordinator. One row per brief section; the detail rows of other slices come from their ledgers.

| Brief section | Authoritative spec (this slice and existing) |
|---|---|
| 1 Advanced animation | `animation/` (existing), slice `anim`; common model derived-content.md §3 rule 5, §6.2, §7 |
| 2 Non-destructive editing | `editor/non-destructive/` (existing), slice `nd`; derived-content.md §3, §5, §6 |
| 3 Procedural assets | `synthesis/` (existing), slice `proc`; derived-content.md §3 (stage `Generate`), qry:dep.product |
| 4 3D-assisted pixel art | slice `3d`; stages `Compose3d`, `Shade` |
| 5 Lighting and materials | `rendering/` (existing), slice `3d`; stage `Shade` |
| 6 Scenes | `environments/` (existing), slice `scenes`; derived-content.md §5 |
| 7 Asset management | slice `scenes`; `qry:dep.*` of ADR-1502 |
| 8 Pixel utilities | slice `util` |
| 9 MCP | `mcp/expanded-surface.md`, `architecture/bulk-operations.md`, REQ-MCP-100 to 104 |
| 10 Unified semantics | `architecture/derived-content.md`, SCN-07 |
| 11 Frontend | `frontend/application-shell/arch-workspace-system.md` and the workspace and panel files of every slice |
| 12 Architecture | `architecture/`, `performance/expanded-workloads.md`, REQ-PRD-154, REQ-PRD-155 |
