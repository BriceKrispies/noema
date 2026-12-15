# External files

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1470 to REQ-UI-1471. Window arrangement: `workspaces/asset-management.md`.

## ui:panel.scene_external_changes — External files

Lists the files the project is linked to (linked images, smart objects, 3D models, audio, reference images) with their state, and resolves a changed or missing file: reload, keep the project's version, relink, detach. Detection is described in `persistence/external-changes.md`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- External files: 5 links, 1 modified ---------------------------- [check now] [+ link] 24
| [!] Modified  hero.psd        smart object   used by 2     policy [ask v]   [Reload] [Keep]| 24
| [ ] Synced    rock.png        linked image   used by 1                                       | 24
| [x] Missing   tree.glb        3D model       used by 4     [Relink...] [Detach]              | 24
+------------------------------------------------------------------------------------------------+
```

- Rows 24 px (`PROP_ROW_H`) because they hold actions: state mark (16 px with text), file name, kind, holder count, change policy drop-down and the actions allowed by the state. A banner row (28 px, `warning` surface with text and icon) appears above the list when a file with policy Ask is Modified: "hero.psd changed on disk".

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.asset_management` (`workspaces/asset-management.md` §2): the group "Left bottom" with the tabs `scene_asset_catalog` and `scene_external_changes`. The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920×1080 | 40, 701, 380, 355 | Body 331 px high, less the 24 px panel header, gives 307 px for the list: 12 rows of 24 px, or 11 rows with the 28 px banner. All columns. |
| 1366×768 | 40, 624, 380, 120 | Body 96 px high, less the 24 px header, gives 72 px: 3 rows of 24 px. All columns; the list scrolls and the banner row scrolls with it. |
| 1024×640 | rail 40, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high. Kind and policy hide behind a details row of each link. |

### Data source

- `qry:external.links` (state, holders, observation, current hash).

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Check now | Ask the host to observe and re-hash the files | `cmd:external.check` |
| + link | Create a link to a file chosen in the file dialog | `cmd:external.link_set` |
| Policy drop-down | Set Ask, AutoReload or Silent | `cmd:external.link_set` |
| Reload, Keep mine, Relink…, Detach | Resolve the file | `cmd:external.resolve` |
| Remove link (context) | Remove a link no holder uses | `cmd:external.link_remove` |
| Used by count | Select the holders | `cmd:selection.set` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

Rows are panel-local. The Used by count selects the holder entities (`SelectionTarget` of their kind) with `cmd:selection.set`.

Virtualization: a project can link more than 200 files. The rows render only the `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8 above and below, `common.md` §9.2), with the fixed 24 px row height. The list is limited to 65 536 rows (`common.md` §9.3); a larger result shows "Showing the first N. Refine the search." in the panel error region.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no links | "No linked files. Add one with + link." |
| Loading | "Loading..." in the list area, shown after 150 ms (`common.md` §2) |
| Checking | Text "checking" with a progress mark on the rows being hashed; Cancel is not offered (hashing is short) |
| Stale | "Stale: the states shown are from the last check. Check now re-reads them." Shown while the rows were read before the most recent check or poll has finished, and cleared when `qry:external.links` answers at the current epoch |
| Unreadable | The file cannot be read (permission or lapsed handle) with a Grant access button that uses the platform file dialog (`eff:PickFile`) |
| Reload failed | `external.reload_failed — the file does not import` with the reason; the project is unchanged |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Reload, Keep mine | "The link is not modified." |
| Relink… | "Only a modified, missing or unreadable link can be relinked." |
| Remove link | "A holder still uses this link." |
| Reveal in file manager | "Not available in the browser." |
| Used by count | "No holders." |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Reload | `cmd:external.resolve` | the link is Modified |
| Keep mine | `cmd:external.resolve` | the link is Modified |
| Relink… | `cmd:external.resolve` | the link is Modified, Missing or Unreadable |
| Detach | `cmd:external.resolve` | always |
| Remove link | `cmd:external.link_remove` | no holder uses it |
| Reveal in file manager | none (`eff:OpenExternal`) | native build, the location is known |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Up and Down move rows, R reloads, K keeps mine, L relinks, Delete removes an unused link, F5 checks now. F5 is reserved by the browser, so the browser profile binds Check now to Mod+Alt+R and binds nothing to F5.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.scene_external_changes` (ADR-1515), and the workspace context `Workspace:ui:ws.asset_management` shares none of them. Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context. R, K and L act only while a row has focus, so they do not capture typing in the search or name fields. No other reserved chord (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, Ctrl+L, Ctrl+Shift+N) is used.

