# Export profiles, pipelines and sync

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1472 to REQ-UI-1473. Window arrangement: `workspaces/export-compilation.md`.

## ui:panel.scene_pipelines — Export profiles, pipelines and sync

Manages export profiles, pipelines, atlas sets and engine sync targets in one panel with four tabs: Profiles, Pipelines, Atlas sets, Sync. It runs a pipeline with a plan preview, shows progress and the report, and starts and stops sync. The export commands are in `export/`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Export ------------------------------------ [Profiles|Pipelines|Atlas sets|Sync] 24
| Pipelines                          | Stages of "game_build"                         |
| game_build          3 stages       | 1 Compile  profile characters                  |
| ui_atlas            2 stages       | 2 Pack atlas set  chars_pbr                    |
|                                    | 3 Validate  names.unique, atlas.fits  [error]  |
| [+] [dup] [del]                    | Naming: snake_case, prefix by kind...          |
|                                    | Loss: refuse   [Edit loss policy]              |
+-------------------------------------+------------------------------------------------+
| Plan: 38 files, 1 loss category [view]   Destination: ...\out   [Preview] [Run]      |
+----------------------------------------------------------------------------------------+
```

- Tab strip 24 px; left list 140 px wide with 20 px rows; right editor with 24 px property rows; footer 28 px. The Sync tab lists targets with a state mark, last run time and the modified files count; the Atlas sets tab shows the page plan occupancy as a bar per page.
- Progress of a run is a determinate bar with stage names and a Cancel button.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.export_compilation` (`workspaces/export-compilation.md`): the group "Right bottom" with the tabs `scene_pipelines` and `log`. The panel body is the group rectangle below its 24 px tab strip, and the panel header (24 px) sits inside it.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 1560, 581, 360, 475 | Body 451 px high. Header 24 and footer 28 leave 399 px for the list and editor, side by side (list 140 px wide). |
| 1366×768 | 1006, 581, 360, 163 | Body 139 px high. Header 24 and footer 28 leave 87 px; list and editor stay side by side (list 140 px wide) and the editor scrolls. |
| 1024×640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high. List and editor are shown in two steps (list, then editor with a Back button). |

### Data source

- `qry:export.profile_list`, `qry:export.pipeline_list`, `qry:export.pipeline_get`, `qry:export.atlas_set_list`, `qry:export.sync_status`.
- `qry:export.pipeline_plan` and `qry:export.atlas_set_plan` for the preview; `qry:export.loss_preview` for the loss line.
- Job events of a run and the `export.pipeline_finished` event for the report.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Profile New, Edit, Delete | Manage profiles | `cmd:export.profile_create`, `cmd:export.profile_update`, `cmd:export.profile_delete` |
| Pipeline New, Edit, Delete | Manage pipelines | `cmd:export.pipeline_create`, `cmd:export.pipeline_update`, `cmd:export.pipeline_delete` |
| Preview | Compute the plan of the run | `qry:export.pipeline_plan` |
| Destination… | Choose the destination folder (file dialog) | `eff:PickFile` |
| Run, Cancel | Run the pipeline as a job; cancel it | `cmd:export.pipeline_run`, `cmd:job.cancel` |
| Remove staged files | Remove leftover staging | `cmd:export.pipeline_clean` |
| Atlas set New, Edit, Delete | Manage atlas sets | `cmd:export.atlas_set_create`, `cmd:export.atlas_set_update`, `cmd:export.atlas_set_delete` |
| Sync target Edit, Remove | Manage sync targets | `cmd:export.sync_target_set`, `cmd:export.sync_target_remove` |
| Sync Start, Stop, Run now | Control sync | `cmd:export.sync_start`, `cmd:export.sync_stop`, `cmd:export.sync_run_now` |
| Modified file: Overwrite, Keep | Decide for an externally modified output | `cmd:export.sync_resolve` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Loss policy editor | Accept loss categories | `cmd:export.loss_policy_set` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

List and stage selection are panel-local. The panel does not change document selection.

