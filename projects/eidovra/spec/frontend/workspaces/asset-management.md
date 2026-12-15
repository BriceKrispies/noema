# ui:ws.asset_management — Asset management workspace

Area `UI`. Index: [index.md](index.md). Identifier blocks REQ-UI-1110 to 1118 (new) and REQ-UI-1478 and 1479 (kept from the scene slice, rewritten for the merged workspace). Mockup: [../mockups/x-asset-management.svg](../mockups/x-asset-management.svg). Shared rules: [shared-rules.md](shared-rules.md). Domain: `persistence/` (catalog, project operations, asset revisions, external files), `architecture/derived-content.md` and `architecture/bulk-operations.md` (dependency graph, impact, plans). This file defines no command, query or domain rule.

The scene slice's earlier `scene_environment` workspace was merged (ADR-1509): its tile, terrain, collision, override, snap and scene-timeline panels are in `ui:ws.scene_composition`; its project asset catalog, dependencies, asset history and external-file panels are here; its pipeline and loss panels are in `ui:ws.export_compilation`.

## 1. Purpose

Find, organise, inspect, compare, repair and operate on every asset of the project in one place: the browser grid of the asset tree, the project-wide catalog (folders, collections, tags, filters, smart collections), dependency and reverse-dependency inspection, unused and missing-reference repair, revision history with visual compare and restore, variants and inherited properties, external file changes, and project-wide batch operations with the affected assets previewed before anything runs (brief section 7; brief section 10 steps 7 and 8).

It adds no document state. A shared asset is edited elsewhere (`cmd:workspace.activate` with the asset selected, never a second editor here, CL-W-25); the workspace shows what depends on it and what a change would do.

## 2. Default panel arrangement

The default tree is `preset(asset_management)` in `application-shell/workspaces-presets.md` section 2.0b (single source). Groups in tree order: the left dock `H[a=380, b=*]`, `V[a=640, b=*]`, holding `Tabs(0)[ui:panel.asset_browser]` above `Tabs(0)[ui:panel.scene_asset_catalog, ui:panel.scene_external_changes]`; the centre column `V[a=*, b=300]` holding `DOC[ui:panel.viewport]` (asset preview and revision compare) above `Tabs(0)[ui:panel.dependencies, ui:panel.jobs, ui:panel.log]`; and the right dock `H[a=*, b=340]`, `V[a=500, b=*]`, holding `Tabs(0)[ui:panel.properties, ui:panel.variations]` above `Tabs(0)[ui:panel.scene_revision_compare, ui:panel.revision_history]`.

Primary panel: `ui:panel.asset_browser`. Panels opened with `cmd:panel.open`: `ui:panel.project_explorer`, `ui:panel.render_bindings`. The Dependencies panel has the views Uses, Used by, Impact, Unused, Missing and Plan; the Plan view is the project operation plan (`panels/scene-batch-plan.md`, `ui:control.dependencies.plan`).

Shared panels and their opening sections (CL-W-26): `ui:panel.properties` opens on its Identity, Source and Export and metadata sections (`arch-workspace-system.md` section 4); `ui:panel.asset_browser` is the same panel as in the other workspaces and here shows the full project tree with the catalog filters applied.

