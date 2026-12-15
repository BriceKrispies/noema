# Shader node editor

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_shader_editor` (editor panel). Requirements REQ-UI-1402. Domain specification: `synthesis/procedural/custom-nodes.md` sections 2 to 5. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_shader_editor` | Shader node editor | bottom | yes | yes | `panels/gen-shader-editor.md` |

## 1. Purpose

Edits one shader node definition in the shader expression language (SEL): ports, uniforms, body text, a live preview from the canonical CPU path and, when available, the GPU preview path with its approximation badge. It refuses raw WGSL.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Shader node editor: ripple (v3) --------------------------------- [x] --+ 24
| [Save] [Revert] [Version v3 v] [Test input v]      GPU preview: approx    | 28
+----------------------------+---------------------+-----------------------+
| Ports                      | Body (SEL)          | Preview 192 x 192     |
|  in  src   Raster          | let d = len(px-c);  | [CPU] [GPU]           |
|  in  time  Real            | out = mix(a,b,s);   |  image                |
|  uni speed Real 1.0        |                     |  fuel 2 + 96          |
|  out out   Raster          | 3 errors            |                       |
+----------------------------+---------------------+-----------------------+
| line 2: err:generator.shader_invalid (undefined name d2)                  | 20
+---------------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Header and toolbar | 24 + 28 | `panel`, buttons `control_fill` |
| Ports column | 200 wide, rows `ROW_H` | `panel` |
| Body editor | flexible, `code` typography, line height `row_height_pt` | `sunken` fill, error underline `error` |
| Preview | 192 x 192 image, mode buttons above | checker tokens |
| Status line | 20 | `error` for errors else `text_secondary` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 345, 756, 1230, 300 | Default preset rectangle of `ui:ws.procedural_synthesis` (workspace file section 2) |
| 1366 x 768 | 345, 444, 676, 300 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 245, 496, 550, 120 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:generator.node_def_list`, `qry:generator.check` with the shader body for diagnostics (`err:generator.shader_invalid` with `reason` and `line`), `qry:generator.probe` of a test instance for the CPU preview.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Save | `cmd:generator.node_def_update` (existing definition) or `cmd:generator.node_def_create` (new) | body parses and the check shows no error | A new version is appended; the status line shows `v4` |
| Revert | `local:revert_text` | text differs from the stored version | Text restored from `qry:generator.node_def_list` |
| Port and uniform rows (add, remove, rename, type) | `local:draft_ports`, committed by Save | always | Draft only; a type change shows the affected use sites from the check |
| Version selector | `qry:generator.node_def_list` | definition has versions | Shows an old version read-only; "Make latest" is Save |
| Test input selector | `local:test_input` | always | Chooses a generator instance output or a built-in test pattern as the `src` input |
| Preview mode CPU, GPU | `local:preview_mode` | GPU available for this shader (exact subset or approximate subset allowed) | GPU shows the "approximate" badge when libm built-ins are used; never feeds any stored value |
| Delete definition | `cmd:generator.node_def_delete` | definition exists | Refused with `err:generator.node_def_in_use` listing users |

## 5. Selection

The edited definition is panel-local; selecting a custom node in the graph editor and pressing Enter opens it here.

## 6. States

**Text table: ui:panel.gen_shader_editor.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document` | `"Open a document to edit a shader node."` | `-` | `REQ-UI-1402` |
| 2 | `no_definition_open` | `"No shader node is open. Make one with Make node or New shader node."` | `-` | `REQ-UI-1402` |
| 3 | `loading(Request)` | `"Loading"` | `-` | `REQ-UI-1402` |
| 4 | `error(Code, Message)` | `"{code} - {message}"` | `-` | `REQ-UI-1402` |
| 5 | `save_blocked(Errors)` | `"Fix the {count} {count, plural, one {error} other {errors}} in the body before saving."` | `count (en-1)` | `REQ-UI-1402` |
| 6 | `revert_unchanged` | `"No changes to revert."` | `-` | `REQ-UI-1402` |
| 7 | `no_earlier_versions` | `"This definition has no earlier versions."` | `-` | `REQ-UI-1402` |
| 8 | `gpu_unavailable(Reason)` | `"GPU preview is unavailable: {reason}"` | `-` | `REQ-UI-1402` |
| 9 | `no_definition_to_delete` | `"Open a shader node first."` | `-` | `REQ-UI-1402` |
| 10 | `raw_shader_pasted` | `"Raw WGSL or GLSL is not accepted. Write the body in the expression language."` | `-` | `REQ-UI-1402` |
| 11 | `body_over_limit(Bytes)` | `"Body is 16 KiB at most ({bytes} bytes)"` | `-` | `REQ-UI-1402` |
| 12 | `node_def_in_use(Count)` | `"Cannot delete: used by {count} {count, plural, one {user} other {users}}."` | `count (en-1)` | `REQ-UI-1402` |
| 13 | `gpu_approximate` | `"Preview is approximate and is never saved"` | `-` | `REQ-UI-1402` |
| 14 | `true` | `"{count} {count, plural, one {error} other {errors}}"` | `count (en-1)` | `REQ-UI-1402` |

