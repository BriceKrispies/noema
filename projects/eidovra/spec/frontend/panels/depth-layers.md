# Depth layers

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-861 to REQ-UI-862 and REQ-UI-1231. The depth partition (`type:LayerPartition`, its bands and
their parallax factors), the band summary and the partition command are ENV's (`environments/depth-render.md`, `cmd:scene.set_layers`,
`qry:scene.layer_plan`). The number of bands is data, from 1 to 256 (ADR-0704), so the panel never assumes a count. The registry row
`ui:panel.depth_layers` is in `application-shell/panel-registry.md` §1.

## Depth layers panel (`ui:panel.depth_layers`)

Shows the depth partition of the active scene as an ordered band list, from the farthest band to the nearest, with each band's depth
range, role, parallax factor and whether it is exported as a layer. The panel edits the band list and sends the whole partition with
one command. The layer plan of the current view is shown as a per-band summary.

### Layout (px)

```
+-- Depth layers ------------------------------------------- [+ band] [del] --+ 24
| Band       Role        Depth (m)        Parallax  Exported                | 20
| sky        backdrop    [48, ∞)          0.00      [x]                     | 20
| hills      midground   [12, 48)        0.40      [x]                     | 20
| meadow     foreground  [0, 12)          1.00      [x]                     | 20
+--------------------------------------------------------------------------+
| Plan for view front: 3 bands · 212 objects placed · 0 bands empty          | 20
+--------------------------------------------------------------------------+
```

- Ranges are half-open `[min, max)`; the first band has no minimum and the last has no maximum.
- The band list holds 1 to 256 bands (ADR-0704). It can exceed 200 rows only at 201 to 256 bands; it then builds only the rows of its `ListWindow`, from `scroll_row` to the last visible row plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). The partition is a bounded set, so it is never truncated.

### Window sizes

