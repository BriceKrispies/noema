# Preview

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-863 to REQ-UI-864. The preview's content is ASE's (`editor/pixel-editor/timeline/playback.md`
section 10: the frame of `qry:frame.playback_at`, visible non-reference layers, no onion skin, `PreviewState` with `show_onion` false).
Playback is the document's sprite playback record, `DocumentView.sprite_playback`, changed only by the sprite playback commands
(`cmd:frame.play`, `cmd:frame.stop`, `cmd:frame.seek`; ADR-0140). The animation commands `cmd:anim.*` belong to animation
documents and are not sent from this panel. The layout, zoom and window position of the preview are UI's.
The registry row `ui:panel.preview` is in `application-shell/panel-registry.md` §1.

## Preview panel (`ui:panel.preview`)

A window that plays the active sprite or clip as it will play in a game: the frame at the playback time, flattened from the visible
layers. The window is a view. Its transport controls send the playback commands of the animation area for the document; nothing else
is changed, and the preview adds no history entry. [checks: AC-UI-863.2, AC-UI-864.2]

### Layout (px)

```
+-- Preview: fox_sprite · walk --------------------------- [zoom 400 % v] --+ 24
|                                                                             |
|                       [ frame 3 of 8, flattened visible layers ]            | 256
|                                                                             |
+-----------------------------------------------------------------------------+
| [|<] [play] [pause] [>|]   scope [ Whole v ]   frame 3 · 0.25 s              | 28
+-----------------------------------------------------------------------------+
```

- The image area is drawn at the zoom chosen in the header; zoom steps follow the display zoom rule (rulings-r1 R5.3).
- The footer time is derived from the playback position for display only; the playback record stores the position, not the time.

### Data source

The preview reads these fields of `DocumentView` (`architecture/state-model.md` §2.3) of the active document, which the view function
receives with `AppState`, and one query:

| Read | Content |
|---|---|
| `DocumentView.sprite_playback` | `SpritePlayback { sprite, scope, once, state, origin, paused_offset_ms }` (ASE `timeline/playback.md` §2): the one stored playback record. The preview keeps no copy of it |
| `DocumentView.preview` | `PreviewState { show_onion }`, always false; the preview draws no onion skin and never reads `DocumentView.onion` |
| `qry:frame.playback_at` | `{ sprite, playback, now }` with `playback` = `DocumentView.sprite_playback` and `now` the Tick time; the result `PlaybackFrame { frame, index, cycle, finished, next_change_at }` names the frame drawn |

The other fields of `DocumentView` (`onion`, `tile_edit`, `tileset_edit`) are not read. A document that is not a sprite shows the state
"Not applicable". [checks: AC-UI-863.3]

### Controls

| Control | Command |
|---|---|
| Play | `cmd:frame.play` `{ document, sprite, scope, once, now }` with the scope chosen in the scope drop-down (`Whole` or a tag) and `once` false |
| Pause | `cmd:frame.stop` `{ document, now }` |
| Step back, step forward | `cmd:frame.seek` `{ document, frame }` with the previous or next frame of the scope in its played order (`qry:frame.list`); it pauses playback |
| Scope drop-down | Local until Play; it is the `scope` of the next Play |
| Zoom | Local; sends no command |
[checks: AC-UI-864.3, AC-UI-864.1]

Onion skin is never drawn in a preview (`show_onion` is false in the type), and the preview has no onion control. A sprite playback
speed does not exist (ASE `timeline/playback.md` §2), so the preview has no speed control. [checks: AC-UI-2692.1, AC-UI-2692.2]

### Selection

None. The preview writes no selection. [checks: AC-UI-864.4]

### States

| State | Text |
|---|---|
| No sprite | "No sprite is active." |
| Not started | The frame shown is the first frame of the scope, and the footer reads "paused" |
| Not a sprite document | "Not applicable" |
| Loading, error | As `common.md` §2 and §8 |
[checks: PC-C3-25]

### Context menu

Play; Pause; Zoom to 100 %; Zoom to fit.

### Keyboard

Space toggles Play and Pause through the shell's shortcut; Left and Right send one `cmd:frame.seek` each. [checks: AC-UI-2694.1, AC-UI-2694.2]

### Accessibility

