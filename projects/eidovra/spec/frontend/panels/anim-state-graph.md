# State graph

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1355 to REQ-UI-1356. Shows the machine of `ui:panel.animation_states` as a node graph (`animation/state-graph.md`, ADR-1309).

## ui:control.animation_states.graph_view — State graph

The panel draws states as nodes and transitions as arrows, edits them and runs a simulation.

### Layout (px)

```
+-- State graph: wolf ------------------------- [auto layout] [simulate] -+ 24
|  (Idle*) ------> (Walk) ------> (Run)                                   |
|     ^----------------|                                                  |
| Params: speed [0.50]  jump [trigger]                                     | 24
| Simulation: 0.0 Idle 1.0 Walk (fade 0.2)                                 | 40
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| State node | 140 x 40 px, corner 6 px, name `body_strong`, entry state has a 2 px `accent` outline |
| Arrow | 2 px line with 8 px head; label `small` with the condition summary |
| Grid snap | 8 px |
| Parameters strip | 24 px |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:animstate.describe` for states, params and transitions.
- `qry:animstate.simulate` for the trace.

### Controls

| Control | Command or query |
|---|---|
| Add state (double-click empty) | `cmd:animstate.add_state` |
| State fields | `cmd:animstate.set_state` |
| Remove state | `cmd:animstate.remove_state` |
| Drag node | `cmd:animstate.set_layout` once on release |
| Auto layout | `cmd:animstate.set_layout` with computed positions |
| Draw or edit arrow | `cmd:animstate.set_transition` |
| Remove arrow | `cmd:animstate.remove_transition` |
| Parameters | `cmd:animstate.add_param`, `cmd:animstate.remove_param`, `cmd:animstate.set_param` |
| Simulate | `qry:animstate.simulate` |

### Selection

The machine is the one of the focused animation binding; states and transitions are panel-local focus (as in `ui:panel.animation_states`).

### States

**Text table: ui:control.animation_states.graph_view.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to see its state machine."` | `-` | `REQ-UI-1355` |
| 2 | `no_machine(Binding)` | `"Create a state machine."` | `-` | `REQ-UI-1355` |
| 3 | `loading` | `"Loading"` | `-` | `REQ-UI-1355` |
| 4 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1355` |
| 5 | `script_invalid(Code, Step)` | `"{code} at step {step}"` | `-` | `REQ-UI-1355` |
| 6 | `true` | `"State graph: {machine}"` | `-` | `REQ-UI-1355` |

Six states: ready (row 6), empty (rows 1 and 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (none, this panel disables no control), and the panel-specific states (row 5).

| State | Text |
|---|---|
| No machine | row 2 of the text table, with a button sending `cmd:animstate.create` |
| Script invalid | The error line shows row 5 of the text table (`err:animstate.script_invalid`) and the step |
| Layout missing | States without a stored position are placed by automatic layout (view only) |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Node: Set as entry; Rename; Delete. Arrow: Edit conditions; Delete. Canvas: Add state here.

### Keyboard

Keymap context: `Panel:animation_states` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Arrow keys move the focused node by 8 px (one command per key release).
- Enter edits the focused node; Delete removes it.
- Tab cycles nodes in name order.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each node reads "<state>, entry or not, <n> outgoing transitions".
- Each arrow reads "<from> to <to>, <condition summary>".

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the lower right group of `ui:ws.animation` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1600, 561, 320, 495 | Default preset rectangle |
| 1366 x 768 | 1046, 561, 320, 183 | Same order of regions; the height follows the dock |
| 1024 x 640 | rail 1000, 56, 24, 560 | The group becomes a 24-point rail; the panel opens as an overlay from its rail tab |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1355 — Dragging nodes stores layout only
- **Statement:** A drag of N nodes sends one `cmd:animstate.set_layout` and changes no evaluation result.
- **Priority:** must

#### AC-UI-1355.1 — Layout
- **Criterion:** Dragging 3 nodes sends one command; `qry:anim.evaluate` at 50 times is equal before and after.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1356 — Simulation is read only
- **Statement:** Running a simulation sends no command and shows the trace.
- **Priority:** must

#### AC-UI-1356.1 — Simulation
- **Criterion:** Running the worked example of AC-ANI-147.2 shows the entry at 1,000,000 us and sends no command.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1355 — State graph
- **Verifies:** AC-UI-1355.1, AC-UI-1356.1
- **Method:** ui-interaction
