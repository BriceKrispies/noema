# Timelapse

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1350 to REQ-UI-1351. Timelapse is ANI's (`animation/paint-timelapse.md` §2, ADR-1305).

## ui:panel.anim_timelapse — Timelapse

The panel records the drawing session as pinned revisions, plays it back and exports it.

### Layout (px)

```
+-- Timelapse ----------------------------------- [record] [stop] -+ 24
| Recordings  fox_walk  312 captures  4:12 s                       |
|  +------------------------+  frame view                          | 120
|  [|<] [>] [>|]   speed [8x v]  pacing [Even v]                   | 24
|  Export [GIF v]  size [2x v]   [Export]                          | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Frame view | fits the document at integer scale, minimum 1x |
| Transport | `HIT_MIN` 22 buttons |
| List rows | `ROW_H` 20 |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:anim.timelapse_list` for the recordings.
- `qry:anim.timelapse_plan` for the playback plan.
- `qry:anim.timelapse_frame` for the image at the playback position.

### Controls

| Control | Command or query |
|---|---|
| Record | `cmd:anim.timelapse_start` |
| Capture (automatic per edit while recording, or the Capture button) | `cmd:anim.timelapse_capture` |
| Stop | `cmd:anim.timelapse_stop` |
| Delete | `cmd:anim.timelapse_delete` |
| Export | `cmd:anim.timelapse_export` |
| Playback | `qry:anim.timelapse_frame` (view state) |

### Selection

Recordings are panel-local focus; they are not selection targets.

### States

**Text table: ui:panel.anim_timelapse.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to record its drawing."` | `-` | `REQ-UI-1350` |
| 2 | `no_recordings(Recordings)` | `"No recordings. Press Record."` | `-` | `REQ-UI-1350` |
| 3 | `loading` | `"Loading"` | `-` | `REQ-UI-1350` |
| 4 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1350` |
| 5 | `recording_active(Session)` | `"A recording is active."` | `-` | `REQ-UI-1351` |
| 6 | `recording_full(Recording)` | `"The recording is full."` | `-` | `REQ-UI-1351` |
| 7 | `export_format_not_offered(Format)` | `"GIF and PNG sequence only."` | `-` | `REQ-UI-1350` |
| 8 | `true` | `"{captures} {captures, plural, one {capture} other {captures}}"` | `captures (en-1)` | `REQ-UI-1351` |

Six states: ready (row 8), empty (rows 1 and 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (none, this panel disables no control), and the panel-specific states (rows 5 to 7).

| State | Text |
|---|---|
| None | row 2 of the text table |
| Already recording | row 5 of the text table (`err:anim.timelapse_active`) |
| Limit | row 6 of the text table (`err:anim.timelapse_limit_exceeded`) |
| Export formats | row 7 of the text table |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Recording: Rename; Export; Delete.

### Keyboard

Keymap context: `Panel:anim_timelapse` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- R starts or stops recording; Space plays or pauses; Left and Right step one capture.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The playback position reads "capture <n> of <total>".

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

### REQ-UI-1350 — Playback does not change the document
- **Statement:** Playing a timelapse sends no document command.
- **Priority:** must

#### AC-UI-1350.1 — Read only
- **Criterion:** Playing 300 captures leaves history and encoding unchanged.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1351 — Recording pins revisions
- **Statement:** Each capture is one `cmd:anim.timelapse_capture`; a stopped recording shows its capture count.
- **Priority:** must

#### AC-UI-1351.1 — Captures
- **Criterion:** Recording 5 edits yields a recording of 5 captures with count shown.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1350 — Timelapse
- **Verifies:** AC-UI-1350.1, AC-UI-1351.1
- **Method:** ui-interaction
