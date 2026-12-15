# Generator graph (node editor)

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-335 to REQ-UI-339. The graph model and its
validity rules are SYN's (`synthesis/language/graph-model.md`); this panel is the editor for them and
follows ADR-0963 for every edit.

## ui:panel.generator_graph — Generator graph

A node editor showing the `GenGraph` of one generator version (SYN). Nodes are placed on an infinite
canvas, ports are typed, wires connect an output port to an input port. The canvas is pannable and
zoomable. The text view of the same generator (Eidos source) is a read-only tab of this panel and always shows
`qry:generator.format` of the same graph.

### Layout (px)

```
+-- Generator: tree_branch  v3 ------- [Graph | Text]  [Validate]  [zoom 100%] --------------+ 24
|                                                                                             |
|   +------------------+           +------------------+          +-----------------+          |
|   | branch_count  o--|--------o--| split        o--|----------|--o  leaf        |          |
|   | int  = 5         |  int      | ... ports:  in   |  f64     |  in  (f64)      |          |
|   +------------------+           +------------------+          +-----------------+          |
|                                                                                             |
|   grid 16 px minor, 64 px major                                                      canvas |
+---------------------------------------------------------------------------------------------+
| 3 nodes · 2 wires · 0 errors · 1 selected                                                  | 20
+---------------------------------------------------------------------------------------------+
```

### Node layout

- Node box: minimum width 128 px, width = max(128, title width + 24) rounded up to 8 px.
- Title bar 20 px (node kind icon 16 px, node name); body: one row of 20 px per port pair, with an
  inline value for literal nodes shown as text in a 22 px field.
- Input ports on the left edge, output ports on the right edge, port marker 8 × 8 px at the edge,
  centred on each port row. The clickable area of a port is its 22 × 22 px hit rectangle (`common.md` §9.1 hit rule).
  Port label 12 px font at 4 px from the marker.
- Node position is stored in the generator's layout record (ADR-0963): `GenGraph` node key → `(x, y)`
  in canvas units, `x, y` as `i32`, canvas unit = 1 px at zoom 100 %.

### Ports and wires

- Port types come from SYN's `GenType` (`Int`, `F64`, `Vec2`, `Vec3`, `Bool`, `Str`, ... as SYN defines).
  A port's colour is its type colour from DS; the wire takes the output port's type colour.
- A wire is a cubic Bézier from the output marker to the input marker with horizontal tangents of
  `max(48, 0.5 × |dx|)` px, where `dx` is the horizontal distance between the two markers. Wires are drawn 2 px wide, 3 px when selected.
