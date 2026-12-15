# ui:ws.material_palette — Material and palette editing workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-730..739. Mockup: [../mockups/material-palette.svg](../mockups/material-palette.svg).

## 1. Purpose

Edit the colours and surfaces that every asset and sprite uses: the palettes (ordered value lists of 1 to 256 entries, ADR-0352), the library of materials and their surface patterns (ART), and the palette usage across the document. The workspace makes palette changes visible before they happen, because an index-moving palette change moves every pixel that uses the moved indices (ADR-0352).

## 2. Default panel arrangement

The default tree of this workspace is `preset(material_palette)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock `H[a=280, b=*]`, `V[a=560, b=*]`, holding the group `ui:panel.palettes`, `ui:panel.palette_usage` above the group `ui:panel.materials`, `ui:panel.asset_browser`; the centre column `V[a=*, b=300]` holding the Document group (DOC, with `ui:panel.viewport`) above the group `ui:panel.pattern_editor`, `ui:panel.log`; and the right dock `H[a=*, b=340]`, `V[a=500, b=*]`, holding the group `ui:panel.properties`, `ui:panel.selection_properties` above the group `ui:panel.palette_remap`, `ui:panel.revision_history`.

Primary panel: `ui:panel.palettes`. Diagnostics is `ui:panel.log`.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(material_palette)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Palette and palette usage | 48, 56, 280, 560 | 48, 56, 280, 560 | 72, 56, 200, 560 |
| Materials and asset browser | 48, 621, 280, 435 | 48, 621, 280, 123 | rail: 48, 56, 24, 560 |
| DOC group | 333, 56, 1242, 695 | 333, 56, 688, 383 | 277, 56, 518, 435 |
| Viewport | 333, 80, 1242, 671 | 333, 80, 688, 359 | 277, 80, 518, 411 |
| Pattern editor and log | 333, 756, 1242, 300 | 333, 444, 688, 300 | 277, 496, 518, 120 |
| Properties and selection properties | 1580, 56, 340, 500 | 1026, 56, 340, 500 | 800, 56, 200, 560 |
| Palette remap and revision history | 1580, 561, 340, 495 | 1026, 561, 340, 183 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 280 − 340 = 1242`; DOC height `995 − 300 = 695`; left groups 560 and `995 − 560 = 435`; right groups 500 and `995 − 500 = 495`.
- 1366×768: no collapse step. Centre width `1308 − 620 = 688`; DOC height `683 − 300 = 383`; left groups 560 and 123; right groups 500 and `683 − 500 = 183`. No clamp applies.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The second group of each dock becomes a 24-point rail outside its 200-point dock. Centre width `976 − 24 − 200 − 5 − 5 − 200 − 24 = 518`; DOC height `560 − 120 − 5 = 435`. Splitters: x 272 to 277, x 795 to 800, y 491 to 496. The viewport is 518 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Palette selector (sprite palette, or a library palette), Add entry (`cmd:palette.add`), Remove entry (`cmd:palette.remove`), Sort (`cmd:palette.sort` with mode: hue, lightness, usage), Resize (`cmd:palette.resize`), Import (`cmd:palette.import`), Save to library (`cmd:palette.library_create`), New material (`cmd:material.create`), Assign material (`cmd:material.assign`), Preview lighting selector (viewport preview only, session).
- **Move entry:** a drag of a palette cell to another cell in the grid is the Move gesture (`cmd:palette.move`, section 6). It has no toolbar button; the keyboard path is the Move entry command of the palette's context menu, with the arrow keys choosing the target and Enter confirming.
- **Tool strip:** Select, Eyedropper (`cmd:color.set_foreground` as session), Pan, Zoom.
- **Status bar:** palette entry count out of 256, selected index, usage count of the selected entry (`qry:palette.usage`), contrast status of the pattern pairs (section 7.4).

## 4. Task-specific tools

