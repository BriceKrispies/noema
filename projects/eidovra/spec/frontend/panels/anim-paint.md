# Animation painting

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1345. Paint advance is ANI's (`animation/paint-timelapse.md` §1, ADR-1305).

## ui:panel.anim_paint — Animation painting

The panel sets how the frame advances after each stroke while painting an animation.

### Layout (px)

```
+-- Animation painting ----------------------------------- [on] -+ 24
| Advance after  [each stroke v]   hold [1] frame(s)                | 24
| Target [next frame v]    At end [Create v]                        | 24
| Copy previous cel [x]    Link cel [ ]                             | 24
| Next: creates frame 7 and copies cel 6                            | 20
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Rows | `PROP_ROW_H` 24 |
| Preview line | `small`, live region |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:anim.paint_advance_plan` for the next-step preview line.

### Controls

| Control | Command or query |
|---|---|
| Any setting | `cmd:anim.set_paint_advance` |
| Advance now | `cmd:anim.paint_advance_apply` |

### Selection

None; reads the active sprite and layer through `qry:selection.get`.

### States

**Text table: ui:panel.anim_paint.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to set how the frame advances."` | `-` | `REQ-UI-1345` |
| 2 | `advance_off(Settings)` | `"Advance is off."` | `-` | `REQ-UI-1345` |
| 3 | `loading` | `"Loading"` | `-` | `REQ-UI-1345` |
| 4 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1345` |
| 5 | `invalid_layer(Layer)` | `"Painting advance needs an image layer."` | `-` | `REQ-UI-1345` |
| 6 | `at_end_stop(Settings)` | `"Reached the last frame."` | `-` | `REQ-UI-1345` |
| 7 | `true` | `"Next: {next_step}"` | `-` | `REQ-UI-1345` |

Six states: ready (row 7), empty (rows 1 and 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (none, this panel disables no control), and the panel-specific states (rows 5 and 6).

| State | Text |
|---|---|
| Off | row 2 of the text table |
| Invalid layer | row 5 of the text table (`err:anim.paint_advance_invalid`) |
| At end, Stop | row 6 of the text table |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Header: Reset settings.

### Keyboard

Keymap context: `Panel:anim_paint` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- A toggles advance; N applies "Advance now".

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The preview line is a live region announcing "Next: ..." after each stroke.

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the first right group of `ui:ws.animation` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1600, 56, 320, 500 | Default preset rectangle |
| 1366 x 768 | 1046, 56, 320, 500 | Same order of regions; the height follows the dock |
| 1024 x 640 | 800, 56, 200, 560 | Compact collapse steps of the workspace |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1345 — A stroke and its advance are one undo step
- **Statement:** The stroke command and the advance plan commands are sent in one envelope.
- **Priority:** must

#### AC-UI-1345.1 — One envelope
- **Criterion:** With advance on and a stroke on frame 6, one envelope carries the stroke and the plan; one undo removes both.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1345 — Animation painting
- **Verifies:** AC-UI-1345.1
- **Method:** ui-interaction
