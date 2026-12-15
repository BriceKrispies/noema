# Dependencies

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1466 to REQ-UI-1467. Window arrangement: `workspaces/asset-management.md`.

## ui:panel.dependencies — Dependencies

Shows what refers to the selected entity (referrers), what it refers to, the impact of a change, the unused entities of the project, and the missing references with repair choices. It is the viewer for `persistence/dependency-graph.md`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration). This file is the panel `ui:panel.dependencies` of the architecture slice and the scene slice together (ADR-1508); it needs no document (project scope).

### Layout (px)

```
+-- Dependencies: oak_tree ----------- [Referrers|Uses|Unused|Missing] [graph] [export] 24
| Referrers (6, transitive on)                                                           |
| v forest_level      scene          places x4   (hard)                                 | 20
|   v grove           nested scene   in forest_level                                     | 20
| v oak_dead          variant of     (hard)                                             | 20
|   export profile    profile        target 2    (soft)                                  | 20
+-----------------------------------------------------------------------------------------+
| Impact of Delete: 6 entities, 2 blocked          [Preview operation...]                |
+-----------------------------------------------------------------------------------------+
```

- Four tabs in a 24 px strip. Rows are 20 px with a disclosure triangle (12 px) and edge class text (hard or soft). The Unused tab columns are name, kind, document, bytes, modified. The Missing tab columns are holder, row, path, candidates (a count and the best candidate).
- The impact footer is 24 px. A Graph button opens the neighbourhood graph (`qry:dep.graph`) as a node-link view of at most 200 nodes in a floating window 480 × 360.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.asset_management` (`workspaces/asset-management.md` §2): the group "Centre bottom" with the tabs `dependencies`, `jobs` and `log`. The Plan view (`ui:control.dependencies.plan`, defined in `scene-batch-plan.md`) is shown in this same group and takes its rectangles. The panel body is the group rectangle below its 24 px tab strip. The panel header (24 px) and the impact footer (24 px) sit inside the body.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 425, 756, 1150, 300 | Body 276 px high. Header 24, footer 24, list 228 px: 11 rows of 20 px. All columns; the Graph window opens at 480 × 360 over the viewport. |
| 1366×768 | 425, 444, 596, 300 | Body 276 px high, as at 1920×1080: 11 rows. All columns, in the 596 px width. |
| 1024×640 | 269, 496, 526, 120 | Not a rail: the group is 120 high. Body 96 px high: header 24, footer 24, list 48 px, 2 rows of 20 px that scroll. The footer and its Preview operation button stay visible. The Graph window opens at 480 × 360 over the viewport. |

Views named by the workspace: the Used by view is the Referrers tab; Uses is the Uses tab; Impact is the impact footer; Unused and Missing are their tabs; the Plan view is opened from the footer, the Replace references entry and Delete unused (below).

### Data source

- `qry:dep.graph` with `direction = Reverse` for Referrers and `direction = Forward` for Uses (paged; `depth` 32 when the transitive switch is on, 1 when it is off).
- `qry:dep.impact` for the footer (on selection).
- `qry:dep.unused` and `qry:dep.missing` for their tabs.
- `qry:dep.graph` with `limit` 200 for the graph window (`persistence/dependency-graph.md`).
- `qry:project.batch_plan` for the Plan view (`scene-batch-plan.md`).

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Tabs, transitive switch, class filter | Switch the view; the lists then read the queries of the Data source | `local:` (panel-local view state, no history entry) |
| Preview operation… (footer) | Open the Plan view with Delete or Replace references filled in | `qry:project.batch_plan` via `ui:control.dependencies.plan` |
| Delete unused… | Open the Plan view with Delete unused filled in | `qry:project.batch_plan` via `ui:control.dependencies.plan` |
| Mark keep (Unused tab) | Set the keep flag so the entity is a root | `cmd:catalog.info_set` |
| Repair… (Missing tab) | Choose Relink, Clear, Remove holder or Placeholder per row, then Apply | `cmd:dep.repair` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Double-click a row | Select and focus the entity | `cmd:selection.set` |
| Why is this stale (product row context menu) | Explain the stage chain of a stale product | `qry:dep.explain` `{ host, stage, time }` |
| Export list | Write the visible list as CSV (host file dialog) | `eff:WriteFiles` through the platform (no document command) |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The panel inspects the first selected entity of any selectable kind (`SelectionTarget::Asset`, `SceneObject`, `TileLayer`, scene, profile). Row selection inside the lists is panel-local; a double-click is the only action that changes document selection.

Virtualization: the Referrers, Uses, Unused and Missing lists and the Plan view's entity list can exceed 200 rows. Each renders only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. A list is limited to 65 536 rows (`common.md` §9.3); a result past the limit shows "Showing the first N. Refine the search." in the panel error region. The graph window is bounded at 200 nodes by `limit`, which is its only bound.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: nothing selected | "Select an entity to see its dependencies." |
| Empty: no referrers | "Nothing refers to this entity." |
| Empty: no unused entities | "Every entity is used." |
| Empty: no missing references | "No missing references." |
| Loading | "Loading..." as a row skeleton, shown after 150 ms (`common.md` §2); a progress bar "Scanning..." with Cancel for scans over 1 s (`eff:CancelJob`) |
| Partial | "2 documents could not be read" with a list (`unscanned`) |
| Stale | The impact footer reads "counting..." while `qry:dep.impact` answers at the current epoch; the rows of the previous selection are not shown after a selection change |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |
| Plan view | The states of the Plan view are the States table of `scene-batch-plan.md`, hosted here unchanged: "Planning...", "Applying...", "Done", the blocked, stale and too-large lines |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Preview operation… | "Select an entity first." |
| Delete unused… | "No unused entities." |
| Replace references… | "Select a referrer or target row first." |
| Mark keep | "Select an unused entity." |
| Repair… and Relink… | "Select a missing reference." |
| Apply (repair) | "Choose a repair for each row first." |
| Remove holder | "This row's policy is not Cascade." |
| Apply (Plan view) | "Blocked: N operations are blocked." while blocked, "Planning..." while computed |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Select entity | `cmd:selection.set` | a row is selected |
| Replace references… | `qry:project.batch_plan` via `ui:control.dependencies.plan` | a referrer or target row is selected |
| Mark keep | `cmd:catalog.info_set` | an Unused row is selected |
| Why is this stale | `qry:dep.explain` | a product row is selected |
| Relink… | `cmd:dep.repair` | a Missing row is selected (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Remove holder | `cmd:dep.repair` | a Missing row whose row policy is Cascade (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Left and Right collapse and expand, Enter selects the entity, Ctrl+1..4 switch tabs, Delete on an Unused row opens the Plan view for it, Ctrl+Enter applies repair choices.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.dependencies` (ADR-1515); the Plan view's chords are bound in the same context. Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context. Ctrl+1..4 is reserved by browsers for tab selection, so the browser profile binds tab switching to Mod+Alt+1..4 and binds nothing to Ctrl+1..4. Ctrl+Enter, Delete and the arrow keys are not reserved. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The Plan view's Ctrl+Z undoes a Done batch; it is the shared undo chord and is not bound by this panel.