### Rectangles (points; x, y, width, height)

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Asset browser | 48, 56, 380, 640 | 48, 56, 380, 563 | 72, 56, 200, 560 |
| Catalog and external files | 48, 701, 380, 355 | 48, 624, 380, 120 | rail: 48, 56, 24, 560 |
| DOC group | 433, 56, 1142, 695 | 433, 56, 588, 383 | 277, 56, 518, 435 |
| Viewport | 433, 80, 1142, 671 | 433, 80, 588, 359 | 277, 80, 518, 411 |
| Dependencies, jobs and log | 433, 756, 1142, 300 | 433, 444, 588, 300 | 277, 496, 518, 120 |
| Properties and variations | 1580, 56, 340, 500 | 1026, 56, 340, 500 | 800, 56, 200, 560 |
| Asset history and revision history | 1580, 561, 340, 495 | 1026, 561, 340, 183 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 380 − 340 = 1142`; DOC height `995 − 300 = 695`; left groups 640 and `995 − 640 = 355`; right groups 500 and `995 − 500 = 495`.
- 1366×768: no collapse step. Centre width `1308 − 720 = 588`; DOC height `683 − 300 = 383`, so the viewport is 359 high, above the floor. The left first group is clamped: `min(640, 683 − 120) = 563`, the second is `683 − 563 = 120`; right groups 500 and `683 − 500 = 183`.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3: both docks are 200 wide and their second groups are 24-point rails (`RL = RR = 24`); centre `x = 253 + 24 = 277`, width `566 − 24 − 24 = 518`; DOC height `560 − 120 − 5 = 435`. The viewport is 518 × 411, above 480×320.

## 3. Toolbar contents

- **Tool-options bar**, left to right: Search field (`qry:catalog.search` after 200 ms idle; tokens `tag:`, `type:`, `-unused`, `missing`), filter chips Tags, Type, Status, Collection (panel-local filter state), Sort and View (`local:`), thumbnail size (`local:`), Compare (switch the viewport to the compare mode, `cmd:viewport.compare_set`), Batch (opens the Plan view: `cmd:workspace.activate`, `cmd:panel.open` for `ui:panel.dependencies`), New asset (`cmd:asset.create`, the new-asset form of `ui:panel.project_explorer`).
- **Tool strip:** Select, Pan, Zoom, Compare slider (session).
- **Status bar:** asset count, selected count, unused count (`qry:dep.unused`), missing-reference count (`qry:dep.missing`), shared asset count, project file name.

## 4. Task-specific tools

| Task | Surface | Command or query | Preview |
|---|---|---|---|
| Find assets | Search field, chips, collections, tags | `qry:catalog.search`, `qry:catalog.folders`, `qry:catalog.tags` | results page of 200 with "Showing the first N. Refine the search." beyond the limit of `common.md` section 9.3 |
| Organise | drag to a collection or folder; Tag, Move | `cmd:catalog.info_set`; bulk through the Plan view | the Plan view lists every affected asset before anything runs |
| Inspect dependencies | Dependencies panel views | `qry:dep.graph` (direction Uses or Used by), `qry:dep.impact` | impact footer for the selection |
| Find unused and missing | Unused and Missing views, smart collections | `qry:dep.unused`, `qry:dep.missing` | the lists |
| Repair a missing reference | Repair… per row (Relink, Clear, Remove holder, Placeholder), then Apply | `cmd:dep.repair` | the row shows the chosen action before Apply (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Compare revisions | Asset history and compare; viewport compare mode | `qry:revision.asset_history`, `cmd:revision.asset_compare`, `qry:revision.diff` | side by side, swipe or difference, with the changed pixel count |
| Restore a revision | Restore this version (in place, as new, undelete) | `cmd:revision.asset_restore` | one new revision is added; no revision is deleted |
| Variants and inheritance | Variations panel; inherited values in Properties marked "inherited" with Detach | `cmd:catalog.variant_create`, `cmd:catalog.info_set` | the field shows the base value and the override count |
| External changes | External files panel | `qry:external.links`, `cmd:external.check`, `cmd:external.resolve` | a changed file is flagged; nothing is applied until Reload, Keep mine, Relink or Detach is chosen |
| Project batch operation | Plan view | `qry:project.batch_plan`, `cmd:project.batch_apply` | affected entities by document, blocked entities, library steps, warnings, plan hash |

## 5. Components

```
AssetManagementWorkspace
├─ ToolOptionsBar: Search, FilterChips, Sort, View, ThumbSize, Compare, Batch, NewAsset
├─ ToolStrip (select, pan, zoom, compare slider)
├─ DockArea
│  ├─ AssetBrowser
│  ├─ AssetCatalog / ExternalChanges
│  ├─ Viewport (asset preview | revision compare)
│  ├─ Dependencies (Uses, Used by, Impact, Unused, Missing, Plan) / Jobs / Log
│  ├─ Properties / Variations
│  └─ AssetHistoryCompare / RevisionHistory
└─ StatusBar
```

## 6. Interaction state diagram (main task: preview and apply a project operation)

`Browsing` → (a bulk control or Batch is pressed) `Planning` (`qry:project.batch_plan` runs as a job; the Plan view shows "Planning..." with Cancel after 150 ms; nothing is sent to the project) → `Previewed` (operations, affected entities by document, library steps, warnings, plan hash) → (Apply) `Applying` (one `cmd:project.batch_apply` with the displayed hash) → `Done` ("Applied to N entities. Undo with Ctrl+Z.") or `Stale` (`err:project.plan_stale`: the plan is recomputed and shown again, nothing was applied) or `Blocked` (`err:project.batch_invalid`: Apply is disabled and the blockers are listed) or `TooLarge` (`err:project.batch_too_large`). Cancel plan or Escape returns to `Browsing` with no command. The Plan view stays inline: the user can browse in the other panels while it is open, and a change made meanwhile makes the plan `Stale` at Apply.

Session or document: filters, sort, view mode, thumbnail size, compare mode and the A and B revision choice are session or panel state; catalog edits, repair, restore and batch apply are commands.

## 7. Operations

- **Transactional and undoable.** `cmd:project.batch_apply` is one transaction: one history entry per affected document and one project entry, undone by Ctrl+Z as separate steps for the documents and for the library steps (the project undo stack, `persistence/history-undo.md` §2.1), which Apply announces before it runs (`persistence/project-operations.md`, P11 of the integration ledger).
- **Reports its effects first.** Every project-wide operation reaches the project only through the Plan view; the Delete, Replace, Tag and Move controls of the other panels open it (checklist CL-X-02).
- **Shared asset propagation.** After a shared asset changes, the Dependencies panel's Used by view shows the updated count and the viewport of any open document that uses it refreshes through the dependency graph (`REQ-ARCH` of `architecture/derived-content.md`); this workspace does not recompute.
- **Restore.** Restore in place adds a new revision whose content equals the chosen one; Restore as new creates a new asset; undelete restores a deleted asset with its catalog facts. Referencing documents resolve to the restored content on their next evaluation.
- **External changes.** A file changed outside the application is detected by `cmd:external.check` or the host observer; its row shows "changed on disk" with Reload, Keep mine, Relink… and Detach; with the policy Ask nothing is applied until one is chosen; Reload keeps a backup (`ui:panel.scene_external_changes`).

## 8. Event to command mapping

| Event | Command or query | Undo |
|---|---|---|
| Search text, filter chip, collection or folder click | `qry:catalog.search`, `qry:catalog.folders`, `qry:catalog.tags` | none |
| Edit catalog facts (folder, tags, collections, description, keep, template) | `cmd:catalog.info_set` | one entry |
| Create variant, instantiate template | `cmd:catalog.variant_create`, `cmd:catalog.template_instantiate` | one entry |
| Rename, duplicate, delete an asset | `cmd:asset.rename`, `cmd:asset.duplicate`, `cmd:asset.delete` | one entry |
| Dependencies view, impact | `qry:dep.graph`, `qry:dep.impact`, `qry:dep.unused`, `qry:dep.missing` | none |
| Repair missing reference | `cmd:dep.repair` | one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Compare revisions | `qry:revision.asset_history`, `cmd:revision.asset_compare`, `qry:revision.diff` | none |
| Restore revision | `cmd:revision.asset_restore` | one entry |
| Check or resolve external file | `cmd:external.check`, `cmd:external.resolve`, `cmd:external.link_set`, `cmd:external.link_remove` | one entry for resolve and link edits |
| Plan then apply a project operation | `qry:project.batch_plan`, `cmd:project.batch_apply` | one transaction |
| Select an entity | `cmd:selection.set` | none |
| Cancel a plan or an apply job | `cmd:job.cancel` | none |
| Open another workspace for an asset | `cmd:workspace.activate` | none |

MCP-only operations: none; each row is a generated tool of its namespace.

## 9. Focus and keyboard

- Opening the workspace focuses the Search field (`Ctrl+F` also focuses it while the workspace is active). Focus order: tool-options bar, tool strip, asset browser, catalog group, viewport, dependencies group, properties group, history group.
- Keymap context `Workspace:asset_management` (defaults, rebindable with `cmd:prefs.keymap_bind`; conflict domain this context and `Global`): Ctrl+F search, Ctrl+Alt+C compare, Ctrl+Alt+B batch plan, Alt+Left and Alt+Right move through the Dependencies views, F2 rename, Delete delete through the Plan view, Ctrl+Enter apply the open plan. Panel chords are in the panel files under `Panel:<id>`.
- Browser profile: no chord uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab or F5; Ctrl+F is allowed because the page takes it only when the canvas does not.
- Escape cancels a draft, then the open Plan view, then leaves an inline editor.

## 10. Responsive behaviour

`index.md` section 10 applies. At `W` compact the catalog group and the history group are 24-point rails opening as 200 × 560 overlays; the asset browser grid drops to one column of 200 points (`panels/asset-browser.md` window sizes). At `H` minimal the dependencies group is 120 high: the Plan view keeps its header, summary and footer, and the entity list shows 3 rows. At 1366×768 the left second group is 120 high, so the catalog list scrolls and its inspector section opens as an overlay of the group (`panels/scene-asset-catalog.md`).

## 11. Native and browser

Identical in structure. External-file observation: native observes through the host's file watcher; the browser uses the picked file handles and the manual Check now, and the status text says "Not watched in the browser" (`platforms/capability-matrix.md`; the control is disabled with that reason where the capability is absent).

## 12. End-to-end walkthrough (rename a tag across the project, then restore a revision)

1. Activate the workspace (`cmd:workspace.activate`); type `tag:tree` in Search (`qry:catalog.search`): 41 assets.
2. Select all, choose Tag → rename `tree` to `flora` in the bulk bar; the Plan view opens (`qry:project.batch_plan`): "41 entities in 3 documents, 1 warning, 0 library steps".
3. Apply (`cmd:project.batch_apply` with the displayed hash); Ctrl+Z undoes the whole batch in one step; redo applies it again.
4. Select `Oak`; the Dependencies panel shows Used by 12 (`qry:dep.graph`); the impact footer shows 3 documents (`qry:dep.impact`).
5. In Asset history and compare choose revisions 12 and 14 and compare (`cmd:revision.asset_compare`); the viewport shows the difference and "412 px changed".
6. Restore revision 12 as new (`cmd:revision.asset_restore`); the history shows revision 15; revisions 13 and 14 are still listed.
7. The Missing view lists `Brush Leafy`; choose Relink and Apply (`cmd:dep.repair`).

## 13. Requirements and acceptance criteria

### REQ-UI-1478 — Workspace arrangement
- **Statement:** The asset management workspace opens with the tree of section 2 and the rectangles of its table at the three reference window sizes and shows the panels listed for each group.
- **Priority:** must

#### AC-UI-1478.1 — Rectangles
- **Criterion:** At 1920×1080, 1366×768 and 1024×640 every group rectangle equals the table of section 2 with tolerance 0 on every edge, with no overlap and no gap other than the 5-point splitters, and the panels of each group are the listed tabs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("asset_management")].
do := [open_workspace("ws.asset_management")].
expect := [region_rect("asset_browser", 1920, 1080) == rect(48, 56, 380, 640), region_rect("asset_browser", 1366, 768) == rect(48, 56, 380, 563), region_rect("asset_browser", 1024, 640) == rect(72, 56, 200, 560), region_rect("catalog_and_external", 1920, 1080) == rect(48, 701, 380, 355), region_rect("catalog_and_external", 1366, 768) == rect(48, 624, 380, 120), region_rect("catalog_and_external", 1024, 640) == rect(48, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(433, 56, 1142, 695), region_rect("doc_group", 1366, 768) == rect(433, 56, 588, 383), region_rect("doc_group", 1024, 640) == rect(277, 56, 518, 435), region_rect("viewport", 1920, 1080) == rect(433, 80, 1142, 671), region_rect("viewport", 1366, 768) == rect(433, 80, 588, 359), region_rect("viewport", 1024, 640) == rect(277, 80, 518, 411), region_rect("dependencies_jobs_log", 1920, 1080) == rect(433, 756, 1142, 300), region_rect("dependencies_jobs_log", 1366, 768) == rect(433, 444, 588, 300), region_rect("dependencies_jobs_log", 1024, 640) == rect(277, 496, 518, 120), region_rect("properties_and_variations", 1920, 1080) == rect(1580, 56, 340, 500), region_rect("properties_and_variations", 1366, 768) == rect(1026, 56, 340, 500), region_rect("properties_and_variations", 1024, 640) == rect(800, 56, 200, 560), region_rect("history_and_revisions", 1920, 1080) == rect(1580, 561, 340, 495), region_rect("history_and_revisions", 1366, 768) == rect(1026, 561, 340, 183), region_rect("history_and_revisions", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-1478.2 — Golden and rails
- **Criterion:** The screenshot at each size matches `goldens/ui/workspace/asset_management.<width>x<height>.png` with at most 0.5 % of pixels differing by more than 2 per channel (viewport exact); at 1024×640 the catalog and history groups are 24-point rails whose overlays are 200 × 560, Escape closes an overlay and opening or closing sends 0 document envelopes. `../mockups/x-asset-management.svg` is the design reference.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("asset_management", Size), click(rail("catalog")), key("Escape")].
golden := stored_golden_image(workspace("asset_management"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.asset_management", Size), overlay_size_at_1024 == size(200, 560), document_envelopes == 0].
```

