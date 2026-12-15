# Lights

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-822 to REQ-UI-823 and REQ-UI-1203. The key light is the art direction's
`LightConvention` (ART, `cmd:artdir.set_light`, `qry:artdir.key_light`; ADR-0417). Additional point and spot lights are
scene objects of kind `SceneObjectKind::Light` (ENV, rulings-r1 R9.1, ADR-0717), added and edited with the scene object
commands. There is no `cmd:light.*`. The registry row `ui:panel.lights` is in `application-shell/panel-registry.md` §1.

## Lights panel (`ui:panel.lights`)

Edits the key light of the art direction and lists the additional light objects of the active scene. Light objects are
placed, selected and removed like other scene objects; this panel is a focused view of them, and it reuses the scene
object commands.

### Layout (px)

```
+-- Lights ------------------------------------------------- [+ point v] --+ 24
| Key light (art direction)                                                | 20
|   Azimuth 135 deg   Elevation 40 deg   Colour #FFF4E0   [apply]          | 24
| Scene lights                                                             | 20
|   lamp_01   point   at (3.0, 1.0, 0.5) m   range 4 m     [del]           | 20
|   lamp_02   spot    at (-2.0, 1.2, 1.0) m  cone 35 deg  [del]           | 20
+--------------------------------------------------------------------------+
| 2 scene lights · key light from the art direction                        | 20
+--------------------------------------------------------------------------+
```

### Window sizes

The panel sits in two workspaces, one row group for each. The panel body is the group rectangle below its 24-point tab strip.

Workspace `ui:ws.material_lighting` (`workspaces/material-lighting.md` section 2): the right top group, tabs `lights` and `properties`.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 56, 340, 480 | Body 456 high. The layout above takes 124 points; the scene light rows are the only part that grows. |
| 1366 x 768 | 1026, 56, 340, 480 | As 1920 x 1080. |
| 1024 x 640 | 800, 56, 200, 560 | Docked. Body 536 high. Rows keep their order; a row's text is clipped with an ellipsis and its `del` control keeps its place at the right edge (`common.md` section 9.2). |

Workspace `ui:ws.scene_composition` (`workspaces/scene-composition.md` section 2): the right bottom group, tabs `scene_terrain_rules`, `scene_collision_editor`, `scene_align_snap`, `scene_settings`, `depth_layers` and `lights`. `lights` is the sixth tab and is reached through the group's tab overflow list.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 481, 340, 575 | Body 551 high. The layout above fits. |
| 1366 x 768 | 1026, 481, 340, 263 | Body 239 high. The layout (124 points) fits. |
| 1024 x 640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high, with the rows of the 200-wide case above. |

### Data source

- `qry:artdir.key_light` for the key light values.
- `qry:scene.objects` for the scene objects of kind `Light` of the active scene. `qry:scene.inspect_object` for the focused
  light's full value.

### Controls

| Control | Command |
|---|---|
| Key light fields, apply | `cmd:artdir.set_light` with the whole light convention |
| `+ point`, `+ spot` | `cmd:scene.object_add` with `SceneObjectKind::Light` and the chosen light kind |
| Light name, position, range, cone | `cmd:scene.object_update` with the whole object value |
| Move (drag in the viewport or the list) | `cmd:scene.object_move` `{ object, index }`, or the transform through `cmd:scene.object_update` |
| `del` | `cmd:scene.object_delete` after confirmation |

### Selection

The focused light is a selection of kind `SelectionTarget::SceneObject` (a light is a scene object). The "select all
lights" action selects `SelectionScope::AllLights` of the active scene, through `cmd:selection.set`. The key light is not a
scene object and is not in the selection.

### States