### Accessibility

Lists are `treegrid`; the tab strip is a `tablist`. Each row's name includes the edge class: "forest_level, scene, places 4, hard". Scan progress is a polite live region; repair errors assertive.

- The list's name is "Dependencies, <tab name>, <N> rows"; the Plan view's group is named "Project operation plan" (`scene-batch-plan.md`).
- Selection: a row selection inside the lists is panel-local and announces nothing. Double-click (which changes document selection) announces "Selected <name>" once.
- Non-colour cues: hard and soft edge classes are written as text, not colour; a missing reference carries an `x` mark and the text "missing"; the blocked count is text.
- Reduced motion: the row skeleton and the progress bar are shown without easing or animation; the Graph window and the Plan view open instantly.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1466 — Dependency queries and repair commands
- **Statement:** The panel reads only the `dep` queries, opens the Plan view for deletion and replacement, and changes the project only through `cmd:dep.repair`, `cmd:catalog.info_set` and `cmd:selection.set`.
- **Priority:** must

#### AC-UI-1466.1 — Reads
- **Criterion:** Opening each tab issues exactly one of `qry:dep.graph` (Reverse, for Referrers), `qry:dep.graph` (Forward, for Uses), `qry:dep.unused`, `qry:dep.missing`; the lists equal the results in order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_dependencies()].
do := [open_tab("Referrers"), open_tab("Uses"), open_tab("Unused"), open_tab("Missing")].
expect := [queries == ["qry:dep.graph(Reverse)", "qry:dep.graph(Forward)", "qry:dep.unused", "qry:dep.missing"], lists_equal_results == true].
```

#### AC-UI-1466.2 — Repair
- **Criterion:** Choosing Relink for 2 rows and Clear for 1 and pressing Apply sends one `dep.repair` envelope with 3 entries and the plan hash of the displayed list; a changed missing set returns `err:dep.plan_stale` and the panel refreshes and shows it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_missing_references(3)].
do := [choose_relink(2), choose_clear(1), press(apply())].
expect := [envelope_kinds == ["dep.repair"], entries(1) == 3, plan_hash_sent == displayed_plan_hash].
```