### Accessibility

A `table` with row headers; the state is in the row's accessible name ("hero.psd, modified, used by 2"). The table's name is "External files, <N> links, <M> modified".

- Selection: moving the focused row announces nothing; the Used by count announces "Selected <N> holders" once when pressed.
- The banner is an alert region announced once per change of its text, not on each check. A failed reload is announced through the `assertive` live region with its error line (`common.md` §11).
- Non-colour cues: each state has a text label ("Modified", "Synced", "Missing", "Unreadable") and a distinct mark shape (a `!` mark for modified, a blank square for synced, an `x` for missing).
- Reduced motion: the checking progress mark is a text and shape cue with no animation; the banner appears instantly.

### Native and browser

On the browser build, a link location is a host handle granted by the user; "Grant access" re-prompts when the permission lapsed, and Reveal in file manager is not offered. Checking uses polling every 2,000 ms while the page is visible (`persistence/external-changes.md` §3).

### REQ-UI-1470 — External file resolution
- **Statement:** The panel resolves a changed file only through `cmd:external.resolve` with the chosen resolution, never changes content on detection, and shows import failures without changing the project.
- **Priority:** must

#### AC-UI-1470.1 — Detection changes nothing
- **Criterion:** A Modified file with policy Ask shows the banner and the actions and sends zero envelopes until the user acts.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [link_with_policy("ask"), file_modified()].
do := [open_panel(), wait_ms(1000)].
expect := [banner_shown == true, envelopes == 0].
```

#### AC-UI-1470.2 — Resolutions
- **Criterion:** Reload, Keep mine, Relink and Detach each send one `external.resolve` envelope with `Reload`, `KeepProject`, `Relink` and `Detach`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [four_modified_links()].
do := [press_on_row(1, reload()), press_on_row(2, keep()), press_on_row(3, relink("b.png")), press_on_row(4, detach())].
expect := [envelope_resolutions == ["Reload", "KeepProject", "Relink", "Detach"]].
```

#### AC-UI-1470.3 — Failure shown
- **Criterion:** `err:external.reload_failed` is shown with its reason and the link stays Modified.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [link_modified(), corrupt_file()].
do := [press(reload())].
expect := [error_line_code == "external.reload_failed", link_state == "Modified"].
```

### REQ-UI-1471 — External files layout
- **Statement:** The rows, banner and actions match the wireframe, and state is shown by text and mark, not colour alone.
- **Priority:** must

#### AC-UI-1471.1 — Layout golden
- **Criterion:** The panel with a modified, a synced and a missing link and the banner matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_external_changes"), three_links(), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1471.1")).
tolerance := exact.
```

#### AC-UI-1471.2 — State cues
- **Criterion:** Each row has a text state and a distinct mark shape; with colour removed the three states remain distinguishable.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [three_links()].
do := [render_without_colour()].
expect := [distinct_shapes == 3, state_text_present == true].
```

### REQ-UI-1241 — External files states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.scene_external_changes` with no browser-reserved chord bound in the browser profile.
- **Priority:** must

#### AC-UI-1241.1 — States, sizes and context
- **Criterion:** The states no_links, loading, checking, stale, unreadable and reload_failed render the exact texts of the States table (string equality, 6 of 6); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 40,701,380,355, 40,624,380,120 and rail 40,56,24,560 with overlay 200 wide and 560 high, at tolerance 0; the chords Up, Down, R, K, L, Delete and Mod+Alt+R are bound in `Panel:ui:panel.scene_external_changes` and F5 is bound in the browser profile zero times.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_external_changes"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_links", "loading", "checking", "stale", "unreadable", "reload_failed"]), read_group_rects(), read_keymap_context(["Up", "Down", "R", "K", "L", "Delete", "Mod+Alt+R", "F5"])].
expect := [state_texts == table_texts, group_rects == [[40, 701, 380, 355], [40, 624, 380, 120], [40, 56, 24, 560]], overlay_1024 == [200, 560], keymap_context == "Panel:ui:panel.scene_external_changes", browser_f5_bound == 0].
```

### TEST-UI-1241 — External files states, sizes and keymap context
- **Verifies:** AC-UI-1241.1
- **Method:** ui-interaction

### TEST-UI-1470 — External file resolution
- **Verifies:** AC-UI-1470.1, AC-UI-1470.2, AC-UI-1470.3
- **Method:** ui-interaction

### TEST-UI-1471 — External files layout
- **Verifies:** AC-UI-1471.1, AC-UI-1471.2
- **Method:** ui-interaction
