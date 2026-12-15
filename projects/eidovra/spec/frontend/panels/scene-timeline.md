# Scene timeline

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1462 to REQ-UI-1463 and REQ-UI-1228. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`). This is the scene view of `ui:panel.timeline`.

## ui:control.timeline.scene_view — Scene timeline

Edits the scene timeline: tracks bound to object properties or animation clips, keys, markers, duration, loop mode and the playhead, with playback in session state. It is the panel for `environments/scene-playback.md`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration). The timeline views are controls of `ui:panel.timeline` (ADR-1509).

### Layout (px)

```
+-- Scene timeline: forest_level  [|<] [<] [>] [>|]  00:01.250 / 03:00  loop [loop v] 24
| Tracks                  | 0s       1s        2s        3s                              |
| camera/position         |  o-----------o------------o                                   |
| oak_tree #3 clip walk   |  [=========walk========]                                      |
| marker                  |  v intro        v boss                                        |
+-----------------------------------------------------------------------------------------+
```

- Track rows 20 px, name column 180 px, time ruler 20 px; keys are 10 px diamonds with a 22 px hit square. The playhead is a 2 px line with the accent colour, the only accent use besides focus.
- Time is shown as minutes, seconds, milliseconds; stored time is integer microseconds.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group centre bottom (tabs timeline (scene view), scene_tile_editor, scatter_rules, log). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 345, 816, 1230, 240 | Tracks column and ruler, up to 8 rows visible then scroll; body 216 px. |
| 1366x768 | 345, 504, 676, 240 | 6 rows visible; body 216 px. |
| 1024x640 | 269, 496, 526, 120 | Height 120, body 96 px: ruler and 3 rows; the name column narrows to 120 px. |

### Data source

- `qry:scene.timeline_get` for tracks, keys and markers with resolved clip names.
- `qry:scene.pose` for the displayed values at the playhead.
- `qry:clip.list` for the clip picker of a clip track.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Duration, loop mode, rate fields | Set the timeline's properties | `cmd:scene.timeline_set` |
| Add track | Add a property track or a clip track | `cmd:scene.track_add` |
| Key drag, key value edit, delete key | Replace a track's value | `cmd:scene.track_update` |
| Remove track, drag to reorder | Remove or move a track | `cmd:scene.track_remove`, `cmd:scene.track_move` |
| Marker add, rename, move, delete | Replace the markers | `cmd:scene.marker_set` |
| Active camera drop-down | Choose the active camera | `cmd:scene.camera_set` |
| Transport buttons, playhead drag | `local:playback`: playback and scrub (session state; not a command) | none (no command) |

A `local:` action in the table above is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

A track selection is panel-local. Selecting a track row also selects its target object: `cmd:selection.set` with `SelectionTarget::SceneObject`.

Virtualization: the tracks can exceed 200 rows. The track list builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). Keys and markers are drawn only inside the visible time range of the ruler, with one `ListWindow` per axis and `OVERSCAN_COLUMNS` 4 columns on each side. A track list with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| No scene (Empty) | "No active scene." |
| No tracks (Empty) | "This scene has no tracks. Add one with Add track." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) in the tracks area |
| Partial | The track list reads "Showing first 512 of N" when the scene has more tracks than it shows |
| Stale | The ruler and tracks keep the last `qry:scene.timeline_get` answer, with no text, until the answer for the new `AppState::epoch` arrives; the values at the playhead always follow `qry:scene.pose` |
| Missing clip | The text "clip missing" and a warning mark on the track; it plays nothing (`err:scene.track_clip_missing` on refusal) |
| Error | `scene.<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Add key at playhead with no property track selected "Select a property track"; Remove track with no track selected "Select a track"; Make active camera on a track that does not target a camera "The track does not target a camera" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Add key at playhead | `cmd:scene.track_update` | a property track is selected |
| Add marker here | `cmd:scene.marker_set` | always |
| Remove track | `cmd:scene.track_remove` | a track is selected |
| Make active camera | `cmd:scene.camera_set` | the track targets a camera |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Space plays or pauses, Left and Right step 1 frame, Home and End go to the start and end, K adds a key at the playhead, M adds a marker, Delete removes the selected key.

