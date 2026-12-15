# Scene settings

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-859 to REQ-UI-860, REQ-UI-870 and REQ-UI-1227. The scene record, its extent, seed, climate,
atmosphere, wind zones, chunking, level of detail and deletion are ENV's (`environments/commands-scene.md`, `cmd:scene.create`,
`cmd:scene.rename`, `cmd:scene.set_extent`, `cmd:scene.set_seed`, `cmd:scene.set_climate`, `cmd:scene.set_atmosphere`,
`cmd:scene.set_wind`, `cmd:scene.set_chunking`, `cmd:scene.set_lod`, `cmd:scene.delete`; `qry:scene.get`). The depth partition is
the depth panel (`depth-layers.md`). The registry row `ui:panel.scene_settings` is in `application-shell/panel-registry.md` §1.

## Scene settings panel (`ui:panel.scene_settings`)

The scene-level settings of the active scene: one section per ENV command group. Each section edits its group as one value and
sends one command for it. The panel never edits the scene's objects, which are in `ui:panel.scene_hierarchy`, nor its depth
partition, which is in `ui:panel.depth_layers`.

### Layout (px)

```
+-- Scene settings: meadow_scene -------------------------------------------+ 24
| > Name and extent     name [ meadow_scene ]   extent 256 × 256 m  [set]    | 24
| > Seed                seed [ 1042 ]                                 [set]  | 24
| > Climate             temperature, moisture ranges                  [set]  | 24
| > Atmosphere          haze density, colour                          [set]  | 24
| v Wind zones          2 zones                                [add zone] [Apply] | 24
|     1 gust_east   bounds … az 90 el 0  5 m/s  0.25  4 s  seed 77   [remove]   | 24
|     2 ridge       bounds … az 200 el 5 12 m/s 0.40 6 s  seed 91   [remove]   | 24
| > Chunking            tile 64 m                                     [set]  | 24
| > Level of detail     policy [ distance v ]                         [set]  | 24
| > Delete scene        [ Delete scene… ]                                    | 24
+----------------------------------------------------------------------------+
```

### Window sizes

Workspace `ui:ws.scene_composition`, group right bottom, reached through the group's tab overflow list (scene_align_snap, scene_settings and the sections after it). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 481, 340, 575 | Full layout as drawn; body 551 px; the sections scroll when expanded together. |
| 1366x768 | 1026, 481, 340, 263 | Full width; body 239 px; sections scroll and the Wind zones list scrolls inside its section. |
| 1024x640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: one field per row in each section, with sections expanded one at a time. |

Virtualization: the wind zones list holds at most `MAX_WIND_ZONES` (16) rows, below the 200-row threshold of `common.md` section 9.2, so it is not virtualized. No other list in the panel can exceed 200 rows.

### Data source

- `qry:scene.get` for the scene record: name, extent, seed, climate, atmosphere, wind zones, chunking and LOD policy.

### Controls

| Section | Command | Confirmation |
|---|---|---|
| Name | `cmd:scene.rename` | none |
| Extent | `cmd:scene.set_extent` | none; the new footprint must contain the scene's objects, else the owner's refusal is shown |
| Seed | `cmd:scene.set_seed` | none |
| Climate | `cmd:scene.set_climate` with the whole climate value | none |
| Atmosphere | `cmd:scene.set_atmosphere` with the whole haze value | none |
| Wind zones | `cmd:scene.set_wind` with the whole list | none; the list editor sends one command per Apply |
| Chunking | `cmd:scene.set_chunking` | none |
| Level of detail | `cmd:scene.set_lod` with the whole policy | none |
| Delete scene | `cmd:scene.delete` | Required, naming the scene and its object count |

The sections carry identifiers that the ENV commands cite as their surfaces (rulings-r1 R10.4: a section is not a `ui:panel` id):