| State | Text |
|---|---|
| No scene | "No scene is active. The key light is still editable." |
| No scene lights | "No scene lights. Use + point or + spot." |
| Loading | "Loading..." in the light list area, shown after 150 ms (`common.md` §2, rule 1) |
| Error | Query error: `code — message` with a Retry button that re-issues the query. Command error: `code — message` in the error line of `common.md` §8 |
| Stale | Not applicable: the list is keyed by `AppState::epoch` and re-reads after each command (`common.md` §4.1), so no stale text is shown |
| Partial | Not shown as a notice: `qry:scene.objects` is paged, and rows past the loaded window load on scroll and are never displayed as absent (`common.md` §4.1) |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` §7).

| Control | Disabled when | Reason text |
|---|---|---|
| `+ point`, `+ spot` | no scene is active | "Open a scene to add lights." |
| `del` | no scene light is focused | "Select a scene light to delete." |
| Duplicate (context menu) | no scene light is focused | "Select a scene light to duplicate." |
| Select all lights | no scene is active | "Open a scene to select its lights." |

### Virtualization

The scene lights list can exceed 200 rows: a scene holds any number of objects, and every light object of kind `Light` is a row. The list renders only the rows in [scroll_row - 8, scroll_row + visible + 8), with `OVERSCAN_ROWS` 8 and `ROW_H` 20 (`common.md` §9.2). It is paged by `qry:scene.objects` in pages of `QUERY_PAGE_ROWS_MAX` 512 rows (`common.md` §4.1), and the list limit is 65 536 rows (`common.md` §9.3). The key light row is not in the list; it is the fixed row above it.

### Context menu

On a scene light: Select; Duplicate (`cmd:scene.object_duplicate`); Delete. On the key light: Show in art direction (local action `OpenPanel(ArtDirection)`, `common.md` §6; it sends no envelope).

### Keyboard

Listbox model for scene lights; Delete starts the delete confirmation; Alt+Up and Alt+Down send one `cmd:scene.object_move`
per press.

Keymap context: the panel's own chords (Alt+Up and Alt+Down) are default bindings of commands in the keymap context `Panel:ui:panel.lights`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. The panel is shown in two workspaces and the chords are the same in both. Delete is a shared key of `common.md` §7, not a binding of this context. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

### Accessibility

Each row names the light, its kind and its position in metres. The key light row names its azimuth and elevation.

Selecting a light exposes `selected = true` and announces its name and position once; a drag announces its result on release, not per move. The key light colour is shown as its hex value in text, so no state depends on colour alone. Reduced motion: the light gizmo and the row changes take effect at once, with no easing.

### Native and browser

Identical.

### REQ-UI-822 — Lights are scene objects or the key light
- **Statement:** The panel lists the scene objects of kind Light and the key light, and sends no command with a `light` name; every light edit is one of `cmd:artdir.set_light` or the scene object commands.
- **Priority:** must

#### AC-UI-822.1 — Commands used
- **Criterion:** Over the edits of a fixture scene with two scene lights and one key light, every envelope is `cmd:artdir.set_light`, `cmd:scene.object_add`, `cmd:scene.object_update`, `cmd:scene.object_move` or `cmd:scene.object_delete`, and zero envelopes name a `light.*` command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_scene(scene_lights(2), key_light(1))].
do := [perform_each_light_edit()].
expect := [envelope_names_in(["artdir.set_light", "scene.object_add", "scene.object_update", "scene.object_move", "scene.object_delete"]) == true, light_prefixed_envelopes == 0].
```

### REQ-UI-823 — Select all lights
- **Statement:** The select-all-lights action sends one `cmd:selection.set` with `SelectionScope::AllLights` and selects only the scene objects of kind Light.
- **Priority:** must

#### AC-UI-823.1 — Scope
- **Criterion:** In a scene with 212 objects of which 2 are lights, the action sends one `cmd:selection.set` and the resulting selection holds exactly the 2 light objects, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene(objects(212), lights(2))].
do := [select_all_lights()].
expect := [selection_envelopes == [cmd:selection.set(AllLights())], selected_objects == light_objects(2), differences == 0].
```

### REQ-UI-1203 — Lights states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle in each of its two workspaces at each window size is the Window sizes table, and its own chords are bindings in the keymap context `Panel:ui:panel.lights`.
- **Priority:** must

#### AC-UI-1203.1 — States, sizes and context

- **Criterion:** The four states no_scene, no_scene_lights, loading and error render the exact texts of the States table (4 of 4 by string equality); the four disabled reasons of the Disabled controls table render as tooltip text (4 of 4); the group rectangles in `ui:ws.material_lighting` are 1580,56,340,480, 1026,56,340,480 and 800,56,200,560, and in `ui:ws.scene_composition` they are 1580,481,340,575, 1026,481,340,263 and the rail 1000,56,24,560 (overlay 200 wide, 560 high), at tolerance 0; Alt+Up and Alt+Down are bound in `Panel:ui:panel.lights` (2 of 2).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_scene(scene_lights(2), key_light(1)), window_sizes(["1920x1080", "1366x768", "1024x640"]), workspaces(["ui:ws.material_lighting", "ui:ws.scene_composition"])].
do := [render_states(["no_scene", "no_scene_lights", "loading", "error"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Alt+Up", "Alt+Down"])].
expect := [state_texts == table_texts, disabled_reason_texts == 4, group_rects_material_lighting == [[1580, 56, 340, 480], [1026, 56, 340, 480], [800, 56, 200, 560]], group_rects_scene_composition == [[1580, 481, 340, 575], [1026, 481, 340, 263], [1000, 56, 24, 560]], keymap_context == "Panel:ui:panel.lights", bound_in_context == 2].
```

### TEST-UI-822 — Light commands
- **Verifies:** AC-UI-822.1
- **Method:** ui-interaction

### TEST-UI-823 — Select all lights
- **Verifies:** AC-UI-823.1
- **Method:** integration

### TEST-UI-1203 — Lights states, sizes and keymap context
- **Verifies:** AC-UI-1203.1
- **Method:** ui-interaction
