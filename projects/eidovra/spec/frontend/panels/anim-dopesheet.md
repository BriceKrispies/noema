# Dope sheet

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1300 to REQ-UI-1303. ANI owns the clip, channel, key, instance, marker and audio commands; this file defines the panel only (ADR-1300, ADR-1303).

## ui:control.timeline.dopesheet_view — Dope sheet

The dope sheet shows one clip on a time grid: a row per channel with its keys as diamonds, a row per cel track and clip instance, a marker lane and one lane per audio placement. It is where frame-by-frame cels and skeletal or interpolated channels sit on one timeline (`animation/unified-timeline.md`).

### Layout (px)

```
+-- Dope sheet: walk ----- [|<][>][||][>|] [snap v] [auto-key] [filter] [+ channel] ------+ 24
|  Channels               |  0     100ms  200ms  300ms  400ms  ...  <- playhead     | 20
+-------------------------+--------------------------------------------------------+
| v Markers               |  [M hit]        [M foot]                               | 20
| v Cels  Layer Body      |  [c][c][c][c][c][c]                                    | 20
| v Instances             |  [== idle x2 =====][== blink ==]                       | 20
| v Skeleton              |                                                        |
|   Bone hip rotation     |  <>----<>------<>-----------<>                         | 20
|   Bone arm rotation     |  <>--------<>------<>                                  | 20
| v Effects  Outline.w    |  <>------------------<>                                | 20
| v Audio  step.wav       |  ~~~~|||~~~~|||~~~~~                                   | 40
+-------------------------+--------------------------------------------------------+
| 3 keys selected - 180 ms - hip rotation                                          | 20
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Header | 24 px, `PANEL_HEADER_H`; transport, snap menu, auto-key toggle, filter field, add channel button |
| Time ruler | 20 px under the header; ticks at the zoom step, labels in milliseconds or frames by the "Ruler unit" setting |
| Name column | `NAME_COL_W` 176 px (min 120, max 360, dragged in whole px) |
| Row | `ROW_H` 20 px; group rows 20 px with a 12 px disclosure triangle |
| Audio row | 40 px (two rows) holding the waveform from `qry:clip.waveform` |
| Key diamond | 10 x 10 px centred on the key time, `HIT_MIN` hit box 22 x 20; fill `accent` when selected, `text_primary` otherwise |
| Cel block | width = frame duration in px, height 16 px, 1 px border; hold extension drawn at 50 % opacity |
| Instance bar | height 16 px, label `small`, loop repetitions drawn as divided segments |
| Marker flag | 12 x 16 px flag at the marker time; a range marker also draws a 4 px bar |
| Time zoom | steps 1, 2, 4, 8, 16, 32, 64, 128 px per 10 ms (default 16); view state, no command |
| Footer | 20 px status line |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:anim.timeline` for the rows of the clip (cel tracks, instances, channels, markers, audio) in one call.
- `qry:anim.frame_sources` for the frame source behind each cel block (authored, detached, derived, corrected).
- `qry:clip.waveform` for the audio rows and `qry:anim.audio_session` for the sync mode.
- `qry:anim.authoring` for the auto-key state and snap setting.

### Controls

| Control | Command or query |
|---|---|
| Drag a key or a group of keys | `cmd:key.move` once on release, all selected keys in one envelope (REQ-UI-1300) |
| Edit a key value (double-click, numeric field) | `cmd:key.set_value` |
| Insert key at the playhead (K, or the diamond button of a row) | `cmd:key.insert` |
| Delete keys (Delete) | `cmd:key.delete` once for the selection |
| Scale time of selected keys (S then drag) | `cmd:curve.scale_time` once on release |
| Interpolation menu on keys | `cmd:key.set_curve` |
| Tween between two keys (Alt+T) | `cmd:key.tween` |
| Add channel (+) | `cmd:clip.add_channel` |
| Remove channel | `cmd:clip.remove_channel` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Enable or mute channel (checkbox) | `cmd:clip.set_channel_enabled` |
| Add or move or remove instance | `cmd:clip.instance_add`, `cmd:clip.instance_set`, `cmd:clip.instance_remove`, `cmd:clip.instance_reorder` |
| Make instance unique | `cmd:clip.instance_make_unique` |
| Add marker (M) or edit or delete | `cmd:clip.add_marker`, `cmd:clip.set_marker`, `cmd:clip.remove_marker` |
| Drag an audio placement or its trim handle | `cmd:clip.audio_set` |
| Clip length and speed fields | `cmd:clip.set_timing` |
| Auto-key toggle, snap menu | `cmd:anim.set_authoring` |
| Transport | `cmd:anim.play`, `cmd:anim.pause`, `cmd:anim.stop`, `cmd:anim.seek`, `cmd:anim.step` |
| Event row | `cmd:clip.add_event`, `cmd:clip.set_event`, `cmd:clip.remove_event` |

### Selection

Cel blocks are selected as `Cel` targets and channel owners as `Node`, `Bone`, `Layer` targets through `selection.items` (common.md §5). Keys, instances, markers and audio placements are not selection targets: they are panel-local focus (common.md §3), a rubber-band drag in empty grid space focuses every item it touches, Shift adds, Ctrl toggles. A command acts on the focused items of its kind. Request: a timeline-item selection kind is asked of the shell owner in `requests-WG-6849-anim.md`.

