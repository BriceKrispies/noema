# Procedural graph editor

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.generator_graph` (canvas panel). Requirements REQ-UI-1400. Domain specification: `synthesis/procedural/model.md`, `custom-nodes.md`, `commands.md`. This file extends the panel `ui:panel.generator_graph` (generator-graph.md, one panel, ADR-1509) with the Eidos graph canvas of images, materials, particles, fluids and effects: node library, groups, custom nodes and live previews.

## 1. Purpose

The node canvas of the one procedural graph model: it edits an Eidos generator graph for images, materials, particles, fluids, terrain, vegetation and effects. Nodes are catalogue operations, groups and custom node definitions. The panel is the visual form of `GenGraph`; every edit is a `cmd:generator.graph_edit`, `cmd:generator.group_create`, `cmd:generator.group_expand` or `cmd:generator.node_def_create` and the text view (`ui:panel.generator_source`) shows the same graph.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Procedural graph editor ----------------------------------------------- [x] --+ 24
| [Add node v] [Group] [Expand] [Make node] [Frame all] | Loop: 24f [Check]      | 28
+----------------------------------------------------------------------+----------+
|  grid canvas (pan, zoom 25..400 %)                                   | node     |
|   +-----------+   +--------------+                                   | library  |
|   | noise     |-->| ramp         |--> [output: sprite]               | search   |
|   | [64x64]   |   | [64x64]      |                                   | list     |
|   +-----------+   +--------------+                                   | 180 w    |
|                                                       +-minimap-+     |          |
|                                                       | 120x80  |     |          |
+----------------------------------------------------------------------+----------+
| 14 nodes · fuel 1 204 / 50 000 000 · job: Idle                                   | 20
+---------------------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Header | panel_title_h 24 | `panel` fill, `text_primary` |
| Toolbar | `toolbar_h` 32 (`control_slot_h + 2 bar_pad_y`, tokens.md section 4.1), buttons `control_slot_h`, gap `xs` 4 | `control_fill`, `control_border`, icons per `icons.md` |
| Canvas | remaining width minus 180; grid cell 16, major line every 8 | `sunken` fill, grid `divider`, wires `text_secondary`, selected wire `accent`, error wire `error` |
| Node | width 160 (min 120, max 320 by drag); header 20; port row `ROW_H` 20; preview 64 x 64 when probed | `raised` fill, `control_border`, header `panel`, selection ring `accent` 2 px |
| Port marker | drawn 8 px, hit `HIT_MIN` 22 x 22 | type colour from `icon_palette` slot per `GenType` family: value, raster, field, material, particles, part |
| Minimap | 120 x 80, bottom right of canvas, `xs` inset | `sunken`, viewport rectangle `accent` |
| Node library | 180 wide, rows 20 | `panel` |
| Status line | `status_bar_h` 20 | `text_secondary` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 345, 756, 1230, 300 | Default preset rectangle of `ui:ws.procedural_synthesis` (workspace file section 2) |
| 1366 x 768 | 345, 444, 676, 300 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 245, 496, 550, 120 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:generator.get` (graph, layout), `qry:generator.format` (text), `qry:generator.check` (diagnostics per node, rendered as node badges), `qry:generator.inspect` (node view with types and fuel), `qry:generator.status` (job and fuel), `qry:generator.loop_status` (loop analysis), `qry:generator.node_def_list` (custom nodes), `qry:generator.library_search` (library rows).
- The node library lists the catalogue by family (sources, maths and logic, colour and palette, sampling and transform, material, shape, particles, fluids, terrain, vegetation, presets, custom nodes), taken from the catalogue data of `synthesis/nodes/*.md` and `procedural/catalog-*.md` through `qry:generator.inspect` of an empty request.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Add node (menu, library double-click, drag from library) | `cmd:generator.graph_edit` with `GraphEdit::AddNode { kind: Call { op }, pos }` | a generator is open and `max_nodes` is not reached | Node appears at the drop point (or canvas centre), selected; type errors show as a badge |
| Connect (drag port to port) | `cmd:generator.graph_edit` with `GraphEdit::Connect { from, to }` | port types match (`qry:generator.check` of the candidate shows no type error); a refused drop shows the `err:generator.*` code at the target port | Wire drawn; one history entry |
| Disconnect (select wire, Delete; drag off a port) | `cmd:generator.graph_edit` with `GraphEdit::Disconnect { to }` | wire selected | Wire removed |
| Move node (drag) | `cmd:generator.graph_edit` with `GraphEdit::MoveNode { key, pos }` on release | always | One entry per drag, no entry per pointer sample |
| Literal / parameter field on a node | `cmd:generator.graph_edit` with `GraphEdit::SetLiteral { key, value }` on Enter or blur | port is a literal input | Value committed; slider commits on release |
| Delete node | `cmd:generator.graph_edit` with `GraphEdit::DeleteNode { key }` | a node is selected | Confirmation only when the node has more than 3 wires |
| Group | `cmd:generator.group_create { nodes, name }` | 2 or more nodes selected, scope depth below 8 | Selected nodes collapse into one group node named by the prompt (default `group`) |
| Expand | `cmd:generator.group_expand { group }` | a group node selected | Group replaced by its body at the same position |
| Make node | `cmd:generator.node_def_create` with a `Graph` kind from the selected group | a group node selected | A custom node appears in the library under Custom |
| Probe (click the eye on a node) | `qry:generator.probe` | instance exists | Thumbnail in the node and in `ui:panel.gen_graph_inspector` |
| Check | `qry:generator.check` | always | Diagnostics refresh; errors listed in the status line |
| Loop field (frames) | `cmd:generator.output_set_loop` | an output is selected | Loop declared or removed; `err:generator.loop_unsafe` names the offending node and highlights its path |
| Frame all, zoom, pan | `local:canvas_view` | always | Canvas transform only |
| Undo and redo | `cmd:history.undo`, `cmd:history.redo` | history has entries | Graph restored |

