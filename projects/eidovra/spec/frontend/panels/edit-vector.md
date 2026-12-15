# Vector and text layer panel

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2108. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/fx-vector.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Vector and text (`ui:panel.vector_inspector`)

Edits the shapes, paths and text of the active vector or text layer. Shapes keep exact geometry and are rasterised on the pixel grid by the integer rules of `fx-vector.md`; the panel shows the geometry and style values and sends one command per edit. The vector tools draw on the canvas and create shapes on release.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.vector_inspector` | Vector and text | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Vector and text ---------------------------------------------------------+ 24
| Shapes                                         [+ v] [to path] [del]       | 24
| [eye][lock] Rectangle 1                                                    | 20
| [eye][lock] Path 2                                                         | 20
+----------------------------------------------------------------------------+
| Geometry  X [ 4 ] Y [ 4 ] W [ 24 ] H [ 16 ]  Corner [ 2 ]                  | 24
| Fill      [#C2A27A] index 5 v  [x] On      Rule: Non-zero v                | 24
| Stroke    [#3B2A1E] index 2 v  Width [ 1 ]  Join: Miter v  Cap: Butt v     | 24
| Edges     Pixel-aligned v                                                  | 24
+----------------------------------------------------------------------------+
| Text      [ multiline field ........................................ ]    | 64
| Font      Bundled sans v   Size [ 12 ]   Anchor: Top left v                | 24
+----------------------------------------------------------------------------+
```

List rows are `ROW_H` 20 px; property rows `PROP_ROW_H` 24 px; the text field is 64 px high. Icons: `ui:icon.close`, `ui:icon.drag_grip`, and the requested icons 'eye' and 'lock' (request row 16). The Geometry row shows the fields of the focused shape kind (rectangle, ellipse, polygon, line, path); for a path it shows the anchor list instead (index, x, y, handle in, handle out).

