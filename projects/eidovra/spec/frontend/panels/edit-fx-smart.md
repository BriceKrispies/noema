# Clones, smart objects and corrections panels

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2106 and REQ-UI-2107. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/fx-smart.md`, `fx-bake.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Clones and smart objects (`ui:panel.fx_smart`)

Shows the source, status, frame mapping and usage of the active clone layer or smart object, and creates, relinks, refreshes, embeds and duplicates them. Linked files are read by the host (the boundary adapter), never by the panel; the panel only offers the pick and passes the bytes in the command.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_smart` | Clones and smart objects | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Clones and smart objects ------------------------------------------------+ 24
| Armour (Smart object, linked)                                              | 20
| Source: art/armour.pixel-editor            Status: Up to date                  | 24
|   [Refresh] [Relink...] [Embed]                                            | 28
+----------------------------------------------------------------------------+
| Frame mapping:  ( ) Fixed [ 1 ]  (o) Sync  ( ) Time [ 100 ] ms  Loop: Loop v| 24
+----------------------------------------------------------------------------+
| Used by: 3 instances, 1 clone                              [Show]           | 20
| [New clone] [Convert to smart object] [Place linked...] [Duplicate v]      | 28
+----------------------------------------------------------------------------+
```

Rows are `PROP_ROW_H` 24 px except the header and counts (`ROW_H` 20 px). Buttons are `FIELD_H` 24 px high; a status word has a 16 px icon (a status icon) and text, so state is never colour-only.

