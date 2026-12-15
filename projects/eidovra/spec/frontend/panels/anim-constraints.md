# Bone constraints

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1320 to REQ-UI-1321. Constraints are RIG data evaluated in step E2c (ADR-1306).

## ui:panel.anim_constraints — Bone constraints

The panel lists the constraints of the selected bone, edits their fields and shows their status.

### Layout (px)

```
+-- Bone constraints: forearm_l ------------------------------- [+ add v] -+ 24
| 1 Copy rotation   source [hand_r v] axes [x][y][z] influence [1.00] [on] | 24
| 2 Look at         target [head v]  up [Y v]  influence [0.50]  [on]     | 24
| 3 Limit distance  ...                                                    |
| status: ok - evaluated after FK, before IK                               | 20
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Row | `PROP_ROW_H` 24 per constraint, expands to the kind fields |
| Influence slider | 120 px, step 0.01, `FIELD_H` 24 numeric field beside it |
| Enable toggle | `HIT_MIN` 22 square |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:bone.constraint_status` for each constraint (resolved, cyclic, on IK link).
- `qry:rig.validate` for rule V17 and V18 issues.

### Controls

| Control | Command or query |
|---|---|
| Add (menu of the six kinds) | `cmd:bone.constraint_add` |
| Any field edit, enable toggle, order change | `cmd:bone.constraint_update` |
| Influence slider drag | `cmd:bone.constraint_update` once on release (REQ-UI-1300 rule) |
| Remove | `cmd:bone.constraint_remove` |
| Key influence (diamond button) | `cmd:key.insert` on the `ConstraintInfluence` channel |

### Selection

Follows the focused bone of `ui:panel.skeleton` through `qry:selection.get`; a constraint row is panel-local focus.

### States

**Text table: ui:panel.anim_constraints.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_bone(State)` | `"Select a bone."` | `-` | `REQ-UI-1320` |
| 2 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1320` |
| 3 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1320` |
| 4 | `refused(State, "bone.constraint_cycle")` | `"This constraint would depend on itself."` | `-` | `REQ-UI-1320` |
| 5 | `refused(State, "bone.constraint_on_ik_link")` | `"This bone is solved by IK; constraints cannot drive it."` | `-` | `REQ-UI-1320` |
| 6 | `refused(State, "bone.constraint_in_use")` | `"Animated by a clip channel."` | `-` | `REQ-UI-1320` |
| 7 | `true` | `"Bone constraints"` | `-` | `REQ-UI-1320` |

Six states: ready (row 7), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (no rows: the file states no disabled reason), and the panel-specific states (rows 4 to 6).

| State | Text |
|---|---|
| No bone | row 1 of the text table |
| Cycle | row 4 of the text table (`err:bone.constraint_cycle`) |
| On IK link | row 5 of the text table (`err:bone.constraint_on_ik_link`) |
| In use | row 6 of the text table on remove (`err:bone.constraint_in_use`) |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Row: Duplicate; Disable; Move up; Move down; Key influence; Remove.

### Keyboard

Keymap context: `Panel:anim_constraints` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Up and Down move between rows; Delete removes the focused constraint; Alt+Up and Alt+Down reorder.
- Enter edits the focused field; Escape cancels.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each row reads "<n>, <kind>, source <bone>, influence <value>, enabled or disabled".

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the lower left group of `ui:ws.skeletal_rigging` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 40, 621, 300, 435 | Default preset rectangle |
| 1366 x 768 | 40, 621, 300, 123 | Same order of regions; the height follows the dock |
| 1024 x 640 | rail 40, 56, 24, 560 | The group becomes a 24-point rail; the panel opens as an overlay from its rail tab |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1320 — Constraint edits are single commands
- **Statement:** Each field edit sends one `cmd:bone.constraint_update` and a refused edit restores the field.
- **Priority:** must

#### AC-UI-1320.1 — One command per edit
- **Criterion:** Typing 0.35 in an influence field and pressing Enter sends one command; entering a source that creates a cycle shows the cycle text and restores the value.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1321 — Status is shown for every row
- **Statement:** Each row shows the status of `qry:bone.constraint_status`.
- **Priority:** must

#### AC-UI-1321.1 — Status
- **Criterion:** A cyclic constraint row shows the status text and a marker; after removal of the cycle the row shows "ok".
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1320 — Bone constraints
- **Verifies:** AC-UI-1320.1, AC-UI-1321.1
- **Method:** ui-interaction
