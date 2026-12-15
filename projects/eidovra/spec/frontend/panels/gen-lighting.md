# Lighting controls

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_lighting` (centre bottom group of `ui:ws.material_lighting`). Requirements REQ-UI-1201 and REQ-UI-1410. Domain specification: `rendering/material-lighting.md` sections 4 to 6. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_lighting` | Lighting | centre bottom | yes | yes | `panels/gen-lighting.md` |

## 1. Purpose

Edits lighting presets (ambient, directional, point and spot lights with colour, intensity, attenuation, shadows and animation), previews them live on the open sprite or scene without touching artwork, and bakes lit pixels into new layers or frames.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Lighting ---------------------------------------------------- [x] --+ 24
| Preset [ dusk v ] [+ New] [Duplicate] [Delete]  Preview [on]  t [ 0 ] | 24
| Style: steps/unit [2.0] max shift [3] quantise [Bayer4 v] tint [none]  | 24
+----------------------------------------------------------------------+
| Ambient   colour [#403050]  intensity [0.20]                           | 24
| (x) Sun       directional az 135 el 40   #FFE0B0  I 1.0  shadow [x]    | 24
| (x) Lamp      point (12,-8,16)  #FF9040  I 1.5  inverse-square 96 [x]  | 24
| ( ) Torch     spot ...                                                 | 24
| [+ Directional] [+ Point] [+ Spot]   scene lights [x]  key light [x]    |
+----------------------------------------------------------------------+
| Shadows [Directional2d v]  Lit pixel 31,22: E 1.34 shift +1 idx 5->6   | 20
| [Bake lit layer...]   Parts [Combined v]  Range [0..23]                | 24
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Preset row | 24 | `control_fill` |
| Style row | 24 | `control_fill` |
| Light rows | `PROP_ROW_H` 24, enable checkbox 16 (hit 22), colour swatch 16 x 16 with `control_border` | `raised` for the selected row |
| Add row | 24 | `control_fill` |
| Readout | 20, `numeric_small` | `text_secondary` |
| Bake row | 24 | `accent` primary on Bake |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

Workspace `ui:ws.material_lighting` (`workspaces/material-lighting.md` section 2): the centre bottom group, tabs `gen_lighting` and `log`. The panel body is the group rectangle below its 24-point tab strip. The rows of the layout in section 2 total 212 points (preset 24, style 24, ambient 24, three light rows 72, add 24, readout 20, bake 24).

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 345, 816, 1230, 240 | Body 216 high; the 212 points of rows fit. Light rows and readout use the full width. |
| 1366 x 768 | 345, 504, 676, 240 | Body 216 high; the rows fit as at 1920 x 1080. The panel keeps its width. |
| 1024 x 640 | 269, 496, 526, 120 | Docked, not a rail. Body 96 high; the 212 points of rows scroll vertically, and moving focus scrolls the focused row into view. |

## 3. Data sources

- `qry:lighting.preset_list`, `qry:lighting.preview_get`, `qry:lighting.evaluate_pixel` (pointer rest of 150 ms), `qry:artdir.key_light`, `qry:scene.objects` (scene light objects when included), `qry:generator.bake_links` for existing baked light layers.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| New, Duplicate, Save (as the draft changes commit) | `cmd:lighting.preset_create`, `cmd:lighting.preset_update` | always; Save when the draft differs | Preset written; refusals `err:lighting.invalid_light`, `err:lighting.duplicate_name`, `err:lighting.limit_exceeded` |
| Delete | `cmd:lighting.preset_delete` | preset exists | Refused with `err:lighting.preset_in_use` when a baked layer references it |
| Preview toggle, preset choice, time field | `cmd:lighting.preview_set` | a sprite or scene is open | Session preview only: no history entry, no document change (`INV-REN-1421`) |
| Light field drag (colour, intensity, angle, position, range, cone) | `cmd:lighting.preview_set` with `LightOverride`s during the drag; `cmd:lighting.preset_update` on release | preset selected | Live preview while dragging; one history entry on release |
| Light position handle in the viewport | `cmd:lighting.preview_set` while dragging, `cmd:lighting.preset_update` on release | viewport shows the lights overlay | Same as the field drag |
| Scene lights and key light checkboxes | `cmd:lighting.preset_update` | preset selected | Preset includes ENV light objects or the art direction key light |
| Shadows selector | `cmd:lighting.preset_update` | preset selected | Off, Directional2d, SceneMaps |
| Animate property (right-click a field: Add keyframe) | `cmd:clip.add_channel` with the lighting target path (target kind requested of ANI); keys are then edited in `ui:panel.animation_curves` (`local:OpenPanel(animation_curves)`) | a clip is selected in the timeline | The field shows the animated marker; the preview time scrubs it |
| Select scene light | `cmd:selection.set` of the scene object | scene light row | Same as `ui:panel.lights` |
| Bake lit layer | `cmd:lighting.bake` | preset exists, range valid | Job; a new layer or frames are created; the link appears in `ui:panel.gen_bake` |
| Rebake | `cmd:lighting.rebake` | a lighting link is selected | Job; corrections kept |
| Pixel read-out | `qry:lighting.evaluate_pixel` | pointer over the canvas | Energy, per-light contributions in a tooltip, shift and indices |

## 5. Selection

A selected light row is panel-local; its handle is highlighted in the viewport. Scene lights are `SelectionTarget::SceneObject`.

## 6. States

| State | Text and placement |
|---|---|
| No preset | "No lighting presets. Create one to preview light." with New |
| Preview off | Preview toggle off; the viewport shows the plain artwork |
| No normal channel | Hint "Add a Normal channel for relief; sprites without one receive flat light" |
| More than 4 casters | Warning "Only 4 lights cast shadows" with the skipped ids |
| Unramped pixels | Readout "n pixels keep their index (not on an art direction ramp)" |
| Light overrides active | Badge "Dragging: not saved" while a drag is in progress |
| Loading | "Loading..." in the light list area, shown after 150 ms (`common.md` section 2, rule 1) |
| Error | Query error: `code — message` with a Retry button that re-issues the query. Command error: `code — message` on the error line (20 px) at the bottom of the panel; the panel value is unchanged |
| Stale | Not applicable: the light list and the preview are keyed by `AppState::epoch` and re-read after each command (`common.md` section 4.1), so no stale text is shown |
| Partial | Not applicable: a preset lists at most 16 lights (the limit of `cmd:lighting.preset_create`), all of them rendered; the preset drop-down is virtualized, see Virtualization |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` section 7).

| Control | Disabled when | Reason text |
|---|---|---|
| Duplicate | no preset is selected | "Select a preset to duplicate." |
| Save | the draft equals the stored preset | "No changes to save." |
| Delete | no preset is selected | "Select a preset to delete." |
| Preview toggle, preset choice, time field | no sprite or scene is open | "Open a sprite or scene to preview light." |
| Light fields, scene lights, key light, shadows | no preset is selected | "Select a preset to edit its lights." |
| Animate property | no clip is selected in the timeline | "Select a clip in the timeline to animate." |
| Bake lit layer | no preset, or the range is invalid | "Create a preset first, or set a range inside the sprite's frames." |
| Rebake | no lighting link is selected | "Select a lighting link to rebake." |

### Virtualization

The light rows are the lights of one preset, at most 16 (the limit of `cmd:lighting.preset_create`), so every row is rendered. The preset drop-down lists the presets of `qry:lighting.preset_list`, at most 256 (the same limit). It renders only the rows in [scroll_row - 8, scroll_row + visible + 8), with `OVERSCAN_ROWS` 8 (`common.md` section 9.2), where `visible` is the number of rows the open drop-down shows; its rows keep `ROW_H` 20.

## 7. Interactions

- The preview never modifies a layer, a cel or a channel; turning it off restores the plain view exactly (`REQ-REN-1424`).
- Lit pixels always lie in the art direction palette; the readout shows the ramp shift per pixel.
- The viewport draws light gizmos (sun arrow, point radius ring, spot cone) in the `accent` and light colour; a light handle drag has the same effect as its fields.
- Baking never touches existing layers (`REQ-REN-1428`); the confirm dialog names the new layer and frame count.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Duplicate light | `cmd:lighting.preset_update` with the copied light | light row |
| Delete light | `cmd:lighting.preset_update` without the light | light row |
| Solo light (preview only this light) | `cmd:lighting.preview_set` | light row |
| Animate this field | `cmd:clip.add_channel` | field |

## 9. Keyboard and focus

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Alt+L | Toggle preview |
| Alt+Up, Alt+Down | Move light focus |
| Space (light row) | Toggle enabled |
| Left, Right (time field) | Step the preview time by one frame |

Focus order: preset row, style row, ambient row, light rows, add row, readout, bake row.

Keymap context: the panel's own chords (Alt+Up and Alt+Down to move light focus, Space to toggle a light row) are default bindings of commands in the keymap context `Panel:ui:panel.gen_lighting`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. Alt+L (preview toggle) is a binding of the workspace context `Workspace:material_lighting` (`workspaces/material-lighting.md` section 9), so its conflict domain is that context and `Global`. Left and Right step the time field only while that field has focus; they are field keys, not bindings. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Light list | role `listbox`; row name "<name>, <kind>, <colour name>, intensity <v>, <enabled or disabled>" | Announces drag results "intensity 1.5" |
| Preview toggle | role `switch`, name "Lighting preview" | Announces on and off |
| Readout | role `status` | Reads energy, shift and indices at the keyboard cursor |
| Colour swatch | role `button`, name "<light> colour <hex>" | Opens the colour picker of the shell |

Selecting a light row exposes `selected = true` and announces its name, kind and colour once. Drags announce only their result when released. Every colour-coded or state-coded cue has a text form: the preview switch reads "on" or "off", the "Dragging: not saved" badge is text, each warning is a text line, and the enabled or disabled state of a light is in its row name. Reduced motion: the preview, the gizmos and the time scrub take effect at once, with no easing and no glide.

## 11. Native and browser

Identical. The live drag preview uses the GPU path on native and browser WebGPU hosts with the approximate marker when the GPU result is not exact; every stored or baked result uses the canonical CPU path.

### REQ-UI-1410 — Lighting preview does not change the document

- **Statement:** Preview toggles, light drags before release and time scrubs send only `cmd:lighting.preview_set`; the document hash and history length are unchanged by them; releasing a drag sends one `cmd:lighting.preset_update`; bake sends `cmd:lighting.bake`.
- **Priority:** must

#### AC-UI-1410.1 — Drag and release

- **Criterion:** Dragging a point light across 40 pointer positions sends 40 `cmd:lighting.preview_set` envelopes and 0 other commands, leaves the document hash unchanged until release, and the release sends 1 `cmd:lighting.preset_update` and appends 1 history entry.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite-lit-preset-two-lights")].
do := [drag_light(40), release()].
expect := [preview_envelopes == 40, other_envelopes_during_drag == 0, document_hash_unchanged_during_drag == true, update_envelopes == 1, history_entries_added == 1].
```

### REQ-UI-1201 — Lighting states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle at each window size is the Window sizes table, and its own chords are bindings in the keymap context `Panel:ui:panel.gen_lighting`.
- **Priority:** must

#### AC-UI-1201.1 — States, sizes and context

- **Criterion:** The six states no_preset, preview_off, no_normal_channel, more_than_4_casters, loading and error render the exact texts of the States table (6 of 6 by string equality); the eight disabled reasons of the Disabled controls table render as tooltip text (8 of 8); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 345,816,1230,240, 345,504,676,240 and 269,496,526,120 at tolerance 0; Alt+Up, Alt+Down and Space are bound in `Panel:ui:panel.gen_lighting`, and Alt+L is bound there zero times.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite-lit-preset-two-lights"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_preset", "preview_off", "no_normal_channel", "more_than_4_casters", "loading", "error"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Alt+Up", "Alt+Down", "Space", "Alt+L"])].
expect := [state_texts == table_texts, disabled_reason_texts == 8, group_rects == [[345, 816, 1230, 240], [345, 504, 676, 240], [269, 496, 526, 120]], keymap_context == "Panel:ui:panel.gen_lighting", alt_l_in_panel_context == 0].
```

### TEST-UI-1410 — Lighting controls
- **Verifies:** AC-UI-1410.1
- **Method:** ui-interaction

### TEST-UI-1201 — Lighting states, sizes and keymap context
- **Verifies:** AC-UI-1201.1
- **Method:** ui-interaction

