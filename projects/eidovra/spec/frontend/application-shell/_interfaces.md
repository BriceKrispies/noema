# Application shell: interfaces with other areas

Owner: UI. This file lists what the shell consumes from other areas, what it provides, and the contract issues the owners must decide.
The validator flags the consumed identifiers in §1 as undefined until their owners define them; those flags are the open cross-area needs.

## 1. Consumes

| Owner | Identifier | Need |
|---|---|---|
| PER | `cmd:project.new`, `cmd:project.open`, `cmd:project.save`, `cmd:project.save_as`, `cmd:project.close`, `cmd:project.export`, `cmd:project.import` | File menu rows (menus-file-edit-view-image-layer-select.md §1); project close and save in the close flow of documents-and-fullscreen.md §3 |
| PER | `cmd:document.open`, `cmd:document.close { document, confirmed }`, `cmd:document.create`, `cmd:document.rename` | Document tabs (documents-and-fullscreen.md §1 and §3). Opening an already-open document is PER's refusal `err:document.already_open`; the shell then selects the tab itself |
| PER | `qry:document.list`, `qry:document.head` (the `dirty` field), `qry:history.list` | Document tab set and dirty marker (`dirty` of `qry:document.head`); `undo_available` and `redo_available` facts of `MenuContext` (`qry:history.list`, replacing the earlier draft's history query) |
| PER | `err:document.unsaved_changes` | Refusal that opens the Confirm modal of documents-and-fullscreen.md §3.1 |
| PER | `cmd:document.activate { document }` (persistence/commands-document-activate-revert.md, AC-PER-059.2): sets `SessionState.active_document` to an open document (`err:document.not_open` otherwise). It is the one owner command (ADR-0022 item 4, closing DEF-UI-R7-540); the shell relies on neither `cmd:document.open` nor `cmd:document.close` setting `active_document`, and `cmd:document.close` sets it to `None` when it closes the active document. The shell reads `active_document` for `document_open` (view-models.md §3.2) | Document tab activation (documents-and-fullscreen.md §1) |
| PER | `cmd:document.revert { document, confirmed }` (persistence/commands-document-activate-revert.md; errors `err:document.not_found`, `err:document.not_open`, `err:document.not_dirty`, `err:store.confirmation_required`, `err:document.in_use`) | The File menu row `ui:menu.file.revert` and the flow of documents-and-fullscreen.md §3.4 (ADR-0022 item 5, closing DEF-UI-R7-546) |
| PER | `cmd:history.undo`, `cmd:history.redo` | Edit menu rows |
| PER | `SessionState.active_document`, session selection | Input of `derive_menu_context` (view-models.md §3.2) |
| viewport | `cmd:viewport.set_zoom`, `cmd:viewport.fit`, `cmd:viewport.set_overlay`, `ViewportState` | View menu rows (menus-file-edit-view-image-layer-select.md §3); overlay facts `grid_visible`, `rulers_visible`, `guides_visible`, `onion_enabled`. Workspaces that name a zoom command must use the viewport owner's `set_zoom` |
| PXL | `cmd:tool.select`, `cmd:tool.set_settings`, `qry:tool.list`, `ToolId`, `ToolSettings`, `ToolState.active`, `err:keymap.unsupported_key` | Tool strip, context bar, Tools menu (menus-tools-window-settings-help.md §1: one `ui:tool.<serial name>` row per `ToolId` variant); the keymap code of `cmd:prefs.keymap_bind` |
| EXP | `cmd:export.compile`, `cmd:export.write`, `cmd:export.profile_create`, `err:export.destination_exists`, `err:export.write_failed` | File menu export rows and the Compile shortcut (menus-file-edit-view-image-layer-select.md §1 and §7) |
| SEC | `err:permission.path_refused` (rule F-SEC-08), `cmd:permission.revoke_all`, `cmd:permission.revoke` | Path refusals (commands-queries.md §6 and §5a); agent revocation rows (menus-tools-window-settings-help.md §6, REQ-UI-141) |
| PLAT | `PointerSample`, `PointerKind`, `PointerPhase`, `CAP-PLAT-PEN`, `CAP-PLAT-PEN-TILT`, `CAP-PLAT-PEN-ERASER` | Stroke input and the Diagnostics pen rows (frontend/index.md rule 7) |
| DS | `ThemeTokens` fields read by `ShellMetrics` (types.md section 9.1): `metrics.menu_bar_h`, `toolbar_h`, `status_bar_h`, `tab_strip_h`, `panel_title_h`; `panels.splitter_hit_w`, `tooltip_max_w`, `floating_min_w/h`, `floating_default_w/h`, `side_min_w`, `bottom_min_h`, `window_min_w/h` | Shell chrome sizes (design-system/tokens.md section 6.1) |
| PXL | `cmd:brush.create_custom`, `cmd:brush.delete`, `cmd:color.swap`, `cmd:color.reset`, `cmd:palette.add`, `cmd:palette.sort`, `cmd:palette.library_create` | Tools menu rows |
| PXL | `cmd:mask.deselect`, `cmd:clipboard.*`, `cmd:frame.*`, `cmd:tag.*`, `cmd:slice.*`, `cmd:tileset.*`, `cmd:tilemap.*`, `cmd:onion.set`, `cmd:guide.*`, `cmd:grid.*`, `cmd:sheet.*` | Sprite, Edit and Select menu rows (menus-sprite-generate-geometry-rig.md) |
| ARCH | `cmd:app.quit` (no payload, no `force`) returning `err:app.unsaved_changes` with the dirty documents (window-and-chrome.md §2.2), `cmd:job.cancel`, `qry:job.list`, `JobStatus`, `LogLevel`, `cmd:diag.set_level`, `cmd:diag.clear` | Window close, progress presentation (dialogs-notifications-progress.md §4), Help menu rows |
| ARCH | `JobRecord.running_since: Option<Timestamp>` (set by the transition that moves a job to `Running`, `None` while `Queued`) and `JobRecord.show_progress`, both carried by the job record of `qry:job.list`. Both are fields of `JobRecord` in state-model.md (`running_since` by ADR-0094, set by rule L2 of effects-jobs.md) and are returned by `qry:job.list` (queries.md); `running_since` is the one source of the 1000 ms rule of dialogs-notifications-progress.md §4.2 | Progress toast rule (AC-UI-082.1) |
| ARCH | `qry:app.status` with the time of the last applied `Tick` | Notification base time (ADR-0972, `UiState::clock_seen`), the status bar app segment (panel-registry.md §2) |
| ARCH | `Effect::Notify`, `Effect::OpenExternal`, `Effect::PickFile` | Notification posting and external pages (commands-queries.md §1); layout and preference files (workspaces-presets.md §6) |
| PLAT | `FilePickRequest`, `ExternalTarget`, the preference store, host fullscreen handling, window minimum size, browser unload prompt | Window and chrome (window-and-chrome.md §2 and §3), workspace import and export, preferences |
| PLAT | ADR-0901 (egui_dock behind `DockTree`), ADR-0903 (browser-reserved chords) | Docking library and the browser keymap (docking.md §12, menus-predicates.md §4) |
| DS | `ThemeTokens`, icon and token ids, scrim, emphasis and focus-accent tokens | Shell colours and sizes; the shell refers to DS tokens and does not define its own font sizes |
| SEC | `write.ui` capability | Commands that change preferences or layouts are allowed only with this capability for MCP sessions |
| MCP | the generated MCP tool and CLI surfaces of every command | `Surfaces` fields of commands-queries.md name them as generated |
| VER | the `ui-interaction` harness and the golden-image harness | testing.md §3 test methods |
| PXL, SYN, GEO, RIG, ANI, PHY, ENV, ART, RAS, EXP, EDIT, REN | menu commands they own | the menu rows of the menus-*.md files |
| panels/, workspaces/ | panel identifier spellings | Workspace and panel documents name panels by the registry rows only. panel-registry.md §1.2 states that the registry is the only written form (rulings-r1 R10.4: no alias rows and no retired-name table); `new_sprite` is the menu row `ui:menu.file.new_sprite`, and the agents' running operations are `ui:panel.mcp_operations`. Default dock trees are those of workspaces-presets.md §2 only; the workspace documents cite them |
| VER | the `ui-interaction` harness and the golden-image harness | testing.md §3 test methods |

## 2. Provides

| Identifier | Consumers | What |
|---|---|---|
| `type:UiState`, `type:Preferences`, `type:MenuContext`, `type:CanvasCursor`, `type:PendingExport`, `type:ViewTransient` | every frontend directory | the shell state and the menu facts (types.md). `UiState` holds the fields of rulings-r1 R4.3 (`canvas_cursor`, `viewports`, `sync_groups`, `outline_epochs`, `selection_primary`, `sampler_paused`, `pending_export`, `interaction`); the viewport's gesture state is `UiState.interaction` (R4.3), and `UiTransient` keeps presentation state only (frontend/index.md rule 3) |
| `ShellMetrics` (types.md section 9.1), `ShellLimits` (types.md section 9) | every frontend directory | the chrome sizes, read from `ThemeTokens`, and the structural limits of the shell |
| `type:PanelDescriptor`, `ui:panel.*` rows | panels/, viewport/, workspaces/ | the panel identifiers and their default placement (panel-registry.md §1) |
| `ui:toolbar.tools`, `ui:toolbar.context`, `ui:context.*`, `ui:statusbar.*` | panels/, viewport/, accessibility/ | the shell surfaces named by other directories (panel-registry.md §2 to §4) |
| `cmd:panel.open`, `cmd:panel.close`, `cmd:panel.set_collapsed` | workspaces/, panels/ | panel placement and collapse commands (commands-queries.md §3); a floating or re-docked panel is `cmd:workspace.dock_move` with a `Floating` or drop target (docking.md §4.2); focusing a panel is `cmd:ui.focus_set` |
| `cmd:workspace.activate`, `cmd:workspace.save_preset`, `cmd:workspace.delete_preset`, `cmd:workspace.reset_layout`, `cmd:workspace.dock_move`, `cmd:workspace.group_move`, `qry:workspace.current` | workspaces/, panels/ | the workspace commands (commands-queries.md §2). The names `switch`, `save_as`, `delete` and `reset` are withdrawn (DEF-UI-R1-650) |
| `cmd:ui.focus_set`, `cmd:ui.modal_open`, `cmd:ui.notify_post`, `cmd:ui.export_pick_destination`, `cmd:ui.export_pick_answer`, `cmd:ui.export_cancel`, `cmd:ui.sampler_pause`, `qry:ui.canvas_cursor` | accessibility/, interactions/, panels/, viewport/ | focus, modal, notification, export-destination, sampler and canvas-cursor commands and queries (commands-queries.md §1, §5, §5a) |
| `qry:ui.palette_search`, `qry:ui.menu_state`, `qry:ui.menu_context` | MCP, CLI | the same answers the UI shows: computed by the `ui_queries` module of `eidovra-core` (view-models.md §1, ADR-0022), not by `eidovra-view` |
| `ShellLimits` | every frontend directory | the size and count limits of the shell (types.md §9) |
| `INV-UI-001` to `INV-UI-009` | every frontend directory | the shell invariants (testing.md §1) |

## 3. Contract issues for owners to decide

1. **Browser reserved chord for the palette.** The default `Mod+Shift+A` is not in the browser-reserved table of platforms/browser-host.md §9.1, so the
   browser profile uses `Mod+Alt+Shift+A` (menus-predicates.md §4.2). PLAT confirms the reserved table and the alternative.
2. **Fullscreen as boundary-derived state.** `UiState::fullscreen` is set by `cmd:ui.fullscreen_set`; the host state is reflected by the
   boundary. No new `Effect` variant is requested; PLAT confirms that the host can set and report window fullscreen.
3. **`qry:app.status` last-tick time.** The notification base time (ADR-0972) needs the time of the last applied `Tick`. ARCH must expose it
   in `qry:app.status`, or the shell stores it from the `Tick` it applies (`UiState::clock_seen`).
4. **Duplicate decisions in the UI and DS range.** ADR-0968, ADR-0969 and ADR-0970 are superseded by ADR-0983, ADR-0984 and ADR-0985 (ADR-0146 item 3; their status lines say so, and ADR-0997, which gave the opposite direction, is superseded by ADR-0146). The shell cites only the surviving numbers. ADR-0991 is superseded by ADR-0994 (preset naming and limits). **ADR numbers in the shared UI and DS range.** The UI shell decisions were written first as ADR-0950 to ADR-0957. Other specialists wrote
   ADR-0950 to ADR-0952 and ADR-0955 to ADR-0979 in the same range, and the earlier UI files were overwritten. The UI shell now uses ADR-0956,
   ADR-0957, ADR-0971 to ADR-0973 and ADR-0983 to ADR-0985. The coordinator must confirm these numbers and update any reference from other directories that
   cites the old numbers (for example `frontend/workspaces/index.md` cites ADR-0951 and ADR-0952 for window chrome and menus).
5. **Font sizes.** The shell uses the DS type scale. Where the panel-registry row height conflicts with the DS row height, DS decides (ADR-0951 DS
   row height).
6. **References to PER-owned identifiers.** `cmd:project.*`, `cmd:document.*`, `qry:document.*`, `qry:history.*` are PER-owned. The shell cites only the
   identifiers listed in §1 and does not define them. No DECISION NEEDED row remains open in §1.
7. **Undefined `err:app.*` codes.** The shell cites none. The quit refusal is ARCH's `err:app.unsaved_changes` (§1, ARCH row); `err:project.unsaved_changes` is PER's refusal of `cmd:project.close` without `confirmed`.
8. **Resolved in round 2 (integ-r2-ui-shell), amended in round 3.** CI-UI-09, CI-UI-11, CI-UI-16 and the C-27 and C-29 requests are accepted:
   the fields and commands are in types.md §1 and commands-queries.md §1, §5 and §5a. Round 3 applies rulings-r1 R4.3 in full: the viewport's
   active interaction is `UiState.interaction` (types.md §1, default `Idle`, not persisted). ADR-0146 item 2 records the placement and marks ADR-0956 superseded on it (types.md §1); the status line of ADR-0956 names ADR-0146. Preset limits and names come
   from ADR-0994 and `PRESET_NAME_MAX_SCALARS`; the default trees are defined in workspaces-presets.md §2 (rulings-r1 R10.3).
9. **Ruling application.** rulings-r1 R1.2 (crate placement, `eidovra-ui-model` and `eidovra-view`), R2.2 (queries carry an actor), R4.3 and
   R4.4 (`UiState.interaction` and the shell fields), R5.3 (display zoom `[0.0625, 64.0]`, integer levels 1..=64 in the menu description,
   and the fit rule of viewport/state.md section 3.5), R5.4 and R5.5 (stroke input is `PointerSample`, frontend/index.md rule 7), R7.3
   (`err:permission.path_refused`, commands-queries.md section 6 and section 5a; the export write is raised to EXP, and the destination panel
   to panels/), R7.11 (browser screen reader `Degraded`), R8 (the dock side type is `DockSide`, the palette view row is `PaletteEntryView`,
   and `type:CommandRef` is the shell's own definition; components/index.md still defines it, raised), and R9.1 (lights: `ui:menu.scene.lights`
   is `cmd:scene.object_add` with `kind: Light`; no light-registry command in the shell) are applied in this area's files.

## 4. Identifier mapping for names other areas use

Names that PXL part C and other directories used before round 3, and the identifier this area defines for each:

| Name used by another area (plain text) | Shell identifier, or status |
|---|---|
| Cel, slice and tileset menu names (link, unlink, new cel, clear, new key, delete key, delete, remove unused) | the menu rows of menus-sprite-generate-geometry-rig.md, with the same identifiers |
| View menu names (grid settings, grid reset, clear guides) | the menu rows of menus-file-edit-view-image-layer-select.md, with the same identifiers |
| Tool names (slice, tile draw, and the other 22 `ToolId` variants) | `ui:tool.<serial name>` rows of menus-tools-window-settings-help.md section 1 |
| Preview window | `ui:panel.preview`, the Preview row of panel-registry.md section 1; its document is `frontend/panels/preview.md` |
| Tileset panel mode controls (two-state Draw Pixels or Draw Tiles, three-state Manual, Auto or Stack) | `ui:panel.tilesets.tile_edit_mode` and `ui:panel.tilesets.tileset_edit_mode`, panel-registry.md section 1.3 |
| Scene panel and depth panel of the ENV scene commands | `ui:panel.scene_settings` and `ui:panel.depth_layers`, panel-registry.md section 1 |
| File menu rows for project import and project export | `ui:menu.file.import_project` and `ui:menu.file.export_project`, menus-file-edit-view-image-layer-select.md section 1 |
| Play menu item of the preview window | not defined; the preview window is `ui:panel.preview` (DEF-UI-R2-432) |
| File menu new-sprite name used before round 3 | not defined; the file menu row is `ui:menu.file.new_sprite` (menus-file-edit-view-image-layer-select.md section 1) |
| Export panel package section, removed id form | `ui:control.export_settings.package`, a control of the Export settings panel (panels/export-settings.md); compile-pipeline.md must name it (raised, DEF-EXP-R3-626) |
| Render menu entries, viewport shortcuts, viewport sub-controls and light panels named by the rendering files | see section 5 |
| Reopen Closed File, New Sprite from Selection, the zoom levels 16 and 32, the Tiled Mode submenu, the timeline transfer between documents (REQ-PXL-800, -807, -809, -811, -814) | `ui:menu.file.reopen_closed`, `ui:menu.edit.new_sprite_from_selection`, `ui:menu.view.zoom_level_16`, `ui:menu.view.zoom_level_32`, `ui:menu.view.tiled_mode` with `ui:menu.view.tiled_off`, `tiled_both`, `tiled_x` and `tiled_y`, `ui:menu.sprite.transfer_from_document` (menus-file-edit-view-image-layer-select.md §9, menus-sprite-generate-geometry-rig.md §5.1) |
| Recover Files list (REQ-PXL-803, -804) and the series confirmation modal (REQ-PXL-819) | `ui:panel.recovery` (panel-registry.md §1 and §1.3) and `ui:modal.sequence_confirm` (dialogs-notifications-progress.md §1.5) |
| Terrain editing (`cmd:terrain.update`, `cmd:terrain.set_heights`, `cmd:terrain.delete`, DEF-UI-R5-541) | `ui:panel.terrain` and the terrain controls of panel-registry.md §1.6 (ADR-0071); ENV must list them in `Surfaces` (raised, DEF-ENV-R6-630) |
| Render menu entry "Render canonical" | `ui:menu.render.render_canonical` (menus-animation-physics-scene.md §3) |
| Keymap contexts Canvas and Timeline:<kind> (shortcuts/index.md §2.2) | `type:KeymapContext` and the resolution order of focus-and-keyboard.md §4.1 |

PXL's `structure/_interfaces.md` line that says these ids are not defined by UI is stale and is raised to PXL (DEF-PXL-R3-627).

## 5. Hosted sub-elements: decision

The viewport controls named by `rendering/commands.md` Surfaces (camera fields, zoom, pan, reset, preview mode, status line), the viewport shortcuts are **not** `ui:` identifiers of this area. The one render menu entry that REN names, "Render canonical", is the shell row `ui:menu.render.render_canonical` (menus-animation-physics-scene.md §3, DEF-UI-R4-720). The host panel `ui:panel.viewport` is the only identifier;
the sub-controls are described in `viewport/` under their own text, and REN names them as plain text (DEF-UI-R1-705, DEF-UI-R2-310). No
`ui:panel.lights.*` identifier exists (ADR-0417); the light scene objects are shown in `ui:panel.lights` (R9.1).