### REQ-UI-1110 — Project operations show their affected assets before they run
- **Statement:** Every control that would change more than one asset (bulk Tag, Move, Delete unused, Replace references, Delete with referrers) opens the Plan view and sends no change command until Apply; Apply sends one `cmd:project.batch_apply` carrying the displayed plan hash.
- **Priority:** must

#### AC-UI-1110.1 — Plan before apply
- **Criterion:** For each of 5 bulk controls the change commands sent before Apply number 0, the Plan view lists exactly the entities of `qry:dep.impact` for the operation grouped by document in ascending id order, and Apply sends 1 envelope named `project.batch_apply` whose `expected_plan` equals the displayed hash.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project of 3 documents, 41 tagged assets"), controls(["tag", "move", "delete_unused", "replace_references", "delete_with_referrers"])].
do := [for_each(Control, open_plan_from(Control)), press(apply())].
expect := [change_envelopes_before_apply == 0, listed_entities_equal_impact == true, envelope_kinds_after_apply == ["project.batch_apply"], expected_plan == displayed_hash].
```

### REQ-UI-1111 — One undo reverses a project operation
- **Statement:** A project operation without library steps is undone by one Ctrl+Z and redone by one Ctrl+Shift+Z; a plan with library steps shows the non-undoable count before Apply.
- **Priority:** must

#### AC-UI-1111.1 — Undo and redo
- **Criterion:** After applying a plan over 41 entities in 3 documents, one undo restores the canonical encoding of all 3 documents and the project to their prior values and one redo restores the applied values; a plan with 2 library steps shows "Library changes are undone separately: 2 steps".
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project of 3 documents, 41 tagged assets")].
do := [apply_plan(), undo(), redo()].
expect := [encodings_after_undo_equal_before == true, encodings_after_redo_equal_applied == true, library_warning_text == "Library changes are undone separately: 2 steps"].
```

