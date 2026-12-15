# ui:ws.geometry_editing — Geometry editing workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-690..699. Mockup: [../mockups/geometry-editing.svg](../mockups/geometry-editing.svg).

## 1. Purpose

Edit the triangle meshes of a document's assets directly: move vertices, add, remove, extrude and subdivide triangles, assign parts and surfaces and corner UVs, set node transforms, and inspect the result in perspective, with mesh checks visible at all times. This is the workspace for volumetric source geometry (brief section 14, "Perspective inspection of volumetric source geometry"). Pixel output comes from the canonical renderer and is shown here only as a preview.

## 2. Default panel arrangement

The default tree of this workspace is `preset(geometry_editing)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock, one group (`ui:panel.document_hierarchy`, `ui:panel.asset_browser`), `H[a=280, b=*]`; the centre column `V[a=*, b=220]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.log`; and the right dock `H[a=*, b=340]`, `V[a=420, b=*]`, holding the group `ui:panel.transform`, `ui:panel.properties` above the group `ui:panel.geometry`.

Primary panel: `ui:panel.viewport`. The surface inspector (surface attribute and corner UV fields, section 4) is the Surface section of `ui:panel.geometry`; the geometry inspector (counts, parts, bounds) is its Geometry section.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(geometry_editing)` and the reference work areas 1880×1000, 1326×688 and 984×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Document hierarchy and asset browser | 40, 56, 280, 1000 | 40, 56, 280, 688 | 40, 56, 200, 560 |
| DOC group | 325, 56, 1250, 775 | 325, 56, 696, 463 | 245, 56, 550, 435 |
| Viewport | 325, 80, 1250, 751 | 325, 80, 696, 439 | 245, 80, 550, 411 |
| Diagnostics and log | 325, 836, 1250, 220 | 325, 524, 696, 220 | 245, 496, 550, 120 |
| Transform inspector and properties | 1580, 56, 340, 420 | 1026, 56, 340, 420 | 800, 56, 200, 560 |
| Geometry and surface inspectors | 1580, 481, 340, 575 | 1026, 481, 340, 263 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1870 − 280 − 340 = 1250`; DOC height `995 − 220 = 775`; right groups 420 and `995 − 420 = 575`.
- 1366×768: no collapse step. Centre width `1316 − 620 = 696`; DOC height `683 − 220 = 463`; the right groups are 420 and `683 − 420 = 263`, so no clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The left dock has one group and no rail; the lower right group becomes the 24-point rail outside the 200-point right dock. Centre width `984 − 200 − 5 − 5 − 200 − 24 = 550`; DOC height `560 − 120 − 5 = 435`. Splitters: x 240 to 245, x 795 to 800, y 491 to 496. The viewport is 550 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Select mode (vertex, edge, triangle, part), Snap (grid, none), Extrude, Subdivide (1 step), Remove triangles, Add triangle (enabled in Add mode), Symmetry X, Y, Z toggles, Perspective toggle with angle field (`cmd:viewport.set_perspective`), Wireframe and Overlay toggles (`cmd:viewport.set_overlays`), Bake shape.
- **Tool strip (viewport tools):** Select, Move, Rotate, Scale, Add triangle, Extrude, Pan, Orbit (perspective inspection only), Zoom. Move, Rotate and Scale are the three gizmo modes: one representation, a session value `gizmo_mode`, set by the tool strip buttons or by W, E and R (the gizmo key rule of `shared-rules.md`). There is no second control for the same mode.
- **Status bar:** selected count by kind, triangle count, vertex count, mesh check result (`qry:geometry.check_mesh`), perspective state.

## 4. Task-specific tools

- **Selection by mode.** The selection is a set of vertices, edges, triangles or parts, determined by Select mode:
  - *Vertex:* click selects one vertex; Ctrl-click toggles; Shift-click selects the vertices of the edge loop between the current vertex and the clicked one.
  - *Edge:* click selects the edge nearest the pointer (two vertices); Ctrl-click toggles; the selection's vertices are the endpoints of its edges, and Move acts on those vertices.
  - *Triangle:* click selects one triangle; Ctrl-click toggles; Shift-click adds the connected region up to the clicked triangle.
  - *Part:* click selects every triangle whose part attribute equals the clicked triangle's part name. Operations then act on those triangles.
  - Box select drag (Select mode, any kind) replaces the selection; Ctrl-drag adds to it.
- **Add triangle.** In Add mode, three vertex picks in order form the triangle. Payload: the three vertex ids in pick order. The normal of the new triangle follows the pick order (right-hand rule). A pick on a vertex that is already one of the picked vertices is refused and the pick is ignored. The state diagram is: `AddIdle` → (first pick) `AddOne` → (second pick) `AddTwo` → (third pick) `AddCommit` (one `cmd:geometry.triangles_add`) → `AddIdle`. Escape at any state returns to `AddIdle` with no command.
- **Extrude.** `cmd:geometry.extrude_triangles` for the selected triangles. Direction: the area-weighted average of the selected triangles' normals, normalized; if that average is zero, the direction is the normal of the first selected triangle. The distance is the gizmo drag's delta projected on that direction, in metres. Created vertices: one copy of each vertex of the selection's boundary (vertices used by exactly one selected triangle's boundary edge are the boundary); each copy is offset by the distance. Side triangles: two per boundary edge, joining the original boundary edge to the copied edge. The selected triangles move to the copied vertices. The payload is the selection, the direction and the distance.
- **Symmetry.** The X, Y and Z toggles mirror every operation that moves vertices (vertex move, gizmo transforms, extrude) and every Add triangle pick (the mirrored triangle is added in the same command). The symmetry plane passes through the node origin. Symmetry scope is the whole selection, not only the visible half.
- **Gizmo:** three axes plus the plane handles; operations act in the node's own space, a right-handed frame with the axes of contracts §7.2.
- **Surface section of `ui:panel.geometry`:** surface attribute (ramp step or colour index; ART ramp-relative, ADR-0504), corner UV fields for the selected triangle's corners (`(u, v)` in `[0, 1]`).
- **Bake shape.** `cmd:geometry.bake_shape` writes the effective geometry (the base mesh with the document's shape overrides applied) into the asset's base mesh and clears the overrides it consumed. One history entry.
- **Perspective:** Orbit and dolly change the viewport's perspective camera only. Perspective is for inspection; the canonical render remains orthographic (contracts §7.3).

## 5. Components

```
GeometryEditingWorkspace
├─ ToolOptionsBar: SelectMode, Snap, Extrude, Subdivide, RemoveTris, AddTri, Symmetry, Perspective, Overlays, BakeShape
├─ ToolStrip (viewport tools; includes the gizmo modes)
├─ DockArea
│  ├─ DocumentHierarchy (node tree) / AssetBrowser
│  ├─ Viewport (mesh overlay, gizmo, perspective camera)
│  ├─ Log (mesh check issues, located)
│  ├─ TransformInspector (node transform fields) / Properties
│  └─ Geometry (Geometry section: counts, parts, bounds; Surface section: attribute, corner UV)
└─ StatusBar
```

## 6. Interaction state diagram (main task: move a vertex)

`Idle` → (press on a selected vertex with Move) `Dragging` (the preview position is computed in the viewport from the drag, no command) → (release) `Committed` (one `cmd:geometry.vertex_move`) → `Idle`. Escape during `Dragging` restores the position with no command. A drag that is released at the press position (zero delta) emits no command.

Gizmo operations follow the same states with `cmd:node.set_transform` on release. Extrude follows the same states with `cmd:geometry.extrude_triangles` on release. Add triangle has its own states (section 4).

## 7. Operations

### 7.1 Vertex move
- Input: selected vertex ids and the total delta from the press point, in node space (the viewport projects the screen delta onto the constraint of the active gizmo axis).
- Output: one `cmd:geometry.vertex_move`; the effective geometry reflects the new positions.
- Symmetry: when a symmetry axis is on, the mirrored vertices move with their partners inside the same command (the command's payload carries the mirror map from the viewport's symmetry settings).
- Errors surface as their GEO owner's codes; the viewport reverts the preview.

### 7.2 Triangle operations
- Add triangle: section 4, one `cmd:geometry.triangles_add` with the picked ids.
- Remove: `cmd:geometry.remove_triangles` on the selection. The returned `VertexMap` (ADR-0308) is applied by RIG and EDIT in the same transaction; the workspace only issues the command, which the runtime makes atomic.
- Extrude: `cmd:geometry.extrude_triangles` with the selection, direction and distance of section 4, on release.
- Subdivide: `cmd:geometry.subdivide` with one step. One step multiplies the triangle count by four (each triangle splits into four, ADR-0302).

### 7.3 Parts and surfaces
- Assign part: `cmd:geometry.assign_parts` for the selected triangles to the chosen part name.
- Surface: `cmd:geometry.set_surface` with the surface attribute of section 4 (ramp-relative or palette index).
- Corner UV: `cmd:geometry.set_corner_uv` for the selected corners; values outside `[0, 1]` are refused in the field with `err:workspace.uv_out_of_range`, and no command is built.

### 7.4 Perspective inspection
- Toggle perspective: session view change, `cmd:viewport.set_perspective`; no document command.
- The canonical preview is orthographic; perspective never affects exports (contracts §7.3).

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Vertex drag release | `cmd:geometry.vertex_move` | one entry |
| Node gizmo release | `cmd:node.set_transform` | one entry |
| Add triangle (third pick) | `cmd:geometry.triangles_add` | one entry |
| Remove selected triangles | `cmd:geometry.remove_triangles` | one entry |
| Extrude release | `cmd:geometry.extrude_triangles` | one entry |
| Subdivide button | `cmd:geometry.subdivide` | one entry |
| Assign part | `cmd:geometry.assign_parts` | one entry |
| Surface field commit | `cmd:geometry.set_surface` | one entry |
| Corner UV commit | `cmd:geometry.set_corner_uv` | one entry |
| Bake shape | `cmd:geometry.bake_shape` | one entry |
| Perspective toggle, orbit, dolly | `cmd:viewport.set_perspective` | none (session) |
| Overlay toggles | `cmd:viewport.set_overlays` | none (session) |
| Gizmo mode change (tool strip, W, E, R) | none (session `gizmo_mode`) | none |
| Selection change | `cmd:selection.set` | none (session) |
| Mesh check refresh | `qry:geometry.check_mesh` | not applicable |

## 9. Focus and keyboard

- Opening the workspace focuses the viewport. W, E, R set the gizmo mode to Move, Rotate, Scale (the gizmo key rule of `shared-rules.md`, ADR-0976); X, Y, Z constrain the active gizmo to the axis.
- **Arrow keys** nudge the selected vertices by one grid step (snap on) or 0.01 m (snap off). A burst of arrow presses is one nudge: it commits one `cmd:geometry.vertex_move` when a non-arrow input arrives or when the burst's 500 ms timer ends with no further arrow press (index section 18, decision D-5). Each press sets the keyed timer `ui.nudge_burst` by `cmd:app.timer_set` in its own transaction (index section 18); the `Command::App(AppCommand::Tick { now })` that reaches the deadline moves the accumulated steps to `UiState.nudge_due`, and the boundary submits `cmd:geometry.vertex_move` from them as its own envelope.
- Delete removes selected triangles through `cmd:geometry.remove_triangles`.
- Tab moves focus through the inspector fields in order: transform, then geometry (Geometry section, then Surface section).

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The geometry group of the right dock becomes a 24-point rail at the window's right edge.
- `H` minimal (640 to 719): step 3. The diagnostics and log group is 120 high; mesh check results remain in the status bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical behaviour. Perspective and orbit use the same viewport camera in both hosts. The CPU result is canonical and an exact GPU path equals it bit for bit, while perspective on the GPU is a labelled preview (`contracts.md` §13, ADR-1561); the canonical CPU path is used only where a GPU capability is missing (ADR-0416), which changes speed only.

## 12. End-to-end walkthrough

1. The user activates the workspace (`cmd:workspace.activate`); the viewport shows the selected asset in orthographic view.
2. The user switches to Vertex select, box-selects four vertices on the left ear and turns on perspective (session).
3. The user chooses Move, drags the vertices; the preview follows; release emits one `cmd:geometry.vertex_move`.
4. The status bar mesh check shows zero issues; the user subdivides once: `cmd:geometry.subdivide` multiplies the triangle count by four.
5. The user sets the ear part name and surface: `cmd:geometry.assign_parts` and `cmd:geometry.set_surface`.
6. Ctrl+Z undoes the surface change; the assignments remain.

## 13. Requirements and acceptance criteria

### REQ-UI-690 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-690.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)]), fixture("geometry editing workspace default arrangement")].
do := [open_workspace("geometry_editing")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => region_rects(S) == section_2_rects("geometry_editing", S))].
```