- **Palette grid** (`ui:panel.palettes`): 256-cell grid, cells ordered by index; cells beyond the entry count are empty and not selectable. The selected cell shows its index, its RGBA value, and an optional name.
- **Palette usage** (`ui:panel.palette_usage`): per entry, the count of pixels and of surface attributes that use it (`qry:palette.usage`).
- **Palette remap preview** (`ui:panel.palette_remap`): the old-to-new index table produced by the palette command's `PaletteIndexMap` (ADR-0352). It has one row per entry of the palette before the operation (n rows, n the entry count, 1 to 256; section 7.2). It is computed before the command is issued, from `qry:palette.get` with the proposed change applied to a copy. The remap choice of section 7.2 (the target index for usages) is an inline control in this panel.
- **Pattern editor** (`ui:panel.pattern_editor`): the parameters of the selected ART pattern (stripes, spots, scales, bark or foliage), with a preview tile at 1 pixel period checks (ART owner).
- **Materials** (`ui:panel.materials`): the library list; each material has a base ramp reference, an optional pattern binding and a name.

## 5. Components

```
MaterialPaletteWorkspace
├─ ToolOptionsBar: PaletteSelect, Add, Remove, Sort, Resize, Import, SaveLibrary, NewMaterial, AssignMaterial, LightPreview
├─ ToolStrip (eyedropper, select, pan, zoom)
├─ DockArea
│  ├─ PaletteGrid / PaletteUsage
│  ├─ Materials / AssetBrowser
│  ├─ Viewport (material sphere and asset preview)
│  ├─ PatternEditor / Log
│  ├─ Properties / SelectionProperties
│  └─ PaletteRemap (remap table, inline remap choice) / RevisionHistory
└─ StatusBar
```

## 6. Interaction state diagram (main task: change a palette entry)

`Idle` → (double-click a cell) `Editing` (colour picker open, the cell shows the proposed colour in the preview only) → (confirm) `Committed` (one `cmd:palette.edit`; no index moves) → `Idle`. Cancel from `Editing` returns to `Idle` with no command.

Index-moving operations (Add, Remove, Move, Sort, Resize, Import) follow: `Idle` → (operation chosen or the cell drag released on another cell) `Previewing` (the remap table of section 4 is shown with one row per entry, the viewport highlights the affected pixels, no command) → (confirm) `Committed` (one transaction containing the palette command; the index map is applied to every cel buffer and to transparent indices, ADR-0352) → `Idle`. Cancel returns to `Idle`. A Move drag is the gesture: pressing a cell and dragging to another cell enters `Previewing` with `cmd:palette.move` as the operation; releasing on the same cell cancels.

## 7. Operations

### 7.1 Edit an entry (no index moves)
`cmd:palette.edit` changes colour and name only (ADR-0352). Every pixel that uses the index shows the new colour immediately after the command.

### 7.2 Index-moving operations
- **Remove an entry used by pixels.** The workspace shows the usage count in the remap panel and refuses the plain removal with the palette owner's index-in-use code (`_interfaces.md` §1). The refusal row has an inline control, Remap usages to, whose choices are the other entries of the palette. Choosing a target and confirming sends one `cmd:palette.remove` with the map in the same transaction. There is no dialog.
- **Sort:** the mode chooses the order (hue, lightness or usage). The sort is a permutation; the map is shown in the remap panel before confirmation.
- **Resize smaller than the highest used index:** refused with the palette owner's index-in-use code, with the highest used index shown in the remap panel.
- **Add at 256 entries:** refused with the palette owner's full-palette code, shown inline on the Add entry control.
- **Import** (section 7.5).

The remap table of every index-moving operation has one row per entry of the palette before the operation, so its height follows the entry count, up to 256 rows; the panel scrolls.

### 7.3 Materials and patterns
- `cmd:material.create`, `cmd:material.update`, `cmd:material.remove`, `cmd:material.assign`. Removing a material that is assigned shows the referrer count (`qry:material.get`) and is refused with the material owner's in-use code unless the referrers are reassigned first. The reassignment is an inline list in the Materials panel with one `cmd:material.assign` per referrer.
- Pattern edits: `cmd:material.pattern_create`, `cmd:material.pattern_update`, `cmd:material.pattern_remove`. Pattern parameters are validated by ART before the command is issued; an invalid parameter shows the ART code in the field.

### 7.4 Contrast status of pattern pairs
The status item counts the pattern pairs of the selected material: a pair is a base ramp colour and a pattern colour that the pattern draws over it. The metric is the WCAG 2.2 contrast ratio of the two sRGB colours (relative luminance per WCAG 2.2, section 1.4.11 reference). The threshold is 3:1, the non-text threshold. The status shows "contrast pairs ok N of M" where N is the number of pairs at or above 3:1 and M the total. The workspace computes the metric itself (display only; it issues no command). The threshold is fixed and is not a user setting.