### REQ-UI-1112 — Search and filters equal the catalog query
- **Statement:** The asset grid shows exactly the result of `qry:catalog.search` for the Search text and chips, in the query's order, in pages of 200.
- **Priority:** must

#### AC-UI-1112.1 — Results
- **Criterion:** For 50 combinations of text, tag, type, status and collection over a project of 5000 assets, the grid rows equal the query result in count and order and the first page renders within the frame budget of `common.md` section 9.2 with at most 8 overscan rows beyond the window.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_assets(5000), filter_combinations(50)].
do := [for_each(Filter, apply_and_read_grid(Filter))].
expect := [grid_equals_query == true, page_size == 200, overscan_rows_at_most == 8].
```

### REQ-UI-1113 — Dependencies are the dependency graph
- **Statement:** The Uses and Used by views equal `qry:dep.graph` for the selection in each direction; the Impact footer equals `qry:dep.impact`; unused and missing views equal `qry:dep.unused` and `qry:dep.missing`.
- **Priority:** must

#### AC-UI-1113.1 — Equality
- **Criterion:** For 30 selected assets the four lists equal their queries exactly; Used by of `Oak` shows 12 rows and the Impact footer 3 documents.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with shared asset Oak used by 12"), selections(30)].
do := [for_each(Asset, select_and_read_views(Asset))].
expect := [uses_equal_graph == true, used_by_equal_graph == true, impact_equal == true, unused_equal == true, missing_equal == true, oak_used_by_rows == 12, oak_impact_documents == 3].
```