#### AC-UI-1466.3 — Delete goes through the plan
- **Criterion:** Delete unused sends no delete command; it opens the Plan view with the unused set and the preview.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_unused(5)].
do := [press(delete_unused())].
expect := [plan_view_opened == "ui:control.dependencies.plan", delete_commands == 0, plan_targets == 5].
```

### REQ-UI-1467 — Dependency panel layout
- **Statement:** The panel draws tabs, rows, edge classes and the impact footer as the wireframe states.
- **Priority:** must

#### AC-UI-1467.1 — Layout golden
- **Criterion:** The panel with 6 referrers and an impact footer matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.dependencies"), project_with_dependencies(), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1467.1")).
tolerance := exact.
```

#### AC-UI-1467.2 — Impact footer
- **Criterion:** The footer text states the entity count and blocked count of `qry:dep.impact` for Delete, equal to the query result.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_with_blocked_referrers(2)].
do := [select(asset())].
expect := [footer_total == impact_total, footer_blocked == 2].
```

### REQ-UI-1242 — Dependencies states, sizes and keymap context
- **Statement:** The panel and its Plan view show the exact texts of their States tables, the group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.dependencies` with no browser-reserved chord bound in the browser profile.
- **Priority:** must

#### AC-UI-1242.1 — States, sizes and context
- **Criterion:** The four empty texts and the loading text "Loading..." render exactly as the States table (string equality, 5 of 5); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 425,756,1150,300, 425,444,596,300 and 269,496,526,120 at tolerance 0, with 11, 11 and 2 list rows of 20 px; the list height is 228, 228 and 48 px; the chords Up, Down, Enter, Ctrl+Enter, Delete and Mod+Alt+1..4 are bound in `Panel:ui:panel.dependencies` and Ctrl+1..4 is bound in the browser profile zero times.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.dependencies"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["nothing_selected", "no_referrers", "no_unused", "no_missing", "loading"]), read_group_rects(), read_list_rows(), read_keymap_context(["Up", "Down", "Enter", "Ctrl+Enter", "Delete", "Mod+Alt+1", "Ctrl+1"])].
expect := [state_texts == table_texts, group_rects == [[425, 756, 1150, 300], [425, 444, 596, 300], [269, 496, 526, 120]], list_rows == [11, 11, 2], keymap_context == "Panel:ui:panel.dependencies", browser_ctrl_1_bound == 0].
```

### TEST-UI-1242 — Dependencies states, sizes and keymap context
- **Verifies:** AC-UI-1242.1
- **Method:** ui-interaction

### TEST-UI-1466 — Dependency queries and repair commands
- **Verifies:** AC-UI-1466.1, AC-UI-1466.2, AC-UI-1466.3
- **Method:** ui-interaction

### TEST-UI-1467 — Dependency panel layout
- **Verifies:** AC-UI-1467.1, AC-UI-1467.2
- **Method:** ui-interaction