### 7.5 Import
- The file is read by the platform file dialog. An unreadable file, or a file of an unknown format, shows "file could not be read" inline in the Import row and issues no command.
- A file with more than 256 entries is refused inline: "palette has N entries; the limit is 256".
- A malformed entry (an unparseable colour) is refused inline with the entry's line number; no entry is applied.
- A valid file goes to the remap panel first: the old-to-new map is shown with one row per old entry; confirm applies one `cmd:palette.import` with the map.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Entry colour or name commit | `cmd:palette.edit` | one entry |
| Add entry | `cmd:palette.add` | one entry (with index map) |
| Remove entry | `cmd:palette.remove` | one entry (with index map) |
| Move entry (cell drag released on another cell) | `cmd:palette.move` | one entry (with index map) |
| Sort | `cmd:palette.sort` | one entry (with index map) |
| Resize | `cmd:palette.resize` | one entry (with index map) |
| Import | `cmd:palette.import` | one entry (with index map) |
| Save to library | `cmd:palette.library_create` | one entry |
| Eyedropper pick | `cmd:color.set_foreground` | none (session) |
| New material | `cmd:material.create` | one entry |
| Material field commit | `cmd:material.update` | one entry |
| Assign material | `cmd:material.assign` | one entry |
| Pattern edit commit | `cmd:material.pattern_update` | one entry |
| Lighting preview change | none (session viewport) | none |

## 9. Focus and keyboard

- Arrow keys move the palette cell selection (grid order, wrap at row end); Enter opens the colour editor for the selected cell; Escape closes it without a command.
- Delete removes the selected entry through the index-in-use check of section 7.2.
- Ctrl+Z and Ctrl+Shift+Z undo and redo palette and material commands in the document history.
- Keyboard Move: the palette context menu's Move entry starts `Previewing`; the arrow keys choose the target cell; Enter confirms and Escape cancels (section 6).
- Tab order: palette selector, grid, name field, usage panel, materials list, pattern editor fields.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The materials group of the left dock and the remap group of the right dock become 24-point rails at the window edges.
- `H` minimal (640 to 719): step 3. The pattern editor and log group is 120 high; the remap preview remains reachable through its rail.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

Identical. Palette import and export use the file dialog of the platform (ADR-0904 on browser). Pattern previews use the canonical renderer (ADR-0004, ADR-0016), so the preview matches exports.

## 12. End-to-end walkthrough

The walkthrough assumes the sprite palette has 48 entries.

1. The user activates the workspace (`cmd:workspace.activate`) and selects the sprite palette.
2. The user double-clicks cell 17 and changes its colour: `Editing` → `Committed` with one `cmd:palette.edit`; the viewport updates.
3. The user chooses Remove on cell 40. The usage panel shows 212 pixels. The plain removal is refused; the remap row offers Remap usages to, and the user chooses cell 41; the remap panel shows the 48-row map; confirm applies one `cmd:palette.remove` transaction.
4. The user assigns a foliage material to the tree asset (`cmd:material.assign`) and adjusts its pattern scale (`cmd:material.pattern_update`).
5. Ctrl+Z reverts the pattern change; the palette change stays.

## 13. Requirements and acceptance criteria