The image is labelled "Preview of fox_sprite, frame 3 of 8". The four transport buttons are named exactly "Play preview", "Pause", "Step back" and "Step forward" (ADR-1643 item 19); the frame change is
announced at most once per second. [checks: AC-UI-2433.1, AC-UI-2695.2]

### Native and browser

Identical. Playback timers differ in precision between native and browser builds; the frame shown is the frame at the recorded playback
position, so the difference is the timer's, not the preview's (ASE timeline/playback.md section 9). [unchecked: see docs/prose-pilot-unchecked.md]

### REQ-UI-863 — The preview reads the playback record
- **Statement:** The frame shown is the frame of `qry:frame.playback_at` for `DocumentView.sprite_playback` of the document; the panel keeps no playback record of its own and reads no other field of `DocumentView` than `sprite_playback` and `preview`.
- **Priority:** must

#### AC-UI-863.1 — Same frame as the timeline
- **Criterion:** For a playback position of frame 3 in the timeline and in the preview, the preview shows the frame that `qry:frame.playback_at` returns for frame 3, with zero differences in the composed pixels over the fixture sprite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_sprite(), playback_position(frame(3))].
do := [open_timeline(), open_preview()].
expect := [preview_frame == qry:frame.playback_at(frame(3)), composed_pixel_differences == 0].
```

#### AC-UI-863.2 — Preview window shows the flattened frame at the playback time
- **Criterion:** For a playback time of 2 seconds in each of 3 fixture sprites with visible and hidden layers, the golden image of the preview window equals the frame at that time flattened from the visible layers only, with zero pixel differences. Fails when any pixel differs or a hidden layer is drawn.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture_sprite(layers_visible_and_hidden), playback_time(seconds(2))].
golden := stored_golden_image(criterion("AC-UI-863.2")).
tolerance := exact.
expect := [preview_pixels == flattened_visible_frame_at(playback_time)].
```

#### AC-UI-863.3 — The preview reads only the playback record of the view
- **Criterion:** Each of the fields `onion`, `tile_edit` and `tileset_edit` of `DocumentView` is read by no code of the preview panel. Fails when the preview reads any of the three.

- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, document_view_other_field,
        holds(preview.reads_field(F) == false)).
evidence := exhaustive.
```

### REQ-UI-864 — Transport sends playback commands only
- **Statement:** Each transport control sends exactly one sprite playback command (`cmd:frame.play`, `cmd:frame.stop` or `cmd:frame.seek`); zoom, scope choice and the window layout send no command.
- **Priority:** must

#### AC-UI-864.1 — Envelope types
- **Criterion:** Play, Pause and Step forward each send exactly one envelope of `cmd:frame.play`, `cmd:frame.stop` and `cmd:frame.seek`; Zoom and the scope drop-down change `PanelLocalState` only and send zero envelopes; no envelope of kind `anim.*` is sent from this panel.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [click("Play preview"), click("Pause"), click("Step forward"), change_zoom(), change_scope()].
expect := [play_envelopes == [cmd:frame.play()], pause_envelopes == [cmd:frame.stop()], pause_envelope_fields == ["document", "now"], step_forward_envelopes == [cmd:frame.seek()], zoom_envelopes == 0, scope_envelopes == 0, anim_envelopes == 0].
```

#### AC-UI-864.2 — Transport changes nothing but playback
- **Criterion:** After 100 generated runs of Play, Pause and Step forward in the preview, the document equals its value before the runs, other than the playback position, and the history has the same entry count and head. Fails when any other document field changes or the history changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "transport runs of Play, Pause and Step forward"), preview_open()].
do := [use_transport_in_sequence(100)].
expect := [document_unchanged_except_playback_position == true, history_entry_count_after == history_entry_count_before, history_head_after == history_head_before].
```

#### AC-UI-864.3 — Scope choice is kept locally until Play
- **Criterion:** After the scope drop-down is changed in a preview whose playback has not started, the scope is kept in the panel only and the next `cmd:frame.play` carries that scope. Fails when a command is sent by the change or the next Play carries a different scope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [preview_open(), playback_not_started()].
do := [change_scope("tag_x"), click("Play preview")].
expect := [envelopes_after_scope_change == 0, play_scope == "tag_x"].
```