**Text table: ui:panel.fx_smart.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Doc)` | `"Open a sprite to see its clones and smart objects."` | `-` | `REQ-UI-2106` |
| 2 | `no_layer(Sel)` | `"Select a clone or smart object layer, or create one below."` | `-` | `REQ-UI-2106` |
| 3 | `loading(Status)` | `"Loading"` | `-` | `REQ-UI-2106` |
| 4 | `error(Status, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2106` |
| 5 | `not_clone(Layer)` | `"Only clone layers can be retargeted."` | `-` | `REQ-UI-2106` |
| 6 | `no_raster_selection(Sel)` | `"Select one or more raster layers to convert."` | `-` | `REQ-UI-2106` |
| 7 | `not_linked(Layer)` | `"Only linked smart objects can be refreshed, relinked or embedded."` | `-` | `REQ-UI-2106` |
| 8 | `not_smart_object(Layer)` | `"Only smart objects can be duplicated or have a frame mapping."` | `-` | `REQ-UI-2106` |
| 9 | `no_usage(Source)` | `"This source has no instances or clones."` | `-` | `REQ-UI-2106` |
| 10 | `status_is(Status, Missing)` | `"File not found: using the stored copy"` | `-` | `REQ-UI-2106` |
| 11 | `status_is(Status, Changed)` | `"The file changed on disk"` | `-` | `REQ-UI-2106` |
| 12 | `true` | `"Used by {count} {count, plural, one {instance} other {instances}}"` | `count (en-1)` | `REQ-UI-2106` |

Six states: ready (row 12), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 9), and the panel-specific states (rows 10 to 11).

### Data source

- `qry:smart.status` for the kind, source, status and frame mapping of the active layer.
- `qry:smart.usage` for the instance and clone counts of its source.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| New clone | `cmd:smart.clone_create` `{ source, include }` | A layer is active |
| Retarget source drop-down | `cmd:smart.clone_set` `{ source, include }` | The layer is a clone |
| Convert to smart object | `cmd:smart.create` `{ layers, name, keep_source }` | One or more raster layers are selected |
| Place linked | The host picks a file, reads it and sends `cmd:smart.link_create` `{ locator, bytes }` | Always |
| Refresh | The host rereads the file and sends `cmd:smart.link_refresh` `{ bytes }` | The layer is linked |
| Relink | The host picks a file and sends `cmd:smart.link_relink` `{ locator, bytes }` | The layer is linked |
| Embed | `cmd:smart.embed` `{ name }` | The layer is linked |
| Duplicate menu (Instance, Independent) | `cmd:smart.duplicate` `{ mode }` | The layer is a smart object |
| Frame mapping controls | `cmd:smart.set_frame_map` `{ frame_map }` | The layer is a smart object |
| Show usage | Local list of `qry:smart.usage`; clicking an entry selects the layer through `cmd:selection.set` | Usage count above 0 |

File picking and reading are host actions (`cmd:ui.export_pick_destination` is the save-side analogue); the panel sends the bytes it receives in the one command. A read failure is reported by the host as `err:platform.file_read_failed` inline and no command is sent.

### Selection

Reads the active layer through `qry:selection.get`; Show usage sets the layer selection through `cmd:selection.set`.

### States

| State | Text |
|---|---|
| No layer | row 2 of the text table |
| Linked file missing | Status row 10 of the text table with Relink offered |
| File changed | Status row 11 of the text table with Refresh offered; nothing refreshes by itself |
| Link refused | The refusal line of `err:smart.locator_invalid` inline |
| Cycle | The refusal line of `err:smart.cycle` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Refresh | `cmd:smart.link_refresh` | Linked |
| Relink | `cmd:smart.link_relink` | Linked |
| Embed | `cmd:smart.embed` | Linked |
| Duplicate as instance | `cmd:smart.duplicate` | Smart object |
| Duplicate as independent copy | `cmd:smart.duplicate` | Smart object |
| Bake to pixels | `cmd:fx.bake` | Clone or smart object (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |

### Keyboard

Keymap context: `Panel:fx_smart`, `Panel:fx_corrections` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Tab | Next control |
| Enter | Activate the focused button |
| Escape | Close an inline choice |

### Accessibility

The status is a `status` region named "Link status" that announces changes once; frame mapping is a `radiogroup`. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2106 — Link actions pass the host's bytes in one command
- **Statement:** Place linked, Refresh and Relink each send one command carrying the bytes the host read; the panel itself reads no file and refreshes nothing on its own.
- **Priority:** must

#### AC-UI-2106.1 — Refresh sends the bytes
- **Criterion:** With a linked smart object whose file changed on disk, Refresh sends one `cmd:smart.link_refresh` carrying the new file bytes (hash equal to the file's); no command is sent before the user activates Refresh.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("linked-smart-object"), file_changed_on_disk("art/armour.pixel-editor"), panel("ui:panel.fx_smart")].
do := [wait_frames(60), click("Refresh")].
expect := [commands_sent == ["cmd:smart.link_refresh"], bytes_hash_equals_file_hash == true, commands_before_click == 0].
```


## Corrections (`ui:panel.fx_corrections`)

Lists the hand corrections painted over generated, baked or effect output and shows which of them drifted because their source changed. Each drifted tile has an inline choice: keep, discard or keep and bake. Nothing is discarded without the user's choice.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_corrections` | Corrections | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Corrections ------------------------------------------ [Clear all] -----+ 24
| Layer       Cels   Tiles   Drifted                                        | 20
| Armour      3      12      2                                    [Review]   | 20
| Hair        1      4       0                                               | 20
+----------------------------------------------------------------------------+
| Armour, frame 2: tile (3, 1) drifted                                       | 20
|  [source thumb] [correction thumb]   ( ) Keep  ( ) Discard  ( ) Keep+bake  | 40
|                                              [Apply choice]                | 28
+----------------------------------------------------------------------------+
```

List rows `ROW_H` 20 px; thumbnails 32 by 32 px, nearest-neighbour; the choice row is `PROP_ROW_H` 24 px inside a 40 px block. Drift is shown by the word "drifted" and a status icon, not by colour alone.

**Text table: ui:panel.fx_corrections.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Doc)` | `"Open a sprite to see its corrections."` | `-` | `REQ-UI-2107` |
| 2 | `no_corrections(Layer)` | `"No corrections on this layer."` | `-` | `REQ-UI-2107` |
| 3 | `loading(Drift)` | `"Loading"` | `-` | `REQ-UI-2107` |
| 4 | `error(Drift, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2107` |
| 5 | `no_drifted_tile_focused(Tile)` | `"Focus a drifted tile to choose what happens to it."` | `-` | `REQ-UI-2107` |
| 6 | `correction_target_off(Target)` | `"Turn on the correction target to paint corrections."` | `-` | `REQ-UI-2107` |
| 7 | `none_drifted(Drift)` | `"No corrections have drifted."` | `-` | `REQ-UI-2107` |
| 8 | `true` | `"{count} {count, plural, one {tile} other {tiles}} drifted"` | `count (en-1)` | `REQ-UI-2107` |

Six states: ready (row 8), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 6), and the panel-specific states (row 7).

