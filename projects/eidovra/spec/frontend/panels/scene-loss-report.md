# Export loss report

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1474 to REQ-UI-1475. Window arrangement: `workspaces/asset-management.md`.

## ui:panel.scene_loss_report — Export loss report

Shows what an export cannot carry: every loss category with its items, weights and remedies, and lets the user accept categories per profile. Nothing is ever dropped silently (`export/loss-reports.md`).

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Loss: characters -> SceneImage -------------------------------------- [Accept all] 24
| [x] scene.structure_flattened   412 objects    Remedy: use scene data target [Apply]  | 24
|     v nested: grove (24)  v group: props (80)  ...                                     | 20
| [ ] scene.timeline_baked          3 tracks     Remedy: export scene data              | 24
| [x] scene.custom_properties      18 properties                                        | 24
+-----------------------------------------------------------------------------------------+
| 2 of 3 categories accepted. Export will be refused until all are accepted.             |
+-----------------------------------------------------------------------------------------+
```

- Category rows 24 px with a checkbox, id, weight and remedy; item rows 20 px under a disclosure. The footer states the outcome in words. A category checkbox that is unchecked shows the text "refused" and the mark shape of an error.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.export_compilation` (`workspaces/export-compilation.md`): the group "Centre bottom" with the tabs `scene_loss_report`, `jobs` and `performance`. The panel body is the group rectangle below its 24 px tab strip, and the panel header (24 px) sits inside it.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 345, 776, 1210, 280 | Body 256 px high. Header 24 and footer 24 leave 208 px: 8 category rows of 24 px or 10 item rows of 20 px, then the list scrolls. Full layout. |
| 1366×768 | 345, 464, 656, 280 | Body 256 px high, as at 1920×1080: 8 category rows. Full layout in 656 px. |
| 1024×640 | 245, 496, 550, 120 | Not a rail: the group is 120 high. Body 96 px high; header 24 and footer 24 leave 48 px: 2 category rows that scroll. The remedy column becomes a button on a second line. |

### Data source

- `qry:export.loss_preview` for the selected profile (report, accepted, would-refuse).

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Category checkbox | Accept or refuse the category in the profile's policy | `cmd:export.loss_policy_set` |
| Accept all | Accept every listed category | `cmd:export.loss_policy_set` |
| Remedy Apply | Perform the suggested remedy command (profile update or target change) | `cmd:export.profile_update` |
| Item double-click | Select the source entity | `cmd:selection.set` |
| Export report | Write the report as JSON (file dialog) | `eff:WriteFiles` through the platform (no document command) |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

Rows are panel-local; double-click selects the source entity with `cmd:selection.set`.

Virtualization: a category can hold more than 200 items (the "412 objects" of the layout). The visible rows are the flattened list of expanded categories and items; only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` is rendered (`OVERSCAN_ROWS` 8, `common.md` §9.2), with 24 px category rows and 20 px item rows. The list is limited to 65 536 rows (`common.md` §9.3); beyond that the panel shows "Showing the first N items of M. Refine the profile's loss policy." in the footer.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no loss | "This export loses no data." |
| Loading | "Loading..." in the list area, shown after 150 ms (`common.md` §2) |
| Loss, all accepted | "All N categories accepted. The report is written next to the output." |
| Loss, refused | "2 of 3 categories accepted. Export will be refused until all are accepted." (the counts are those of `qry:export.loss_preview`) |
| Stale | "Report out of date. It was computed for an earlier profile; it refreshes when `qry:export.loss_preview` answers." while the profile changed and the answer is pending |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Accept all | "All categories are accepted." (no category refused) |
| Remedy Apply | "No remedy is available for this category." |
| Select source | "Select an item row first." |
| Export report | "No report: this export loses no data." |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Accept category | `cmd:export.loss_policy_set` | the category is refused |
| Refuse category | `cmd:export.loss_policy_set` | the category is accepted |
| Select source | `cmd:selection.set` | an item row is selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Space toggles the focused category, Enter expands items, Ctrl+A accepts all after a confirmation naming the count.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.scene_loss_report` (ADR-1515). Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context, and the workspace context `Workspace:ui:ws.export_compilation` binds none of them. Space, Enter and Ctrl+A are not reserved by a browser. No chord of this panel uses a browser-reserved chord (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N), so the browser profile binds the same chords.