- A connection is valid only when the types match (SYN's rules). An invalid drop shows the rule's
  message as the wire tooltip and sends nothing.

### Pan, zoom and view limits

| Input | Result |
|---|---|
| Middle drag, or Space + left drag | Pan (view state, no command) |
| Mouse wheel, Ctrl + wheel | Zoom about the pointer; steps 25, 50, 75, 100, 150, 200, 300, 400 % |
| F | Fit all nodes with 32 px margin. On an empty graph (zero nodes) F does nothing: the view is unchanged and the footer reads "0 nodes" |
| Ctrl+0 (native); Alt+0 (browser profile, ADR-0903) | Zoom 100 % about the canvas centre |

Zoom is clamped to `[25 %, 400 %]`. Pan has no bounds. Zoom and pan are `PanelLocalState` values.

Graph size limits (DEF-UI-R1-322):

- `GRAPH_NODES_MAX = 2 048` nodes and `GRAPH_WIRES_MAX = 8 192` wires are drawn. A larger graph shows its first 2 048
  nodes in `GenNodeKey` order and the wires among them, and the notice "Showing 2048 of N nodes; the rest are in the Text
  tab". The notice is always shown when nodes are not drawn; the graph is never truncated silently.
- Culling: a node is built only when its box, expanded by 64 px, intersects the visible canvas rectangle. A wire is drawn
  only when the bounding box of its Bézier, expanded by 64 px, intersects that rectangle. Culling changes no state.

### Editing (ADR-0963)

Every structural edit is one command, owned by SYN and requested in `_interfaces.md` as CR-5:

```text
cmd:generator.graph_edit   payload: { document, generator, version, edits: Vec<GraphEdit> }   (synthesis/commands.md §3)
GraphEdit = AddNode { kind: NewNodeKind, pos: (i32, i32) } | DeleteNode { key: GenNodeKey }
          | Connect { from: GenNodeKey, to: GenPort } | Disconnect { to: GenPort }
          | SetLiteral { key: GenNodeKey, value: GenValue } | MoveNode { key: GenNodeKey, pos: (i32, i32) }
GenPort   = { node: GenNodeKey, arg: SmolStr, index: Option<u32> }
NewNodeKind = Const { value } | Param { ty, default, range } | Call { op }        (synthesis/commands.md §1)
Result    = { version: u32, new_version: bool, allocated: Vec<GenNodeKey> }
```

The panel sends no node key with `AddNode`: SYN allocates the new `GenNodeKey` from the graph record's counter
(`allocated` in the result, CR-5, DEF-SYN-R1-300), which is deterministic for the same record and edit sequence and uses no randomness.

| Gesture | Edit | Notes |
|---|---|---|
| Right-click canvas > Add node > kind | `AddNode { kind: NewNodeKind, pos }` | `kind` is `Const`, `Param` or `Call { op }` from the menu; pos is the click point in canvas units, snapped to 8 px |
| Drag output port to input port | `Connect { from, to: GenPort }` | `from` is the output node's key; `to` is the input argument (`arg`, and `index` for a list item); replaces the existing wire into that input |
| Drag a wire end off a port and release on empty canvas | `Disconnect { to: GenPort }` | |
| Delete / Backspace on selected nodes | `DeleteNode { key }` for each | wires to them are removed by SYN |
| Drag node title | `MoveNode { key, pos }` | one command on release; a drag of 0 px sends nothing |
| Edit literal field | `SetLiteral { key, value }` | commits by the rules of `common.md` §4.3 |

All edits of one gesture are one `cmd:generator.graph_edit`; the result stores the new version through
SYN's version rules (`instances-and-versioning.md`), so an edit that leaves the semantic hash unchanged
does not create a version (the command's own result says so).

The graph gestures are enabled: `cmd:generator.graph_edit` is defined and implemented in `synthesis/commands.md` §3, so the
editor has no read-only fallback for it. The Text tab is read-only in every case (DEF-UI-R1-321): the
panel never writes source text. A text edit is not a feature of this panel; the source is changed only by the graph
gestures above, or by SYN's whole-source command `cmd:generator.replace_source` from another panel. The Text tab shows
`qry:generator.format` and, when the graph has an error, the error line of `qry:generator.check` above the text.

### Data source

- `qry:generator.inspect` for node views (the graph in declaration order, scope nodes with paths).
- `qry:generator.get` for the version, with `GeneratorVersion::params`.
- `qry:generator.format` for the Text tab and to check that the editor and the source agree.
- `qry:generator.check` after each committed edit, for the error count in the footer and the Validate
  button.
- Node layout comes from the generator record in the same query result.

### Selection

- Node selection is `SelectionTarget::GenNode(GenNodeKey)` in `selection.items` (`frontend/interactions/selection-commands.md` §1).
  The footer says "1 selected".
- Ctrl-click and Shift-click follow `common.md` §5 rule 2; Delete acts on the `GenNode` items of `selection.items`.
- Editing a node's literal in the properties panel goes through the same command.

### States

The text table of this panel is the one in `gen-graph-editor.md` section 6 (one panel, one table); rows 1 and 2 there are the native library rows used below.

| State | Text |
|---|---|
| Native library | Header shows the badge (the text table of `gen-graph-editor.md`); the canvas reads the text table of `gen-graph-editor.md` (a native version has an empty source and an empty layout, SYN `libraries-and-mounts.md` §1); the parameters of the descriptor are listed read only from `qry:generator.get`; every gesture of the Editing table is disabled and sends nothing, so `err:generator.native_readonly` never occurs from this panel |
| Loading, error | As `common.md` §2 and §8 (the text table of `gen-graph-editor.md`) |

### Context menu

`common.md` §6 applies: a right-click on a node first makes that node the only selected item (one `selection.set`, mode `Replace`); a
right-click on a node that is already in a multi-node selection keeps the selection. "Edit" below means one `cmd:generator.graph_edit`
whose `edits` list is given, one envelope per entry. Every Edit entry is disabled with the reason "Native library, read only" for a
native library, and with the reason "The generator is not loaded" while the panel is in the Loading or Error state of `common.md` §2.
The pointer position of the click is `pos` in canvas units, snapped to 8 px.

| Target | Entry | Command or local action | Enabled when | Disabled reason |
|---|---|---|---|---|
| Canvas | Add Node > Const, Param, Call (one entry per `NewNodeKind`, `Call` per op) | Edit: `AddNode { kind, pos }` | the generator is editable | as above |
| Canvas | Reset View | `LocalAction::ResetPanel` | always | none |
| Node | Delete Node (destructive) | Edit: `DeleteNode { key }` | the generator is editable | as above |
| Node | Disconnect Inputs | Edit: `Disconnect { to }` for each connected input port of the node | the node has a connected input | "No connected inputs" |
| Node | Copy Node Name | `LocalAction::CopyText(name)` | the name is not empty | none |
| Input port | Disconnect | Edit: `Disconnect { to: GenPort }` | the port is connected | "Port is not connected" |
| Output port | Disconnect All | Edit: `Disconnect { to }` for each wire leaving the port | at least one wire leaves it | "No wires on this port" |
| Input or output port | Copy Port Type | `LocalAction::CopyText(type text)` | always | none |
| Wire | Delete Wire (destructive) | Edit: `Disconnect { to }` of the wire's input | the generator is editable | as above |
| Selection of 2 or more nodes | Delete N Nodes (destructive) | Edit: one `DeleteNode { key }` per selected node | the generator is editable | as above |
| Selection of 2 or more nodes | Disconnect Inputs | Edit: `Disconnect { to }` for each connected input of every selected node | any selected node has a connected input | "No connected inputs" |
| Selection of 2 or more nodes | Copy Node Names | `LocalAction::CopyText(names joined by newline, in GenNodeKey order)` | always | none |

Destructive entries open the confirmation of `common.md` §6 naming the count. An Edit that changes nothing sends no envelope (REQ-UI-337).

### Keyboard

| Key | Behaviour |
|---|---|
| Arrow keys | Move focus to the neighbour of the focused node in the arrow's direction (DEF-UI-R1-322 rule below) |
| Tab / Shift+Tab | Next or previous port of the focused node (exception below) |
| Enter on a port | Start a connection; Enter again on another port completes it; Escape cancels |
| Escape | Cancels the connection in progress; otherwise leaves the port mode and returns Tab to the common meaning of `common.md` §7 |
| Delete, Backspace | Delete selected nodes (one `DeleteNode` per node in one transaction) |
| F | Fit view |
| Space + arrows | Pan by 16 px per press (Space held); a Space press alone toggles nothing in this panel |

Directional neighbour rule: from the focused node's centre `c`, a candidate is a node whose centre `p` satisfies
`angle(p − c, direction) ≤ 45°` (a 90° cone). The nearest candidate by Euclidean distance `|p − c|` wins; an exact
tie goes to the lower `GenNodeKey`. If no node lies in the cone, the focus does not move.

Exception to `common.md` §7 (stated here and applied only in the canvas): while the focus is on the canvas, Tab and
Shift+Tab move between the ports of the focused node, and Enter on a port starts a connection. Escape ends the port
mode, after which Tab has its common meaning. The exception does not apply to the Text tab or to any control outside the
canvas. Conflict tests: TEST-UI-455 sends Tab in the canvas and in the Text tab and asserts the two results.

### Accessibility

The canvas is a `group` with an accessible name "Generator graph, N nodes, M wires". Each node is a button
named by kind and name with its port list in the description. Connection by keyboard is the Enter sequence
above; the state change is announced ("Connected f64 output to input").

### Native and browser

Identical. Wheel zoom on the browser respects `ctrlKey` for pinch and is not intercepted by the browser's
page zoom (the browser's zoom shortcut Ctrl+0 is reserved, ADR-0903; the alternative chord Alt+0 zooms the
canvas in the browser profile).

### REQ-UI-335 — Node layout and wires
- **Statement:** Nodes are drawn at the stored layout positions with the box rules above, and each wire is drawn as the cubic Bézier of this file.
- **Priority:** must

#### AC-UI-335.1 — Node width rule
- **Criterion:** For titles of 40, 100 and 200 px text width, node widths are 128, 128 and 224 px at scale 1.0 (title + 24 = 224).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.generator_graph"), title_text_widths_px([40, 100, 200]), scale_factor(1.0)].
golden := stored_golden_image(criterion("AC-UI-335.1")).
tolerance := exact.
expect := [node_width_px(40) == 128, node_width_px(100) == 128, node_width_px(200) == 224].
```

#### AC-UI-335.2 — Wire tangent
- **Criterion:** For output and input markers 300 px apart horizontally, the Bézier control offsets are 150 px; for 40 px apart the offset is 48 px.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.wire_tangent_offset(300) == 150 and ui.wire_tangent_offset(40) == 48).
evidence := concrete.
```

#### AC-UI-335.3 — Port hit area
- **Criterion:** A port marker of 8 × 8 px centred at (100, 100) is hit by a pointer at (89, 100) and not at (88, 100) (the 22 × 22 px rectangle of `common.md` §9.1).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.marker_hit(ui.marker(100, 100, 8), 89, 100) and (\+ ui.marker_hit(ui.marker(100, 100, 8), 88, 100))).
evidence := concrete.
```

### REQ-UI-336 — Pan and zoom bounds
- **Statement:** Zoom is clamped to [25 %, 400 %] and steps through the listed values with the wheel.
- **Priority:** must

#### AC-UI-336.1 — Clamp
- **Criterion:** Repeated wheel input yields zoom values only from the step list and never below 25 % or above 400 %, over 500 wheel events.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, ui.wheel_event_sequence, holds(array.all(ui.zoom_trace(W), Z => ui.in_zoom_steps(Z) and Z >= 25 and Z =< 400))).
evidence := sampled(gen.WheelEventSequence(500), 1).
```

#### AC-UI-336.2 — Empty graph fit and directional focus
- **Criterion:** On an empty graph F leaves the zoom and pan unchanged and sends nothing. With nodes A at (0, 0), B at (100, 10) and C at (0, 200), Right from A focuses B (B's angle is 5.7°, inside the cone; C is outside), and Down from A focuses C.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.view_after_fit(ui.empty_graph(), ui.view_state()) == ui.view_state() and ui.fit_envelope_count(ui.empty_graph()) == 0 and ui.neighbour_focus(ui.nodes_abc(), "A", Right()) == "B" and ui.neighbour_focus(ui.nodes_abc(), "A", Down()) == "C").
evidence := concrete.
```

#### AC-UI-336.3 — Size limit notice and culling
- **Criterion:** A graph of 2 049 nodes draws 2 048 nodes and shows the notice "Showing 2048 of 2049 nodes; the rest are in the Text tab"; a node whose box lies 65 px outside the visible rectangle is not built.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.generator_graph"), graph_fixture(nodes(2049)), node_box_outside_visible_rectangle_px(65)].
do := [open_graph()].
expect := [drawn_node_count == 2048, notice == "Showing 2048 of 2049 nodes; the rest are in the Text tab", built("node_box_outside_visible_rectangle_px(65)") == false].
```

### REQ-UI-337 — Each gesture sends one graph edit
- **Statement:** Every gesture of the Editing table and every Edit entry of the Context menu table sends exactly one `cmd:generator.graph_edit` envelope, and a gesture that changes nothing sends none.
- **Priority:** must

#### AC-UI-337.2 — Native library is read only
- **Criterion:** With a native library open (origin Native), each of the six gestures of the Editing table sends zero envelopes, the badge "Native" is shown, and the canvas text is "Native library, read only. It has no graph."
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [library(origin("Native")), editing_table_gestures(6)].
do := [perform_each_gesture()].
expect := [envelopes_sent == 0, badge_shown == "Native", canvas_text == "Native library, read only. It has no graph."].
```

#### AC-UI-337.1 — Envelope per gesture
- **Criterion:** Each gesture of the table sends one envelope; a zero-distance node drag and an invalid connection each send zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [editable_graph(), editing_table_gestures(6)].
do := [perform_each_gesture(), zero_distance_node_drag(), invalid_connection()].
expect := [envelope_counts_per_gesture == [1, 1, 1, 1, 1, 1], zero_distance_drag_envelopes == 0, invalid_connection_envelopes == 0].
```

#### AC-UI-337.3 — Entries, rules and envelopes
- **Criterion:** For a graph of 3 nodes and 2 wires, each of the 12 rows of the table is opened and its entry is built with the stated command or local action, and each entry whose command is `cmd:generator.graph_edit` resolves in the registry (the check of REQ-UI-306); activating an Edit entry sends one envelope with the stated `GraphEdit` variants, and activating a `LocalAction` entry sends zero envelopes. For a native library every Edit entry is disabled with the reason "Native library, read only" and sends zero envelopes. Zero deviations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [graph(nodes(3), wires(2)), context_menu_table_rows(12), library(origin("Native"))].
do := [open_each_row(), activate_each_entry()].
expect := [entries_built == 12, edit_entries_resolve_in_registry == true, edit_entry_envelopes_have_stated_variants == true, local_action_envelopes == 0, native_edit_entries_disabled_reason == "Native library, read only", native_edit_envelopes == 0, deviations == 0].
```

### REQ-UI-338 — Text and graph agree
- **Statement:** After every committed edit the Text tab shows `qry:generator.format` of the current graph, and the editor and the text are identical.
- **Priority:** must

#### AC-UI-338.1 — Text equality
- **Criterion:** After 100 scripted edits, the text of the Text tab equals `qry:generator.format` of the stored graph, byte for byte, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [graph(), scripted_edits(100)].
do := [apply_each_edit()].
expect := [text_tab == qry:generator.format(stored_graph), text_differences == 0].
```

#### AC-UI-338.2 — Text tab is read-only
- **Criterion:** Typing into the Text tab and pressing Enter sends zero envelopes and leaves the stored version unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [text_tab_open(), stored_version(V)].
do := [type_text("text"), key("Enter")].
expect := [envelopes_sent == 0, stored_version == V].
```

### REQ-UI-339 — Graph gestures are enabled
- **Statement:** Every edit gesture of the Editing table is enabled, because `cmd:generator.graph_edit` is defined by SYN
  (`synthesis/commands.md` §3). A gesture that the graph does not allow is refused by the command, not disabled by the panel.
- **Priority:** must

#### AC-UI-339.1 — Gestures send the graph-edit command
- **Criterion:** In the registry `cmd:generator.graph_edit` resolves, and each gesture of the table sends exactly one envelope naming `cmd:generator.graph_edit` with the `GraphEdit` variant of the table; zero envelopes name any other command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [registry(), editing_table_gestures(6)].
do := [perform_each_gesture()].
expect := [resolves(cmd:generator.graph_edit) == true, envelope_counts_per_gesture == [1, 1, 1, 1, 1, 1], envelope_command_names == "generator.graph_edit", other_command_envelopes == 0].
```

### TEST-UI-335 — Node and wire geometry
- **Verifies:** AC-UI-335.1, AC-UI-335.2, AC-UI-335.3
- **Method:** golden-image, unit

### TEST-UI-336 — Zoom clamp, fit, focus and limits
- **Verifies:** AC-UI-336.1, AC-UI-336.2, AC-UI-336.3
- **Method:** property, unit, ui-interaction

### TEST-UI-337 — Gesture envelopes
- **Verifies:** AC-UI-337.1, AC-UI-337.2, AC-UI-337.3
- **Method:** ui-interaction

### TEST-UI-338 — Text equality and read-only tab
- **Verifies:** AC-UI-338.1, AC-UI-338.2
- **Method:** integration, ui-interaction

### TEST-UI-339 — Graph gestures send the graph-edit command
- **Verifies:** AC-UI-339.1
- **Method:** ui-interaction

## 6. Data types

### type:GraphNodeView

- **Owner:** UI

The view model of one generator node, built from the rows of SYN's `type:NodeView` (`synthesis/commands.md` §1, the
inspect row of `qry:generator.inspect`). `type:NodeView` is SYN's keeper (rulings-r1 R8); this panel defines only
`GraphNodeView` and never a second `NodeView` (DEF-UI-R2-164). The node's position `pos` is the SYN presentation record, read through the generator record; the panel
never stores it.

```rust
pub struct GraphNodeView {
    pub key: GenNodeKey,              // SYN
    pub kind_label: SmolStr,
    pub name: SmolStr,
    pub pos: (i32, i32),              // layout, canvas units
    pub inputs: Vec<PortView>,
    pub outputs: Vec<PortView>,
    pub error: Option<ErrorCode>,     // from qry:generator.check
    pub selected: bool,               // membership of SelectionTarget::GenNode(key) in selection.items
}
```

### type:PortView

- **Owner:** UI

```rust
pub struct PortView { pub name: SmolStr, pub ty: SmolStr, pub connected: bool }
```