Virtualization: a list of profiles, pipelines, atlas sets, sync targets or plan files can exceed 200 rows. It renders only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. The plan's file list is limited to 65 536 rows (`common.md` §9.3); a larger plan shows "Showing the first N. Refine the search." in the panel error region.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no profiles | "No export profiles. Create one with New." |
| Empty: no pipelines | "No pipelines. A pipeline runs profiles in order." |
| Loading | "Loading..." in the list and editor area, shown after 150 ms (`common.md` §2) |
| Stale | "Plan out of date. Preview again." when the plan was computed at an earlier epoch than the pipeline; Run is disabled until Preview runs again |
| Plan has loss | "N loss categories" with a link that opens `ui:panel.scene_loss_report`; Run is disabled unless every category is accepted (the compile would refuse) |
| Running | Progress bar, current stage name, Cancel; the editor is read-only |
| Finished | Report summary: files, bytes, validation issues, loss, digest; Open folder (`eff:OpenExternal`) |
| Blocked sync | "3 files modified" on the target with Overwrite and Keep per file |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query; stage failures list the stage and the typed error |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Run | "Choose a destination first." (no destination) or "Preview first." (no plan of this pipeline and destination) or "Unaccepted loss: <category>." (loss not accepted) |
| Duplicate, Delete pipeline | "Select a pipeline first." (Delete while in use: "A sync target or profile uses this pipeline.") |
| Start sync | "The target is already running." |
| Stop sync | "The target is not running." |
| Destination… | "Not available here: the platform has no file dialog." (where `eff:PickFile` is unavailable) |
| Sync tab | "Live sync needs a folder the browser can write. Grant a folder." (browser build without a granted handle) |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Run pipeline | `cmd:export.pipeline_run` | a pipeline is selected and a destination is chosen |
| Duplicate pipeline | `cmd:export.pipeline_create` | a pipeline is selected |
| Delete pipeline | `cmd:export.pipeline_delete` | a pipeline is selected and not in use |
| Start sync | `cmd:export.sync_start` | a sync target is selected and stopped |
| Stop sync | `cmd:export.sync_stop` | a sync target is running |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Ctrl+Enter runs, Ctrl+P previews, Escape cancels a run in progress after a confirmation, F2 renames the selected item.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.scene_pipelines` (ADR-1515). Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context, and the workspace context `Workspace:ui:ws.export_compilation` binds none of them. Ctrl+P opens the browser print dialog, so the browser profile binds Preview to Mod+Alt+P and binds nothing to Ctrl+P. Ctrl+Enter, Escape and F2 are not reserved.

### Accessibility

Tabs are a `tablist`; lists are `listbox`; the run progress is a `progressbar` with stage text and a polite live region; run completion and failures announce through an alert.

- The progressbar is named "Run <pipeline name>, stage <n> of <N>: <stage name>"; the stage name is announced when it changes, not on each progress tick.
- Selection: choosing a pipeline or sync target announces nothing; a Run result announces once ("Finished: <files> files, <N> issues").
- Non-colour cues: a sync target's state is its text ("Running", "Stopped", "Blocked") beside its state mark; a validation issue carries the text "error" or "warning"; the atlas page occupancy bar has its percentage as text.
- Reduced motion: the progress bar fills in steps without easing and the editor's read-only state is shown as text, not as a fade.

### Native and browser

Destination folders use the platform file dialog; on the browser build the destination is browser storage or a granted directory handle where supported (`compile-pipeline.md` §8) and Sync is available only with a granted directory handle; without it the Sync tab shows "Live sync needs a folder the browser can write. Grant a folder."

### REQ-UI-1472 — Pipeline and sync commands
- **Statement:** The panel creates, edits, runs, cancels and cleans pipelines, manages atlas sets and sync targets and decides modified files only through the named commands, and previews with `qry:export.pipeline_plan` before a run.
- **Priority:** must

#### AC-UI-1472.1 — Preview before run
- **Criterion:** Run sends `export.pipeline_run` only after a Preview of the same pipeline and destination; the plan shows the file count equal to `qry:export.pipeline_plan`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pipeline("game_build"), destination_chosen()].
do := [press(preview()), press(run())].
expect := [queries_before_run == ["export.pipeline_plan"], envelope_kinds == ["export.pipeline_run"], plan_files_shown == plan_query_files].
```