Keymap context: the chords of this panel (Space, Left, Right, Home, End, K, M and Delete) are default bindings of commands in the keymap context `Panel:ui:panel.timeline`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

The tracks list is a `listbox`; the ruler is a slider (`aria-valuenow` in milliseconds) controlling the playhead. Keys are options named "key at 1.000 s, value 12.0". Playback state changes announce politely once per change (play or pause), never per playhead tick. A missing clip is named "clip missing" in the track name, so it is not shown by colour alone. Reduced motion: the playhead does not glide; it jumps to its new time at once.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1462 — Timeline edits are commands, playback is not
- **Statement:** Track, key, marker, duration and camera edits send the named commands; scrubbing and playback send none and read `qry:scene.pose`.
- **Priority:** must

#### AC-UI-1462.1 — Edits send commands
- **Criterion:** Adding a track, dragging a key, adding a marker and changing the loop mode send `scene.track_add`, `scene.track_update`, `scene.marker_set` and `scene.timeline_set` once each.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_timeline()].
do := [press(add_track()), drag_key("k1", to_ms(1500)), add_marker("intro", 0), set_loop("pingpong")].
expect := [envelope_kinds == ["scene.track_add", "scene.track_update", "scene.marker_set", "scene.timeline_set"]].
```

#### AC-UI-1462.2 — Playback sends nothing
- **Criterion:** Playing 2 s and scrubbing 50 times send zero document envelopes and update the displayed values from `qry:scene.pose` at each time.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_timeline()].
do := [press(play()), advance_ms(2000), scrub_times(50)].
expect := [document_envelopes == 0, values_equal_pose_query == true].
```

### REQ-UI-1463 — Timeline layout and time display
- **Statement:** The timeline draws rows, ruler, keys and playhead as the wireframe states and shows stored microseconds as minutes, seconds, milliseconds exactly.
- **Priority:** must

#### AC-UI-1463.1 — Layout golden
- **Criterion:** The panel with 3 tracks and 2 markers matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:control.timeline.scene_view"), scene_with_timeline(), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1463.1")).
tolerance := exact.
```

#### AC-UI-1463.2 — Time text
- **Criterion:** A playhead at 1,250,000 microseconds shows "00:01.250" and at 180,000,000 shows "03:00.000".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_timeline()].
do := [set_playhead_us(1250000), set_playhead_us(180000000)].
expect := [time_text_1 == "00:01.250", time_text_2 == "03:00.000"].
```

### REQ-UI-1228 — Scene timeline states, sizes and keymap context
- **Statement:** The scene timeline shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, its playback and scrub are local, and its keys are default bindings in `Panel:ui:panel.timeline`.
- **Priority:** must

#### AC-UI-1228.1 — States, sizes and keys
- **Criterion:** The group rectangle is 345, 816, 1230, 240 at 1920x1080, 345, 504, 676, 240 at 1366x768 and 269, 496, 526, 120 at 1024x640, at tolerance 0; with no tracks the panel shows "This scene has no tracks. Add one with Add track."; Space, Left, Right, Home and End send zero envelopes; K, M and Delete send one envelope each, of kinds `scene.track_update`, `scene.marker_set` and `scene.track_update`; the keys resolve in `Panel:ui:panel.timeline`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_timeline(), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), press_keys(["Space", "Left", "Right", "Home", "End"]), press_keys(["K", "M", "Delete"]), read_keymap_context(["Space", "Left", "Right", "Home", "End", "K", "M", "Delete"])].
expect := [rect_1920 == (345, 816, 1230, 240), rect_1366 == (345, 504, 676, 240), rect_1024 == (269, 496, 526, 120), envelopes_from_navigation == 0, envelope_kinds_from_keys == ["scene.track_update", "scene.marker_set", "scene.track_update"], keymap_context == "Panel:ui:panel.timeline"].
```

### TEST-UI-1462 — Timeline edits are commands, playback is not
- **Verifies:** AC-UI-1462.1, AC-UI-1462.2
- **Method:** ui-interaction

### TEST-UI-1463 — Timeline layout and time display
- **Verifies:** AC-UI-1463.1, AC-UI-1463.2
- **Method:** ui-interaction

### TEST-UI-1228 — Scene timeline states, sizes and keys
- **Verifies:** AC-UI-1228.1
- **Method:** ui-interaction