#### AC-UI-690.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/geometry-editing.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("geometry_editing", Size)].
golden := stored_golden_image(workspace("geometry_editing"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_region_rects("geometry_editing", S) == section_2_rects("geometry_editing", S))].
```

### REQ-UI-691 — One vertex move, one command

- **Statement:** A drag of vertices emits no command until release and exactly one `cmd:geometry.vertex_move` on release.
- **Priority:** must

#### AC-UI-691.1 — Command count

- **Criterion:** A scripted drag of 200 moves emits 0 commands before release and 1 on release; a zero-delta release emits 0 commands.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("vertices selected")].
do := [drag_vertices(moves(200)), release(), drag_vertices(zero_delta()), release()].
expect := [commands_before_release == 0, commands_on_release == 1, zero_delta_release_commands == 0].
```

### REQ-UI-692 — Escape restores geometry

- **Statement:** Escape during a vertex drag restores the pre-drag positions and emits nothing.
- **Priority:** must

#### AC-UI-692.1 — Restore

- **Criterion:** After a drag of 100 moves and Escape, the vertex positions equal the pre-drag positions bit for bit and the history head is unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("vertices with known positions")].
do := [drag_vertices(moves(100)), press("Escape")].
expect := [bytes_equal(vertex_positions_after, vertex_positions_before_drag), history_head_after == history_head_before].
```

### REQ-UI-693 — UV range enforced in the field

- **Statement:** A corner UV component outside `[0, 1]` is refused before a command is built.
- **Priority:** must

#### AC-UI-693.1 — Refusal

- **Criterion:** Entering 1.01 for u emits 0 commands and shows `err:workspace.uv_out_of_range`; entering 1.0 emits one `cmd:geometry.set_corner_uv`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.field_command_ids("corner_uv.u", "1.01")) == 0 and ui.field_error("corner_uv.u", "1.01") == Some("workspace.uv_out_of_range")
              and ui.field_command_ids("corner_uv.u", "1.0") == ["cmd:geometry.set_corner_uv"]).
evidence := concrete.
```

