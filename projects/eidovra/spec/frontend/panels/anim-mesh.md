# Sprite mesh

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1325 to REQ-UI-1326. Sprite mesh data and rasterisation are RIG's (`rigging/mesh2d.md`, ADR-1307).

## ui:panel.anim_mesh — Sprite mesh

The panel generates a triangle mesh over a cel, sets its source and shows mesh statistics; the editing tools work in the viewport on the mesh overlay.

### Layout (px)

```
+-- Sprite mesh: arm ------------------------------------ [generate] -+ 24
| Source  sprite [fox v] layer [Arm v] frame [Fixed 1 v | Animated]  | 24
| Generate  cell [8] margin [2] alpha threshold [0]                  | 24
| Tools  [vertex][edge][triangle][subdivide]                         | 24
| Pivot  x [12] y [30]    pixels per unit [16]                       | 24
| 312 vertices - 560 triangles - skin: 312 weighted                  | 20
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Rows | `PROP_ROW_H` 24 |
| Tool buttons | `HIT_MIN` 22 square with labels |
| Mesh overlay | edges 1 px in `accent`, vertices 5 x 5 px; selected vertices `on_accent` fill |
| Statistics | `small` |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:rig.sprite_mesh_deform` for the posed vertices and `qry:node.get` for the mesh component.
- `qry:rig.sprite_mesh_raster` for the optional posed preview.

### Controls

| Control | Command or query |
|---|---|
| Generate | `cmd:rig.sprite_mesh_generate` |
| Source fields, pivot | `cmd:rig.sprite_mesh_set_source` |
| Add, move, remove vertex; flip edge; remove or add triangle; subdivide | `cmd:rig.sprite_mesh_edit` once per gesture |
| Preview pose toggle | `qry:rig.sprite_mesh_raster` (no command) |

### Selection

The mesh node is selected as `Node`; selected vertices are panel-local focus drawn in the viewport.

### States

**Text table: ui:panel.anim_mesh.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_mesh(State)` | `"This node has no mesh. Generate one from the cel."` | `-` | `REQ-UI-1325` |
| 2 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1325` |
| 3 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1325` |
| 4 | `refused(State, "rig.mesh_source_invalid")` | `"The source cel is empty or not an image layer."` | `-` | `REQ-UI-1325` |
| 5 | `refused(State, "rig.mesh_limit_exceeded")` | `"The mesh is too large."` | `-` | `REQ-UI-1325` |
| 6 | `refused(State, "rig.mesh_op_invalid")` | `"{code} - operation {operation}"` | `-` | `REQ-UI-1326` |
| 7 | `true` | `"{vertices} {vertices, plural, one {vertex} other {vertices}} - {triangles} {triangles, plural, one {triangle} other {triangles}}"` | `vertices (en-1), triangles (en-1)` | `REQ-UI-1326` |

Six states: ready (row 7), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (no rows: the file states no disabled reason), and the panel-specific states (rows 4 to 6).

| State | Text |
|---|---|
| No mesh | row 1 of the text table |
| Source invalid | row 4 of the text table (`err:rig.mesh_source_invalid`) |
| Limit | row 5 of the text table (`err:rig.mesh_limit_exceeded`) |
| Operation refused | row 6 of the text table |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Viewport on a vertex: Delete vertex; Select connected; Flip edge. On empty cel: Add vertex.

### Keyboard

Keymap context: `Panel:anim_mesh` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- V, E and T choose the vertex, edge and triangle tool.
- Arrow keys move selected vertices by one pixel (Shift 8); each key release sends one `cmd:rig.sprite_mesh_edit`.
- Delete removes selected vertices.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The statistics line is a live region announcing counts after a change.
- Vertices are exposed in the viewport tree as "vertex <n>, x, y".

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the lower right group of `ui:ws.skeletal_rigging` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 401, 340, 655 | Default preset rectangle |
| 1366 x 768 | 1026, 401, 340, 343 | Same order of regions; the height follows the dock |
| 1024 x 640 | rail 1000, 56, 24, 560 | The group becomes a 24-point rail; the panel opens as an overlay from its rail tab |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1325 — A gesture is one mesh edit
- **Statement:** Dragging selected vertices sends one `cmd:rig.sprite_mesh_edit` on release carrying the moves; a refused edit changes nothing.
- **Priority:** must

#### AC-UI-1325.1 — One edit per gesture
- **Criterion:** Moving 8 vertices over 30 pointer moves sends one command; undo restores their positions and skin.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1326 — Generate shows the result at once
- **Statement:** After `cmd:rig.sprite_mesh_generate` the statistics line shows the reported vertex and triangle counts.
- **Priority:** must

#### AC-UI-1326.1 — Counts
- **Criterion:** Generating with cell 8 on the 16 x 16 example of AC-RIG-110.1 shows "4 vertices, 2 triangles".
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1325 — Sprite mesh
- **Verifies:** AC-UI-1325.1, AC-UI-1326.1
- **Method:** ui-interaction