### REQ-UI-730 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-730.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("material_palette")].
do := [open_workspace("ws.material_palette")].
expect := [region_rect("palette_and_palette_usage", 1920, 1080) == rect(48, 56, 280, 560), region_rect("palette_and_palette_usage", 1366, 768) == rect(48, 56, 280, 560), region_rect("palette_and_palette_usage", 1024, 640) == rect(72, 56, 200, 560), region_rect("materials_and_asset_browser", 1920, 1080) == rect(48, 621, 280, 435), region_rect("materials_and_asset_browser", 1366, 768) == rect(48, 621, 280, 123), region_rect("materials_and_asset_browser", 1024, 640) == rect(48, 56, 24, 560), region_rect("doc_group", 1920, 1080) == rect(333, 56, 1242, 695), region_rect("doc_group", 1366, 768) == rect(333, 56, 688, 383), region_rect("doc_group", 1024, 640) == rect(277, 56, 518, 435), region_rect("viewport", 1920, 1080) == rect(333, 80, 1242, 671), region_rect("viewport", 1366, 768) == rect(333, 80, 688, 359), region_rect("viewport", 1024, 640) == rect(277, 80, 518, 411), region_rect("pattern_editor_and_log", 1920, 1080) == rect(333, 756, 1242, 300), region_rect("pattern_editor_and_log", 1366, 768) == rect(333, 444, 688, 300), region_rect("pattern_editor_and_log", 1024, 640) == rect(277, 496, 518, 120), region_rect("properties_and_selection_properties", 1920, 1080) == rect(1580, 56, 340, 500), region_rect("properties_and_selection_properties", 1366, 768) == rect(1026, 56, 340, 500), region_rect("properties_and_selection_properties", 1024, 640) == rect(800, 56, 200, 560), region_rect("palette_remap_and_revision_history", 1920, 1080) == rect(1580, 561, 340, 495), region_rect("palette_remap_and_revision_history", 1366, 768) == rect(1026, 561, 340, 183), region_rect("palette_remap_and_revision_history", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-730.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/material-palette.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("material_palette", Size)].
golden := stored_golden_image(workspace("material_palette"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.material_palette", Size)].
```

### REQ-UI-731 — Colour edits move no index

- **Statement:** Changing an entry's colour or name emits `cmd:palette.edit` only and no index map.
- **Priority:** must

#### AC-UI-731.1 — Edit only

- **Criterion:** After a colour edit, every cel buffer of the document is byte-equal to its value before the edit, and the command's result has no index map.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with cel buffers and a palette"), fixture("palette entry")].
do := [cmd:palette.edit(Entry, Colour)].
expect := [bytes_equal(cel_buffers_after, cel_buffers_before), index_map(result_of("cmd:palette.edit")) == None()].
```

### REQ-UI-732 — Index-moving commands show their map before commit

- **Statement:** Add, Remove, Move, Sort, Resize and Import show the palette remap table, with one row per entry before the operation, before any command is issued.
- **Priority:** must

#### AC-UI-732.1 — Preview then commit

- **Criterion:** For each index-moving operation on a palette of n entries (1 ≤ n ≤ 256), the remap panel shows exactly n rows before confirmation and zero commands are emitted before confirmation.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [for_each(operation, [Add(), Remove(), Move(), Sort(), Resize(), Import()]), for_each(entries, entry_count_range(1, 256))].
do := [request_operation(Operation, entries)].
expect := [remap_panel_rows_before_confirmation == entries, commands_before_confirmation == 0].
```

### REQ-UI-733 — Index in use refuses removal

- **Statement:** Removing or shrinking past an index used by any pixel is refused unless a remap target is chosen inline.
- **Priority:** must

#### AC-UI-733.1 — Refusal

- **Criterion:** Removing an entry with 212 used pixels emits 0 commands, shows the usage count 212 and the index-in-use code inline; choosing a remap target and confirming emits exactly one `cmd:palette.remove` with the map.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ws.material_palette.commands(ws.material_palette.remove_entry_attempt(212))) == 0
        and ws.material_palette.usage_shown(ws.material_palette.remove_entry_attempt(212)) == 212
        and ws.material_palette.error_shown(ws.material_palette.remove_entry_attempt(212)) == Some("palette.entry_in_use")
        and array.len(ws.material_palette.commands(ws.material_palette.remove_entry_confirmed(212))) == 1
        and ws.material_palette.command_ids(ws.material_palette.remove_entry_confirmed(212)) == ["palette.remove"]
        and ws.material_palette.remap_to(ws.material_palette.remove_entry_confirmed(212)) \== None()).
evidence := concrete.
```

### REQ-UI-734 — Remap applies atomically

- **Statement:** A remap-and-remove is one transaction: all cel buffers and transparent indices are remapped together, or nothing changes.
- **Priority:** must

#### AC-UI-734.1 — Atomic

- **Criterion:** After a remap-and-remove and one undo, every cel buffer equals its value before the operation by canonical encoding.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("palette with a used index and cel buffers"), fixture("remap target")].
do := [cmd:palette.remove(with_map(Target)), undo()].
expect := [canonical_encoding(cel_buffers_after_undo) == canonical_encoding(cel_buffers_before)].
```

### REQ-UI-735 — Material in use is refused

- **Statement:** Removing an assigned material is refused with the material owner's in-use code and the referrer count is shown.
- **Priority:** must

#### AC-UI-735.1 — Refusal

- **Criterion:** Removing a material with 3 referrers emits 0 commands and shows the count 3.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ws.material_palette.commands(ws.material_palette.remove_material_attempt(3))) == 0
        and ws.material_palette.referrer_count_shown(ws.material_palette.remove_material_attempt(3)) == 3).
evidence := concrete.
```

### REQ-UI-736 — Palette size bounds

- **Statement:** A palette holds 1 to 256 entries; add beyond 256 and resize below 1 are refused.
- **Priority:** must

#### AC-UI-736.1 — Bounds

- **Criterion:** Add at 256 entries emits 0 commands and shows the full-palette code inline; Resize to 0 emits 0 commands.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ws.material_palette.commands(ws.material_palette.add_entry_attempt(256))) == 0
        and ws.material_palette.error_shown(ws.material_palette.add_entry_attempt(256)) == Some("palette.size_limit")
        and array.len(ws.material_palette.commands(ws.material_palette.resize_attempt(0))) == 0).
