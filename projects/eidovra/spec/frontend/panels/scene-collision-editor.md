# Collision editor

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1456 to REQ-UI-1457 and REQ-UI-1224. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_collision_editor — Collision editor

Edits the collider of the selected scene object or tile: shape kind, vertex list, simplification, and sensor flag, with vertex operations performed in the viewport. It is the panel of `cmd:scene.collider_edit` (`environments/scene-editing.md` §3).

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Collision: oak_tree (object 12) ------------------------------------- [simplify] 24
| Kind [polygon v]   Sensor [ ]   Layer [world v]   Mask [world, player]                |
| Vertices (6)                                  | Operation                              |
|  0  (-12.0,   0.0)                            | [insert after] [remove] [move to x,y]  |
|  1  ( 12.0,   0.0)    <- selected             | Tolerance [0.5] px   [simplify]        |
|  2  ( 14.0, -30.0)                            | [make convex] [reset from tile]        |
+-----------------------------------------------------------------------------------------+
```

- Header row 24 px; vertex list rows 20 px, columns index, x, y in object-local pixels, fixed to one decimal place of display (stored values are exact). Operations column 160 px wide.
- Vertex dragging and edge insertion happen in the viewport with the handles drawn by `frontend/viewport/`; the list highlights the same vertex.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group right bottom (tabs scene_terrain_rules, scene_collision_editor first). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 481, 340, 575 | Both columns visible: the vertex list and the Operations column of 160 px; body 551 px. |
| 1366x768 | 1026, 481, 340, 263 | Both columns visible; body 239 px, and the vertex list scrolls. |
| 1024x640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: the Operations column stacks above the vertex list, and both stay visible. |

### Data source

- `qry:scene.collider_info` for the selected object's collider, vertex list and validity.
- `qry:selection.get`.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Kind, sensor, layer, mask fields | Set the collider's kind and flags | `cmd:scene.collider_edit` |
| Insert after, Remove, Move to x,y | Edit the selected vertex | `cmd:scene.collider_edit` |
| Simplify with tolerance | Reduce vertices within the tolerance | `cmd:scene.collider_edit` |
| Make convex, Reset from tile | Replace the polygon by its convex hull, or by the tile's stored shape | `cmd:scene.collider_edit` |
| Drag a vertex in the viewport | On release, one move operation | `cmd:scene.collider_edit` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The panel shows the collider of the first selected `SelectionTarget::SceneObject`, or of the tile under a selected `SelectionTarget::TileCell`. A vertex selection is panel-local.

Virtualization: the vertex list can exceed 200 rows. It builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A collider with no cursor shows its first 512 vertices with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| No selection (Empty) | "Select an object or tile to edit its collider." |
| No collider (Empty) | "This object has no collider. Choose a kind to add one." |
| Invalid shape | A warning with the validity reason from `qry:scene.collider_info` (self-intersection, fewer than 3 vertices); edits that fix it are allowed, others are refused |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Partial | A collider with more than 512 vertices shows "Showing first 512 of N" (`common.md` section 4.1) |
| Stale | The vertex list keeps the last `qry:scene.collider_info` answer, with no text, until the answer for the new `AppState::epoch` arrives; a drag preview is not a state |
| Error | `scene.<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Remove vertex on a triangle "A shape keeps at least 3 vertices"; Simplify on a non-polygon collider "Simplify needs a polygon collider"; Insert after, Remove and Move with no vertex selected "Select a vertex"; Copy collider to selection with one object "Select more than one object" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Insert vertex after | `cmd:scene.collider_edit` | a vertex is selected |
| Remove vertex | `cmd:scene.collider_edit` | a vertex is selected and the shape keeps 3 vertices |
| Simplify… | `cmd:scene.collider_edit` | a polygon collider |
| Copy collider to selection | `cmd:scene.collider_edit` | more than one object selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Up and Down move the vertex focus, Delete removes the vertex, Enter commits a coordinate field, Shift+arrows nudge by 1 px, Escape cancels a drag.

Keymap context: the chords of this panel (Up, Down, Delete, Enter, Shift+arrows and Escape) are default bindings of commands in the keymap context `Panel:ui:panel.scene_collision_editor`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

