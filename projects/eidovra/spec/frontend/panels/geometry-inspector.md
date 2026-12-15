# Geometry inspector

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-355 to REQ-UI-359.

## ui:panel.geometry — Geometry inspector

Shows the geometry of the selected node: its `Mesh3` or `Shape` (GEO), vertex and triangle counts, the
surface parts and their UV extents, bounds, and the mesh-check result. Edits are the GEO commands
(`geometry.*`), issued from the viewport's geometry tools; this panel shows the numbers and offers the
structural commands that have no tool.

### Layout (px)

```
+-- Geometry: node "trunk" (oak_tree_17) ------------------------------------------ [check] --+ 24
| Kind          Mesh3 (triangles)                                                               | 24
| Vertices      1 204       Triangles 2 388       Parts 3                                      | 24
| Bounds min    (-0.420, 0.000, -0.380) m  max (0.420, 4.800, 0.380) m                         | 24
| Surface       part "bark"  u 0..1  v 0..1   UV extent  1.00 × 1.00                          | 24
| Mesh check    OK  (0 non-manifold edges, 0 degenerate triangles)                              | 24
| ------------------------------------------------------------------------------------------- |
| Subdivide ×1   Assign part [ bark v ]                                                          | 24
+-----------------------------------------------------------------------------------------------+
```

- Read-only number rows show integers with a thousands separator; bounds are 3-decimal metres.
- Mesh check line shows the result of `qry:geometry.check_mesh`; a failure shows the first 3 issues
  as a list of 20 px rows.

### Data source

- `qry:geometry.bounds`, `qry:geometry.check_mesh`, `qry:geometry.surface_metric` for the surface
  extent; `qry:node.get` for the geometry component's counts.

### Controls

| Control | Command |
|---|---|
| Check | `qry:geometry.check_mesh` (query, no envelope) |
| Subdivide ×1 | `cmd:geometry.subdivide` (ADR-0302, loop subdivision) |
| Assign part | `cmd:geometry.assign_parts` |

Each command is one envelope and one history entry. Subdivide on a mesh above the triangle limit of GEO
returns the owner's error and the panel shows it (`err:geometry.*` code from the command).

### Selection

Shows the node selected in `selection.items`. Triangle and vertex selections made in the viewport are viewport-local
state (the viewport tool owns them; they are not AppState, not PanelLocalState and not a request to CR-2). This panel
reads no triangle selection, so the Remove selected triangles action is not in this panel: `cmd:geometry.remove_triangles`
`{ node, triangles, class }` is issued by the viewport's geometry tool from its own selection (DEF-UI-R1-338). Not applicable for a shape-only
node: shows the Shape variant's own counts and no triangle controls.

### States

| State | Text |
|---|---|
| Not applicable | "Select a node with geometry." |
| No geometry component | "This node has no geometry. Add one from the node's component menu." |
| Check failed | "Mesh check failed: N issues" plus the list |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Copy bounds; Check mesh; Subdivide; Assign part.

### Keyboard

Tab across controls; Enter on Check runs the query; no keys change geometry without a button.

### Accessibility

Number rows are read as "Vertices, 1204". The check result is a status region with politeness `polite`.

### Native and browser

Identical.

### REQ-UI-355 — Counts and bounds display
- **Statement:** The panel shows vertex, triangle, part counts and bounds from the queries of this file, formatted as stated.
- **Priority:** must

#### AC-UI-355.1 — Format
- **Criterion:** Counts 1204, 2388, 3 display "1 204", "2 388", "3"; bounds show three decimals in metres; zero differences over 20 nodes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.count_text(1204) == "1 204" and ui.count_text(2388) == "2 388" and ui.count_text(3) == "3")
    & all(N, ui.geometry_node, holds(ui.bounds_text(N) == ui.metres_text(ui.node_bounds(N), 3))).
evidence := [concrete, sampled(gen.GeometryNode, 20)].
```

### REQ-UI-356 — Check result shown
- **Statement:** The mesh-check line shows OK or the first three issues from `qry:geometry.check_mesh`, and never more than three.
- **Priority:** must

#### AC-UI-356.1 — Three-issue cap
- **Criterion:** For a mesh with 9 issues the panel lists exactly 3 issue rows and the text "and 6 more".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [mesh_with_issues(9)].
do := [click("Check")].
expect := [issue_rows == 3, more_text == "and 6 more"].
```

### REQ-UI-357 — Commands are one envelope
- **Statement:** Subdivide and Assign part each send exactly one geometry command; the panel sends no `cmd:geometry.remove_triangles`.
- **Priority:** must

#### AC-UI-357.1 — Envelope per button
- **Criterion:** Each button sends one envelope of its named kind per activation and zero other envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [mesh(), buttons(["Subdivide", "Assign part"])].
do := [activate("Subdivide"), activate("Assign part")].
expect := [envelopes_from("Subdivide") == [cmd:geometry.subdivide], envelopes_from("Assign part") == [cmd:geometry.assign_parts], other_envelopes == 0].
```

### REQ-UI-358 — Shape-only nodes
- **Statement:** For a node whose geometry is a Shape (GEO), the panel hides the triangle controls and shows the shape's point count and closed flag.
- **Priority:** must

#### AC-UI-358.1 — Shape view
- **Criterion:** Selecting a Shape node shows the rows "Points" and "Closed" and no Subdivide, Assign part or Remove controls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [shape_node()].
do := [select_node(shape_node())].
expect := [row_visible("Points") == true, row_visible("Closed") == true, control_visible("Subdivide") == false, control_visible("Assign part") == false, control_visible("Remove") == false].
```

### REQ-UI-359 — Empty geometry text
- **Statement:** A node without geometry shows the text of the States table.
- **Priority:** must

#### AC-UI-359.1 — Text equality
- **Criterion:** The text equals the States row for "No geometry component" with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [node_without_geometry()].
do := [select_node(node_without_geometry())].
expect := [panel_text == "This node has no geometry. Add one from the node's component menu.", text_differences == 0].
```

### TEST-UI-355 — Format
- **Verifies:** AC-UI-355.1
- **Method:** unit

### TEST-UI-356 — Issue cap
- **Verifies:** AC-UI-356.1
- **Method:** ui-interaction

### TEST-UI-357 — Envelopes
- **Verifies:** AC-UI-357.1
- **Method:** ui-interaction

### TEST-UI-358 — Shape view
- **Verifies:** AC-UI-358.1
- **Method:** ui-interaction

### TEST-UI-359 — Empty text
- **Verifies:** AC-UI-359.1
- **Method:** ui-interaction