evidence := concrete.
```

### REQ-UI-737 — Eyedropper is session-only

- **Statement:** Eyedropper picks change the session foreground or background colour only.
- **Priority:** must

#### AC-UI-737.1 — No history

- **Criterion:** After 100 eyedropper picks, the history head is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, eyedropper_pick(Pick))].
do := [apply(Pick)].
expect := [history_head_after_100_picks == history_head_before].
```

### REQ-UI-738 — Keyboard reach

- **Statement:** Every palette, material, pattern and move action is reachable by keyboard.
- **Priority:** must

#### AC-UI-738.1 — Keyboard only

- **Criterion:** A keyboard-only script edits an entry colour, adds an entry, moves an entry to another index and assigns a material with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("material palette with an entry and a material"), keyboard_only(true)].
do := [edit_entry_colour_by_keyboard(), add_entry_by_keyboard(), move_entry_by_keyboard(), assign_material_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:palette.edit", "cmd:palette.add", "cmd:palette.move", "cmd:material.assign"]].
```

#### AC-UI-738.2 — Import failures

- **Criterion:** Importing an unreadable file, a 257-entry file and a file with one malformed entry each emits 0 commands and shows its inline message (section 7.5); a valid file emits one `cmd:palette.import` after confirmation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("unreadable file"), fixture("257-entry file"), fixture("file with one malformed entry"), fixture("valid palette file")].
do := [import(unreadable_file), import(entries_257_file), import(malformed_file), import(valid_file), confirm()].
expect := [commands_for_unreadable_file == 0, commands_for_257_entry_file == 0, commands_for_malformed_file == 0, inline_message(unreadable_file) == "file could not be read", inline_message(entries_257_file) == "palette has 257 entries; the limit is 256", str.contains(inline_message(malformed_file), line_number_of_malformed_entry), emitted_command_ids_after_confirm == ["cmd:palette.import"]].
```

#### AC-UI-738.3 — Contrast status

- **Criterion:** For a material whose pattern pairs have contrast ratios 2.9 and 3.0 and 4.5, the status shows "contrast pairs ok 2 of 3".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ws.material_palette.contrast_status([2.9, 3.0, 4.5]) == "contrast pairs ok 2 of 3").
evidence := concrete.
```

### REQ-UI-739 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-739.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.material_palette")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

## 14. Errors

The palette owner's index-in-use and full-palette codes, the material owner's in-use code and the palette import errors are shown inline on the control that raised them (`_interfaces.md` §1; RAS and ART define the codes). Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Palette cells are announced with index, RGBA value and name; the contrast status is text, not colour alone.
- Keyboard Move and keyboard remap are complete (REQ-UI-738).
- Reduced motion removes the cell-drag preview animation; the remap table updates at once.

## 16. Test identifiers

### TEST-UI-730 — Layout, remap preview and keyboard reach

- **Verifies:** AC-UI-730.1, AC-UI-732.1, AC-UI-738.1, AC-UI-739.1
- **Method:** ui-interaction

### TEST-UI-731 — Colour edits, atomic remap and eyedropper

- **Verifies:** AC-UI-731.1, AC-UI-734.1, AC-UI-737.1
- **Method:** integration

### TEST-UI-732 — Index in use, material in use, size bounds, import and contrast

- **Verifies:** AC-UI-733.1, AC-UI-735.1, AC-UI-736.1, AC-UI-738.2, AC-UI-738.3
- **Method:** unit

### TEST-UI-733 — Golden screenshots at three sizes

- **Verifies:** AC-UI-730.2
- **Method:** golden-image
