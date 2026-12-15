# pixel editor parity matrix (aggregate, round 4)

Owner of this matrix: the round-4 parity convergence author (conv-r4-parity), after the round-3 parity writer. It names identifiers and defines none, so it
owns no `REQ-`, `AC-`, `TEST-`, `INV-` or `ADR-` number. Baseline: pixel editor v1.3.18 as recorded in
`editor/pixel-editor/baseline.md` (capture date 2026-12-07; the year of the release date is unconfirmed there).

This matrix is split over three files, because the whole matrix is over the 30 KB limit:

- `pixel-editor-parity.md` (this file): method, status vocabulary, counts, the menu groups (File, Edit, Sprite, Layer,
  Frame, Select, View, Help) and the Gaps section.
- `pixel-editor-parity-tools.md`: every tool, brushes and inks, timeline, palette, tilemaps, slices, scripting and
  CLI, and preferences.
- `pixel-editor-parity-cli.md`: one row per option of the pixel editor CLI page.

The row sources are the part files `editor/pixel-editor/parity/part-a.md`, `part-b.md`, `part-c.md`, `part-d.md`,
`part-d-session.md` and `part-d-preferences.md`. Each feature row cites the owning file or the row of the part file where the
status was decided, and the parity file it came from is named when the cell alone does not show it.

## 1. Method and sources