#### AC-UI-1472.2 — Loss blocks Run
- **Criterion:** With an unaccepted loss category Run is disabled with the reason "Unaccepted loss: scene.structure_flattened", and the loss link opens the loss report panel.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [pipeline_with_unaccepted_loss()].
do := [open_panel(), press(loss_link())].
expect := [run_disabled == true, reason_text == "Unaccepted loss: scene.structure_flattened", opened_panel == "ui:panel.scene_loss_report"].
```

#### AC-UI-1472.3 — Cancel
- **Criterion:** Cancel during a run sends one `job.cancel` envelope after confirmation and the progress shows Cancelled.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [running_pipeline()].
do := [press(cancel()), confirm()].
expect := [envelope_kinds == ["job.cancel"], status == "Cancelled"].
```

#### AC-UI-1472.4 — Modified output
- **Criterion:** Overwrite and Keep for two modified files send two `export.sync_resolve` envelopes with `Overwrite` and `Keep`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [blocked_sync_target(2)].
do := [press_on_file(1, overwrite()), press_on_file(2, keep())].
expect := [envelope_decisions == ["Overwrite", "Keep"]].
```

### REQ-UI-1473 — Export panel layout
- **Statement:** The panel draws tabs, list, editor, footer and progress as the wireframe states, and the atlas page occupancy equals the plan.
- **Priority:** must

#### AC-UI-1473.1 — Layout golden
- **Criterion:** The panel on the Pipelines tab with 3 stages and a completed plan matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_pipelines"), pipeline("game_build"), plan_done(), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1473.1")).
tolerance := exact.
```

#### AC-UI-1473.2 — Occupancy
- **Criterion:** The Atlas sets tab shows one bar per page whose length in parts per thousand equals `occupancy` of the plan.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [atlas_set_plan(3)].
do := [open_tab("Atlas sets")].
expect := [bars == 3, bar_values == plan_occupancy].
```

### REQ-UI-1244 — Export pipelines states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.scene_pipelines`.
- **Priority:** must

#### AC-UI-1244.1 — States, sizes and context
- **Criterion:** The states empty-profiles, empty-pipelines, loading, stale, running and the loss line render the exact texts of the States table (string equality, 6 of 6); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 1560,581,360,475, 1006,581,360,163 and rail 1000,56,24,560 with overlay 200 wide and 560 high, at tolerance 0; the chords Ctrl+Enter, Ctrl+P, Escape and F2 are bound in `Panel:ui:panel.scene_pipelines`, and Ctrl+P is bound in the browser profile zero times.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_pipelines"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_profiles", "no_pipelines", "loading", "stale", "running", "plan_has_loss"]), read_group_rects(), read_keymap_context(["Ctrl+Enter", "Ctrl+P", "Escape", "F2"])].
expect := [state_texts == table_texts, group_rects == [[1560, 581, 360, 475], [1006, 581, 360, 163], [1000, 56, 24, 560]], overlay_1024 == [200, 560], keymap_context == "Panel:ui:panel.scene_pipelines", browser_ctrl_p_bound == 0].
```

### TEST-UI-1244 — Export pipelines states, sizes and keymap context
- **Verifies:** AC-UI-1244.1
- **Method:** ui-interaction

### TEST-UI-1472 — Pipeline and sync commands
- **Verifies:** AC-UI-1472.1, AC-UI-1472.2, AC-UI-1472.3, AC-UI-1472.4
- **Method:** ui-interaction

### TEST-UI-1473 — Export panel layout
- **Verifies:** AC-UI-1473.1, AC-UI-1473.2
- **Method:** ui-interaction