#### AC-UI-864.4 — The preview writes no selection
- **Criterion:** In 100 generated preview sessions, the selection items of the document are equal before and after every preview action, with zero differences. Fails when a preview action changes `selection.items`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "preview sessions with transport and scope actions")].
do := [use_transport_and_scope_in_sequence()].
expect := [selection_items_after == selection_items_before].
```

#### AC-UI-864.5 — Step back and Step forward send one seek and pause
- **Criterion:** While playback runs at frame 2 of the scope 1, 2, 3 in played order, clicking "Step back" sends one `cmd:frame.seek` naming frame 1 and pauses playback, and clicking "Step forward" then sends one `cmd:frame.seek` naming frame 2 and leaves playback paused. Fails when a click sends another number of envelopes, names another frame or leaves playback running.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document(), scope_frames([1, 2, 3]), playback_running_at(frame(2))].
do := [click("Step back"), click("Step forward")].
expect := [seek_command_after_back == "cmd:frame.seek", seek_frame_after_back == frame(1), playback_running_after_back == false, seek_frame_after_forward == frame(2), playback_running_after_forward == false, envelopes_after_back == 1, envelopes_after_forward == 1].
```

### REQ-UI-2433 — Preview frame announcements are rate limited
- **Statement:** While a screen reader is active, a change of the preview frame is announced at most once per second.
- **Priority:** must

#### AC-UI-2433.1 — Announcement rate
- **Criterion:** During a playback of 60 seconds with a screen reader active in which the frame changes at every tick, the number of frame announcements is at most 60 and no two are less than 1 second apart. Fails when two announcements are less than one second apart or more than 60 are made.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), screen_reader_active(), playback_running(seconds(60))].
do := [play_to_end()].
expect := [announcements_at_most_once_per_second == true, announcement_count =< 60].
```

### REQ-UI-2691 — Preview states
- **Statement:** The preview shows "Not applicable" for a document that is not a sprite, "No sprite is active." when there is no sprite, and a not-started preview shows the first frame of the scope with the footer "paused".
- **Priority:** must

#### AC-UI-2691.1 — Not applicable for a document that is not a sprite
- **Criterion:** For a document that is not a sprite, the preview shows the state text "Not applicable". Fails when the preview shows any other text for such a document.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), document_that_is_not_a_sprite()].
do := [open_preview()].
expect := [preview_state_text == "Not applicable"].
```

#### AC-UI-2691.2 — No-sprite text
- **Criterion:** With no sprite, the preview body shows the text "No sprite is active.". Fails when the body shows any other text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), no_active_sprite()].
do := [open_preview()].
expect := [body_text == "No sprite is active."].
```

#### AC-UI-2691.3 — Not started preview shows the first frame and paused
- **Criterion:** For a sprite whose playback has not started, the preview shows the first frame of the scope and the footer reads "paused". Fails when the frame shown is not the first frame of the scope or the footer does not read "paused".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document(), playback_not_started()].
do := [open_preview()].
expect := [frame_shown == first_frame_of_scope, footer_text == "paused"].
```

### REQ-UI-2692 — No onion skin and no speed control
- **Statement:** The preview never draws onion skin and offers no onion control and no playback speed control.
- **Priority:** must

#### AC-UI-2692.1 — No onion skin and no onion control
- **Criterion:** With onion skin enabled in the document, the preview draws no onion skin pixel and offers no onion control. Fails when any onion skin pixel is drawn, an onion control is offered, or the preview state reports `show_onion` as true.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document(), onion_skin_enabled_in_document()].
do := [open_preview()].
expect := [onion_pixels_in_preview == 0, onion_control_present == false, preview_show_onion == false].
```

#### AC-UI-2692.2 — No playback speed control
- **Criterion:** The preview of a sprite offers no playback speed control. Fails when a control that sets the playback speed is offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [read_controls("ui:panel.preview")].
expect := [speed_control_present == false].
```

### REQ-UI-2693 — Preview context menu
- **Statement:** The preview context menu offers Play, Pause, "Zoom to 100 %" and "Zoom to fit".
- **Priority:** must

#### AC-UI-2693.1 — Play entry
- **Criterion:** The context menu of the preview of a sprite offers the entry "Play". Fails when the entry is not offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [open_context_menu("ui:panel.preview")].
expect := [menu_offers("Play") == true].
```

#### AC-UI-2693.2 — Pause entry
- **Criterion:** The context menu of the preview of a sprite offers the entry "Pause". Fails when the entry is not offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [open_context_menu("ui:panel.preview")].
expect := [menu_offers("Pause") == true].
```