### REQ-UI-694 — Perspective is session-only and never reaches exports

- **Statement:** Perspective toggling and orbiting change no document state; the canonical output is orthographic for every perspective setting.
- **Priority:** must

#### AC-UI-694.1 — No document change

- **Criterion:** After toggling perspective on and off and orbiting 360 degrees, the document canonical encoding is unchanged and the history head is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("geometry editing document")].
do := [toggle_perspective(on), toggle_perspective(off), orbit(360.0)].
expect := [document_canonical_encoding_after == document_canonical_encoding_before, history_head_after == history_head_before].
```

### REQ-UI-695 — Mirrored vertices move in one command

- **Statement:** With a symmetry axis enabled, the mirrored partners of moved vertices move in the same command.
- **Priority:** must

#### AC-UI-695.1 — Symmetric move

- **Criterion:** With X symmetry on, moving one vertex emits one command whose result moves its mirror by the mirrored delta, within 1e-12 metres.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("symmetry on X axis"), fixture("mesh with a vertex and its mirror partner"), delta(Delta)].
do := [move_vertex(Delta)].
expect := [commands_emitted == 1, v3.distance(mirror_partner_displacement, mirrored_delta(Delta)) =< 1.0e-12].
```

#### AC-UI-695.2 — Symmetric add

- **Criterion:** With X symmetry on, adding one triangle from three picks emits one `cmd:geometry.triangles_add` whose result contains the triangle and its mirror, and the triangle count rises by two.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("symmetry on X axis"), three_picks()].
do := [add_triangle_from_picks()].
expect := [triangles_add_commands == 1, array.any(triangles_in_result, T => T == picked_triangle), array.any(triangles_in_result, T => T == mirror_of(picked_triangle)), triangle_count_after - triangle_count_before == 2].
```

### REQ-UI-696 — Subdivision count

- **Statement:** One subdivision step produces exactly four triangles per input triangle.
- **Priority:** must

#### AC-UI-696.1 — Count

- **Criterion:** Subdividing a mesh of T triangles once yields 4T triangles in the effective geometry.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, mesh3, holds(geo.triangle_count(subdivision.mesh(M, 1, Loop())) == 4 * geo.triangle_count(M) and geo.triangle_count(subdivision.mesh(M, 1, Midpoint())) == 4 * geo.triangle_count(M))).
evidence := universal.
```

