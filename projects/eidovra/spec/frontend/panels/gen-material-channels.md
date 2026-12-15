# Material channels

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_material_channels` (left-dock panel, the left top group of `ui:ws.material_lighting`). Requirements REQ-UI-1200 and REQ-UI-1409. Domain specification: `rendering/material-lighting.md` sections 2, 3 and 6. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_material_channels` | Material channels | left | yes | yes | `panels/gen-material-channels.md` |

## 1. Purpose

Creates and maintains the material group of a sprite (colour layer plus normal, height, depth, emission, roughness, metallic, occlusion and custom channel layers), shows each channel in its own visualisation mode, paints with the linked brush, generates supporting maps and exports channels with the colour layout.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Material channels ------------------------------------------- [x] --+ 24
| Group [ hero v ] [+ New] [Delete]   Sync [Full v]  In sync: yes       | 24
+----------------------------------------------------------------------+
| View: [Colour][Normal][Height][Depth][Emission][Rough][Metal][AO][+]  | 24
|        [Split v]                                                      |
+----------------------------------------------------------------------+
| (eye) Normal      layer hero_n   Gray/RGB  [Generate v]  [x]          | 20
| (eye) Height      layer hero_h   Gray8     [Generate v]  [x]          | 20
| (eye) Emission    layer hero_e   Gray8     [Generate v]  [x]          | 20
+----------------------------------------------------------------------+
| Linked brush [on]  Height [ 40 ]  Normal tilt [ 30 ] angle [ 90 ]     | 24
| Pixel 12,9: idx 7  N (0.10,0.70,0.71)  H 40  E 0  R 200  M 0  AO 255  | 20
+----------------------------------------------------------------------+
| [Export channels...]                                                  | 24
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Group row | 24 | `control_fill` |
| View strip | 24 per row, buttons `control_slot_h`, wraps at narrow width | active `accent` underline |
| Channel rows | `ROW_H` 20, eye 16 (hit 22), kind 96, layer name flexible | `panel`, kind swatch from the icon palette slot |
| Brush row | 24 | `control_fill` |
| Pixel read-out | 20, `numeric_small` | `text_secondary` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

Workspace `ui:ws.material_lighting` (`workspaces/material-lighting.md` section 2): the left top group, tabs `gen_material_channels` and `materials`. The panel body is the group rectangle below its 24-point tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 40, 56, 300, 460 | Body 436 high. All regions of the layout above, in order. Channel row: eye 16, kind 96, layer name 188 (flexible). |
| 1366 x 768 | 40, 56, 300, 460 | Same as 1920 x 1080: the group does not change size at this window. |
| 1024 x 640 | 64, 56, 200, 560 | Docked, not a rail: 200 wide is above `PANEL_MIN_W` 180. Body 536 high. Layer name 88 wide (78 when the scrollbar shows). The view strip wraps to more 24-point rows. |

## 3. Data sources