| Identifier | Section | Command |
|---|---|---|
| `ui:control.scene_settings.name_extent` | Name and extent | `cmd:scene.rename`, `cmd:scene.set_extent` |
| `ui:control.scene_settings.seed` | Seed | `cmd:scene.set_seed` |
| `ui:control.scene_settings.climate` | Climate | `cmd:scene.set_climate` |
| `ui:control.scene_settings.atmosphere` | Atmosphere | `cmd:scene.set_atmosphere` |
| `ui:control.scene_settings.wind` | Wind zones | `cmd:scene.set_wind` |
| `ui:control.scene_settings.chunking` | Chunking | `cmd:scene.set_chunking` |
| `ui:control.scene_settings.lod` | Level of detail | `cmd:scene.set_lod` |
| `ui:control.scene_settings.delete` | Delete scene | `cmd:scene.delete` |

#### Wind zones list editor

The Wind zones section is the one home of the zone list (`environments/interaction-physics.md` section 2.2; `ui:menu.scene.wind` opens this section). The editor holds a draft of the whole `wind: [WindZone]` list as `PanelLocalState`; nothing is sent until Apply. The list has at most `MAX_WIND_ZONES` (16) rows, in the order of the stored list. The controls build only values that section 2.2 accepts:

| Identifier | Control | Input and range | Value written |
|---|---|---|---|
| `ui:control.scene_settings.wind.list` | Zone list, one row per zone, listbox model | row selection is panel-local focus; Up and Down move the row | the order of the rows is the order of `wind` |
| `ui:control.scene_settings.wind.add_zone` | Button `Add zone`, disabled at 16 zones with the reason "At most 16 wind zones" | none | appends a row with the new-zone defaults of section 2.2: `bounds` the scene extent over 0 to 64 m of height, `az` 90, `el` 0, speed 5, amplitude 0.25, period 4 and a drawn seed |
| `ui:control.scene_settings.wind.remove_zone` | Button `Remove`, disabled with no focused row | none | drops the focused row from the draft |
| `ui:control.scene_settings.wind.name` | Text field | `EnvName`, 1 to 64 UTF-8 bytes | the NFC-normalized text |
| `ui:control.scene_settings.wind.bounds` | Six number fields `min x, y, z`, `max x, y, z` | metres, finite, `min <= max` on each axis | `Aabb3 { min, max }` |
| `ui:control.scene_settings.wind.direction` | Two number fields `az` and `el` | `az` in `[0, 360)` degrees, `el` in `[-90, 90]` degrees | the unit vector of section 2.2 |
| `ui:control.scene_settings.wind.speed` | Number field | `[0, 60]` m/s | `speed_mps` |
| `ui:control.scene_settings.wind.gust_amplitude` | Number field | `[0, 1]` | `gust_amplitude` |
| `ui:control.scene_settings.wind.gust_period` | Number field | `[0.1, 600]` s | `gust_period_s` |
| `ui:control.scene_settings.wind.seed` | Integer field and the action `New seed` | `u64`; a value above `2^53 - 1` is held as a string | the integer; `New seed` draws a value and shows it, so the stored seed is always explicit |
| `ui:control.scene_settings.wind.apply` | Button `Apply` | none | one `cmd:scene.set_wind` carrying the whole draft list |

A field is checked on commit (`common.md` section 4.3): a value outside its range is not accepted into the draft, the field shows `err:panel.invalid_number` in its tooltip and names itself, and Apply stays disabled with the reason "Fix the field wind zone N, <field>" while any field is invalid. Apply is also disabled when the draft equals the stored list. An empty list is valid and removes all zones. A refusal that still arrives (`err:scene.wind_invalid` with `details.zone` and `details.field`, or `err:scene.limit_exceeded` with `details.field = "wind"`) is shown in the section with its code, and the row of the zone named by `details.zone` (its position in the sent list) is focused; the draft is kept. Editing a row sends nothing, and Add zone and Remove send nothing.

Focus rule of the zone list (panel-local focus, never a selection). The focused row is `None` when the panel opens the section and while the draft is empty. A click on a row, or Up and Down while the list has keyboard focus, move the focused row; the first Down with no focused row focuses row 1 and the first Up focuses the last row. `Add zone` appends the row and focuses it (the new last row, so with 2 rows it focuses row 3). `Remove` drops the focused row and focuses the row that now has its index, or the new last row when the removed row was the last, or `None` when the draft becomes empty. A refusal focuses the row it names. Focus changes send nothing.

