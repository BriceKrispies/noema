# 3D viewport

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:control.viewport.three_d_view` (viewport panel). Requirements REQ-UI-1406. Domain specification: `rendering/pixel-3d.md`, `geometry/model-import.md` section 2, `rendering/camera.md`. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:control.viewport.three_d_view` | 3D viewport | left | yes | yes | `panels/gen-viewport-3d.md` |

## 1. Purpose

Shows an asset or scene in three forms at once or one at a time: the free 3D view (orbit, optional perspective, session only), the pixel view (the canonical render at the camera and view size, magnified by integer or fractional display zoom) and a side-by-side. Edits object hierarchy and transforms through the gizmo. The pixel grid size is the camera view size and never the viewport size.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- 3D viewport: knight ------------------------------------------- [x] --+ 24
| [Free] [Pixel] [Split]  Cam [iso-2-1 v] 128x128  Zoom [400%] [Fit]      | 28
| Tools: [Select][Move][Rotate][Scale]  Shading [Pixel v] Overlay [Grid]   | 28
+--------------------------------------+-----------------------------------+
|                                      |                                   |
|   free 3D view (orbit)               |   pixel view 128 x 128 at 400 %   |
|                                      |   (canonical render, integer zoom)|
|                                      |                                   |
+--------------------------------------+-----------------------------------+
| Pixel 64,40  index 12  depth 1.25 m  part arm_l  | job: Idle   fps 60    | 20
+--------------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Mode and camera bar | 28 | `panel`, active mode `accent` underline |
| Tool bar | 28 | `control_fill` |
| Free view | fills; background `sunken`; grid `divider`; gizmo axes red, green, blue from the icon palette | no document value; session camera |
| Pixel view | view_width x view_height canonical pixels times display zoom; nearest-neighbour; centred; checker behind transparency | `viewport_checker_a`, `viewport_checker_b` |
| Status line | `status_bar_h` 20 | `text_secondary`, `numeric_small` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 345, 56, 1230, 695 | Default preset rectangle of `ui:ws.three_d` (workspace file section 2) |
| 1366 x 768 | 345, 56, 676, 383 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 269, 56, 526, 435 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:model.hierarchy` (nodes, world transforms, bounds), `qry:camera.get`, `qry:camera.preset_list`, `qry:render.cache_status`, `qry:render.inspect_pixel` (status line pixel read, on pointer rest of 150 ms), `qry:render.source_bounds`, `qry:model.evaluated`, `qry:lighting.preview_get`, `qry:render.pass_timings`.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Mode Free, Pixel, Split | `local:viewport_mode` | always | Changes the display only |
| Camera preset selector | `cmd:camera.preset_apply` to the binding camera | a render binding is the active target | Camera replaced by a copy of the preset |
| Projection fields (ground X, ground Z, vertical), iso angles, slope | `qry:camera.iso_projection`, then `cmd:camera.set` on commit | a binding camera is the active target | Projection updated; refusal shows `err:camera.invalid_projection` |
| View size fields | `cmd:camera.set` | binding camera; the sprite size must equal it (`err:render.invalid_view`) | Pixel grid size changed; independent of the viewport |
| Display zoom (wheel, field, Fit) | `local:display_zoom`; never reaches a request (`INV-REN-1400`) | always | Pixel view magnified; fractional zoom is allowed in the viewport only |
| Pan in pixel view | `cmd:camera.pan` (whole canonical pixels) | binding camera | Target moved by whole pixels |
| Free view orbit, zoom, perspective toggle, fov, near, far | `local:free_camera` | always | Session camera; perspective is inspection only (`pixel-3d.md` section 3) |
| Select (click, marquee) | `cmd:selection.set` | always | Node or part selected |
| Move, Rotate, Scale gizmo drag | `cmd:node.set_transform` on release | a node is selected | One history entry per drag; keys W, E, R select the mode (`workspaces/shared-rules.md`) |
| Reparent (drag in the hierarchy list of this panel or Ctrl-drag in view) | `cmd:node.reparent` with `keep_world = true` | target is not a descendant | World transform preserved |
| Render now | `cmd:render.canonical` | a binding is active | Job; pixel view shows the stored render when ready |
| Show as reference | `cmd:render.reference_create` | a sprite is open with the camera size | Render reference added to the sprite |
| Bake to pixels | `cmd:render.detach_range` | a binding with renders | One history entry |
| Shading selector (Pixel, Flat, Normals, Depth, Palette index) | `local:shading_view` | always | Visualisation of the stored outputs: never changes a canonical request |
| Overlays (grid, bounds, bones, lights, camera frustum, pixel grid) | `local:overlays` | always | Display only |

## 5. Selection

`SelectionTarget::Node` for objects, `SelectionTarget::Part` for parts; `SelectionScope::AllLights` for the select-all-lights action.

## 6. States

**Text table: ui:control.viewport.three_d_view.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document` | `"Open a document to see it here."` | `-` | `REQ-UI-1406` |
| 2 | `no_asset` | `"Open or import a model to see it here."` | `-` | `REQ-UI-1406` |
| 3 | `no_binding` | `"No render binding. Create one to see pixels."` | `-` | `REQ-UI-1406` |
| 4 | `loading(Request)` | `"Loading"` | `-` | `REQ-UI-1406` |
| 5 | `error(Code, Message)` | `"{code} - {message}"` | `-` | `REQ-UI-1406` |
| 6 | `no_binding_active` | `"Create a render binding first."` | `-` | `REQ-UI-1406` |
| 7 | `no_node_selected` | `"Select a node first."` | `-` | `REQ-UI-1406` |
| 8 | `no_renders` | `"Render the binding first."` | `-` | `REQ-UI-1406` |
| 9 | `no_sprite_open` | `"Open a sprite of this camera size first."` | `-` | `REQ-UI-1406` |
| 10 | `render_missing` | `"Not rendered"` | `-` | `REQ-UI-1406` |
| 11 | `render_running(JobState)` | `"job: {job_state}"` | `-` | `REQ-UI-1406` |
| 12 | `device_lost` | `"Graphics device lost, restoring"` | `-` | `REQ-UI-1406` |
| 13 | `true` | `"3D viewport"` | `-` | `REQ-UI-1406` |

