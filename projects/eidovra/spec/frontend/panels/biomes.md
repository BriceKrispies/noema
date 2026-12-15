# Biomes

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-810 to REQ-UI-811 and REQ-UI-1230. The biome records, their evaluation and the
biome commands are ENV's (`environments/`, `cmd:biome.create`, `cmd:biome.update`, `cmd:biome.delete`,
`qry:biome.evaluate`). The registry row `ui:panel.biomes` is in `application-shell/panel-registry.md` §1.

## Biomes panel (`ui:panel.biomes`)

Lists the biomes of the active scene and edits the focused biome: its name, its climate and terrain conditions, and the
ranges that decide where it applies. The panel shows what the biome does at a probed point through `qry:biome.evaluate`.

### Layout (px)

```
+-- Biomes ----------------------------- [+ biome] [dup] [del] --+ 24
| Name         Priority   Share                                  | 20
| meadow       2          38 %                                   | 20
| dry_hill     1          22 %                                   | 20
+---------------------------------------------------------------- +
| Biome: meadow   temperature 4..22 C   moisture 0.3..0.8         | 24
| Probe at 12.0, 4.5 m   -> meadow (weight 0.81)                  | 24
+-----------------------------------------------------------------+
```

- The list is 180 px wide; the editor fills the remaining width. The list can exceed 200 rows only in a scene with more than 200 biomes; it then builds only the rows of its `ListWindow`, from `scroll_row` to the last visible row plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A list with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1).

### Window sizes

Workspace `ui:ws.scene_composition`, group left bottom (tabs asset_browser, tilesets, biomes). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 40, 521, 300, 535 | Full layout as drawn; body 511 px; the list is 180 wide and the editor takes the other 120 px. |
| 1366x768 | 40, 521, 300, 223 | Same columns; body 199 px; the editor scrolls. |
| 1024x640 | rail 40, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: the list and the editor stack vertically, each full width. |

### Data source

- `qry:scene.get` for the biome list of the active scene.
- `qry:biome.evaluate` for the probe readout at the point typed in the probe field.

### Controls

| Control | Command |
|---|---|
| `+ biome` | `cmd:biome.create` |
| `dup` | `cmd:biome.create` with a copy of the focused biome's value |
| `del` | `cmd:biome.delete` after confirmation |
| Name, priority, ranges | `cmd:biome.update` with the whole biome value |
| Probe point field | `local:probe`: the draft probe point (session state); the readout is `qry:biome.evaluate` | none (no command) |

Each field edit sends one `cmd:biome.update`. The probe field sends no command.

A `local:` action in the table above is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

### Selection

A biome row is panel-local focus. Biomes are not `SelectionTarget` kinds.

### States

| State | Text |
|---|---|
| No biomes (Empty) | "No biomes in this scene. Use + biome." |
| Probe outside the scene extent | "The probe point is outside the scene extent." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Partial | The list reads "Showing first 512 of N" when it has more rows than it shows |
| Stale | The biome rows keep the last `qry:scene.get` answer, with no text, until the answer for the new `AppState::epoch` arrives; the probe readout is read again on each change of the probe point |
| Error | `<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Delete with no biome focused "Select a biome to delete"; dup with no biome focused "Select a biome to duplicate"; Probe here with no object selected "Select an object to probe" |

### Context menu

Duplicate; Delete; Probe here (sets the probe point to the focused object's position in the scene, a view action).

### Keyboard

Listbox model for biomes. Enter opens the name field; Delete starts the delete confirmation.

Keymap context: the chords of this panel (Enter and Delete) are default bindings of commands in the keymap context `Panel:ui:panel.biomes`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

Each row names the biome, its priority and its share of the extent. Selecting a biome announces "<name>, selected" once per change. Reduced motion: the probe readout updates at once, with no easing.

### Native and browser

Identical.

### REQ-UI-810 — Biome list from the scene
- **Statement:** The list shows the biomes of `qry:scene.get` in their stored order with their priority and share.
- **Priority:** must

#### AC-UI-810.1 — Order
- **Criterion:** For a scene with three biomes stored in the order B, A, C, the rows appear in that order with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.biome_row_order(["B", "A", "C"]) == ["B", "A", "C"]).
evidence := concrete.
```

### REQ-UI-811 — One update per field edit
- **Statement:** Each field edit sends one `cmd:biome.update` with the whole biome value; the probe sends no command.
- **Priority:** must

#### AC-UI-811.1 — Envelope count
- **Criterion:** Changing the name and then the priority sends two `cmd:biome.update` envelopes, and typing in the probe field sends zero.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [biome_selected(), probe_field()].
do := [change_name(), change_priority(), type_in_probe("x")].
expect := [biome_update_envelopes == 2, probe_envelopes == 0].
```

### REQ-UI-1230 — Biomes states, sizes and keymap context
- **Statement:** The biomes panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and its probe point is local state that sends no command.
- **Priority:** must

#### AC-UI-1230.1 — States, sizes and probe
- **Criterion:** The group rectangle is 40, 521, 300, 535 at 1920x1080, 40, 521, 300, 223 at 1366x768 and 40, 56, 24, 560 (rail, overlay 200 by 560) at 1024x640, at tolerance 0; with no biomes the list shows "No biomes in this scene. Use + biome."; typing "12.0, 4.5" in the probe field sends zero envelopes; Delete with no biome focused shows "Select a biome to delete"; Enter and Delete resolve in `Panel:ui:panel.biomes`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_biomes(0), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), read_state(), type_in_probe("12.0, 4.5"), press("Delete"), read_keymap_context(["Enter", "Delete"])].
expect := [rect_1920 == (40, 521, 300, 535), rect_1366 == (40, 521, 300, 223), rail_1024 == (40, 56, 24, 560), overlay_1024 == (200, 560), empty_text == "No biomes in this scene. Use + biome.", probe_envelopes == 0, delete_disabled_text == "Select a biome to delete", keymap_context == "Panel:ui:panel.biomes"].
```

### TEST-UI-810 — Biome order
- **Verifies:** AC-UI-810.1
- **Method:** unit

### TEST-UI-811 — Envelope count
- **Verifies:** AC-UI-811.1
- **Method:** ui-interaction

### TEST-UI-1230 — Biomes states, sizes and probe
- **Verifies:** AC-UI-1230.1
- **Method:** ui-interaction