### REQ-UI-1114 — Revision compare and restore keep history
- **Statement:** Compare is read-only; Restore adds one revision and removes none.
- **Priority:** must

#### AC-UI-1114.1 — Restore
- **Criterion:** Comparing revisions 12 and 14 sends `cmd:revision.asset_compare` only and leaves the history head unchanged; Restore as new of revision 12 adds exactly 1 revision, and all earlier revisions remain listed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("asset with 14 revisions")].
do := [compare(12, 14), restore_as_new(12)].
expect := [history_head_after_compare == history_head_before, revisions_after_restore == 15, earlier_revisions_listed == 14].
```

### REQ-UI-1115 — External changes are never applied silently
- **Statement:** A file changed on disk is flagged and changes the project only when the user chooses Reload, Keep mine, Relink or Detach.
- **Priority:** must

#### AC-UI-1115.1 — Ask policy
- **Criterion:** With policy Ask and one externally modified linked file, `cmd:external.check` flags 1 row, 0 resolve envelopes are sent until a choice is made, and Reload sends 1 `cmd:external.resolve` and creates a backup of the previous content.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("linked file, policy Ask"), modify_file_on_disk()].
do := [check_now(), read_rows(), choose_reload()].
expect := [flagged_rows == 1, resolve_envelopes_before_choice == 0, resolve_envelopes_after_choice == 1, backup_created == true].
```