Six states: ready (row 13), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (rows 6 to 9), and the panel-specific states (rows 10 to 12).

| State | Text and placement |
|---|---|
| No asset | row 2 of the text table, with an Import model button that opens `ui:panel.gen_model_import` |
| No binding | Pixel view: row 3 of the text table, with a Create binding button that sends `cmd:render.binding_create` |
| Render missing | Pixel view dimmed, row 10 of the text table, with Render now; `qry:render.cache_status` absent |
| Render running | Progress in the status line (row 11 of the text table); previous render stays visible with a stale marker |
| Device lost | Banner, row 12 of the text table, with the canonical output still shown (`rendering/gpu-capabilities.md` section 8) |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (row 5 of the text table, 20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- The pixel view always shows the canonical render of the binding; the free view may show a GPU approximation; both agree on silhouette and object identity.
- A drag of the gizmo updates the free view live and the pixel view when the render job for the previous value completes (one pending render at most).
- Changing the display zoom never starts a render (`INV-REN-051`).
- Dragging a model file into the viewport opens the import panel.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Select | `cmd:selection.set` | object under pointer |
| Frame selection | `local:frame` | selection |
| Hide, Isolate | `local:visibility`: session view state of this panel only; it never writes the authored `SceneObject.visible`, which only `cmd:scene.object_update { value }` sets | object (session) |
| Duplicate | `cmd:node.create` with the copied subtree | node |
| Delete | `cmd:node.delete` | node |
| Camera here (use the free view as the binding target) | `cmd:camera.set` with the target under the pointer | binding camera |
| Show as reference | `cmd:render.reference_create` | sprite open |

## 9. Keyboard and focus

Keymap context: `Panel:viewport` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| W, E, R | Gizmo Move, Rotate, Scale |
| F | Frame selection |
| Numpad 1, 3, 7 | Free view front, side, top |
| Numpad 5 | Toggle free view perspective |
| Ctrl+0 (native), Alt+0 (browser) | Display zoom 100 % |
| +, - | Display zoom steps |
| Arrow keys (pixel view) | Pan by 1 canonical pixel (`cmd:camera.pan`) |
| Ctrl+R | Render now |

Focus order: mode bar, camera bar, tool bar, free view, pixel view, status line.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Free view | role `application`, name "3D view of <asset>" | Announces selection changes |
| Pixel view | role `img`, name "Rendered pixel view <w> by <h> pixels at <zoom> percent" | Announces pixel read-outs on keyboard cursor move |
| Gizmo handles | role `slider`, name "Move X", "Rotate Y"; keyboard arrows adjust by the step | Announces the committed value |
| Camera selector | role `combobox`, name "Camera preset" | Announces the applied preset |

## 11. Native and browser

Native uses the GPU path for the free view and the canonical CPU render for the pixel view (GPU preview of the pixel view may be shown with the approximate marker). The browser profile reserves Ctrl+0; Alt+0 zooms to 100 %. Touch: two-finger orbit and pinch zoom in the free view; the gizmo handle hit area is 24 points.

### REQ-UI-1406 — Viewport state never reaches the render request

- **Statement:** Orbit, free-view perspective, display zoom, shading view and overlay changes send no command and leave every `RenderRequest` hash unchanged; camera and view-size edits are `cmd:camera.set`, `cmd:camera.pan` or `cmd:camera.preset_apply`; transform edits are `cmd:node.set_transform` on release.
- **Priority:** must

#### AC-UI-1406.1 — Display zoom does not render

- **Criterion:** Changing the display zoom 6 times and orbiting 10 times sends 0 envelopes and 0 render jobs, and the request hash of the binding is equal before and after; moving the gizmo once sends 1 `cmd:node.set_transform`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("binding-asset-128")].
do := [zoom_display(6), orbit(10), drag_gizmo(1)].
expect := [envelopes_during_zoom_and_orbit == 0, render_jobs_started == 0, request_hash_equal == true, node_transform_envelopes == 1].
```

### TEST-UI-1406 — 3D viewport
- **Verifies:** AC-UI-1406.1
- **Method:** ui-interaction