The vertex list is a `listbox`; rows are named "vertex 1, x 12.0, y 0.0". Selecting a vertex announces "vertex N selected" once. A drag announces nothing until release. Validity changes announce through an assertive live region, and the validity text names the reason, so colour is not the only cue. Reduced motion: the vertex highlight moves at once, with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1456 — Collider edits are named operations
- **Statement:** Every edit of the collision panel is one `cmd:scene.collider_edit` envelope with a named operation and the vertex index it affects; a viewport drag is one envelope on release.
- **Priority:** must

#### AC-UI-1456.1 — Operations
- **Criterion:** Insert after vertex 1, remove vertex 2, move vertex 0, simplify and make convex each send one `scene.collider_edit` envelope whose operation names equal `Insert`, `Remove`, `Move`, `Simplify` and `MakeConvex`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [polygon_collider(6)].
do := [insert_after(1), remove(2), move_to(0, 1.0, 2.0), simplify(0.5), make_convex()].
expect := [envelope_ops == ["Insert", "Remove", "Move", "Simplify", "MakeConvex"]].
```

#### AC-UI-1456.2 — Drag
- **Criterion:** Dragging a vertex sends nothing until release, then one `Move` envelope with the final position.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [polygon_collider(6)].
do := [drag_vertex(0, to(5, 5)), release()].
expect := [envelopes_during_drag == 0, envelope_ops == ["Move"], final_position == (5, 5)].
```

#### AC-UI-1456.3 — Refusals shown
- **Criterion:** Removing a vertex of a triangle returns `err:scene.collider_invalid` and the panel shows it with the shape unchanged; an out-of-range index shows `scene.collider_vertex_index`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [triangle_collider()].
do := [remove(0), remove_index(9)].
expect := [error_codes == ["scene.collider_invalid", "scene.collider_vertex_index"], shape_unchanged].
```

### REQ-UI-1457 — Collision panel layout
- **Statement:** The collision panel layout matches the wireframe at the reference sizes and lists the vertices of `qry:scene.collider_info` in order.
- **Priority:** must

#### AC-UI-1457.1 — Layout golden
- **Criterion:** The panel with a 6-vertex polygon matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_collision_editor"), polygon_collider(6), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1457.1")).
tolerance := exact.
```

#### AC-UI-1457.2 — Vertex order
- **Criterion:** The listed vertices equal the vertices returned by the query in order, with coordinates displayed to one decimal.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [polygon_collider(6)].
do := [open_panel()].
expect := [listed_vertices == query_vertices, decimals_displayed == 1].
```

### REQ-UI-1224 — Collision editor states, sizes and keymap context
- **Statement:** The collision editor shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, its disabled Remove control names the minimum vertex count, and its keys are default bindings in `Panel:ui:panel.scene_collision_editor`.
- **Priority:** must

#### AC-UI-1224.1 — States, sizes and context
- **Criterion:** The group rectangle is 1580, 481, 340, 575 at 1920x1080, 1026, 481, 340, 263 at 1366x768 and the rail 1000, 56, 24, 560 at 1024x640 (overlay 200 by 560), at tolerance 0; Remove on a triangle is disabled with "A shape keeps at least 3 vertices" and sends zero envelopes; Up, Down, Delete, Enter, Shift+Right and Escape resolve in `Panel:ui:panel.scene_collision_editor`; the browser profile binds 0 of the seven reserved chords.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [triangle_collider(), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), press("Remove"), read_keymap_context(["Up", "Down", "Delete", "Enter", "Shift+Right", "Escape"]), count_reserved_chords_bound()].
expect := [rect_1920 == (1580, 481, 340, 575), rect_1366 == (1026, 481, 340, 263), rect_1024 == (1000, 56, 24, 560), overlay_1024 == (200, 560), remove_disabled_reason == "A shape keeps at least 3 vertices", envelopes_sent == 0, keymap_context == "Panel:ui:panel.scene_collision_editor", reserved_chords_bound == 0].
```

### TEST-UI-1456 — Collider edits are named operations
- **Verifies:** AC-UI-1456.1, AC-UI-1456.2, AC-UI-1456.3
- **Method:** ui-interaction

### TEST-UI-1457 — Collision panel layout
- **Verifies:** AC-UI-1457.1, AC-UI-1457.2
- **Method:** ui-interaction

### TEST-UI-1224 — Collision editor states, sizes and keymap context
- **Verifies:** AC-UI-1224.1
- **Method:** ui-interaction
