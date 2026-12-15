# Procedural graph inspector and debugger

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_graph_inspector` (right-dock tabbed panel). Requirements REQ-UI-1401. Domain specification: `synthesis/procedural/model.md` sections 3 to 8, `commands.md`. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_graph_inspector` | Graph inspector | right | yes | yes | `panels/gen-graph-inspector.md` |

## 1. Purpose

Shows and edits the selected node, the exposed parameters of the generator, its outputs and loop, the evaluation environment, and the intermediate results (probes) of the graph. It is the debugger: any node value can be inspected as an image with statistics, fuel and cache status without changing the evaluation.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Graph inspector --------------------------------------------- [x] --+ 24
| [Node] [Parameters] [Output] [Environment] [Probes]                  | 24
+----------------------------------------------------------------------+
| Node: ramp  (field_to_ramp)                                          |
|  ramp      [ forest v ]        bands [ 4 ]   dither [ bayer4 v ]     |
|  Result  64 x 64 · fuel 412 · cache hit                              |
|  +------------------+   min 0.00 max 1.00 mean 0.47                  |
|  |  image 192 x 192 |   distinct colours 4                           |
|  +------------------+   [Zoom 1:1] [Pixel grid] [Copy hash]          |
+----------------------------------------------------------------------+
| Evaluated frame 7 of 24 · job Done                                   | 20
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Header and tab strip | `panel_title_h` 24 + `tab_strip_h` 24 | `panel`, active tab accent bar on its top (`chrome.md` section 5) |
| Property rows | `PROP_ROW_H` 24, label `LABEL_W` 120, field `FIELD_H` 24 | `text_secondary` labels, `control_fill` fields |
| Image view | square, width of panel minus 2 x `panel_padding`, at most 320; integer zoom 1..16 and fit; pixel grid at zoom 8 and above | `viewport_checker_a`, `viewport_checker_b` behind transparency; grid `divider` |
| Stats block | 4 rows of `ROW_H` 20 | `numeric_small` typography |
| Status line | 20 | `text_secondary` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 581, 340, 475 | Default preset rectangle of `ui:ws.procedural_synthesis` (workspace file section 2) |
| 1366 x 768 | 1026, 581, 340, 163 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | rail 1000, 56, 24, 560 (overlay when opened) | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:generator.inspect` (node view), `qry:generator.get` (parameters and outputs, `ParamUi`), `qry:generator.environment`, `qry:generator.probe`, `qry:generator.status`, `qry:generator.loop_status`, `qry:generator.check`.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Node tab: argument fields | `cmd:generator.graph_edit` `SetLiteral` on commit | selected node is a call with a literal input | Value committed on Enter or blur; sliders commit on release |
| Parameters tab: widget per `ParamWidget` | `cmd:generator.instance_set_params` on commit | an instance is selected | Parameter value changed; auto-evaluate rules of `workspaces/procedural-synthesis.md` section 7 |
| Parameters tab: label, group, widget, order fields (edit mode) | `cmd:generator.param_set_ui` | Edit layout toggle on (`local:param_edit_mode`) | Presentation changes; no evaluation |
| Seed field and dice | `cmd:generator.instance_set_seed` | instance selected | Seed changed; dice draws at the boundary (workspace section 8.1) |
| Output tab: loop frames and fps | `cmd:generator.output_set_loop` | output selected | Loop declared; refusal shows `err:generator.loop_unsafe` with the node path as links |
| Environment tab | `qry:generator.environment` | instance selected | Read-only table of the <!--n:fields:EvalEnvironment-->seven `EvalEnvironment` fields and `env_hash`; Copy hash is `local:copy` |
| Probes tab: probe list, Pin | `qry:generator.probe`; Pin is `local:pin_probe` (session only; pinned probes are not stored) | instance exists | Selected node value shown; stale marker while a job runs |
| Frame scrubber (loops and animation) | `qry:generator.probe` with `frame_index` | output has a loop or an animated parameter | Scrub issues one query per released step, not per pointer sample |
| Evaluate, Cancel | `cmd:generator.evaluate`, `cmd:job.cancel` | as the workspace | As `workspaces/procedural-synthesis.md` section 6 |

## 5. Selection

Follows the graph editor selection (`SelectionTarget::GenNode`); with no node selected the Node tab shows the generator summary.

## 6. States

**Text table: ui:panel.gen_graph_inspector.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a document to inspect its graph."` | `-` | `REQ-UI-1401` |
| 2 | `no_node_selected(Selection)` | `"Select a node to inspect it."` | `-` | `REQ-UI-1401` |
| 3 | `loading(Node)` | `"Loading"` | `-` | `REQ-UI-1401` |
| 4 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1401` |
| 5 | `no_literal_input(Node)` | `"This node has no literal input."` | `-` | `REQ-UI-1401` |
| 6 | `no_instance(Selection)` | `"Select an instance first."` | `-` | `REQ-UI-1401` |
| 7 | `layout_edit_off(Mode)` | `"Turn on Edit layout first."` | `-` | `REQ-UI-1401` |
| 8 | `no_output_selected(Selection)` | `"Select an output first."` | `-` | `REQ-UI-1401` |
| 9 | `no_loop_or_animation(Output)` | `"Only looping or animated outputs can be scrubbed."` | `-` | `REQ-UI-1401` |
| 10 | `no_probe(Probe)` | `"Show a probe first."` | `-` | `REQ-UI-1401` |
| 11 | `not_raster(Probe)` | `"Only raster values can be baked."` | `-` | `REQ-UI-1401` |
| 12 | `node_not_demanded(Node)` | `"This node is not used by any output."` | `-` | `REQ-UI-1401` |
| 13 | `value_pending(Node)` | `"Evaluating..."` | `-` | `REQ-UI-1401` |
| 14 | `list_truncated(Value)` | `"and {count} more"` | `-` | `REQ-UI-1401` |
| 15 | `environment_stale(Instance)` | `"Stale"` | `-` | `REQ-UI-1401` |
| 16 | `true` | `"Evaluated frame {frame} of {frames}, job {job}"` | `-` | `REQ-UI-1401` |

Six states: ready (row 16), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 11), and the panel-specific states (rows 12 to 15).

| State | Text and placement |
|---|---|
| No node selected | Node tab: row 2 of the text table |
| Node not demanded | Image view: row 12 of the text table (`err:generator.node_not_demanded`) |
| Value pending | Image view dimmed with a spinner (`spinner_period_ms`) and row 13 of the text table |
| Non-image value | A text rendering of the value (numbers, vectors, lists to 64 items with row 14 of the text table) |
| Environment stale | Environment tab shows the changed field names in `warning` and the instance status row 15 of the text table |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Image zoom uses integer steps with the wheel; Shift+wheel pans; middle-drag pans; a click on a pixel shows its colour index, RGBA and palette name in the stats block (read from the probe result; no query per pixel).
- Probing is observation only: it never changes any key or fuel (`INV-SYN-1401`); the panel states "Observation only" in the tab tooltip.
- The comparison toggle shows two probes side by side (`local:compare`), each from its own query.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Copy value hash | `local:copy` | probe shown |
| Bake this node | `local:OpenPanel(gen_bake)` with the node preselected | raster probe |
| Pin probe | `local:pin_probe` | probe shown |
| Jump to node | `local:select_node` | always |

## 9. Keyboard and focus

Keymap context: `Panel:gen_graph_inspector` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Left, Right (scrubber focused) | Previous or next frame |
| Home, End | First, last frame |
| +, - | Image zoom |
| 0 | Fit image |

Focus order: tab strip, active tab content in reading order, image view, status line.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Tab strip | role `tablist`; tabs role `tab` named by the title | Announces the selected tab |
| Property field | role per control; name "<label>, <value>" | Announces the new value after commit |
| Image view | role `img`, name "Value of <node name>, <w> by <h> pixels, <distinct> colours" | Announces the pixel under the keyboard cursor "x, y, index, colour" |
| Scrubber | role `slider`, name "Frame", value "<n> of <total>" | Announces the frame on release |

## 11. Native and browser

Identical. The scrubber and image view support touch drag in the browser profile.

### REQ-UI-1401 — The inspector is an observer and a parameter editor

- **Statement:** The inspector sends only `cmd:generator.graph_edit` (SetLiteral), `cmd:generator.instance_set_params`, `cmd:generator.instance_set_seed`, `cmd:generator.param_set_ui`, `cmd:generator.output_set_loop`, `cmd:generator.evaluate` and `cmd:job.cancel`; viewing, probing, scrubbing, zooming and comparing send no command and change no document value.
- **Priority:** must

#### AC-UI-1401.1 — Observation sends nothing

- **Criterion:** Probing 5 nodes, scrubbing 24 frames and zooming the image 4 times sends 0 commands and leaves the document hash unchanged; each probe is exactly 1 `qry:generator.probe`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("generator-loop-24-instance")].
do := [probe_nodes(5), scrub_all_frames(), zoom_image(4)].
expect := [command_envelopes == 0, probe_queries == 5 + 24, document_hash_unchanged == true].
```

### TEST-UI-1401 — Procedural graph inspector and debugger
- **Verifies:** AC-UI-1401.1
- **Method:** ui-interaction