Six states: ready (row 14), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 9), and the panel-specific states (rows 10 to 13).

| State | Text and placement |
|---|---|
| No definition open | row 2 of the text table |
| Raw shader pasted | Status line: row 10 of the text table (`err:generator.shader_raw_refused`) |
| Body over limit | row 11 of the text table, with the byte count in `warning` |
| GPU unavailable | GPU button disabled with the reason from the capability report (row 8 of the text table; `qry:render.pass_timings` is not used) |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (row 4 of the text table, 20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Diagnostics refresh 300 ms after the last keystroke by `qry:generator.check`; the editor never sends a command per keystroke.
- Ctrl+S saves. Ctrl+Enter refreshes the preview from the CPU path.
- The preview shows fuel from the probe and the unrolled expression count.
- Autocomplete lists the SEL built-ins of `custom-nodes.md` section 3 and the declared ports.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Insert built-in | `local:insert_text` | editor focused |
| Go to error | `local:goto_line` | status line error |
| Copy body | `local:copy` | always |

## 9. Keyboard and focus

Keymap context: `Panel:gen_shader_editor` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Ctrl+S | Save |
| Ctrl+Enter | Refresh preview |
| Ctrl+Z, Ctrl+Y | Text undo and redo within the editor (not document history until Save) |
| F8 | Next error |

Focus order: toolbar, ports column, body editor, preview mode buttons, status line.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Body editor | role `textbox` multiline, name "Shader body" | Announces the first error line on check |
| Port row | role `group`, name "<direction> <name> <type>" | Announces add and remove |
| Preview | role `img`, name "Shader preview from CPU path" or "from GPU path, approximate" | None |
| Approximation badge | role `status`, text "Preview is approximate and is never saved" | Announced when the mode changes to GPU |

## 11. Native and browser

Native only for the GPU preview of approximate shaders on adapters that pass the corpus; the browser profile offers the GPU preview where WebGPU passes the same corpus (`custom-nodes.md` section 4); otherwise CPU only.

### REQ-UI-1402 — Shader editing commits through node definition commands only

- **Statement:** Saving, creating and deleting shader definitions send `cmd:generator.node_def_update`, `cmd:generator.node_def_create` or `cmd:generator.node_def_delete`; typing, previewing and mode changes send none; raw shader text produces `err:generator.shader_raw_refused` and no stored change.
- **Priority:** must

#### AC-UI-1402.1 — Raw WGSL refused

- **Criterion:** Pasting a WGSL `@fragment` body and pressing Save sends 1 `cmd:node_def_create` envelope whose refusal is `err:generator.shader_raw_refused`, and the library is unchanged; typing 200 characters sends 0 envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("shader-editor-empty")].
do := [type_text(200), paste_raw_wgsl(), press_save()].
expect := [envelopes_during_typing == 0, last_error == "generator.shader_raw_refused", library_unchanged == true].
```

### TEST-UI-1402 — Shader node editor
- **Verifies:** AC-UI-1402.1
- **Method:** ui-interaction