Workspace `ui:ws.scene_composition`, group right bottom (tabs scene_terrain_rules, scene_collision_editor, scene_align_snap, scene_settings, depth_layers, lights; depth_layers is reached through the group's tab overflow list). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 481, 340, 575 | Full layout as drawn; body 551 px. |
| 1366x768 | 1026, 481, 340, 263 | Full layout; body 239 px; the band list scrolls. |
| 1024x640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high; the plan line wraps to two lines. |

### Data source

- `qry:scene.get` for the partition as stored, the bands in ascending depth order.
- `qry:scene.layer_plan` for the per-band summary of the current view (`BandSummary`, one per band in partition order).

### Controls

| Control | Command |
|---|---|
| Band name, role, range, parallax, exported | `cmd:scene.set_layers` with the whole partition after the edit |
| `+ band` | `cmd:scene.set_layers` with one band inserted |
| `del` | `cmd:scene.set_layers` with the band removed; refused by the owner when the partition would be empty |
| Move band up or down | `cmd:scene.set_layers` with the reordered partition |

Every edit replaces the whole partition. The panel validates the ranges before sending: interior bounds must be finite and ascending,
and the ranges must be contiguous.

### Selection

The focused band is panel-local focus. A band is not a `SelectionTarget` kind.

### States

| State | Text |
|---|---|
| No partition (Empty) | "This scene has no depth partition. Add a band to start one." |
| Range invalid | "Band 2 starts before band 1 ends." (the panel sends nothing) |
| Band empty in the view | The band row shows "empty in this view" in the plan line |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Stale | The band rows keep the last `qry:scene.get` answer, and the plan line keeps the last `qry:scene.layer_plan` answer, with no text, until the answers for the new `AppState::epoch` arrive |
| Error | `<code> — <message>` with a Retry button (`common.md` section 8); a partition the owner refuses, such as an empty one, keeps the stored partition |
| Disabled controls | Move band up on the first band "Already first"; Move band down on the last band "Already last"; Delete band when one band is left "A partition keeps at least one band" |

### Context menu

Insert band above; Insert band below; Delete band; Copy band name.

### Keyboard

Listbox model; Alt+Up and Alt+Down move the focused band; Enter opens the band editor.

Keymap context: the chords of this panel (Alt+Up, Alt+Down and Enter) are default bindings of commands in the keymap context `Panel:ui:panel.depth_layers`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

Each row name reads the band, its role, its range and its parallax, for example "hills, midground, depth 12 to 48 metres, parallax 0.40". Moving a band announces "<band> moved to position N" politely. The range message is text, so the invalid state is not shown by colour alone. Reduced motion: the band move is instant, with no easing.

### Native and browser

Identical.

### REQ-UI-861 — Whole partition per edit
- **Statement:** Each committed band edit sends one `cmd:scene.set_layers` with the whole partition after the edit, in ascending depth order.
- **Priority:** must

#### AC-UI-861.1 — Envelope per edit
- **Criterion:** Setting the parallax of the hills band to 0.5 sends one `cmd:scene.set_layers` whose partition has three bands in the stated order with only that parallax changed, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.set_layers_envelope_count(ui.parallax_edit("hills", 0.5)) == 1 and ui.band_names(ui.partition_after_parallax_edit("hills", 0.5)) == ["meadow", "hills", "sky"] and ui.partition_after_parallax_edit("hills", 0.5) == ui.partition_with_parallax(ui.partition_before(), "hills", 0.5)).
evidence := concrete.
```

### REQ-UI-862 — Ranges are checked before sending
- **Statement:** A band edit whose ranges are not contiguous, finite and ascending is not sent; the panel shows the range message and sends nothing.
- **Priority:** must

#### AC-UI-862.1 — Invalid range
- **Criterion:** Setting the minimum of the hills band to 50 (above the hills band's maximum of 48) sends zero envelopes and shows "Band 2 starts before band 1 ends."; a valid value of 40 sends one `cmd:scene.set_layers`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [partition("depth-layers-layout"), band("hills", range(12, 48))].
do := [set_band_minimum("hills", 50), set_band_minimum("hills", 40)].
expect := [envelopes_after_minimum_50 == 0, text_after_minimum_50 == "Band 2 starts before band 1 ends.", set_layers_envelopes_after_minimum_40 == 1].
```

### REQ-UI-1231 — Depth layers states, sizes and keymap context
- **Statement:** The depth layers panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, it draws at most the rows of its window for a 256-band partition, and Alt+Up and Alt+Down are default bindings in `Panel:ui:panel.depth_layers`.
- **Priority:** must

#### AC-UI-1231.1 — States, sizes and context
- **Criterion:** The group rectangle is 1580, 481, 340, 575 at 1920x1080, 1026, 481, 340, 263 at 1366x768 and 1000, 56, 24, 560 (rail, overlay 200 by 560) at 1024x640, at tolerance 0; for a partition of 256 bands the band rows built per frame are at most the visible rows plus 16; Alt+Up on the first band shows "Already first" and sends zero envelopes; Alt+Up and Alt+Down resolve in `Panel:ui:panel.depth_layers`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [partition_with_bands(256), band_focused(1), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), count_band_rows_built_per_frame(), press("Alt+Up"), read_keymap_context(["Alt+Up", "Alt+Down", "Enter"])].
expect := [rect_1920 == (1580, 481, 340, 575), rect_1366 == (1026, 481, 340, 263), rail_1024 == (1000, 56, 24, 560), overlay_1024 == (200, 560), bands_in_partition == 256, band_rows_built_excess_over_window == 0, alt_up_disabled_text == "Already first", envelopes_sent == 0, keymap_context == "Panel:ui:panel.depth_layers"].
```

### TEST-UI-861 — Partition envelope
- **Verifies:** AC-UI-861.1
- **Method:** unit

### TEST-UI-862 — Range check
- **Verifies:** AC-UI-862.1
- **Method:** ui-interaction

### TEST-UI-1231 — Depth layers states, sizes and keymap context
- **Verifies:** AC-UI-1231.1
- **Method:** ui-interaction