Each section is applied by its own Apply control. Editing one section does not send another section's command.

### Selection

The scene is the document's active scene. The panel writes no selection.

### States

| State | Text |
|---|---|
| No scene (Empty) | "No scene is active. Create one from the project explorer." |
| No wind zones (Empty) | "No wind zones. Add zone adds the first one." |
| Refused by the owner | `<code> — <message>` in the section, with a Retry button; the draft is kept |
| Loading | "Loading..." after 150 ms (`common.md` section 2) in place of the section values |
| Stale | The section values keep the last `qry:scene.get` answer, with no text, until the answer for the new `AppState::epoch` arrives; an open draft is kept and sent only by its own Apply |
| Error | `scene.<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Apply with no change "No changes to apply"; Apply while a field is invalid "Fix the field wind zone N, <field>"; Add zone at 16 zones "At most 16 wind zones"; Remove with no focused row "Select a wind zone to remove" |

### Context menu

None beyond the section controls.

### Keyboard

Each section header is a disclosure control: Enter expands or collapses it; Tab moves through the section's fields in order.

Keymap context: the panel binds no chord of its own. Its keys are the shared keys of `common.md` section 7 (Enter on a section header expands or collapses it; Tab moves through the fields of a section; Up and Down move the focused wind zone row), and they are default bindings in the keymap context `Panel:ui:panel.scene_settings`; the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

Each section header names the section and whether it is expanded; each Apply control names the section it applies. Focus on a wind zone row announces "<name>, zone N of M" once per focus change, never per tick. A refusal announces its code assertively. An invalid field carries its reason in its tooltip and in the Apply text, so colour is not the only cue. Reduced motion: section expansion is instant, with no easing.

### Native and browser

Identical.

### REQ-UI-859 — One command per section
- **Statement:** Each section's Apply sends exactly one command of that section's group and carries the whole value of the group.
- **Priority:** must

#### AC-UI-859.1 — Section envelopes
- **Criterion:** Applying the Seed section sends one `cmd:scene.set_seed`; applying the Climate section sends one `cmd:scene.set_climate` with the whole climate value; editing a field without Apply sends zero envelopes; zero differences over the eight sections.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sections(8)].
do := [apply_seed_section(), apply_climate_section(), edit_field_without_apply()].
expect := [seed_apply_envelopes == [cmd:scene.set_seed()], climate_apply_envelopes == [cmd:scene.set_climate(whole_climate_value())], edit_without_apply_envelopes == 0, differences == 0].
```

### REQ-UI-860 — Delete names the scene
- **Statement:** Delete scene sends `cmd:scene.delete` only after a confirmation that names the scene and its object count; Cancel sends nothing.
- **Priority:** must