### REQ-UI-697 — Mesh check always visible

- **Statement:** The status bar shows the mesh check result of the selected asset at all times, refreshed after every committed geometry command.
- **Priority:** must

#### AC-UI-697.1 — Refresh

- **Criterion:** After each of 20 committed commands the status bar check value equals `qry:geometry.check_mesh` for the same revision.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(20, committed_geometry_command(Command))].
do := [apply(Command)].
expect := [status_bar_check_value == qry:geometry.check_mesh(revision_after_command)].
```

### REQ-UI-698 — Keyboard reach

- **Statement:** Every select, gizmo and triangle operation is reachable by keyboard.
- **Priority:** must

#### AC-UI-698.1 — Keyboard only

- **Criterion:** A keyboard-only script selects a vertex, nudges it with the arrow keys, and subdivides, with zero pointer events. Ten arrow presses in one burst emit exactly one `cmd:geometry.vertex_move`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("geometry editing document with a vertex")].
do := [select_vertex_by_keyboard(), arrow_burst(10), subdivide_by_keyboard()].
expect := [pointer_events == 0, vertex_move_commands_for_burst == 1, commands_after_subdivide == ["cmd:geometry.subdivide"]].
```

#### AC-UI-698.2 — Edge and part selection

- **Criterion:** In Edge mode a click selects two vertices (the endpoints of one edge); in Part mode a click selects exactly the triangles whose part attribute equals the clicked triangle's part name.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("mesh with parts and edges"), mode(Edge())].
do := [click_edge(Edge), set_mode(Part()), click_triangle(Triangle)].
expect := [edge_mode_selected_vertices == endpoints_of(Edge), part_mode_selected_triangles == triangles_with_part_name(part_name_of(Triangle))].
```

### REQ-UI-699 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-699.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [open_workspace("geometry_editing")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

## 14. Errors

`err:workspace.uv_out_of_range` (workspace field check). Command errors surface from `cmd:geometry.*` and `cmd:node.*` as their GEO and PER owners define them. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Selection mode and gizmo mode are announced with their names; the viewport announces the selected count by kind.
- Every operation of section 4 is keyboard reachable (REQ-UI-698).
- Reduced motion removes the gizmo hover animation only.

## 16. Test identifiers

### TEST-UI-690 — Layout, vertex drag and keyboard reach

- **Verifies:** AC-UI-690.1, AC-UI-691.1, AC-UI-692.1, AC-UI-698.1, AC-UI-698.2, AC-UI-699.1
- **Method:** ui-interaction

### TEST-UI-691 — Perspective, symmetry and mesh check

- **Verifies:** AC-UI-694.1, AC-UI-695.1, AC-UI-695.2, AC-UI-697.1
- **Method:** integration

### TEST-UI-692 — UV range and subdivision count

- **Verifies:** AC-UI-693.1, AC-UI-696.1
- **Method:** unit

### TEST-UI-693 — Golden screenshots at three sizes

- **Verifies:** AC-UI-690.2
- **Method:** golden-image