### REQ-UI-1116 — Keyboard reach
- **Statement:** Every search, filter, compare, repair, restore and plan action is reachable without a pointer.
- **Priority:** must

#### AC-UI-1116.1 — Keyboard only
- **Criterion:** A keyboard-only script searches, filters by tag, opens a plan for Tag, applies it, compares two revisions and restores one with zero pointer events and sends the envelopes of section 8 only.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with tagged assets and revisions"), keyboard_only(true)].
do := [search_by_keyboard(), tag_plan_by_keyboard(), apply_by_keyboard(), compare_by_keyboard(), restore_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:project.batch_apply", "cmd:revision.asset_compare", "cmd:revision.asset_restore"]].
```

### REQ-UI-1117 — Layout floors at breakpoints
- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-1117.1 — Floor
- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport is at least 480×320 (518 × 411, 588 × 359 and 1142 × 671).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.asset_management")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

### REQ-UI-1479 — Menu rows bind to existing commands
- **Statement:** Every menu row of section 14 sends only the command it names, with the enable rule it states, and the new-from-template form refuses a cyclic or non-template choice with the owner's error. The rows are requests to the shell owner (`tools/eidovra-spec/requests-WG-6849-uib-b.md`).
- **Priority:** must

#### AC-UI-1479.1 — New from template
- **Criterion:** Choosing a template and a name sends one `scene.template_instantiate` envelope; a template that would create a cycle returns `err:scene.cycle`, which the form shows without closing and without changing the project.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_template("level_template"), project_with_cyclic_template("loop_template")].
do := [choose_menu("ui:menu.scene.new_from_template"), submit_form("level_template", "level_2"), choose_menu("ui:menu.scene.new_from_template"), submit_form("loop_template", "level_3")].
expect := [envelope_kinds == ["scene.template_instantiate", "scene.template_instantiate"], error_line_code_2 == "scene.cycle", form_open_after_2 == true, project_unchanged_by(2)].
```

#### AC-UI-1479.2 — Enable rules
- **Criterion:** Group selection is disabled with fewer than 2 selected objects, Ungroup is disabled unless a group is selected, and each disabled row sends nothing when activated.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_objects(3), selection(1)].
do := [activate(menu("ui:menu.scene.group")), activate(menu("ui:menu.scene.ungroup"))].
expect := [group_enabled == false, ungroup_enabled == false, envelopes == 0].
```

## 14. Menu rows (requests to the shell owner)

| Id | Label | Command | Shortcut | Enabled when | Notes |
|---|---|---|---|---|---|
| `ui:menu.scene.new_from_template` | New scene from template… | `cmd:scene.template_instantiate` (form: template, name, slot values from `qry:scene.template_slots`) | — | a project is open and at least one template scene exists | The form lists the template's slots with their defaults and sends one command; refusals (`err:scene.not_derived`, `err:scene.cycle`) are shown in the form |
| `ui:menu.scene.new_tile_layer` | New tile layer | `cmd:tilelayer.create` | — | a scene is active | Opens the property block of `ui:panel.scene_tile_layers` |
| `ui:menu.scene.group` | Group selection | `cmd:scene.object_group` | Ctrl+G | two or more objects selected | |
| `ui:menu.scene.ungroup` | Ungroup | `cmd:scene.object_ungroup` | Ctrl+Shift+G | a group is selected | |
| `ui:menu.scene.nest_scene` | Insert scene as nested… | `cmd:scene.object_add` | — | a scene is active and another scene exists | The picker lists scenes without a cycle (`qry:scene.containing`) |
| `ui:menu.project.batch_operation` | Project operation… | `qry:project.batch_plan` via `ui:control.dependencies.plan` | Ctrl+Alt+B | a project is open | Activates this workspace and opens the Plan view |

## 15. Errors

Each error is shown on the control or row that raised it, never in a modal dialog:

- The refusals of `cmd:project.batch_apply` for an invalid, stale or oversized plan appear in the state line of the Plan view, with Apply disabled where the state says so (section 6).
- The errors of `cmd:dep.repair` appear on the row of the Missing view that raised them.
- The errors of `cmd:revision.asset_compare` and `cmd:revision.asset_restore` appear on the row of Asset history and compare.
- The errors of `cmd:external.resolve` and `cmd:external.link_set` appear on the row of External files.
- The errors of `cmd:catalog.info_set` appear inline on the inspector field that raised them.

Layout errors: [errors.md](errors.md).

## 16. Accessibility

- Asset grid cells are announced with name, kind and badges ("Oak, sprite, shared, used by 12"); the Used by and Uses lists are lists with the row count announced on change.
- Badges (shared, variant, unused, missing, inherited) are text, never colour alone. The Plan view announces "41 entities in 3 documents, 1 warning" in a polite live region; blockers are assertive.
- Reduced motion removes the thumbnail fade-in and the compare swipe animation; the swipe position follows the slider value. The general rules of `shared-rules.md` apply.

## 17. Test identifiers

### TEST-UI-1478 — Workspace arrangement
- **Verifies:** AC-UI-1478.1, AC-UI-1478.2, AC-UI-1117.1
- **Method:** ui-interaction

### TEST-UI-1479 — Menu rows
- **Verifies:** AC-UI-1479.1, AC-UI-1479.2
- **Method:** ui-interaction

### TEST-UI-1110 — Plan before apply, search, dependencies and keyboard reach
- **Verifies:** AC-UI-1110.1, AC-UI-1112.1, AC-UI-1113.1, AC-UI-1116.1
- **Method:** ui-interaction

### TEST-UI-1111 — Undo, restore and external files
- **Verifies:** AC-UI-1111.1, AC-UI-1114.1, AC-UI-1115.1
- **Method:** integration
