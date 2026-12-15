# Audio tracks

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1315 to REQ-UI-1316. Sound is played by the host; the core produces plans (ADR-1303).

## ui:panel.anim_audio — Audio tracks

The panel manages the audio assets of the project, the placements on the active clip, the waveform view, onset detection and synchronisation.

### Layout (px)

```
+-- Audio ----------------------------------------------------- [import] [sync v] -+ 24
| Assets            | Waveform of step.wav                                          |
| step.wav  0.4 s   |  ~~|~~~|~|~~~~|~~~|~~~~  onsets ^ ^   ^                        | 80
| hit.wav   0.2 s   |  placement  start [0] trim [0..400] gain [0 dB] [x] mute      | 24
|                   |  [Detect onsets] threshold [0.6]  [Add markers at onsets]      | 24
| Sync mode: Wall   |  [x] scrub audio while dragging the playhead                  | 22
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Assets list | `NAME_COL_W` 160 px, rows `ROW_H` 20 |
| Waveform | 80 px high; peak columns one per px; zero line 1 px; playhead 2 px |
| Placement row | `PROP_ROW_H` 24 with fields `FIELD_H` 24 |
| Onset tick | 1 px line with a 6 px triangle |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:clip.waveform` for peak columns of the visible range.
- `qry:clip.audio_onsets` for detected onsets.
- `qry:anim.audio_session` for sync mode and scrub setting.
- `qry:anim.audio_plan` to show what the host will play (read-only list in the footer).

### Controls

| Control | Command or query |
|---|---|
| Import (opens the file chooser, stages the file, then sends the hash) | `cmd:clip.audio_import` |
| Remove asset | `cmd:clip.audio_remove` |
| Place on clip (drag asset to the dope sheet or "Place") | `cmd:clip.audio_place` |
| Placement fields | `cmd:clip.audio_set` |
| Remove placement | `cmd:clip.audio_unplace` |
| Add markers at onsets | `cmd:clip.add_marker` once per onset in one envelope |
| Sync mode, scrub toggle | `cmd:anim.set_audio` |
| Detect onsets | `qry:clip.audio_onsets` |

### Selection

Audio assets and placements are not selection targets; the focused row is panel-local focus.

### States

**Text table: ui:panel.anim_audio.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_audio(State)` | `"No audio yet. Import a WAV file."` | `-` | `REQ-UI-1315` |
| 2 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1315` |
| 3 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1315` |
| 4 | `refused(State, "clip.audio_unsupported")` | `"Only WAV (PCM or float) is supported."` | `-` | `REQ-UI-1315` |
| 5 | `refused(State, "clip.audio_too_large")` | `"This file is too large."` | `-` | `REQ-UI-1315` |
| 6 | `refused(State, "clip.audio_in_use")` | `"{count} {count, plural, one {placement} other {placements}}. Remove them first."` | `count (en-1)` | `REQ-UI-1315` |
| 7 | `waveform_pending(State)` | `"Building waveform"` | `-` | `REQ-UI-1315` |
| 8 | `true` | `"Audio tracks"` | `-` | `REQ-UI-1315` |

Six states: ready (row 8), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (no rows: the file states no disabled reason), and the panel-specific states (rows 4 to 7).

| State | Text |
|---|---|
| No audio | row 1 of the text table |
| Unsupported | row 4 of the text table (`err:clip.audio_unsupported`) |
| Too large | row 5 of the text table with size and limit (`err:clip.audio_too_large`) |
| Waveform pending | row 7 of the text table with progress |
| Asset in use | row 6 of the text table (`err:clip.audio_in_use`) |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Asset: Place on clip; Remove. Placement: Mute; Solo; Remove; Add markers at onsets.

### Keyboard

Keymap context: `Panel:anim_audio` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Left and Right nudge the focused placement by one frame (one `cmd:clip.audio_set` per key release).
- M mutes the focused placement.
- Space plays or pauses; the playhead moves in the dope sheet.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The waveform has a text alternative: duration, peak level and onset count.
- Asset and placement rows read name, duration and mute state.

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

### REQ-UI-1315 — Import is staged
- **Statement:** The panel never reads a file path in the core: it stages the file through the host, then sends `cmd:clip.audio_import` with the content hash.
- **Priority:** must

#### AC-UI-1315.1 — Staging
- **Criterion:** Importing a valid WAV sends one `cmd:clip.audio_import` whose payload holds a hash and no path; a missing staged blob is refused with `err:clip.audio_source_missing` and shows the text of the error line.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1316 — Sync mode never changes the document
- **Statement:** Changing sync mode or scrub sends `cmd:anim.set_audio` only and leaves the document revision unchanged.
- **Priority:** must

#### AC-UI-1316.1 — Session only
- **Criterion:** After 20 sync changes the history and canonical encoding are unchanged.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1315 — Audio tracks
- **Verifies:** AC-UI-1315.1, AC-UI-1316.1
- **Method:** ui-interaction
