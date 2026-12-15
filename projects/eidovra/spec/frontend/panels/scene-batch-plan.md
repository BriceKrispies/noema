# Project operation plan

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1476 to REQ-UI-1477. Window arrangement: `workspaces/asset-management.md`.

## ui:control.dependencies.plan — Project operation plan view

The plan view previews and applies a project-wide operation: it shows the operations, the affected entities grouped by document with their effect, blocked entities, library (non-undoable) steps and warnings, and applies the plan only after the user presses Apply. It is the one place where `cmd:project.batch_apply` is sent (`persistence/project-operations.md`).

**Decision (WG-6849 uib, replaces the modal dialog of the scene slice).** The view is not a modal. It is the Plan view of `ui:panel.dependencies` (a view of one panel, like the Timeline's dope sheet view), so the choice it asks for is an inline control of a panel (`workspaces/errors.md` section 4, checklist CL-W-15, CL-X-05) and the user can keep working while a plan is computed. The Dependencies panel sits in the lower centre group of `ui:ws.asset_management` (1150 × 300 points at 1920×1080). Every opener (the asset catalog bulk bar, the Dependencies footer, the menu row `ui:menu.project.batch_operation`, a scene or export workspace) issues `cmd:workspace.activate` for `ui:ws.asset_management` when it is not active, then `cmd:panel.open` for `ui:panel.dependencies` with the view `Plan` and the operation filled in; it never opens a second editor (CL-W-25). The view has no dock position of its own and is not a `PanelKind`.

`ui:dialog.scene_batch_plan` is the earlier spelling of this view. It is kept as an alias only because `persistence/project-operations.md` and the command traceability cite it; the change request that removes it is `tools/eidovra-spec/requests-WG-6849-uib-b.md` R-2. No frontend document writes it.

### ui:dialog.scene_batch_plan — alias of ui:control.dependencies.plan

An alias definition: the id denotes the same view and adds no behaviour.

### Layout (px)

```
+-- Dependencies | Plan ---------------------------------------------------------- 24
| Plan: Rename tag "tree" -> "flora"   Operations (1) [Edit]  Label [Rename tag ____]  24
| Affected: 41 entities in 3 documents   Library steps: 0   Warnings: 1                 24
| v forest.eid  (28)   Edited: oak_tree  Edited: pine ...                                list
| v caves.eid   (9)    ...                                                               (rows 20)
| ! 1 entity unchanged (already tagged)                                                  |
| Plan hash 9f2c...                                        [Cancel plan]  [Apply]        28
+--------------------------------------------------------------------------------------+
```

- The view fills the body of the group that holds `ui:panel.dependencies` (below its 24-point strip). The entity list scrolls with 20-point rows grouped under 24-point document headers. Buttons are 24 points high (the pointer minimum of `shared-rules.md`), 8 points apart. Apply is disabled while the plan is being computed, when `blocked` is non-empty, or when the plan has an error; the reason is shown as text next to it.
- A plan with library steps shows the text "Library changes are undone separately: 2 steps" above Apply, and the Apply label becomes "Apply (library steps use the project undo)".

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 24 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `raised`, text `text_primary` and `text_secondary`, `accent` only for the selection bar, the primary Apply button and the focus ring, status `error`, `warning` with a text cue.

### Window sizes

The group rectangle is that of `ui:panel.dependencies` in `workspaces/asset-management.md` §2; the view is the panel body.

| Window | Group rectangle (x, y, w, h) | Behaviour |
|---|---|---|
| 1920×1080 | 425, 756, 1150, 300 | Full layout; the list shows 8 document and entity rows. |
| 1366×768 | 425, 444, 596, 300 | Same order; the operation summary wraps to two lines. |
| 1024×640 | 269, 496, 526, 120 | The group is 120 high: the header and summary stay; the list scrolls in 3 rows; Apply stays visible in the footer row. |

### Data source

- `qry:project.batch_plan` for the operations given by the opener (recomputed on edit).
- `qry:dep.impact` is included in the plan result.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Edit operations | Change the operation parameters; the plan is recomputed (debounced 200 ms) | `qry:project.batch_plan` |
| Label field | The history label of the result | none |
| Apply | Apply the plan with its hash | `cmd:project.batch_apply` |
| Cancel plan, Escape | Return to the Uses view without sending | none |
| Entity row double-click | Select the entity (the view stays) | `cmd:selection.set` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The plan view does not change selection except by the explicit double-click.

Virtualization: a list that can exceed 200 rows renders the visible window plus `OVERSCAN_ROWS` (8) above and below, and a result larger than the limit of `common.md` §9.3 shows "Showing the first N. Refine the search." (`common.md` §9.2).

### States

| State | Text |
|---|---|
| Computing | Progress bar "Planning..." with Cancel (`cmd:job.cancel`) after 150 ms |
| Blocked | `project.batch_invalid — N operations are blocked` with the blockers listed; Apply disabled |
| Stale | `project.plan_stale — the project changed. Review the new plan.` with the plan refreshed and shown highlighted |
| Too large | `project.batch_too_large — N targets exceed the limit` with the limit |
| Applying | Progress bar "Applying..." with Cancel while the plan is computed or applied in jobs; the view stays open and Apply stays disabled until the commit phase ends |
| Done | "Applied to N entities. Undo with Ctrl+Z." with Close |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Select entity | `cmd:selection.set` | an entity row is selected |
| Copy plan hash | none (local) | always |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Enter applies when enabled, Escape cancels the plan, Tab cycles label, list and buttons, Ctrl+Z after Done undoes the whole batch.

### Accessibility

A group named "Project operation plan"; focus starts on the Apply button when enabled, otherwise on Cancel plan. Plan results announce "41 entities in 3 documents, 1 warning" in a polite live region; blockers are assertive.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1476 — Apply is bound to the previewed plan
- **Statement:** Apply sends one `cmd:project.batch_apply` with the plan hash of the displayed plan; a stale plan refreshes the view and sends nothing more; library steps are announced before Apply.
- **Priority:** must

#### AC-UI-1476.1 — Hash and label
- **Criterion:** Apply sends one `project.batch_apply` envelope whose `expected_plan` equals the displayed hash and whose label equals the field.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [plan_computed(41)].
do := [type_in(label(), "Rename tag"), press(apply())].
expect := [envelope_kinds == ["project.batch_apply"], expected_plan == displayed_hash, label == "Rename tag"].
```

#### AC-UI-1476.2 — Stale refresh
- **Criterion:** `err:project.plan_stale` shows the stale text, recomputes the plan, and sends no further apply envelope until the user presses Apply again.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [plan_computed(41), target_edited_elsewhere()].
do := [press(apply())].
expect := [error_line_code == "project.plan_stale", plan_recomputed == true, further_apply_envelopes == 0].
```

#### AC-UI-1476.3 — Blocked disables
- **Criterion:** A plan with blockers disables Apply, lists the blockers, and a forced command returns `err:project.batch_invalid`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [plan_with_blockers(2)].
do := [open_plan_view(), force_apply()].
expect := [apply_enabled == false, blockers_listed == 2, error_code == "project.batch_invalid"].
```

#### AC-UI-1476.4 — Library warning
- **Criterion:** A plan with 2 library steps shows the separate-undo text and the changed button label before Apply is pressed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [plan_with_library_steps(2)].
do := [open_plan_view()].
expect := [warning_text == "Library changes are undone separately: 2 steps", apply_label == "Apply (library steps use the project undo)"].
```

### REQ-UI-1477 — Plan view layout
- **Statement:** The plan view draws operations, summary, grouped entities, warnings and buttons as the wireframe states, with the entity list equal to the plan's impact.
- **Priority:** must

#### AC-UI-1477.1 — Layout golden
- **Criterion:** The plan view with a 41-entity plan over 3 documents matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [view("ui:control.dependencies.plan"), plan_computed(41), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1477.1")).
tolerance := exact.
```

#### AC-UI-1477.2 — List equals impact
- **Criterion:** The listed entities and effects equal `plan.impact` exactly, grouped by document in ascending id order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [plan_computed(41)].
do := [open_plan_view()].
expect := [listed == plan_impact, grouped_order == ascending_document_id].
```

### TEST-UI-1476 — Apply is bound to the previewed plan
- **Verifies:** AC-UI-1476.1, AC-UI-1476.2, AC-UI-1476.3, AC-UI-1476.4
- **Method:** ui-interaction

### TEST-UI-1477 — Plan view layout
- **Verifies:** AC-UI-1477.1, AC-UI-1477.2
- **Method:** ui-interaction
