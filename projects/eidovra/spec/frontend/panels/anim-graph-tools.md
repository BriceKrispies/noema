# Graph tools

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1305 to REQ-UI-1306. The curve graph itself is `ui:panel.animation_curves`; this panel adds easing, tween and authoring defaults (ADR-1301).

## ui:control.animation_curves.tools — Graph tools

A side panel of the curve editor with the easing preset grid, the tween control, the custom easing editor and the key defaults.

### Layout (px)

```
+-- Graph tools --------------------------------------------------- [apply to v] -+ 24
| Easing                                                                          | 20
| [lin][quad][cubic][quart][quint][sine][expo][circ]   in | out | in-out          | 24
| [back][bounce][elastic][steps]  [Custom v]  [+ save]                            | 24
|  +---------------------+  preview curve 160 x 96                               |
|  |        .--          |                                                        | 96
|  +---------------------+  [Apply to selected segments]                         | 24
| Tween  from [key v] to [key v]  [Apply]                                         | 24
| Defaults  interpolation [Bezier v]  snap keys to frames [x]  auto-key [x]       | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Header | 24 px |
| Preset tile | 56 x 40 px, `raised` fill, curve thumbnail 48 x 24 |
| Preview | 160 x 96 px, curve drawn in `accent` 2 px, grid in 1 px |
| Direction toggle | three `HIT_MIN` buttons: in, out, in-out |
| Custom easing fields | four numeric fields, `FIELD_H` 24, range 0 to 1 for x, finite for y |
| Spacing | `m` 8 between groups |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:curve.easing_presets` for the standard and saved presets.
- `qry:curve.easing_preview` for the thumbnail and preview samples of the chosen preset.
- `qry:anim.authoring` for auto-key, defaults and snap.

### Controls

| Control | Command or query |
|---|---|
| Apply to selected segments | `cmd:curve.apply_easing` once |
| Save custom easing | `cmd:curve.easing_preset_save` |
| Delete saved easing (context menu) | `cmd:curve.easing_preset_delete` |
| Tween Apply | `cmd:key.tween` |
| Defaults and auto-key controls | `cmd:anim.set_authoring` |
| Preset hover | `qry:curve.easing_preview` (no command) |

### Selection

Reads the key selection of `ui:panel.animation_curves` and the dope sheet through `qry:selection.get`; "Apply" is enabled when at least one segment between two selected keys exists.

### States

**Text table: ui:control.animation_curves.tools.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_keys_selected(State)` | `"Select two or more keys to apply an easing."` | `-` | `REQ-UI-1305` |
| 2 | `loading(State)` | `"Loading"` | `-` | `REQ-UI-1305` |
| 3 | `query_failed(State)` | `"{code} - {message}"` | `-` | `REQ-UI-1305` |
| 4 | `kind_has_no_inbetweens(State)` | `"Only Steps applies to this channel."` | `-` | `REQ-UI-1305` |
| 5 | `custom_invalid(State)` | `"x must be between 0 and 1"` | `-` | `REQ-UI-1305` |
| 6 | `refused(State, "curve.easing_limit_exceeded")` | `"The easing library is full."` | `-` | `REQ-UI-1305` |
| 7 | `true` | `"Graph tools"` | `-` | `REQ-UI-1305` |

Six states: ready (row 7), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (row 4), and the panel-specific states (rows 5 to 6).

| State | Text |
|---|---|
| No keys selected | row 1 of the text table |
| Channel kind has no in-betweens | row 4 of the text table (the other tiles are disabled; reason `err:curve.easing_kind_invalid`) |
| Custom invalid | Field outline in the error token and row 5 of the text table |
| Library full | row 6 of the text table on save (`err:curve.easing_limit_exceeded`) |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Preset tile: Apply; Save as custom; Rename (saved only); Delete (saved only).

### Keyboard

Keymap context: `Panel:animation_curves` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Arrow keys move among preset tiles; Enter applies the focused tile to the selected segments (one command).
- I, O and B set in, out and in-out on the focused tile.
- Ctrl+Enter applies the Tween control.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each tile is a button named "<family> <direction> easing".
- The preview has a text alternative listing five sample values.
- Disabled tiles state the reason in their description.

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

### REQ-UI-1305 — Apply is one command and exact
- **Statement:** Pressing Apply sends one `cmd:curve.apply_easing` for all selected segments; the preview equals the written handles within 1.0e-9.
- **Priority:** must

#### AC-UI-1305.1 — Apply and preview
- **Criterion:** Selecting 6 segments and applying Cubic In-Out sends one command; the segment handles equal the table of `animation/easing-tweening.md`; undo restores the previous handles in one step.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1306 — Tween shows its range
- **Statement:** Tween is enabled only for two keys of the same channel with the first before the second.
- **Priority:** must

#### AC-UI-1306.1 — Tween range
- **Criterion:** With keys on two channels selected Tween is disabled with the reason; with two keys of one channel it sends one `cmd:key.tween`.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1305 — Graph tools
- **Verifies:** AC-UI-1305.1, AC-UI-1306.1
- **Method:** ui-interaction
