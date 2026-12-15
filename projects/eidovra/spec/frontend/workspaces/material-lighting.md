# ui:ws.material_lighting — Material channels and lighting workspace

Area `UI`. Index: [index.md](index.md). Identifier blocks REQ-UI-1100 to 1105 (this file) and REQ-UI-1413 (the generation slice's walkthrough requirement). Mockup: [../mockups/x-material-lighting.svg](../mockups/x-material-lighting.svg) (the `x-` file stays until the architecture agent merges it into the mockup index, request R-3 of `tools/eidovra-spec/requests-WG-6849-uib-b.md`). Shared rules: [shared-rules.md](shared-rules.md). Domain: `rendering/material-lighting.md` (channels, lights, bake) and `architecture/derived-content.md` §6 (bake and correction model). This file defines no domain rule and no command.

## 1. Purpose

Paint and generate the supporting channels of a sprite (normal, height, depth, emission, roughness, metallic, occlusion and custom channels) in sync with its colour layer; preview the sprite or a scene under adjustable lights without changing the artwork; bake lighting into a new editable pixel layer; export channels and synchronised sheets. It serves the brief scenario step "add non-destructive effects and material maps" and "preview the character under different scene lighting" (brief section 10, steps 5 and 10).

It never edits pixels itself (every stroke is a pixel-editor cel write), never stores a light of its own (lights are presets of `qry:lighting.preset_list` or scene light objects), and holds no selection of its own (CL-W-22). Palettes, brushes, layers and the timeline are the drawing workspace's panels reached by `cmd:workspace.activate` (CL-W-25).

## 2. Default panel arrangement

The default tree is `preset(material_lighting)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (ADR-1509). Groups in tree order, in the notation of [shared-rules.md](shared-rules.md): the left dock `H[a=300, b=*]`, `V[a=460, b=*]`, holding the group `Tabs(0)[ui:panel.gen_material_channels, ui:panel.materials]` above the group `Tabs(0)[ui:panel.asset_browser, ui:panel.palettes]`; the centre column `V[a=*, b=240]` holding the Document group `DOC[ui:panel.viewport]` above the group `Tabs(0)[ui:panel.gen_lighting, ui:panel.log]`; and the right dock `H[a=*, b=340]`, `V[a=480, b=*]`, holding the group `Tabs(0)[ui:panel.lights, ui:panel.properties]` above the group `Tabs(0)[ui:panel.gen_bake, ui:panel.performance, ui:panel.revision_history]`.

Primary panel (focus on open): `ui:panel.gen_material_channels`. Panels that exist but are opened with `cmd:panel.open`: `ui:panel.gen_camera_presets`, `ui:panel.render_bindings`, `ui:panel.layer_hierarchy`, `ui:panel.timeline`. The viewport is one panel with two panes in the split mode (section 4).

Shared panels and their sections here (CL-W-26): `ui:panel.properties` opens on its Material and lighting section (`application-shell/arch-workspace-system.md` section 4, order 5); `ui:panel.asset_browser` opens filtered to material groups and lighting presets; `ui:panel.palettes` is the same panel as in the drawing workspace.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(material_lighting)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Material channels and materials | 48, 56, 300, 460 | 48, 56, 300, 460 | 72, 56, 200, 560 |
| Asset browser and palettes | 48, 521, 300, 535 | 48, 521, 300, 223 | rail: 48, 56, 24, 560 |
| DOC group | 353, 56, 1222, 755 | 353, 56, 668, 443 | 277, 56, 518, 435 |
| Viewport | 353, 80, 1222, 731 | 353, 80, 668, 419 | 277, 80, 518, 411 |
| Lighting and log | 353, 816, 1222, 240 | 353, 504, 668, 240 | 277, 496, 518, 120 |
| Lights and properties | 1580, 56, 340, 480 | 1026, 56, 340, 480 | 800, 56, 200, 560 |
| Bake, performance and revision history | 1580, 541, 340, 515 | 1026, 541, 340, 203 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 300 − 340 = 1222`; DOC height `995 − 240 = 755`; left groups 460 and `995 − 460 = 535`; right groups 480 and `995 − 480 = 515`.
- 1366×768: no collapse step. Centre width `1308 − 640 = 668`; DOC height `683 − 240 = 443`, so the viewport is 419 high, above the 320 floor and no floor step applies; left groups 460 and `683 − 460 = 223`; right groups 480 and `683 − 480 = 203`. No clamp applies (each first group is at most `683 − 120 = 563`).
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `976 − 24 − 200 − 5 − 5 − 200 − 24 = 518`; DOC height `560 − 120 − 5 = 435`. Splitters x 272 to 277, x 795 to 800, y 491 to 496. The viewport is 518 × 411, above the 480×320 floor.
- Tab fit: the first right group holds two tabs and the second three (Bake and links, Performance profiling, Revision history, about 300 points of strip at 12-point text), so no tab overflows at 340 points; at 200 points the group scrolls its strip with the two 20-point buttons of `docking.md` section 6.

## 3. Toolbar contents

- **Tool-options bar**, left to right: Channel view (segmented: Colour, Channel, Split, Lit; `cmd:channel.view_set`), Active channel selector (`local:active_channel`, the paint target; a session value), Linked brush toggle (`local:linked_brush`), Preview toggle (`cmd:lighting.preview_set`), Preset selector (`cmd:lighting.preview_set` with the preset), Time field (`cmd:lighting.preview_set` with `time`), Generate maps (`cmd:channel.generate`), Bake lighting (`cmd:lighting.bake`), Export channels (`cmd:channel.export`). A disabled item shows its reason as text next to it.
- **Tool strip:** the pixel tools of the drawing workspace in the same order (the 23-tool strip is unchanged), plus the four channel tools Normal brush, Bevel, Dome stamp and Level appended after Zoom; the appended tools are tools of this workspace only (CL-W-23 applies to the drawing workspace, not to this one).
- **Status bar:** active channel, channel count of the group out of the limit, light count, preview cost in milliseconds (`qry:lighting.preview_get`), and the text "original artwork unchanged" while the preview is on.

## 4. Task-specific tools

| Tool or control | Issues | Preview rule |
|---|---|---|
| Normal brush, Bevel, Dome stamp, Level | the pixel editor's cel write commands on the channel layer, one entry per stroke (`pixel-edit.md` section 4) | the channel pane shows the stroke live; the linked brush mirrors the stroke to the other channels of the group at the same pixels |
| Light handle (point, spot position; sun arrow) | `cmd:lighting.preview_set` with `LightOverride` while dragging, `cmd:lighting.preset_update` on release | live lit pane; one history entry on release; Escape restores and sends nothing |
| Split view | `local:split_mode` (session) | left pane channel view, right pane lit view; zoom and pan are synchronised through `cmd:viewport.sync_set` |
| Compare to plain artwork | `cmd:viewport.compare_set` | session |
| Pixel inspector | `qry:channel.inspect_pixel`, `qry:lighting.evaluate_pixel` | follows the pointer after a 150 ms rest |

Lighting preview, split view and compare are session state; none of them appends a history entry or changes a document value (`INV-REN-1421`).

## 5. Components

```
MaterialLightingWorkspace
├─ ToolOptionsBar: ChannelView, ActiveChannel, LinkedBrush, PreviewToggle, PresetSelect, TimeField, Generate, Bake, Export
├─ ToolStrip (pixel tools + Normal brush, Bevel, Dome stamp, Level)
├─ DockArea
│  ├─ GenMaterialChannels / Materials
│  ├─ AssetBrowser / Palettes
│  ├─ Viewport (channel pane | lit pane, light handles, pixel inspector)
│  ├─ GenLighting / Log
│  ├─ Lights / Properties
│  └─ GenBake / Performance / RevisionHistory
└─ StatusBar
```

## 6. Interaction state diagram (main task: preview a preset and bake it)

Preview: `PreviewOff` → (Preview toggle, `cmd:lighting.preview_set`) `PreviewOn` (session) → (light handle press) `Dragging` (live `LightOverride`; no entry) → (release) `PreviewOn` with one `cmd:lighting.preset_update`; Escape in `Dragging` returns to `PreviewOn` and sends nothing. Bake: `Idle` → (Bake lighting) `Queued` (an `Effect::Job`, `shared-rules.md` job policy) → `Running` (progress from `qry:job.get`) → `Done` (a new layer or frames) or `Failed` (code shown, previous result kept) or `Cancelled` (`cmd:job.cancel`, the document equals its state before the command). A commit while `Running` makes the state `Dirty` without cancelling. The preview state is separate from the bake state and is never `Dirty`.

Session or document: channel view, active channel, split mode, linked brush, preview, preset choice, time and handles are session; channel and preset edits, bake and export are document commands.

## 7. Operations

- **Channels.** A group exists per colour layer (`cmd:channel.group_create`); channels are added or removed (`cmd:channel.add`, `cmd:channel.remove`) and synchronised (`cmd:channel.set_sync`). A channel generated from another keeps the painted pixels on regeneration through the correction model of `architecture/derived-content.md` §6; the Regenerate control names the count of kept pixels before it runs (`qry:channel.export_plan` is the read for export; the count of kept pixels is part of the `cmd:channel.generate` result and is shown on the control as text).
- **Lighting.** Presets are created, edited and deleted with `cmd:lighting.preset_create`, `cmd:lighting.preset_update` and `cmd:lighting.preset_delete`; a preset in use by a baked layer is refused with `err:lighting.preset_in_use`.
- **Bake.** `cmd:lighting.bake` writes a new layer or frame range and never touches an existing layer (`REQ-REN-1428`); `cmd:lighting.rebake` re-bakes from the changed preset and keeps manual corrections of the baked layer (`architecture/derived-content.md` §6.5); a conflict (a corrected pixel whose source changed) is an inline choice in `ui:panel.gen_bake`, never a dialog.
- **Export.** `cmd:channel.export` after `qry:channel.export_plan`; the plan lists files, sizes and any loss. Loss is shown before the command is sent (`ui:ws.export_compilation` holds the full loss report).

## 8. Event to command mapping

| Event | Command or query | Undo |
|---|---|---|
| Create group, add or remove channel, toggle sync | `cmd:channel.group_create`, `cmd:channel.add`, `cmd:channel.remove`, `cmd:channel.set_sync` | one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Paint a channel stroke | the pixel editor's cel write commands | one entry per stroke |
| Generate a map | `cmd:channel.generate` | one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Channel view buttons, split, compare | `cmd:channel.view_set`, `cmd:viewport.compare_set`, `cmd:viewport.sync_set` | none |
| Preset create, edit, delete | `cmd:lighting.preset_create`, `cmd:lighting.preset_update`, `cmd:lighting.preset_delete` | one entry |
| Preview toggle, preset choice, time scrub, handle drag | `cmd:lighting.preview_set` | none |
| Handle release | `cmd:lighting.preset_update` | one entry |
| Bake, rebake | `cmd:lighting.bake`, `cmd:lighting.rebake` | one entry on commit |
| Cancel a running bake | `cmd:job.cancel` | none (the document equals its prior state) |
| Export channels | `qry:channel.export_plan`, `cmd:channel.export` | none |
| Select a scene light | `cmd:selection.set` | none |
| Activate another workspace | `cmd:workspace.activate` | none |

MCP-only operations (no control here): none. Every operation above is a generated MCP tool of its namespace.

## 9. Focus and keyboard

- Opening the workspace focuses `ui:panel.gen_material_channels`. Focus order: tool-options bar, tool strip, left top group, left bottom group, viewport, centre bottom group, right top group, right bottom group (`application-shell/focus-and-keyboard.md`).
- Keymap context `Workspace:material_lighting` holds the defaults (rebindable with `cmd:prefs.keymap_bind`; conflict domain: this context and `Global`): Alt+1 to Alt+9 show the colour layer and channels 1 to 8, Alt+L toggles the preview, Alt+B toggles the linked brush, Alt+S toggles split view, Alt+G generates the active channel. Panel chords are in each panel file under `Panel:<id>`. No chord is added to `Global` or `Canvas` (`REQ-UI-2207`).
- Browser profile: Alt+1 to Alt+9 switch browser tabs on some hosts; the browser profile binds Alt+Shift+1 to Alt+Shift+9 instead and Alt+L, Alt+B, Alt+S, Alt+G stay.
- Escape cancels a drag, then closes an inline editor; it never leaves the workspace.

## 10. Responsive behaviour

Collapse follows `index.md` section 10. At `W` compact (1024 to 1279) steps 1, 2 and 4 apply: both docks are 200 wide, the asset browser and palettes group and the bake group become 24-point rails whose panels open as 200 × 560 overlays, tool labels hide. At `H` minimal (640 to 719) step 3: the lighting group is 120 high and the time tracks scroll. At 1366×768 no step applies. The floor rule holds at all three sizes (section 2).

## 11. Native and browser

Identical in structure. The live lit pane uses the GPU path and shows the approximate marker when the GPU path is not exact (`rendering/material-lighting.md`); bake and export use the canonical integer path and equal the CPU reference exactly. Browser screen reader state is `Degraded` (`shared-rules.md`).

## 12. End-to-end walkthrough

1. Activate the workspace (`cmd:workspace.activate`); select layer `body`.
2. Create a material group with Normal and Height (`cmd:channel.group_create`, `cmd:channel.add`).
3. Generate Height from luma, then Normal from Height (`cmd:channel.generate`, two entries).
4. Paint a dome stamp on the shield in Height with the linked brush on (one entry per stroke).
5. Create the preset `dusk` with ambient, sun and a point light (`cmd:lighting.preset_create`, `cmd:lighting.preset_update`).
6. Turn the preview on and drag the lamp (`cmd:lighting.preview_set`, then `cmd:lighting.preset_update` on release); the pixel hash of every layer is unchanged.
7. Bake into a new layer (`cmd:lighting.bake`); cancel once from the progress entry (`cmd:job.cancel`) and run it again.
8. Fix two pixels on the baked layer, change the lamp colour and rebake (`cmd:lighting.rebake`); the two pixels are kept.
9. Export Normal and Height with the colour sheet layout (`qry:channel.export_plan`, `cmd:channel.export`).

## 13. Requirements and acceptance criteria

### REQ-UI-1100 — Default arrangement at all reference sizes
- **Statement:** The workspace opens with the tree of section 2 and the rectangles of its table at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-1100.1 — Rectangles
- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("material_lighting")].
do := [open_workspace("ws.material_lighting")].
expect := [region_rect("channels_and_materials", 1920, 1080) == rect(48, 56, 300, 460), region_rect("channels_and_materials", 1366, 768) == rect(48, 56, 300, 460), region_rect("channels_and_materials", 1024, 640) == rect(72, 56, 200, 560), region_rect("asset_browser_and_palettes", 1920, 1080) == rect(48, 521, 300, 535), region_rect("asset_browser_and_palettes", 1366, 768) == rect(48, 521, 300, 223), region_rect("asset_browser_and_palettes", 1024, 640) == rect(48, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(353, 56, 1222, 755), region_rect("doc_group", 1366, 768) == rect(353, 56, 668, 443), region_rect("doc_group", 1024, 640) == rect(277, 56, 518, 435), region_rect("viewport", 1920, 1080) == rect(353, 80, 1222, 731), region_rect("viewport", 1366, 768) == rect(353, 80, 668, 419), region_rect("viewport", 1024, 640) == rect(277, 80, 518, 411), region_rect("lighting_and_log", 1920, 1080) == rect(353, 816, 1222, 240), region_rect("lighting_and_log", 1366, 768) == rect(353, 504, 668, 240), region_rect("lighting_and_log", 1024, 640) == rect(277, 496, 518, 120), region_rect("lights_and_properties", 1920, 1080) == rect(1580, 56, 340, 480), region_rect("lights_and_properties", 1366, 768) == rect(1026, 56, 340, 480), region_rect("lights_and_properties", 1024, 640) == rect(800, 56, 200, 560), region_rect("bake_performance_history", 1920, 1080) == rect(1580, 541, 340, 515), region_rect("bake_performance_history", 1366, 768) == rect(1026, 541, 340, 203), region_rect("bake_performance_history", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-1100.2 — Golden
- **Criterion:** The screenshot at each size matches the stored golden image `goldens/ui/workspace/material_lighting.<width>x<height>.png` with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal section 2; the viewport region is exact. `../mockups/x-material-lighting.svg` is the design reference for the 1920×1080 content and callouts.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("material_lighting", Size)].
golden := stored_golden_image(workspace("material_lighting"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.material_lighting", Size)].
```

### REQ-UI-1101 — Preview and view modes never change history
- **Statement:** Channel view, split, compare, preview toggle, preset choice, time scrubbing and a light drag in progress leave the history head and the canonical document encoding unchanged; a light drag commits one `cmd:lighting.preset_update` on release.
- **Priority:** must

#### AC-UI-1101.1 — Session controls
- **Criterion:** After 20 view-mode changes, 20 preview toggles, 100 time scrubs and one cancelled drag, the history head and the canonical encoding equal their values before; a completed drag adds exactly 1 entry and sends exactly 1 `lighting.preset_update` envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite with material group and preset dusk")].
do := [change_views(20), toggle_preview(20), scrub_time(100), drag_light_and_press_escape(), drag_light_and_release()].
expect := [history_entries_added == 1, envelopes_named_preset_update == 1, canonical_encoding_equals_before_except_preset == true].
```

### REQ-UI-1102 — Channels stay in sync and keep painted pixels
- **Statement:** With the linked brush on, a stroke writes the same pixel set to every synchronised channel in one history entry; regenerating a channel from its source keeps painted pixels and states how many before running.
- **Priority:** must

#### AC-UI-1102.1 — Linked stroke
- **Criterion:** One stroke of 40 pixels with the linked brush over a group of 3 synchronised channels adds 1 history entry and changes exactly 40 pixels in each of the 3 channel layers.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("group with 3 synchronised channels")].
do := [stroke(40, linked_brush(true))].
expect := [history_entries_added == 1, changed_pixels_per_channel == [40, 40, 40]].
```

#### AC-UI-1102.2 — Regenerate keeps painted pixels
- **Criterion:** With 212 painted pixels in a generated Normal channel, the Regenerate control shows "keeps 212 painted pixels" before running and after `cmd:channel.generate` all 212 pixels equal their previous values.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("generated normal channel with 212 painted pixels")].
do := [read_regenerate_label(), regenerate()].
expect := [label == "keeps 212 painted pixels", painted_pixels_equal_before == 212].
```

### REQ-UI-1103 — Bake never edits existing layers and cancels cleanly
- **Statement:** Bake writes a new layer or frame range; Cancel leaves the document equal to its state before the command.
- **Priority:** must

#### AC-UI-1103.1 — Bake and cancel
- **Criterion:** After a completed bake, every pre-existing layer's pixel hash equals its value before and 1 new layer exists; after a bake cancelled at 50 % the document `ContentHash` equals its value before the command, within 200 ms of the cancel press.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-body-layer with preset dusk")].
do := [bake(), bake_and_cancel_at(0.5)].
expect := [existing_layer_hashes_unchanged == true, new_layers == 1, content_hash_after_cancel == content_hash_before, cancel_ms_at_most == 200].
```

### REQ-UI-1104 — Keyboard reach
- **Statement:** Every channel, lighting, bake and export action is reachable without a pointer.
- **Priority:** must

#### AC-UI-1104.1 — Keyboard only
- **Criterion:** A keyboard-only script shows the Normal channel, adds a channel, creates a preset, toggles the preview, bakes and exports with zero pointer events and sends the envelopes of section 8 only.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with material group"), keyboard_only(true)].
do := [show_channel_by_keyboard(), add_channel_by_keyboard(), create_preset_by_keyboard(), toggle_preview_by_keyboard(), bake_by_keyboard(), export_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:channel.view_set", "cmd:channel.add", "cmd:lighting.preset_create", "cmd:lighting.preview_set", "cmd:lighting.bake", "cmd:channel.export"]].
```

### REQ-UI-1105 — Layout floors at breakpoints
- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-1105.1 — Floor
- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport is at least 480×320 (518 × 411, 668 × 419 and 1222 × 731).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.material_lighting")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

### REQ-UI-1413 — The workspace previews without editing and edits only through commands
- **Statement:** Preview, view modes and light drags are session state; channel, lighting and export actions are the commands of section 8.
- **Priority:** must

#### AC-UI-1413.1 — Dusk walkthrough
- **Criterion:** Running the walkthrough of section 12 leaves the pixel hash of every pre-existing layer unchanged by steps 6 and 7, sends only commands of section 8, and keeps the 2 corrected pixels after the rebake.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite-body-layer")].
do := [run_dusk_walkthrough()].
expect := [existing_layers_unchanged_by_preview_and_bake == true, envelope_names_subset_of_section_8 == true, corrected_pixels_kept == 2].
```

## 14. Errors

Each error is shown on the control that raised it, never in a modal dialog:

- The lighting errors of `cmd:lighting.preset_create` and `cmd:lighting.preset_update` (an invalid light, a duplicate preset name, the light limit) appear inline on the light row or the preset name field of `ui:panel.gen_lighting`.
- The refusal of `cmd:lighting.preset_delete` for a preset used by a baked layer appears inline on the Delete control with the names of the referencing layers (the code is defined in `rendering/material-lighting.md`).
- The errors of `cmd:channel.*` appear inline on the channel row.
- A failed bake or export job appears on its row in `ui:panel.jobs` and in the status bar with the code; the previous result is kept.
- A conflict between a rebake and a manual correction is the inline choice of `ui:panel.gen_bake`.

Layout errors: [errors.md](errors.md).

## 15. Accessibility

- A channel view is announced when selected ("Showing Normal channel"); the lit pane is announced as "Lighting preview on, preset dusk" on change, not per frame.
- Light handles are focusable list items ("Torch, point light, 12 6 4 metres") reachable with Alt+Up and Alt+Down; arrow keys nudge a focused handle by one pixel, Shift by 8, committing per burst (D-5 of `shared-rules.md`).
- Channel state (synced, painted, generated) is text, never colour alone. Reduced motion removes the playhead glide of the light tracks. The general rules of `shared-rules.md` apply.

## 16. Test identifiers

### TEST-UI-1100 — Layout, golden and floors
- **Verifies:** AC-UI-1100.1, AC-UI-1100.2, AC-UI-1105.1
- **Method:** ui-interaction

### TEST-UI-1101 — Session controls and keyboard reach
- **Verifies:** AC-UI-1101.1, AC-UI-1104.1
- **Method:** ui-interaction

### TEST-UI-1102 — Linked stroke, regenerate and bake
- **Verifies:** AC-UI-1102.1, AC-UI-1102.2, AC-UI-1103.1
- **Method:** integration

### TEST-UI-1413 — Material channels and lighting workspace
- **Verifies:** AC-UI-1413.1
- **Method:** ui-interaction