- `qry:channel.list`, `qry:channel.inspect_pixel` (pointer rest of 150 ms over the canvas), `qry:channel.export_plan`, `qry:lighting.preview_get`.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| New group (colour layer, channel checklist, depth range) | `cmd:channel.group_create` | a sprite is open and the colour layer is not in a group | Channel layers created, one per checked kind; refusals `err:channel.layer_in_group`, `err:channel.duplicate_kind`, `err:channel.invalid_custom` |
| Delete group | `cmd:channel.group_delete` | group exists | Optional "Delete channel layers" checkbox |
| + (add channel), x (remove channel) | `cmd:channel.add`, `cmd:channel.remove` | group exists | Layer added or removed (the layer is kept unless the box is checked) (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Sync selector | `cmd:channel.set_sync` | group exists | Switching to Full refuses when out of sync (`err:channel.out_of_sync`) |
| View buttons, Split | `cmd:channel.view_set` | group exists | Session visualisation (colour, a channel, normal as colour, height as grey, depth false colour, lit composite, split) |
| Eye toggles | `cmd:layer.set_properties` on the channel layer visibility | channel layer exists | Per-layer visibility (one entry) |
| Generate menu per channel (methods of `material-lighting.md` section 3.3), mode Replace or FillUnpainted | `cmd:channel.generate` | sources of the method are present | Channel written for the chosen frames; one entry; reports pixels changed (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Linked brush toggle and values | `local:linked_brush` (session tool option); strokes write cels through the brush commands of the pixel editor | always | One stroke writes colour and every listed channel in one history entry |
| Export channels | `qry:channel.export_plan` then `cmd:channel.export` | group exists | Plan dialog lists files, encodings and the shared layout; confirm sends the command |
| Pixel read-out | `qry:channel.inspect_pixel` | pointer over the canvas | Values decoded: normal as a unit vector |

## 5. Selection

The active layer is the channel layer being drawn on; selecting a channel row makes its layer active through `cmd:selection.set` of the layer. The colour layer remains the group anchor.

## 6. States

| State | Text and placement |
|---|---|
| No sprite | "Open a sprite to add channels." |
| No group | "This sprite has no material channels." with New group |
| Out of sync | Header badge "Out of sync" in `error` and the first offending layer and frame; Sync cannot be set to Full |
| Generating | Row progress for jobs over 4 194 304 pixels, with the text "Generating <kind>..." on the row |
| Missing source | Generate item disabled with the tooltip naming the missing channel (`err:channel.source_missing`) |
| Loading | "Loading..." in the channel list area, shown after 150 ms (`common.md` section 2, rule 1); the group row stays visible |
| Error | Query error: `code — message` on the error line (20 px) at the bottom of the panel, with a Retry button that re-issues the query. Command error: `code — message` on the same line; the panel value is unchanged and there is no Retry |
| Stale | Not applicable: the channel list is keyed by `AppState::epoch` (`common.md` section 4.1) and re-reads after every command, so no stale text is shown |
| Partial | Not applicable: a group holds at most 16 channels (`rendering/material-lighting.md` section 3.1) and the list is not paged, so it is never partial |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` section 7).

| Control | Disabled when | Reason text |
|---|---|---|
| New group | no sprite is open | "Open a sprite to add channels." |
| New group | the colour layer is already in a group | "The colour layer is already in a group." |
| Delete group, +, x, Export channels | the sprite has no group | "Create a group with New group first." |
| Sync selector set to Full | the group is out of sync | "Out of sync at <layer>, frame <n>. Fix it before setting Full." |
| Generate (one channel) | the method's source is missing | "Missing source: the <kind> channel is not in this group." |

### Virtualization

Not applicable. The channel list shows the layers of one group, at most 16 (`rendering/material-lighting.md` section 3.1), far below the 200 rows of `common.md` section 9.2, so every row is rendered. The view strip is a fixed set of buttons.

## 7. Interactions

- Channel visualisation never changes pixels. The colour layer stays visible in Split.
- Moving, resizing, linking and frame operations on any layer of a group apply to all (`material-lighting.md` section 3.1); the history entry names the group.
- A normal brush stroke writes a renormalised quantised normal (`section 2.2`); the read-out shows the decoded vector.
- FillUnpainted never changes a pixel that differs from the neutral value of the channel.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Show only this channel | `cmd:channel.view_set` | row |
| Generate... | `cmd:channel.generate` | row (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Remove channel | `cmd:channel.remove` | row (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Export this channel | `cmd:channel.export` | row |

## 9. Keyboard and focus

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| 1 to 9 (canvas focused, Alt held) | Show colour, then the channels in row order |
| Alt+B | Toggle linked brush |
| Alt+Up, Alt+Down | Move channel focus |

Focus order: group row, view strip, channel rows, brush row, export button.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

Keymap context: the chords the panel owns (Alt+Up and Alt+Down) are default bindings of commands in the keymap context `Panel:ui:panel.gen_material_channels`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. Alt+1 to Alt+9 and Alt+B are bindings of the workspace context `Workspace:material_lighting` (`workspaces/material-lighting.md` section 9), so their conflict domain is that context and `Global`; the browser profile binds Alt+Shift+1 to Alt+Shift+9 in place of Alt+1 to Alt+9. The shared keys of `common.md` section 7 are not repeated here. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Channel list | role `listbox`; row name "<kind>, layer <name>, visible or hidden" | Announces generation results "<n> pixels changed" |
| View button | role `radio`, name "View <kind>" | Announces the mode |
| Sync badge | role `status` | Announces out of sync with layer and frame |
| Pixel read-out | role `status` | Reads the values on keyboard cursor move |

Selecting a channel row announces "<kind>, layer <name>" once; toggling the eye announces "visible" or "hidden" once. Nothing is announced per tick of the Generating progress; only the result line is announced when generation ends. Every colour-coded state has a non-colour cue: "Out of sync" is the badge text, a missing source is a disabled control with its reason as text, and every error is the text line. Reduced motion: no easing and no transition on the view strip or on the Split change, which take effect at once, and the Generating progress shows its value without animation.

## 11. Native and browser

Identical.

### REQ-UI-1409 — Channel edits use channel commands

- **Statement:** Group, channel, sync, generation and export controls send exactly `cmd:channel.group_create`, `cmd:channel.group_delete`, `cmd:channel.add`, `cmd:channel.remove`, `cmd:channel.set_sync`, `cmd:channel.generate`, `cmd:channel.export` and visibility edits `cmd:layer.set_properties`; view changes send `cmd:channel.view_set` and no history entry.
- **Priority:** must

#### AC-UI-1409.1 — View changes leave history alone

- **Criterion:** Switching the view 8 times sends 8 `cmd:channel.view_set` envelopes, appends 0 history entries and leaves the document hash unchanged; creating a group with 2 channels sends 1 `cmd:channel.group_create` and appends 1 entry.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite-3-frames-body")].
do := [switch_view(8), create_group(["Normal", "Height"])].
expect := [view_envelopes == 8, history_entries_during_views == 0, document_hash_unchanged_during_views == true, group_create_envelopes == 1, history_entries_added_by_group == 1].
```

### REQ-UI-1200 — Material channels states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle at each window size is the Window sizes table, and its own chords are bindings in the keymap context `Panel:ui:panel.gen_material_channels`.
- **Priority:** must

#### AC-UI-1200.1 — States, sizes and context

- **Criterion:** The six states no_sprite, no_group, out_of_sync, missing_source, loading and error render the exact texts of the States table (6 of 6 by string equality); the five disabled reasons of the Disabled controls table render as tooltip text (5 of 5); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 40,56,300,460, 40,56,300,460 and 64,56,200,560 at tolerance 0; Alt+Up and Alt+Down are bound in `Panel:ui:panel.gen_material_channels`, and Alt+B is bound there zero times.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite-3-frames-body"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_sprite", "no_group", "out_of_sync", "missing_source", "loading", "error"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Alt+Up", "Alt+Down", "Alt+B"])].
expect := [state_texts == table_texts, disabled_reason_texts == 5, group_rects == [[40, 56, 300, 460], [40, 56, 300, 460], [64, 56, 200, 560]], keymap_context == "Panel:ui:panel.gen_material_channels", alt_b_in_panel_context == 0].
```

### TEST-UI-1409 — Material channels

- **Verifies:** AC-UI-1409.1
- **Method:** ui-interaction

### TEST-UI-1200 — Material channels states, sizes and keymap context

- **Verifies:** AC-UI-1200.1
- **Method:** ui-interaction