#### AC-UI-860.1 — Confirmed delete
- **Criterion:** For the scene meadow_scene with 212 objects, the confirmation reads "Delete meadow_scene and its 212 objects?"; Cancel sends zero envelopes; Confirm sends one `cmd:scene.delete`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene("meadow_scene", objects(212))].
do := [click("Delete scene…"), click("Cancel"), click("Delete scene…"), click("Confirm")].
expect := [confirmation_text == "Delete meadow_scene and its 212 objects?", envelopes_after_cancel == 0, envelopes_after_confirm == 1, envelope == cmd:scene.delete(scene("meadow_scene"))].
```

### REQ-UI-870 — The wind list is applied as one value
- **Statement:** The Wind zones editor sends one `cmd:scene.set_wind` carrying the whole zone list on Apply, sends nothing on any other action, and cannot produce a zone outside the ranges of `environments/interaction-physics.md` section 2.2.
- **Priority:** must

#### AC-UI-870.1 — One envelope per Apply
- **Criterion:** Starting from the stored zones A (`gust_east`) and B (`ridge`) with no focused row, Add zone appends a third row C and focuses row 3; editing the speed of row 3 (C) to 12 leaves A and B unchanged; focusing row 1 and pressing Remove drops A and focuses row 1, which is now B; pressing Apply sends exactly one `cmd:scene.set_wind` whose `wind` is [B, C] in that order with C's `speed_mps` equal to 12 and B equal to its stored value; the earlier actions sent zero envelopes; with 15 zones Add zone leaves 16 rows and is then disabled with the reason "At most 16 wind zones", and removing the focused last row of a 1-row draft leaves an empty draft with no focused row, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenario("two_zones", wind_zones(zone("gust_east"), zone("ridge")), focused_row(None())), scenario("fifteen_zones", zones_at(15)), scenario("one_row_draft", single_row_draft())].
do := [click("Add zone"), edit_speed(row(3), 12), focus_row(1), click("Remove"), click("Apply"), add_zone_at_fifteen(), remove_focused_last_of_one_row()].
expect := [added_row_count == 3, focused_after_add == row(3), zone_a_unchanged == true, zone_b_unchanged == true, focused_after_remove == row(1), focused_name_after_remove == "ridge", envelopes_before_apply == 0, envelopes_sent_on_apply == 1, envelope == cmd:scene.set_wind(wind([zone("ridge"), zone_c_with_speed(12)])), rows_at_fifteen_after_add == 16, add_zone_disabled_reason == "At most 16 wind zones", draft_after_removing_last == [], focused_after_empty == None(), differences == 0].
```

#### AC-UI-870.2 — Ranges and refusal display
- **Criterion:** Entering speed 61, gust amplitude 1.5, gust period 0.05, az 360 and el 91 each leaves Apply disabled with the field named and sends zero envelopes; a refusal `err:scene.wind_invalid` for the second zone of the list (`details.field` `speed_mps`) is shown in the section and focuses the second row, and the draft is unchanged, with zero differences over the five values.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [wind_zones(2), draft_with_stored_values()].
do := [enter_speed(61), enter_gust_amplitude(1.5), enter_gust_period(0.05), enter_azimuth(360), enter_elevation(91), refuse_second_zone("speed_mps")].
expect := [apply_disabled_after_each_invalid_value == true, field_named_after_each_invalid_value == true, envelopes_sent == 0, refusal_line == Err("scene.wind_invalid"), refusal_details_field == "speed_mps", focused_row_after_refusal == row(2), draft_unchanged == true, differences == 0].
```

### REQ-UI-1227 — Scene settings states, sizes and keymap context
- **Statement:** The scene settings panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and it binds no chord of its own in `Panel:ui:panel.scene_settings`.
- **Priority:** must

#### AC-UI-1227.1 — States, sizes and context
- **Criterion:** The group rectangle is 1580, 481, 340, 575 at 1920x1080, 1026, 481, 340, 263 at 1366x768 and the rail 1000, 56, 24, 560 at 1024x640 (overlay 200 by 560), at tolerance 0; with 16 wind zones Add zone is disabled with "At most 16 wind zones" and sends zero envelopes; the panel has zero chords of its own bound in `Panel:ui:panel.scene_settings` on the browser profile.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene("meadow_scene", wind_zones(16)), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), press("Add zone"), read_keymap_context_bindings()].
expect := [rect_1920 == (1580, 481, 340, 575), rect_1366 == (1026, 481, 340, 263), rail_1024 == (1000, 56, 24, 560), overlay_1024 == (200, 560), add_zone_disabled_text == "At most 16 wind zones", envelopes_sent == 0, own_chords_bound == 0].
```

### TEST-UI-859 — Section envelopes
- **Verifies:** AC-UI-859.1
- **Method:** ui-interaction

### TEST-UI-860 — Delete confirmation
- **Verifies:** AC-UI-860.1
- **Method:** ui-interaction

### TEST-UI-870 — Wind zones editor
- **Verifies:** AC-UI-870.1, AC-UI-870.2
- **Method:** ui-interaction

### TEST-UI-1227 — Scene settings states, sizes and context
- **Verifies:** AC-UI-1227.1
- **Method:** ui-interaction