### States

**Text table: ui:control.timeline.dopesheet_view.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_clip(State)` | `"Choose or create a clip."` | `-` | `REQ-UI-1300` |
| 2 | `no_channels(State)` | `"No channels yet. Add a channel or key a property."` | `-` | `REQ-UI-1300` |
| 3 | `filtered_out(State)` | `"No channels match the filter."` | `-` | `REQ-UI-1300` |
| 4 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1300` |
| 5 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1300` |
| 6 | `mixed_targets(State)` | `"{keys} {keys, plural, one {key} other {keys}} on {channels} {channels, plural, one {channel} other {channels}}"` | `keys (en-1), channels (en-1)` | `REQ-UI-1300` |
| 7 | `waveform_pending(State)` | `"Building waveform"` | `-` | `REQ-UI-1300` |
| 8 | `key_refused(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1300` |
| 9 | `true` | `"Dope sheet"` | `-` | `REQ-UI-1300` |

Six states: ready (row 9), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (no rows: the file states no disabled reason), and the panel-specific states (rows 6 to 8).

| State | Text |
|---|---|
| No clip | row 1 of the text table, with a "Create clip" button sending `cmd:clip.create` |
| Empty clip | row 2 of the text table, with the add-channel button |
| Mixed targets selected | Footer reads row 6 of the text table |
| Playing | Header transport shows pause; keys are not draggable and the grid does not take edits |
| Waveform pending | The audio row shows row 7 of the text table and a 2 px progress bar until `err:clip.waveform_pending` clears |
| Key refused | The error line shows row 8 of the text table, for example `err:key.time_occupied`, and the keys return to their stored times |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Key: Insert key; Delete; Interpolation (Linear, Bezier, Constant, Easing preset...); Tween to next; Copy; Paste at playhead. Row: Add key at playhead; Enable or mute; Remove channel; Show in graph. Instance: Set loop mode; Make unique; Remove. Marker: Rename; Delete. Empty grid: Add marker here; Paste.

### Keyboard

Keymap context: `Panel:timeline` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Left and Right move the playhead one frame (`cmd:anim.step`); Shift moves the selected keys by one frame, sending one `cmd:key.move`.
- K inserts a key on the focused channel at the playhead; Delete removes selected items; M adds a marker; Space toggles play and pause.
- Up and Down move the focused channel row; Right on a group row expands it, Left collapses it.
- Ctrl+A selects all keys of the focused channel; Ctrl+C and Ctrl+V copy and paste keys at the playhead.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The grid is one `grid` with row and column header semantics; each channel row is named "<target>, <n> keys".
- Each key reads "<channel>, <value>, at <time> ms, <interpolation>"; selection state is announced.
- Colour is never the only carrier: selected keys are also drawn with a 2 px outline, held cels with a hatch.
- Every drag has a keyboard equivalent (Shift+arrow, numeric fields in the footer).

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the timeline group of `ui:ws.animation` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 305, 656, 1290, 400 | Default preset rectangle |
| 1366 x 768 | 305, 624, 736, 120 | Same order of regions; the height follows the dock |
| 1024 x 640 | 245, 496, 550, 120 | Compact collapse steps of the workspace |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1300 — One drag is one envelope
- **Statement:** A drag of one or many keys, instance bars, markers, placements, or constraint or effect sliders sends exactly one command envelope on release and nothing while moving; the preview during the drag is view state.
- **Priority:** must

#### AC-UI-1300.1 — One envelope per release
- **Criterion:** Dragging 12 selected keys across 40 pointer moves sends zero envelopes during the drag and one `cmd:key.move` on release containing all 12 keys; pressing Escape mid-drag sends none and restores the keys.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1301 — Rows follow the unified timeline
- **Statement:** The rows and their order come from `qry:anim.timeline`: markers, cel tracks, instances, then channels grouped by target kind, then audio.
- **Priority:** must

#### AC-UI-1301.1 — Row order
- **Criterion:** For a clip with one cel track, two instances, 5 channels, 2 markers and 1 audio placement the rows appear in the order Markers, Cels, Instances, Skeleton or Effects groups, Audio, and a document change that adds a channel inserts its row at the group position without moving the others.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1302 — Hit-testing is integer
- **Statement:** Time to pixel conversion is `x = round_half_even(t_us * px_per_10ms / 10000)`; a click selects the key whose diamond box contains the pixel, ties go to the lower key time.
- **Priority:** must

#### AC-UI-1302.1 — Hit box
- **Criterion:** At zoom 16, a click 5 px right of a key selects it; two keys 6 px apart receive clicks at the point nearest each, and a click exactly between selects the earlier key.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1303 — Cel and channel keys coexist
- **Statement:** Cel blocks, instance bars and channel keys of the same clip are drawn on one time axis, and a drag of a cel block uses the commands of the sprite timeline (`ui:panel.timeline`), not channel commands.
- **Priority:** must

#### AC-UI-1303.1 — One axis
- **Criterion:** With a cel block starting at 200 ms and a key at 200 ms, both are at the same x within 0 px; dragging the block changes frame durations through the timeline commands and the key stays.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1300 — Dope sheet
- **Verifies:** AC-UI-1300.1, AC-UI-1301.1, AC-UI-1302.1, AC-UI-1303.1
- **Method:** ui-interaction