## 5. Selection

A node selection is panel-local (`PanelLocalState`) and mirrored as `SelectionTarget::GenNode { generator, key }` for the inspector through `cmd:selection.set`. Marquee selection with Shift-drag; Ctrl+click toggles.

## 6. States

**Text table: ui:panel.generator_graph.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `native_library(Graph)` | `"Native library, read only. It has no graph."` | `-` | `REQ-UI-337` |
| 2 | `native_badge(Graph)` | `"Native"` | `-` | `REQ-UI-337` |
| 3 | `no_generator(Project)` | `"No generator is open. Choose a generator or create one."` | `-` | `REQ-UI-1400` |
| 4 | `graph_empty(Graph)` | `"The graph is empty. Add a node from the library or press Space."` | `-` | `REQ-UI-1400` |
| 5 | `search_no_hits(Library)` | `"No nodes match the search."` | `-` | `REQ-UI-1400` |
| 6 | `loading(Graph)` | `"Loading"` | `-` | `REQ-UI-1400` |
| 7 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1400` |
| 8 | `node_limit_reached(Graph)` | `"The graph has reached its node limit."` | `-` | `REQ-UI-1400` |
| 9 | `ports_mismatch(Ports)` | `"Port types do not match."` | `-` | `REQ-UI-1400` |
| 10 | `no_wire_selected(Selection)` | `"Select a wire first."` | `-` | `REQ-UI-1400` |
| 11 | `literal_not_allowed(Port)` | `"Only literal inputs take a value."` | `-` | `REQ-UI-1400` |
| 12 | `no_node_selected(Selection)` | `"Select a node first."` | `-` | `REQ-UI-1400` |
| 13 | `group_needs_nodes(Selection)` | `"Select two or more nodes to group."` | `-` | `REQ-UI-1400` |
| 14 | `group_depth_limit(Scope)` | `"Groups cannot nest deeper than 8 levels."` | `-` | `REQ-UI-1400` |
| 15 | `no_group_selected(Selection)` | `"Select a group node first."` | `-` | `REQ-UI-1400` |
| 16 | `no_output_selected(Selection)` | `"Select an output first."` | `-` | `REQ-UI-1400` |
| 17 | `no_instance(Generator)` | `"Evaluate the generator first."` | `-` | `REQ-UI-1400` |
| 18 | `nothing_to_undo(History)` | `"Nothing to undo."` | `-` | `REQ-UI-1400` |
| 19 | `nothing_to_redo(History)` | `"Nothing to redo."` | `-` | `REQ-UI-1400` |
| 20 | `check_error(Node)` | `"{code} - {message}"` | `-` | `REQ-UI-1400` |
| 21 | `read_only(Version)` | `"Version {version} of {head} (read only)"` | `-` | `REQ-UI-1400` |
| 22 | `true` | `"{count} {count, plural, one {node} other {nodes}}"` | `count (en-1)` | `REQ-UI-1400` |

Six states: ready (row 22), empty (rows 3 to 5), loading (row 6, shown after 150 ms), error (row 7, with Retry), disabled (rows 8 to 19), and the panel-specific states (rows 1, 2, 20 and 21).

| State | Text and placement |
|---|---|
| No generator open | Centre of canvas: row 3 of the text table, with a Create button that sends `cmd:generator.create` |
| Empty graph | Centre: row 4 of the text table |
| Check errors | Offending nodes carry a 12 px `error` badge; the status line lists the first error with row 20 of the text table and a Jump link that selects the node (`local:select_node`) |
| Job running | Status line shows progress from `qry:generator.status`; Cancel sends `cmd:job.cancel` |
| Read-only (a version older than head is shown) | Header badge row 21 of the text table; every editing control is disabled |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- A wire drag shows the compatible ports (types equal under the rules of `language/types.md`); incompatible ports dim to `text_disabled` and refuse the drop without a command.
- Space opens the node search popup at the pointer (type to filter, Enter adds). Dragging a raster wire onto empty canvas opens the same popup filtered to operations that accept the type.
- A group node opens in place with a double-click (breadcrumb in the header shows the scope path); Escape returns to the parent scope. Scope navigation is `local:scope`.
- Preview thumbnails update after each completed job; a node whose value is stale shows its last thumbnail dimmed.
- Node positions are presentation (`Generator::layout`); moving a node never marks an instance stale.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Add node here | `cmd:generator.graph_edit` AddNode | canvas background |
| Probe | `qry:generator.probe` | node |
| Group | `cmd:generator.group_create` | 2+ nodes |
| Expand group | `cmd:generator.group_expand` | group node |
| Make node | `cmd:generator.node_def_create` | group node |
| Duplicate | `cmd:generator.graph_edit` (AddNode and SetLiteral for each) | node |
| Delete | `cmd:generator.graph_edit` DeleteNode | node |
| Disconnect all | `cmd:generator.graph_edit` Disconnect per wire | node with wires |
| Open in inspector | `local:OpenPanel(gen_graph_inspector)` | node |

## 9. Keyboard and focus

Keymap context: `Panel:generator_graph` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Space | Node search popup |
| Arrow keys | Move the node selection to the nearest node in that direction |
| Shift+Arrow | Nudge selected nodes by 16 (sends one `GraphEdit::MoveNode` after 500 ms of no key) |
| Ctrl+G, Ctrl+Shift+G | Group, Expand |
| F | Frame selection |
| A | Frame all |
| Ctrl+0 (native), Alt+0 (browser) | Zoom 100 % |
| Ctrl+Z, Ctrl+Y | Undo, redo |
| P | Probe the selected node |

Focus order: toolbar left to right, canvas (nodes in reading order of their positions, then wires), node library search, node library list.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Canvas | role `application`, name "Procedural graph canvas" | Announces "14 nodes, 1 selected" on selection change |
| Node | role `group`, name "<op name>, <n> inputs, <m> outputs, <error text if any>" | Announces moves as "moved to <x>, <y>" only when the keyboard moved it |
| Port | role `button`, name "<node> <port name>, <type>, connected to <other port> or not connected" | Announces the result of a connect or a refusal code |
| Wire | role `listitem` in the wire list reachable from a port | Announces "disconnected" |
| Toolbar buttons | role `button`, name equals the menu entry of the command | Disabled state announced |
| Minimap | role `img`, name "Graph overview" | None |

## 11. Native and browser

Identical. The browser profile uses Alt+0 for zoom 100 % (ADR-0903) and binds no F5 chord. Pointer targets are 24 x 24 on touch.

### REQ-UI-1400 — Graph editor edits only through graph commands

- **Statement:** Every edit of the procedural graph editor is one of `cmd:generator.graph_edit`, `cmd:generator.group_create`, `cmd:generator.group_expand`, `cmd:generator.node_def_create`, `cmd:generator.output_set_loop`, `cmd:generator.create`, `cmd:job.cancel`, `cmd:history.undo`, `cmd:history.redo` or `cmd:selection.set`; probes and checks are queries; canvas view, scope and popups send nothing.
- **Priority:** must

#### AC-UI-1400.1 — Commands used

- **Criterion:** Over a scripted session of adding 3 nodes, connecting 2 wires, moving 1 node, grouping 2 nodes, setting a loop of 24 frames and panning the canvas, every envelope is one of the listed commands, the move is 1 envelope, and the pan sends 0 envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("generator-empty-image-graph")].
do := [add_nodes(3), connect(2), drag_node(1), group_selected(2), set_loop(24), pan_canvas()].
expect := [envelope_names_in(["generator.graph_edit", "generator.group_create", "generator.output_set_loop"]) == true, move_envelopes == 1, pan_envelopes == 0].
```

### TEST-UI-1400 — Procedural graph editor
- **Verifies:** AC-UI-1400.1
- **Method:** ui-interaction