#### AC-UI-2693.3 — Zoom to 100 % entry
- **Criterion:** The context menu of the preview of a sprite offers the entry "Zoom to 100 %". Fails when the entry is not offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [open_context_menu("ui:panel.preview")].
expect := [menu_offers("Zoom to 100 %") == true].
```

#### AC-UI-2693.4 — Zoom to fit entry
- **Criterion:** The context menu of the preview of a sprite offers the entry "Zoom to fit". Fails when the entry is not offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [open_context_menu("ui:panel.preview")].
expect := [menu_offers("Zoom to fit") == true].
```

### REQ-UI-2694 — Preview keyboard
- **Statement:** Space toggles Play and Pause of the preview, and Left and Right each send one `cmd:frame.seek` while the preview is focused.
- **Priority:** must

#### AC-UI-2694.1 — Space toggles Play and Pause
- **Criterion:** With the preview focused and playback stopped, Space starts playback and a second Space stops it. Fails when either press leaves the playback state unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document(), preview_focused()].
do := [key("Space"), key("Space")].
expect := [playback_running_after_first == true, playback_running_after_second == false].
```

#### AC-UI-2694.2 — Left and Right send one seek each
- **Criterion:** With the preview focused at frame 4 of the scope, pressing Right sends one `cmd:frame.seek` and pressing Left sends one `cmd:frame.seek`. Fails when a press sends zero or more than one envelope, or sends another command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document(), playback_at(frame(4)), preview_focused()].
do := [key("Right"), key("Left")].
expect := [envelopes_after_right == 1, envelopes_after_left == 1, command_sent == "cmd:frame.seek"].
```

### REQ-UI-2695 — Preview accessible names
- **Statement:** The preview image is labelled with the sprite name and the frame, and the transport buttons carry the names of their actions.
- **Priority:** must

#### AC-UI-2695.1 — Image label
- **Criterion:** For the sprite "fox_sprite" at frame 3 of 8, the preview image has the accessible name "Preview of fox_sprite, frame 3 of 8". Fails when the name differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite("fox_sprite", frames(8)), playback_at(frame(3))].
do := [read_accessible_name("ui:panel.preview", "image")].
expect := [image_accessible_name == "Preview of fox_sprite, frame 3 of 8"].
```

#### AC-UI-2695.2 — Names of the other transport buttons
- **Criterion:** With the preview open on a sprite, the transport row shows four buttons, left to right, whose accessible names are exactly "Play preview", "Pause", "Step back" and "Step forward", and no other transport button (ADR-1643 item 19). Fails when a name differs, a button is missing or another transport button is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preview_open(), sprite_document()].
do := [read_accessible_names("transport row")].
expect := [transport_button_names == ["Play preview", "Pause", "Step back", "Step forward"]].
```

### TEST-UI-2433 — Preview announcements
- **Verifies:** AC-UI-2433.1
- **Method:** ui-interaction

### TEST-UI-863 — Playback record
- **Verifies:** AC-UI-863.1, AC-UI-863.2, AC-UI-863.3
- **Method:** integration

### TEST-UI-864 — Transport envelopes
- **Verifies:** AC-UI-864.1, AC-UI-864.2, AC-UI-864.3, AC-UI-864.4, AC-UI-864.5
- **Method:** ui-interaction

### TEST-UI-2691 — Preview states
- **Verifies:** AC-UI-2691.1, AC-UI-2691.2, AC-UI-2691.3
- **Method:** ui-interaction

### TEST-UI-2692 — No onion and no speed control
- **Verifies:** AC-UI-2692.1, AC-UI-2692.2
- **Method:** ui-interaction

### TEST-UI-2693 — Preview context menu
- **Verifies:** AC-UI-2693.1, AC-UI-2693.2, AC-UI-2693.3, AC-UI-2693.4
- **Method:** ui-interaction

### TEST-UI-2694 — Preview keyboard
- **Verifies:** AC-UI-2694.1, AC-UI-2694.2
- **Method:** ui-interaction

### TEST-UI-2695 — Preview accessible names
- **Verifies:** AC-UI-2695.1, AC-UI-2695.2
- **Method:** ui-interaction