### Data source

- `qry:fx.correction_drift` for the layers, cels and tiles with corrections and their drift state.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Choice radio and Apply choice | `cmd:fx.correction_resolve` `{ frame, tiles, resolution }` | A drifted tile is focused (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Clear all (per layer) | `cmd:fx.correction_clear` `{ frames, rect, confirm_lose }` after the dry run shows the count | The layer has corrections |
| Review | Focuses the first drifted tile and shows it on the canvas; no command | A drifted tile exists |
| Paint correction (with the correction target on) | `cmd:fx.correction_paint` `{ frame, patch }` by the drawing tools | The correction target is on |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active layer through `qry:selection.get`; focused tile is panel-local.

### States

| State | Text |
|---|---|
| No corrections | row 2 of the text table |
| None drifted | row 7 of the text table |
| Resolve refused | The refusal line of `err:fx.no_drift` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Keep | `cmd:fx.correction_resolve` | Drifted tile focused (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Discard | `cmd:fx.correction_resolve` | Drifted tile focused (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Keep and bake | `cmd:fx.correction_resolve` | Drifted tile focused (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Clear corrections of this layer | `cmd:fx.correction_clear` | Layer has corrections (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |

### Keyboard

Keymap context: `Panel:fx_smart`, `Panel:fx_corrections` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between rows and tiles |
| K, D, B | Choose Keep, Discard, Keep and bake for the focused tile (this panel only) |
| Enter | Apply the choice |

### Accessibility

The tile list is a `list` named "Drifted tiles"; the choice is a `radiogroup`; the result of Apply is announced once. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2107 — Drift never discards without a choice
- **Statement:** A drifted correction stays in the document until the user applies Keep, Discard or Keep and bake; Apply sends one `cmd:fx.correction_resolve` with the chosen resolution for the focused tiles.
- **Priority:** must

#### AC-UI-2107.1 — Resolve
- **Criterion:** With 2 drifted tiles focused and Discard chosen, Apply sends one `cmd:fx.correction_resolve` with `resolution` `Discard` and both tiles; before Apply, the correction cel hash is unchanged; with Keep the cel hash is unchanged after Apply.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("drifted-corrections"), panel("ui:panel.fx_corrections")].
do := [focus_tiles(2), choose("Discard"), click("Apply choice")].
expect := [commands_sent == ["cmd:fx.correction_resolve"], resolution == "Discard", tiles_in_command == 2, correction_hash_unchanged_before_apply == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.clone` | New clone layer | `cmd:smart.clone_create` | — | `layer_selected` | — | Creates a clone of the active layer above it. |
| `ui:menu.layer.convert_to_smart_object` | Convert to smart object | `cmd:smart.create` | — | `layer_selected` | — | Moves the selected layers into an embedded smart object. |
| `ui:menu.file.place_linked` | Place linked smart object... | `cmd:smart.link_create` | — | `sprite_active` | — | Reads a file chosen by the host and places it as a linked smart object. |

Requested for the Layer and File menus of `application-shell/menus-file-edit-view-image-layer-select.md`.

## Tests

### TEST-UI-2106 — Link actions pass the host's bytes in one command
- **Verifies:** AC-UI-2106.1
- **Method:** ui-interaction

### TEST-UI-2107 — Drift never discards without a choice
- **Verifies:** AC-UI-2107.1
- **Method:** ui-interaction