**Text table: ui:panel.vector_inspector.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Doc)` | `"Open a sprite to edit its vector and text layers."` | `-` | `REQ-UI-2108` |
| 2 | `no_layer(Sel)` | `"Select a vector or text layer."` | `-` | `REQ-UI-2108` |
| 3 | `no_shapes(Doc)` | `"No shapes. Use a vector tool or + ."` | `-` | `REQ-UI-2108` |
| 4 | `loading(Shapes)` | `"Loading"` | `-` | `REQ-UI-2108` |
| 5 | `error(Shapes, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2108` |
| 6 | `not_vector_layer(Layer)` | `"Select a vector layer to add shapes."` | `-` | `REQ-UI-2108` |
| 7 | `not_text_layer(Layer)` | `"Select a text layer to edit its text."` | `-` | `REQ-UI-2108` |
| 8 | `no_shape_focused(Shape)` | `"Focus a shape first."` | `-` | `REQ-UI-2108` |
| 9 | `shape_locked(Shape)` | `"Shape is locked"` | `-` | `REQ-UI-2108` |
| 10 | `not_path(Shape)` | `"Only paths have anchors to edit."` | `-` | `REQ-UI-2108` |
| 11 | `not_parametric(Shape)` | `"Only parametric shapes can be converted to a path."` | `-` | `REQ-UI-2108` |
| 12 | `fewer_than_two_shapes(Doc)` | `"Add a second shape to reorder shapes."` | `-` | `REQ-UI-2108` |
| 13 | `true` | `"{count} {count, plural, one {shape} other {shapes}}"` | `count (en-1)` | `REQ-UI-2108` |

Six states: ready (row 13), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (rows 6 to 12), and the panel-specific states (no rows: the file shows no panel-specific message).

### Data source

- `qry:vector.get` for the shapes, paths, styles and the text document of the active layer.
- `qry:vector.hit_test` for the anchor and handle under the pointer while editing a path on the canvas.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + menu (Rectangle, Ellipse, Polygon, Line, Path) | `cmd:vector.shape_add` `{ geom, fill, stroke, fill_rule, edge }` with the default geometry at the viewport centre | A vector layer is active |
| Eye and lock toggles | `cmd:vector.shape_set` `{ visible }` or `{ locked }` | A shape is listed |
| Rename (F2) | `cmd:vector.shape_set` `{ name }` | A shape is focused |
| Geometry fields | `cmd:vector.shape_set` `{ geom }` on release or Enter | The shape is not locked |
| Fill and stroke fields, rule, join, cap, edge | `cmd:vector.shape_set` with the field | The shape is not locked |
| Grip drag in the list | `cmd:vector.shape_reorder` `{ shape, to_index }` on release | Two or more shapes |
| To path | `cmd:vector.shape_to_path` `{ shape }` | The focused shape is parametric |
| Delete | `cmd:vector.shape_remove` `{ shape }` | A shape is focused |
| Anchor list edits and canvas anchor and handle drags | `cmd:vector.path_edit` `{ shape, op }` on release | The focused shape is a path |
| Text, font, size, anchor, box width, colour | `cmd:vector.text_set` with the field | A text layer is active |
| Vector tools (canvas) | `cmd:vector.shape_add` on pointer release; a click-drag preview is session state | A vector layer is active |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active layer through `qry:selection.get`; the focused shape is panel-local state.

### States

| State | Text |
|---|---|
| No layer | row 2 of the text table |
| No shapes | row 3 of the text table |
| Shape locked | Geometry and style fields disabled with the reason row 9 of the text table |
| Not a path | Anchor list hidden; the refusal of `err:vector.not_a_path` shown if a path edit is attempted |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Rename | `cmd:vector.shape_set` | Always |
| Duplicate | `cmd:vector.shape_add` with the geometry of the shape, at the next index | Always |
| Bring forward / Send backward | `cmd:vector.shape_reorder` | Not at the end of the order |
| Convert to path | `cmd:vector.shape_to_path` | The shape is parametric |
| Delete | `cmd:vector.shape_remove` | Always |

### Keyboard

Keymap context: `Panel:vector_inspector` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between shapes |
| Space | Toggle visibility of the focused shape |
| Alt+Up, Alt+Down | Reorder the focused shape |
| Delete | Remove the focused shape |
| F2 | Rename |
| Escape | Cancel an edit or a drag and send nothing |

### Accessibility

The shape list is a `list` named "Shapes" and each row announces its kind and name; the text field is a multiline `textbox`; canvas anchors have keyboard access through the anchor list. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2108 — Shape edits are single commands
- **Statement:** Each field edit, reorder, conversion and removal sends one command of the controls table with the shown values; a tool gesture sends one `cmd:vector.shape_add` on release and none on Escape.
- **Priority:** must

#### AC-UI-2108.1 — Tool and fields
- **Criterion:** Dragging the Rectangle tool from (4, 4) to (28, 20) sends one `cmd:vector.shape_add` with a rectangle of 24 by 16 at (4, 4) on release and none while dragging; setting Corner to 2 sends one `cmd:vector.shape_set`; Escape during a drag sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("vector-layer"), tool("vector_rect"), panel("ui:panel.vector_inspector")].
do := [drag_canvas((4, 4), (28, 20)), type_in("Corner", "2"), begin_drag_canvas((4, 4)), press("Escape")].
expect := [commands_sent == ["cmd:vector.shape_add", "cmd:vector.shape_set"], rect_w == 24, rect_h == 16, envelopes_during_drag == 0].
```


## Tool rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:tool.vector_rect` | Rectangle shape | `cmd:tool.select { tool: vector_rect }` | `U` | `sprite_active` | `ui:predicate.tool_active` | Drag creates a rectangle shape on release; Shift keeps a square. |
| `ui:tool.vector_ellipse` | Ellipse shape | `cmd:tool.select { tool: vector_ellipse }` | — | `sprite_active` | `ui:predicate.tool_active` | Drag creates an ellipse shape on release. |
| `ui:tool.vector_polygon` | Polygon shape | `cmd:tool.select { tool: vector_polygon }` | — | `sprite_active` | `ui:predicate.tool_active` | Drag sets the radius, the panel sets the number of sides. |
| `ui:tool.vector_line` | Line shape | `cmd:tool.select { tool: vector_line }` | — | `sprite_active` | `ui:predicate.tool_active` | Drag creates a line shape on release. |
| `ui:tool.vector_pen` | Pen (path) | `cmd:tool.select { tool: vector_pen }` | — | `sprite_active` | `ui:predicate.tool_active` | Click adds anchors, drag sets handles, Enter or double click ends the path. |

The tools are requested for `application-shell/menus-tools-window-settings-help.md`; the strip order of the 23 pixel tools is unchanged (CL-W-23): vector tools appear in the tool-options bar of the vector layer and in the Tools menu only.

## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.new_vector` | New vector layer | `cmd:vector.layer_create` | — | `sprite_active` | — | Adds an empty vector layer above the active layer. |
| `ui:menu.layer.new_text` | New text layer | `cmd:vector.text_create` | — | `sprite_active` | — | Adds a text layer above the active layer and opens its text field. |

## Tests

### TEST-UI-2108 — Shape edits are single commands
- **Verifies:** AC-UI-2108.1
- **Method:** ui-interaction