### Accessibility

A `tree`; each category is a `treeitem` with a checkbox named "accept <category id>, <weight> <unit>". The footer is a polite live region that updates on every change.

- The tree's name is "Export loss report, <profile name>, <N> categories".
- Selection: moving focus announces nothing; Accept all announces its outcome once ("3 categories accepted"); a row's checkbox change is announced through the footer only.
- Non-colour cues: an accepted category shows the text "accepted" and a checked box; a refused one shows the text "refused" and the error mark shape (`AC-UI-1475.2`).
- Reduced motion: the disclosure of items is instant with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1474 — Loss acceptance is explicit
- **Statement:** Each acceptance is one `cmd:export.loss_policy_set`; Accept all names the number of categories in a confirmation; the footer outcome equals `qry:export.loss_preview`.
- **Priority:** must

#### AC-UI-1474.1 — Per-category acceptance
- **Criterion:** Checking one category sends one `export.loss_policy_set` envelope whose accepted set differs from the previous by exactly that category.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [loss_with_categories(3)].
do := [check("scene.timeline_baked")].
expect := [envelope_kinds == ["export.loss_policy_set"], accepted_diff == ["scene.timeline_baked"]].
```

#### AC-UI-1474.2 — Accept all confirmation
- **Criterion:** Accept all opens a confirmation stating "Accept 3 categories?" and sends one envelope with all 3 on Confirm, none on Cancel.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [loss_with_categories(3)].
do := [press(accept_all()), cancel(), press(accept_all()), confirm()].
expect := [confirmation_text == "Accept 3 categories?", envelopes == 1, accepted_count == 3].
```

#### AC-UI-1474.3 — Footer equals preview
- **Criterion:** The footer shows the accepted count and the refused categories listed by `would_refuse`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [loss_with_categories(3), accepted(2)].
do := [open_panel()].
expect := [footer_accepted == 2, footer_refused == preview_would_refuse].
```

### REQ-UI-1475 — Loss report layout
- **Statement:** The loss rows, remedies and footer match the wireframe, and accepted and refused are distinguishable without colour.
- **Priority:** must

#### AC-UI-1475.1 — Layout golden
- **Criterion:** The panel with 3 categories, one expanded, matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_loss_report"), loss_with_categories(3), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1475.1")).
tolerance := exact.
```

#### AC-UI-1475.2 — Refused cue
- **Criterion:** A refused category shows the text "refused" and the error mark shape in addition to colour.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [loss_with_categories(3), accepted(2)].
do := [render_without_colour()].
expect := [refused_text_present == true, error_mark_present == true].
```

### REQ-UI-1245 — Loss report states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.scene_loss_report`.
- **Priority:** must

#### AC-UI-1245.1 — States, sizes and context
- **Criterion:** The states no-loss, loading, loss-all-accepted, loss-refused and stale render the exact texts of the States table (string equality, 5 of 5); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 345,776,1210,280, 345,464,656,280 and 245,496,550,120 at tolerance 0, with 8, 8 and 2 category rows; the chords Space, Enter, Ctrl+A and the arrow keys are bound in `Panel:ui:panel.scene_loss_report` and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_loss_report"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_loss", "loading", "all_accepted", "refused", "stale"]), read_group_rects(), read_category_rows(), read_keymap_context(["Space", "Enter", "Ctrl+A", "Up", "Down"])].
expect := [state_texts == table_texts, group_rects == [[345, 776, 1210, 280], [345, 464, 656, 280], [245, 496, 550, 120]], category_rows == [8, 8, 2], keymap_context == "Panel:ui:panel.scene_loss_report", reserved_chords_bound == 0].
```

### TEST-UI-1245 — Loss report states, sizes and keymap context
- **Verifies:** AC-UI-1245.1
- **Method:** ui-interaction

### TEST-UI-1474 — Loss acceptance is explicit
- **Verifies:** AC-UI-1474.1, AC-UI-1474.2, AC-UI-1474.3
- **Method:** ui-interaction

### TEST-UI-1475 — Loss report layout
- **Verifies:** AC-UI-1475.1, AC-UI-1475.2
- **Method:** ui-interaction
