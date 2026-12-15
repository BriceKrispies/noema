# Motion paths

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1310 to REQ-UI-1311. Paths are derived, never stored (ADR-1302).

## ui:panel.anim_motion_paths — Motion paths

The panel configures the motion path overlay of the viewport for the selected object, bone or layer and edits points and handles through the viewport.

### Layout (px)

```
+-- Motion paths ----------------------------------------------- [show] -+ 24
| Source   [Layer position v]   Space [World v]                        | 24
| Range    from [0] to [800] ms   step [16] ms   [x] ghosts            | 24
| Snap to pixel [x]                                                   | 22
| Points 51 - keys 6                                                  | 20
| [Edit points]  [Edit handles]                                        | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Header | 24 px |
| Rows | `PROP_ROW_H` 24 |
| Overlay path | 2 px line in `accent`; key points 8 x 8 px squares; handle points 6 x 6 px circles joined by 1 px lines |
| Ghost frames | sprite outline at every path sample step at 30 % opacity |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:anim.motion_path` for the sampled polyline, key points and handles of the chosen source and space.
- `qry:anim.timeline` to list the position channels that can be a source.

### Controls

| Control | Command or query |
|---|---|
| Drag a key point in the viewport | `cmd:curve.set_path_point` once on release (with snap_pixel from the Snap checkbox) |
| Drag a handle in the viewport | `cmd:curve.set_path_handle` once on release |
| Source, space, range and step fields | view state, then `qry:anim.motion_path` |
| Show toggle | view state |

### Selection

Follows the selected node, bone, layer or IK target through `qry:selection.get`; the source list is the position channels of that item.

### States

**Text table: ui:panel.anim_motion_paths.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to see its motion paths."` | `-` | `REQ-UI-1310` |
| 2 | `nothing_selected(Selection)` | `"Select an object, bone or layer with a position channel."` | `-` | `REQ-UI-1310` |
| 3 | `source_has_no_keys(Source)` | `"No keys to draw a path from."` | `-` | `REQ-UI-1310` |
| 4 | `loading` | `"Loading"` | `-` | `REQ-UI-1310` |
| 5 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1310` |
| 6 | `segment_not_bezier(Segment)` | `"Change the segment to Bezier to edit its handle."` | `-` | `REQ-UI-1310` |
| 7 | `space_not_offered(Source, Space)` | `"World space is not available for this source."` | `-` | `REQ-UI-1310` |
| 8 | `true` | `"Points {points} - keys {keys}"` | `-` | `REQ-UI-1310` |

Six states: ready (row 8), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (row 6), and the panel-specific states (row 7).

| State | Text |
|---|---|
| Nothing selected | row 2 of the text table |
| Source has no keys | row 3 of the text table |
| Space not offered | row 7 of the text table (`err:anim.path_invalid`) |
| Segment not Bezier | Handle dragging is disabled; hint: row 6 of the text table (`err:curve.segment_not_bezier`) |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Viewport path: Insert key here; Delete key; Set Bezier; Snap this point.

### Keyboard

Keymap context: `Panel:anim_motion_paths` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- P toggles the overlay.
- Arrow keys move a focused path point by one pixel (Shift 8 px) and send one command on key release or after 300 ms idle.
- Tab moves between points in time order.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each path point has the name "key <n> at <time> ms, x <x>, y <y>".
- Points are focusable in the viewport tree; Enter opens their numeric fields in the footer.

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the first right group of `ui:ws.animation` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1600, 56, 320, 500 | Default preset rectangle |
| 1366 x 768 | 1046, 56, 320, 500 | Same order of regions; the height follows the dock |
| 1024 x 640 | 800, 56, 200, 560 | Compact collapse steps of the workspace |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1310 — Dragging a point edits the keys
- **Statement:** A point drag sends one `cmd:curve.set_path_point` on release; the path redrawn from the new keys passes through the dropped point within 0.5 px when snap is off and exactly through a pixel centre when snap is on.
- **Priority:** must

#### AC-UI-1310.1 — Point drag
- **Criterion:** Dragging key 3 by (12, -5) px with snap off sends one command and the redrawn point lies within 0.5 px of the drop position; with snap on its coordinates are integers.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1311 — The path is never stored
- **Statement:** Showing, hiding or changing source, space or range changes no document revision.
- **Priority:** must

#### AC-UI-1311.1 — View state only
- **Criterion:** After 50 changes of source, space and range the document revision and history are unchanged.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1310 — Motion paths
- **Verifies:** AC-UI-1310.1, AC-UI-1311.1
- **Method:** ui-interaction
