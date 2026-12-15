# Geometry modifiers

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_modifiers` (right-dock panel). Requirements REQ-UI-1405. Domain specification: `geometry/model-import.md` section 3. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_modifiers` | Modifiers | right | yes | yes | `panels/gen-modifiers.md` |

## 1. Purpose

Shows and edits the modifier stack of the selected node: add, reorder, enable, set opacity, edit parameters, remove. The base geometry is never changed; the evaluated statistics are shown.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Modifiers: body ------------------------------------------- [x] --+ 24
| [+ Add v]                                       evaluated 4 812 tri | 24
+---------------------------------------------------------------------+
| (x) Mirror      axis X  merge 0.001            opacity 1.0   [v][^] | 28
| (x) Subdivide   levels 2                       opacity 1.0   [v][^] | 28
| ( ) Displace    scale 0.4 amp 0.05 oct 2       opacity 0.6   [v][^] | 28
+---------------------------------------------------------------------+
| error: Subdivide levels 4 exceeded 2 097 152 triangles (modifier 2)  | 20
+---------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Toolbar | 24 | `control_fill` |
| Modifier row | 28 high (a stack row is two lines at compact width: 28 + 20), checkbox 16, drag handle 16 at hit 22 | `raised` fill, selected row `selection_bg` |
| Error line | 20 | `error` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 40, 521, 300, 535 | Default preset rectangle of `ui:ws.three_d` (workspace file section 2) |
| 1366 x 768 | 40, 521, 300, 223 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | rail 40, 56, 24, 560 (overlay when opened) | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:model.modifier_list` for the selected node, `qry:model.evaluated` (statistics and the failed modifier id).

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Add | `cmd:model.modifier_add` | a node with geometry is selected and the stack has fewer than 32 modifiers | Modifier appended (or inserted after the selected row) with defaults; evaluated statistics refresh |
| Enable checkbox, opacity field, parameter fields | `cmd:model.modifier_update` | modifier exists | Committed on release or Enter |
| Reorder (drag handle, Alt+Up, Alt+Down) | `cmd:model.modifier_reorder` | modifier exists | One entry per move |
| Remove | `cmd:model.modifier_remove` | modifier exists | Confirmation not required (undoable) |

## 5. Selection

Follows the selected node (`SelectionTarget::Node`); a selected modifier row is panel-local.

## 6. States

**Text table: ui:panel.gen_modifiers.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document` | `"Open a document to edit its modifiers."` | `-` | `REQ-UI-1405` |
| 2 | `no_node_selected` | `"Select an object to edit its modifiers."` | `-` | `REQ-UI-1405` |
| 3 | `node_without_geometry` | `"This object has no geometry."` | `-` | `REQ-UI-1405` |
| 4 | `stack_empty` | `"No modifiers. Use Add."` | `-` | `REQ-UI-1405` |
| 5 | `loading(Request)` | `"Loading"` | `-` | `REQ-UI-1405` |
| 6 | `error(Code, Message)` | `"{code} - {message}"` | `-` | `REQ-UI-1405` |
| 7 | `stack_failed(Modifier, Reason)` | `"error: {kind} {reason} (modifier {index})"` | `-` | `REQ-UI-1405` |
| 8 | `stack_full(Count)` | `"The stack has 32 modifiers, the maximum."` | `-` | `REQ-UI-1405` |
| 9 | `no_modifier_selected` | `"Add a modifier first."` | `-` | `REQ-UI-1405` |
| 10 | `true` | `"evaluated {triangles} tri"` | `-` | `REQ-UI-1405` |

Six states: ready (row 10), empty (rows 1 to 4), loading (row 5, shown after 150 ms), error (row 6, with Retry), disabled (rows 8 to 9), and the panel-specific states (row 7).

| State | Text and placement |
|---|---|
| No node selected | row 2 of the text table |
| Node without geometry | row 3 of the text table |
| Stack failed | Error line names the modifier and reason (row 7 of the text table, `err:model.modifier_failed`); the evaluated count shows the last good value dimmed |
| Empty stack | row 4 of the text table |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (row 6 of the text table, 20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Opacity 0 and the disabled checkbox are equivalent for the evaluated result (`REQ-GEO-1404`); both are shown so the artist can compare.
- Parameter drags show the value only and commit on release (`common.md` section 4.3).

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Duplicate modifier | `cmd:model.modifier_add` with the same kind | row |
| Move to top, to bottom | `cmd:model.modifier_reorder` | row |
| Remove | `cmd:model.modifier_remove` | row |

## 9. Keyboard and focus

Keymap context: `Panel:gen_modifiers` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Alt+Up, Alt+Down | Move the focused modifier |
| Space | Toggle enabled |
| F2 | No rename (modifiers are unnamed) |

Focus order: toolbar, then rows top to bottom (checkbox, first parameter field, further fields, handle).

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Stack list | role `listbox`, name "Modifier stack" | Announces order changes "moved to position <n> of <m>" |
| Row | role `option`, name "<kind>, <summary>, <enabled or disabled>, opacity <v>" | Announces failures |
| Add menu | role `menu` | None |

## 11. Native and browser

Identical.

### REQ-UI-1405 — Modifier edits use modifier commands

- **Statement:** Every stack edit is `cmd:model.modifier_add`, `cmd:model.modifier_update`, `cmd:model.modifier_remove` or `cmd:model.modifier_reorder`; the base geometry is unchanged by all of them.
- **Priority:** must

#### AC-UI-1405.1 — Commands used

- **Criterion:** Adding 2 modifiers, toggling 1, reordering 1 and removing 1 sends 5 envelopes of the 4 named commands, and the `Geometry` component bytes are equal before and after.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("node-with-mesh")].
do := [add(2), toggle(1), reorder(1), remove(1)].
expect := [envelope_count == 5, envelope_names_in(["model.modifier_add", "model.modifier_update", "model.modifier_remove", "model.modifier_reorder"]) == true, geometry_bytes_equal == true].
```

### TEST-UI-1405 — Geometry modifiers
- **Verifies:** AC-UI-1405.1
- **Method:** ui-interaction