1. The feature list comes from the pixel editor documentation index (https://www.pixel-editor.org/docs/, fetched 2026-12-07)
   and from the page set it names: Workspace, Image and Sprite, Color, Drawing, Selecting, Transformations, Sprite,
   Layers, Animation, Tilemap, Slices, Files, Save, Exporting, Sprite Sheet, CLI, Customization, Preferences,
   Keyboard Shortcuts, Workspace Layout, Extensions, Scripting, Canvas, Flip, Rotate, Resize, Color Mode, Color
   Profile, Zoom, Onion Skinning, New Sprite, Data Recovery, Reset Preferences. Pages marked "not on this page" in the
   fetched text are not used as evidence of absence. The menu grouping follows the task (File, Edit, Sprite, Layer,
   Frame, Select, View, Help); tool, timeline, palette, brush, tilemap, slice, scripting and preference features are
   in the tools file.
2. Each feature is matched to a `REQ-ASE` id and, where one exists, a `cmd:` id, as the part files state them.
   Identifiers are copied from the part files and were checked by `tools/specval.py --check`.
3. A feature with no Eidovra requirement is a gap (section 5). Each gap has a deficiency with subsystem ASE and
   severity high. In round 4 every gap of round 3 was closed by a requirement in `editor/pixel-editor/parity-gaps/`.
4. The external facts used beyond the part files: the Blur and Jumble tools exist in the pixel editor scripting API
   tool identifiers (`blur`, `jumble`, https://pixel-editor.org/api/app); their keys (R, and R pressed twice for Jumble)
   appear only in third-party cheat sheets and are not official. Eidovra binds no key to them (part A, the S2 and S8
   rows, `part-a.md`).

## 2. Status vocabulary

| Status | Meaning |
|---|---|
| `specified` | Eidovra specifies the feature, with the pixel editor behaviour as stated by its page, or with an Eidovra decision where the page is silent and the part file records the decision. |
| `specified-with-difference: <difference>` | Eidovra specifies the feature and differs from the pixel editor behaviour in the stated way. The deciding ADR, when one exists, follows the difference. |
| `excluded: <reason>; <ADR or rationale>` | Eidovra does not provide the feature. The reason is stated and the deciding ADR is cited, or, where no ADR exists, the part-file rationale is named. |
| `gap G<n>` | No Eidovra requirement covers the feature. It is listed in section 5 and has a deficiency. Round 7 has one such row (G10). |

## 3. Counts

Counts are status rows: 141 rows in the menu groups of this file, 121 rows in `pixel-editor-parity-tools.md` and 53 rows in `pixel-editor-parity-cli.md` (one per CLI option), 315 in
all. A feature listed under two groups is counted under each row where it appears. Round 7 recounted the status column of the three files with a status-cell match
(the cell starts with `specified` not followed by `-`, with `specified-with-difference`, `excluded` or `gap`). Per file, specified / specified-with-difference / excluded / gap:
menu groups 100 / 34 / 6 / 1, tools 105 / 11 / 5 / 0, CLI 47 / 3 / 3 / 0.

| Status | Rows |
|---|---|
| `specified` (including those with a trailing note) | 252 |
| `specified-with-difference` | 48 |
| `excluded` | 14 |
| `gap` | 1 |
| Total rows | 315 |

## 4. Menu groups

### 4.1 File

| Feature (pixel editor page) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| New sprite, Ctrl+N (New Sprite) | REQ-ASE-497, REQ-ASE-498 | cmd:sprite.create | specified: `Mod+N` runs cmd:sprite.create in the Global context on the native profiles, the same chord as the pixel editor's File > New (`editor/pixel-editor/shortcuts/index.md` §5, ADR-1156); the menu row `ui:menu.file.new_sprite` binds the same chord; cmd:document.create and cmd:project.new have no default chord; the browser reserves `Mod+N`, so the browser profile binds `Mod+Alt+N` to the same command (ADR-0024 item 2, `frontend/application-shell/menus-predicates.md` §4.2, `platforms/browser-host.md`), a platform rule applying to every reserved chord and not a behaviour difference of the command |
| Open a sprite file (Open an existing one; native and other formats) | REQ-ASE-600, REQ-ASE-619, REQ-ASE-640 | cmd:sprite.import | specified (`part-d.md` PD-FMT-01 and PD-FMT-03; ADR-0490, ADR-0492) |
| Open a numbered image series as one animation (frame0.png to frameN.png; File > Open and the load-sequence confirmation) | REQ-ASE-817, REQ-ASE-818, REQ-ASE-819 | cmd:sprite.import_sequence, qry:sprite.sequence | specified-with-difference: the page states no naming rule, so the rule is an Eidovra decision (series from the picked file, no gap bridged; `parity-gaps/sequence-cli.md` §2, ADR-1154) |
| Open Recent submenu, most recent first, one entry per path (File menu) | REQ-ASE-802 | cmd:prefs.recent_add, cmd:prefs.recent_clear (`ui:menu.file.open_recent`) | specified (limit `min(files.recent_limit, ShellLimits::RECENT_MAX)`, 16 by default; `parity-gaps/session-help.md` §3; ADR-1150) |
| Reopen Closed File, Ctrl+Shift+T, with the closed document kept 15 minutes by default (Data Recovery) | REQ-ASE-800, REQ-ASE-801 | cmd:sprite.reopen_closed, qry:sprite.closed_documents | specified-with-difference: the chord is dropped on the web, where the platform reserves it (`shortcuts/index.md` §4.3), and at most 16 records are kept, and a dirty document closed with `confirmed` loses its unsaved edits, so a reopen always restores a saved head (`parity-gaps/session-help.md` §2.1; ADR-1150, ADR-1155) |
| Save, Ctrl+S (Save) | REQ-ASE-765 | document save (PER lifecycle) | specified (`part-d-session.md` §4.1, NoEntry class) |
| Save as `.pixel-editor`, and other formats (Save) | REQ-ASE-600, REQ-ASE-683 | cmd:sprite.export_file | specified (`part-d.md` §3.4 and REQ-ASE-683) |
| Export As, animated GIF and PNG sequence (Exporting) | REQ-ASE-626, REQ-ASE-623, REQ-ASE-629 | qry:sprite.encode | specified (ADR-0491, ADR-0492) |
| Export frames selection, one layer, tag and split output (Exporting) | REQ-ASE-688, REQ-ASE-689 | qry:sprite.encode | specified (`part-d.md` §3.2) |
| Export resize, nearest-neighbour (Exporting, "Resize") | REQ-ASE-628 | qry:sprite.encode | specified |
| Export animation direction Forward, Backward, Ping-Pong (Exporting) | REQ-ASE-627 | qry:sprite.encode | specified (`formats/png-gif.md` §6) |
| Export apply pixel ratio (Exporting) | REQ-ASE-630 | qry:sprite.encode | specified (default off, `part-d.md` PD-FMT-07) |
| Export for Twitter (last-frame delay workaround) | REQ-ASE-986 | qry:sprite.encode, cmd:sprite.export_file | specified (GIF delays, PNG last-pixel alpha and size hint; ADR-1230, `formats/modern-formats.md` §7) |
| Export Sprite Sheet (Sprite Sheet) | REQ-ASE-650, REQ-ASE-667 | cmd:sheet.export | specified (sheet export and packing: ADR-0484, ADR-0760 and ADR-0496; ADR-0495, now superseded for the packed layout by ADR-0760, still decides the horizontal, vertical, rows, columns and extrude placement) |
| Import Sprite Sheet: offsets, size, padding, sheet type (Sprite Sheet) | REQ-ASE-663, REQ-ASE-673 | cmd:sheet.import | specified (ADR-0496, import orders frames by trailing number) |
| Recover Files tab and Recover Sprite after a crash (Data Recovery) | REQ-ASE-803, REQ-ASE-804 (with REQ-PER-072 and REQ-PER-073) | qry:autosave.recoverable (list), cmd:autosave.recover (Keep, one project), cmd:project.discard_recovery (discard) | specified-with-difference: sessions are projects with `recovery_pending`, recovered to the last committed batch, with no one-week expiry (`parity-gaps/session-help.md` §3; ADR-1150) |
| Autosave backup interval, edited-data retention, closed-in-memory retention (Data Recovery) | REQ-ASE-721, REQ-ASE-722, REQ-ASE-801 | none | specified-with-difference: the preference default `files.recover_interval_s` is 60 s and equals the PER default, and the documented default is 2 minutes; closed-in-memory retention is `files.closed_retention_min`, 15 minutes as documented |
| Scripts submenu and Open Scripts Folder (Scripting) | REQ-ASE-1004 | `cmd:script.run`, `cmd:script.open_folder`, `cmd:script.rescan`, `qry:script.list` | specified (`parity-gaps/scripting.md` §6, ADR-1237) |
| Close document with unsaved changes (confirm) | REQ-ASE-745 | none | specified (`err:document.unsaved_changes`, `part-d-session.md` §3.2) |
| Exit | none | none | excluded: the application shell, not a document feature; the process lifecycle is PLAT |

### 4.2 Edit

| Feature (pixel editor page) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| Undo and redo, Ctrl+Z and Ctrl+Y (Drawing, Workflow) | REQ-ASE-762, REQ-ASE-768 | history.undo, history.redo (PER) | specified (`part-d-session.md` §4.2) |
| Cut, Ctrl+X (Edit menu) | REQ-ASE-220 | cmd:clipboard.cut | specified (`selection/clipboard.md` §3.2) |
| Copy, Ctrl+C (Edit menu) | REQ-ASE-220 | cmd:clipboard.copy | specified (copy is NoEntry) |
| Copy merged, Ctrl+Shift+C (Edit menu) | REQ-ASE-221 | cmd:clipboard.copy_merged | specified |
| Paste, Ctrl+V (Edit menu) | REQ-ASE-222 | cmd:clipboard.paste | specified (atomic one-shot form, ADR-0477 items 2 to 4; the floating form is ADR-1205) |
| Paste floating (lifted content before commit) | REQ-ASE-900, REQ-ASE-901 | cmd:clipboard.paste_begin, cmd:clipboard.paste_move, cmd:clipboard.paste_commit, cmd:clipboard.paste_cancel | specified (`parity-gaps/paste-reference.md` §2; ADR-1205) |
| Paste Special: as new layer, as new sprite (Edit menu) | REQ-ASE-223 | cmd:clipboard.paste_as_new_layer, cmd:clipboard.paste_as_new_sprite | specified |
| Paste as reference layer (Paste Special) | REQ-ASE-902 | cmd:clipboard.paste_as_reference_layer | specified (`parity-gaps/paste-reference.md` §4; ADR-1206) |
| New Reference Layer from File (Layer > New) | REQ-ASE-903 | cmd:layer.create_reference | specified (`parity-gaps/paste-reference.md` §4.2; ADR-1206) |
| Delete and Clear, Del (Edit menu, Layers page) | REQ-ASE-226 | cmd:image.clear | specified (`selection/commands.md` §5a) |
| Transform, Ctrl+T (Transformations; Selecting) | REQ-ASE-231, REQ-ASE-232 | cmd:transform.apply | specified (`transform/transform.md` §3; pivot at centre) |
| Flip Horizontal and Vertical, Shift+H and Shift+V (Flip) | REQ-ASE-233 | cmd:transform.flip | specified (Shift+H is axis Horizontal and Shift+V axis Vertical, target Mask, `shortcuts/index.md` §5) |
| Rotate 90 and 180 (Rotate, Edit > Rotate) | REQ-ASE-234 | cmd:transform.rotate_quarter | specified (exact integer map, ADR-0469) |
| Rotate arbitrary angle with Shift snapping (Rotate) | REQ-ASE-231, REQ-ASE-232 | cmd:transform.apply | specified (ADR-1208) |
| Fast Rotation and RotSprite (Rotate) | REQ-ASE-235, REQ-ASE-906 | cmd:transform.apply | specified (RotSprite for every operation list and for the mask; `parity-gaps/resize-rotate.md` §3, ADR-1208) |
| Resize selection with handles, skew (Transformations) | REQ-ASE-231 | cmd:transform.apply | specified (skew not on the pixel editor page; tangent limit 16, ADR-1208) |
| Adjustments: Brightness and Contrast | REQ-ASE-245 | cmd:image.brightness_contrast | specified (`color-image/adjustments.md` §4) |
| Adjustments: Hue and Saturation, Ctrl+U (Adjustments) | REQ-ASE-246 | cmd:image.hue_saturation | specified (`adjustments.md` §5) |
| Adjustments: Color Curve, Ctrl+M (Adjustments) | REQ-ASE-247 | cmd:image.color_curve | specified (monotone cubic, `adjustments.md` §6) |
| Invert color (Adjustments) | REQ-ASE-248 | cmd:image.invert | specified (`adjustments.md` §7) |
| Adjustments on Indexed sprites | REQ-ASE-261, REQ-ASE-910, REQ-ASE-911 | cmd:image.invert and the other adjustment commands | specified (palette form without a selection, pixel form through the palette colour, index channel; `parity-gaps/filters-indexed.md` §3, ADR-1211) |
| Replace color with tolerance (Replace Color) | REQ-ASE-240 | cmd:image.replace_color | specified (ADR-0476) |
| FX: Outline, Shift+O (FX) | REQ-ASE-249 | cmd:image.outline | specified (`filters.md` §2) |
| FX: Convolution Matrix, F9 (FX) | REQ-ASE-250, REQ-ASE-907, REQ-ASE-908 | cmd:image.convolution, cmd:image.convolution_matrix | specified (five presets, ADR-0468; user matrices, ADR-1209) |
| FX: Despeckle (FX) | REQ-ASE-251 | cmd:image.despeckle | specified (median, `filters.md` §5) |
| New Brush, Ctrl+B (Brushes) | REQ-ASE-025 | cmd:brush.create_custom | specified (`brushes.md` §2) |
| Keyboard Shortcuts dialog (Keyboard Shortcuts) | REQ-ASE-702, REQ-ASE-707 | none (UI `prefs` commands) | specified (`shortcuts/index.md`; ADR-0497) |
| Preferences (Preferences) | REQ-ASE-720, REQ-ASE-727 | none (UI `prefs` commands) | specified (`part-d-preferences.md`; ADR-0498) |

### 4.3 Sprite

| Feature (pixel editor page) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| Sprite properties: pixel ratio, transparent index (Color Mode, Sprite > Properties) | REQ-ASE-404, REQ-ASE-403 | cmd:sprite.set_properties | specified (transparent index in `color-image/convert-replace.md`) |
| Color mode RGB, Indexed, Grayscale (Color Mode) | REQ-ASE-241, REQ-ASE-244 | cmd:image.convert_mode | specified (`convert-replace.md` §3) |
| Colour mode conversion dithering (Color Mode) | REQ-ASE-241 | cmd:image.convert_mode | specified (ADR-0478) |
| Colour quantisation: octree, rgb5a3, default, useRange (Color Mode) | REQ-ASE-242, REQ-ASE-909 | cmd:image.quantize | specified-with-difference: the default is octree (ADR-0478); a palette range is replaced by `replace` (ADR-1210) |
| Color profile assign and convert (Color Profile) | REQ-ASE-609 (the stored colour-profile chunk), REQ-ASE-815, REQ-ASE-816 | cmd:sprite.assign_profile, cmd:sprite.convert_profile | specified: conversion by the exact matrix and curve pipeline for sRGB, gamma and ICC profiles, assign and convert as in pixel editor, the six colour preferences, the file policy and the display transform (`parity-gaps/colour-management.md`, REQ-ASE-1050 to 1056; ADR-1248) |
| Canvas size with anchor and insets (Canvas) | REQ-ASE-252 | cmd:image.canvas_size, delegating to cmd:sprite.resize_canvas (REQ-ASE-496) | specified (`canvas-and-size.md` §2; the delegated step is in `structure/sprite.md` §1); Undo class Edit named Canvas Size |
| Crop to selection (Canvas) | REQ-ASE-254 | cmd:image.crop | specified (`canvas-and-size.md` §4) |
| Trim transparent borders (Canvas, Sprite > Trim) | REQ-ASE-255 | cmd:image.trim | specified (`canvas-and-size.md` §5) |
| Sprite Size, nearest-neighbour (Resize, Sprite Size) | REQ-ASE-253 | cmd:image.sprite_size | specified (`canvas-and-size.md` §3.2) |
| Sprite Size, bilinear and RotSprite (Resize) | REQ-ASE-253, REQ-ASE-904, REQ-ASE-905 | cmd:image.sprite_size | specified (`parity-gaps/resize-rotate.md` §2; ADR-1207) |
| Sprite Size lock ratio (Resize) | REQ-ASE-253 | cmd:image.sprite_size | specified (boundary rule, `canvas-and-size.md` §3.1) |
| Flatten layers (Layers, Sprite > Flatten) | REQ-ASE-256 | cmd:image.flatten | specified (`canvas-and-size.md` §6; reference layers refused, ADR-0461) |
| Flip canvas horizontal and vertical (Flip) | REQ-ASE-233 | cmd:transform.flip (target sprite) | specified (`transform.md` §5) |
| Rotate canvas 90, 180 and 270 (Rotate) | REQ-ASE-234 | cmd:transform.rotate_quarter (target sprite) | specified (canvas dimensions swap, `transform.md` §5) |
| Duplicate sprite | REQ-ASE-497 | cmd:sprite.duplicate | specified |
| Background of a new sprite (New Sprite, Layers page) | REQ-ASE-497 | cmd:sprite.create | specified (`structure/sprite.md` §1) |
| Sprite size input expressions (New Sprite) | REQ-ASE-497 | cmd:sprite.create | specified (dimensions are integers; the math input of the pixel editor field is not specified) |
| New Sprite from Selection, Ctrl+Alt+N (Selecting page: not described) | REQ-ASE-814 | cmd:clipboard.new_sprite_from_selection | specified (merged composite of the mask bounds through the paste-as-new-sprite constructor; chord `Mod+Alt+N` on the native profiles and menu only on the web, where `Mod+Alt+N` is the browser alternative of New sprite (`cmd:sprite.create`, `shortcuts/index.md` §4.3); ADR-1153, ADR-1155, ADR-1156) |

### 4.4 Layer

| Feature (pixel editor page) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| New Layer, Shift+N (Layers) | REQ-ASE-410 | cmd:layer.create | specified |
| New Group (Layers) | REQ-ASE-421 | cmd:layer.group | specified |
| New Tilemap Layer, Space+N (Tilemap) | REQ-ASE-412, REQ-ASE-570 | cmd:tilemap.create | specified |
| New layer from selection, cut Ctrl+Shift+J and copy Ctrl+J (Layers) | REQ-ASE-223 | cmd:clipboard.layer_from_selection | specified (`clipboard.md` §4.4) |
| Duplicate layer (Layers, Edit) | REQ-ASE-414 | cmd:layer.duplicate | specified |
| Delete layer | REQ-ASE-413 | cmd:layer.delete | specified (undo of structure commands) |
| Merge Down, Layer menu (not on the Layers page, `baseline.md` S17; the menu-reference page answers 404) | REQ-ASE-821, REQ-ASE-822, REQ-ASE-823 | cmd:layer.merge_down | specified-with-difference: the pixel editor's rule is undocumented, so the source's opacity and blend are applied at merge, groups and tilemap layers are refused, and the chord is unbound because `Mod+E` is export (`parity-gaps/layer-merge.md`; ADR-1157); the flatten-preservation claim of AC-ASE-821.2 does not hold for a non-Normal source over a transparent target pixel (DEF-ASE-R11-660, open; owner fix DEF-ASE-R11-980) |
| Layer properties, Shift+P: name, opacity, blend mode (Layers) | REQ-ASE-415, REQ-ASE-417 | cmd:layer.set_properties | specified (19 blend modes, RAS formulas) |
| Visible, Shift+X (Layers) | REQ-ASE-416, REQ-ASE-578 | cmd:layer.set_properties | specified (fixture AC-ASE-578.1) |
| Locked, editable (Layers) | REQ-ASE-416, REQ-ASE-578 | cmd:layer.set_properties | specified (`structure/layers.md` §4.1) |
| Move layer up and down (Layers) | REQ-ASE-419, REQ-ASE-420 | cmd:layer.move | specified |
| Group and ungroup, collapse (Layers) | REQ-ASE-419, REQ-ASE-421 | cmd:layer.group, cmd:layer.ungroup | specified |
| Background layer, one per sprite at the bottom (Layers) | REQ-ASE-422, REQ-ASE-423 | cmd:layer.convert_background | specified-with-difference: fixed opacity, blend and reference state (ADR-0460) |
| Convert To Background and Convert To Layer (Layers) | REQ-ASE-422 | cmd:layer.convert_background | specified-with-difference: the same ADR-0460 rules as the background row |
| Convert To Tilemap (Tilemap) | REQ-ASE-576 | cmd:layer.convert_to_tilemap | specified (`tilemaps/tilemap-edit.md` §3) |
| Continuous layer (Layers) | REQ-ASE-418, REQ-ASE-441 | cmd:layer.set_properties | specified (`cels.md` §4.2) |
| Prefer linked cels (Layers) | REQ-ASE-418, REQ-ASE-463 | cmd:layer.set_properties | specified (`cels.md` §4.1) |
| Reference layer (file format flag) | REQ-ASE-424 | cmd:layer.set_properties | specified-with-difference: excluded from every export flatten (ADR-0461) |
| Blend modes 19 (Layers) | REQ-ASE-417 | cmd:layer.set_properties | specified |
| Layer user data and name rules | REQ-ASE-403, REQ-ASE-415 | cmd:layer.set_properties | specified |

### 4.5 Frame

| Feature (Animation) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| New frame, Alt+N (Animation) | REQ-ASE-440 | cmd:frame.create | specified |
| New empty frame and new frame copying current (Animation) | REQ-ASE-440 | cmd:frame.create | specified |
| Duplicate frame (Animation) | REQ-ASE-443 | cmd:frame.duplicate | specified |
| Remove frame (Animation) | REQ-ASE-442 | cmd:frame.delete | specified (`frames.md` §5 for tag rules) |
| Move frames (Animation) | REQ-ASE-444 | cmd:frame.move | specified |
| Reverse frames (Animation) | REQ-ASE-445 | cmd:frame.reverse | specified |
| Frame duration in milliseconds (Animation) | REQ-ASE-446 | cmd:frame.set_duration | specified-with-difference: a zero duration is refused and an imported zero stores 1 ms (ADR-0462, ADR-0483) |
| Frame user data | REQ-ASE-447 | cmd:frame.set_user_data | specified |
| Tags: New Tag, F2 (Animation, Tags) | REQ-ASE-490, REQ-ASE-491 | cmd:tag.create | specified-with-difference: F2 names the first unused Loop name (`timeline/behaviour.md` §4.1) |
| Tag direction Forward, Reverse, Ping-pong (Animation) | REQ-ASE-493, REQ-ASE-578 | cmd:tag.set_properties | specified (fixture AC-ASE-578.3) |
| Tag Ping-pong Reverse (file code 3) | REQ-ASE-493 | cmd:tag.set_properties | specified-with-difference: end frames not repeated (ADR-0463) |
| Tag repeat count (file format) | REQ-ASE-494, REQ-ASE-531 | cmd:tag.set_properties | specified-with-difference: repeat 0 is unbounded in play and one cycle in export (ADR-0463, ADR-0488) |
| Tag colour, default black (Animation) | REQ-ASE-403 | cmd:tag.set_properties | specified-with-difference: default colour is opaque black (ADR-0463) |
| Loop a section, play once (Animation) | REQ-ASE-530, REQ-ASE-532 | cmd:frame.play | specified-with-difference: a tag is the loop section and play once stops on the last frame (ADR-0466) |
| Preview and Play, Enter (Animation) | REQ-ASE-533, REQ-ASE-534 | cmd:frame.play, qry:frame.playback_at | specified-with-difference: the preview is a view of the visible layers (ADR-0466) |
| Onion skin, F3, range and tint (Onion Skinning) | REQ-ASE-540, REQ-ASE-541, REQ-ASE-545 | cmd:onion.set, qry:onion.get | specified (red before, blue after; `timeline/onion-skin.md` §1.1) |
| Onion skin opacity and blend mode (Onion Skinning) | REQ-ASE-541, REQ-ASE-545 | qry:onion.plan | specified-with-difference: onion composite of `timeline/onion-skin.md` §3 (ADR-0466) |
| Frame navigation: Left and Right, comma and period (Animation) | REQ-ASE-533 | cmd:frame.seek | specified |
| Linked cels (Animation) | REQ-ASE-464, REQ-ASE-465, REQ-ASE-467 | cmd:cel.link, cmd:cel.unlink | specified-with-difference: holder id and re-homing (ADR-0459) |
| Move cels, copy cels by Ctrl-drag (Animation) | REQ-ASE-470, REQ-ASE-471 | cmd:cel.move | specified-with-difference: a copy is independent; Ctrl-drag copies (ADR-0462) |
| Copy frames, layers or cels between files; move across files (Animation) | REQ-ASE-811, REQ-ASE-812, REQ-ASE-813 | cmd:sprite.transfer | specified-with-difference: copy only, between sprites of equal colour mode and palette, tilemap layers refused; a move across files is a transfer then a delete in the source (`parity-gaps/transfer-profile.md` §2; ADR-1153) |

### 4.6 Select

| Feature (Selecting) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| Marquee tool, rectangle, M (Selecting) | REQ-ASE-201 | cmd:mask.select_rect | specified (`selection/commands.md` §3) |
| Elliptical marquee | REQ-ASE-202 | cmd:mask.select_ellipse | specified (`shapes-and-wand.md` §2.2) |
| Lasso and polygonal lasso | REQ-ASE-203 | cmd:mask.select_lasso, cmd:mask.select_polygon | specified (ADR-0480 vertex snap) |
| Replace, Add, Subtract, Intersect modes (Selecting) | REQ-ASE-204 | all shape and wand commands | specified-with-difference: Add is Shift with primary drag, Subtract is secondary drag, Intersect is Shift with secondary drag (`shortcuts/index.md` §3.5; combine rules ADR-0473) |
| Select All, Ctrl+A (Selecting) | REQ-ASE-207 | cmd:mask.select_all | specified |
| Deselect, Ctrl+D (Selecting) | REQ-ASE-207 | cmd:mask.deselect | specified |
| Reselect, Ctrl+Shift+D (Selecting) | REQ-ASE-207 | cmd:mask.reselect | specified (`previous` slot, `selection/state.md` §3.1) |
| Invert, Ctrl+Shift+I (Selecting) | REQ-ASE-207 | cmd:mask.invert | specified (ADR-0473) |
| Select the content of a layer, Ctrl+click (Selecting) | REQ-ASE-209 | cmd:mask.select_layer_content | specified (non-transparent pixels of the active frame) |
| Modify selection: border, expand, contract (Selecting) | REQ-ASE-208 | cmd:mask.modify | specified (ADR-0475; square radius) |
| Save and load a selection as a channel (not on the pixel editor pages) | REQ-ASE-210 | cmd:mask.save, cmd:mask.load, cmd:mask.delete_saved | specified-with-difference: 16 named slots per sprite (ADR-0474) |
| Magic wand: tolerance, contiguous, layer or visible sample | REQ-ASE-205 | cmd:mask.magic_wand | specified (ADR-0476) |
| Select by colour | REQ-ASE-206 | cmd:mask.select_by_color | specified (`shapes-and-wand.md` §5) |

### 4.7 View

| Feature (Workspace, Zoom, Workspace Layout) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| Zoom tool: left click in, right click out, drag, Z (Zoom) | REQ-ASE-021 | none (viewport state) | specified (display zoom `[0.0625, 64.0]`, ruling R5.3) |
| Zoom field and slider in the status bar (Zoom) | REQ-ASE-021 | none (viewport state) | specified (UI, `frontend/` viewport) |
| Zoom presets, keys 1 to 6 for 100 to 3200 percent (Zoom) | REQ-ASE-807 | cmd:viewport.set_zoom with `Level(1, 2, 4, 8, 16, 32)` (`ui:menu.view.zoom_actual` is `Mod+1`; `ui:menu.view.zoom_level_2`, `_4` and `_8` have no chord; `ui:menu.view.zoom_fit` is `Mod+0`) | specified-with-difference: keys 1 to 6 are bound in the Canvas context only, and `Mod+1` is an added chord for the key 1 level; 1600 and 3200 percent (levels 16 and 32) have no menu entry; the six Canvas rows are in `editor/pixel-editor/shortcuts/index.md` §5 and cite ADR-1151 (`parity-gaps/view.md` §2.1) |
| Hold-key zoom, a key the user configures that zooms while held (Zoom; v1.3-beta12 and later; the page names no default key) | REQ-ASE-808 | cmd:viewport.set_zoom (`In`, `Out` steps) | specified-with-difference: bound as `Hold:<chord>`, unbound by default, a Drag Value binding (`term:drag-value`: the Hold chord, a direction of increase and points per unit, defaults `Up` and 24) with one ladder step per unit (`parity-gaps/view.md` §2.2; ADR-1151, ADR-1155) |
| Hand pan, H and Space (Keyboard Shortcuts) | REQ-ASE-021, REQ-ASE-032 | cmd:tool.select (temporary) | specified |
| Timeline show and hide, View > Timeline, Tab (Workspace) | REQ-ASE-721 (`timeline.show_auto`) | none (UI) | specified (`frontend/panels/animation-timeline.md`) |
| Workspace layouts, Shift+W, Default and Mirrored Default, docking (Workspace Layout) | none | none | specified by UI (`frontend/application-shell/workspaces-presets.md`); owned by UI, not an ASE gap |
| Grid: pixel grid, custom grid, visible grid (Preferences, Grid) | REQ-ASE-510 | cmd:grid.set, cmd:grid.reset | specified (ADR-0465) |
| Snap to grid and guides (Preferences, Guides) | REQ-ASE-512 | qry:grid.snap | specified (ADR-0465 tolerance) |
| Guides: create, move, delete (Guides) | REQ-ASE-511 | cmd:guide.create, cmd:guide.move, cmd:guide.delete | specified |
| Symmetry options: horizontal, vertical, axis handle, reset (Symmetry) | REQ-ASE-028 | cmd:tool.set_symmetry | specified (ADR-0472; no diagonal mode) |
| Display options: scroll bars, auto-scroll on edges, wheel zoom (Editor preferences) | REQ-ASE-721 | none (UI prefs) | specified (`part-d-preferences.md` §1.6) |

### 4.8 Help

| Feature (Help menu entries; Troubleshooting, Reset Preferences, Debug Option) | REQ-ASE | cmd: | Status |
|---|---|---|---|
| Documentation (Help) | REQ-ASE-805 | cmd:ui.open_external (`ui:menu.help.documentation`) | specified (`frontend/application-shell/menus-tools-window-settings-help.md`; `parity-gaps/session-help.md` §4) |
| Bug Report and Feedback (Help) | REQ-ASE-805 | cmd:ui.open_external (`ui:menu.help.report_issue`) | specified-with-difference: one target for both entries (ADR-1150) |
| Known Issues (Help) | REQ-ASE-805 | cmd:ui.open_external (`ui:menu.help.changelog`) | specified-with-difference: known issues are part of the release notes (ADR-1150) |
| Keyboard shortcuts, Licenses and About (Help; Eidovra rows) | REQ-ASE-805 | cmd:ui.modal_open (`ui:menu.help.keyboard`, `ui:menu.help.about`); cmd:ui.open_external (`ui:menu.help.licenses`) | specified |
| Troubleshooting (Help) | REQ-ASE-805 | cmd:panel.open (`ui:menu.help.show_log`) | specified-with-difference: the diagnostics log panel is the aid, not a reference page (ADR-1150) |
| Quick Reference, FAQ and Tutorial (Help) | REQ-ASE-805 | none | excluded: no Eidovra page exists for them and the documentation target covers them; ADR-1150 |
| Data Recovery reference page (Help) | REQ-ASE-805, REQ-ASE-803 | none | excluded: replaced by the in-application recovery list; ADR-1150 |
| Reset Preferences, the full reset (Reset Preferences) | REQ-ASE-722 (one group), REQ-ASE-806 (all groups) | cmd:prefs.reset with scope All (`ui:menu.settings.reset_preferences`) | specified-with-difference: every group and the keymap return to defaults and the preferences file is rewritten with defaults, not deleted with its folder (`parity-gaps/session-help.md`; ADR-1150) |
| Debug option, trace log (Debug Option) | REQ-ASE-680 | CLI `--debug` | specified-with-difference: the trace log goes to the log directory, not the desktop (`part-d.md` §3.2; no ADR) |
| Version and About (`--version`) | REQ-ASE-680 | CLI `--version` | specified (`part-d.md` §3.2) |

## 5. Gaps

Round 7 found one feature without an Eidovra requirement: Merge Down (G10, section 4.4). Round 8 fetched the Layers page (`baseline.md` S17, 2026-12-08); every entry it names has a row in section 4.4, and Merge Down, which the page does not describe, is specified by REQ-ASE-821 to REQ-ASE-823. The nine gaps of round 3 are closed by the requirements below, which are defined in
`editor/pixel-editor/parity-gaps/` (index in `index.md` of that directory). Their deficiencies are resolved in `reviews/resolutions/r4-parity.yaml`.

| Gap | Feature | Closed by | Rows |
|---|---|---|---|
| G10 | Merge Down (Layer menu) | REQ-ASE-821, REQ-ASE-822, REQ-ASE-823 (`layer-merge.md`) | section 4.4 |
| G1 | Reopen Closed File and retention of the closed document | REQ-ASE-800, REQ-ASE-801, REQ-ASE-802 (`session-help.md`) | section 4.1 |
| G2 | Recover Files list and Recover Sprite | REQ-ASE-803, REQ-ASE-804 (`session-help.md`) | section 4.1 |
| G3 | Help entries and the full preferences reset | REQ-ASE-805, REQ-ASE-806 (`session-help.md`) | section 4.8 |
| G4 | Zoom presets and hold-key zoom | REQ-ASE-807, REQ-ASE-808 (`view.md`) | section 4.7 |
| G5 | Copy of frames, layers and cels between documents | REQ-ASE-811, REQ-ASE-812, REQ-ASE-813 (`transfer-profile.md`) | section 4.5 |
| G6 | New Sprite from Selection | REQ-ASE-814 (`transfer-profile.md`) | section 4.3 |
| G7 | Colour profile assignment and conversion | REQ-ASE-815, REQ-ASE-816 (`transfer-profile.md`) | section 4.3 |
| G8 | Tiled Mode | REQ-ASE-809, REQ-ASE-810 (`view.md`), REQ-ASE-874 to REQ-ASE-876 (`tiled-drawing.md`) | `pixel-editor-parity-tools.md` section 1 |
| G9 | Numbered image series | REQ-ASE-817, REQ-ASE-818, REQ-ASE-819 (`sequence-cli.md`) | section 4.1 |

Defects of the existing rows were listed with the rows themselves in round 3: the Flip shortcuts (DEF-ASE-R3-913) and the recovery interval defaults
(DEF-ASE-R3-914). The CLI options have their own file, `pixel-editor-parity-cli.md`.
