# Bake to pixels

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1340 to REQ-UI-1341. Baking and corrections are ANI's (`animation/pixel-bake.md`, ADR-1304).

## ui:panel.anim_bake — Bake to pixels

The panel creates a bake of a clip or pose into sprite frames and shows the status of manual corrections per frame.

### Layout (px)

```
+-- Bake to pixels ------------------------------------- [Bake] [Rebake] -+ 24
| Source  asset [wolf v] clip [run v]   Camera [side v]                    | 24
| Frames  from [0] speed [100%]   [x] link identical frames                | 24
| Sprite  [wolf_run v]   Layer: derived (read only)                       | 24
| Frame  1   2   3   4   5   6                                             |
| Status  C   C   *   *   D   C       C clean  * corrected  D drifted      | 24
| [Accept source] [Transfer corrections...] [Promote to layer...]          | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Frame strip | cells 28 x 24 px, one per frame, status letter `small` |
| Corrected mark | 4 px dot in `accent` on the cell |
| Drift mark | 4 px triangle in the warning colour |
| Buttons | `HIT_MIN` 22 high |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:anim.bake_list` for existing bakes.
- `qry:anim.correction_status` for each frame (Clean, Corrected, Drifted, Detached).
- `qry:render.cache_status` for the render of each frame.

### Controls

| Control | Command or query |
|---|---|
| Bake | `cmd:anim.bake_pixels` |
| Change source | `cmd:anim.bake_set_source` |
| Rebake | `cmd:anim.rebake` |
| Accept source (drifted frames) | `cmd:anim.correction_accept` |
| Transfer corrections | `cmd:anim.correction_transfer` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Promote corrections to a layer | `cmd:anim.correction_promote` |
| Remove bake | `cmd:anim.bake_remove` |
| Paint a correction | pixel tools of `ui:panel.viewport` (EDIT override commands) |

### Selection

The sprite is selected as a `Layer` or `Cel` target through `selection.items`; the bake and the frames of the strip are panel-local focus.

### States

**Text table: ui:panel.anim_bake.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_bake(State)` | `"Bake an animation to sprite frames."` | `-` | `REQ-UI-1340` |
| 2 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1340` |
| 3 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1340` |
| 4 | `refused(State, "anim.bake_has_derived_layer")` | `"This sprite already has a derived layer."` | `-` | `REQ-UI-1340` |
| 5 | `refused(State, "anim.bake_has_corrections")` | `"This bake has corrections. Promote or discard them first."` | `-` | `REQ-UI-1341` |
| 6 | `drifted(State)` | `"The source changed since you corrected this frame. Accept, transfer or keep."` | `-` | `REQ-UI-1340` |
| 7 | `rendering(State)` | `"Rendering"` | `-` | `REQ-UI-1340` |
| 8 | `true` | `"Bake to pixels"` | `-` | `REQ-UI-1340` |

Six states: ready (row 8), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (no rows: the file states no disabled reason), and the panel-specific states (rows 4 to 7).

| State | Text |
|---|---|
| No bake | row 1 of the text table |
| Has derived layer | row 4 of the text table (`err:anim.bake_has_derived_layer`) |
| Drifted | row 6 of the text table, per frame |
| Remove with corrections | row 5 of the text table (`err:anim.bake_has_corrections`) |
| Rendering | row 7 of the text table, with progress per frame |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Frame: Accept source; Transfer to...; Promote; Show corrections only. Bake: Rebake; Remove.

### Keyboard

Keymap context: `Panel:anim_bake` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Left and Right move among frames; Enter shows the frame in the viewport.
- Ctrl+B bakes; Ctrl+Shift+B rebakes.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each frame cell reads "frame <n>, <status>"; drift is spoken as a warning.

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the lower right group of `ui:ws.animation` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1600, 561, 320, 495 | Default preset rectangle |
| 1366 x 768 | 1046, 561, 320, 183 | Same order of regions; the height follows the dock |
| 1024 x 640 | rail 1000, 56, 24, 560 | The group becomes a 24-point rail; the panel opens as an overlay from its rail tab |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1340 — Rebake never deletes corrections
- **Statement:** Rebake changes no correction entry; drifted frames are marked and only explicit buttons change them.
- **Priority:** must

#### AC-UI-1340.1 — Corrections kept
- **Criterion:** Rebaking a bake with 3 corrected frames after changing the source leaves the 3 corrections active and marks them Drifted; accepting one clears only its mark.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1341 — Remove is guarded
- **Statement:** Remove bake is refused while corrections exist and the panel shows the guarded text.
- **Priority:** must

#### AC-UI-1341.1 — Guard
- **Criterion:** Removing a bake with one active correction shows the text and changes nothing.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1340 — Bake to pixels
- **Verifies:** AC-UI-1340.1, AC-UI-1341.1
- **Method:** ui-interaction
