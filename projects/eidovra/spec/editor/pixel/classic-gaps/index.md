# Classic gaps (area PXL, requirement range 800 to 899)

Owner: PXL. These files specify the features of the reference editor that the parity matrix (`traceability/pixel-editor.md`) listed as gaps in round 3, with full requirements,
acceptance criteria, tests and commands. They define REQ-PXL-800 to REQ-PXL-823 and REQ-PXL-900 to REQ-PXL-911, AC-PXL-800.n to AC-PXL-823.n and AC-PXL-900.n to AC-PXL-911.n, and TEST-PXL-800 to TEST-PXL-823 and TEST-PXL-900 to TEST-PXL-908. The
acceptance criteria, tests and commands. They define REQ-PXL-800 to REQ-PXL-823 and REQ-PXL-1000 to REQ-PXL-1039, AC-PXL-800.n to AC-PXL-823.n and AC-PXL-1000.n to AC-PXL-1039.n, and TEST-PXL-800 to TEST-PXL-823 and TEST-PXL-1000 to TEST-PXL-1039. The
parts A to D files (`parity/`) own the numbers 001 to 799 and are unchanged by these files.

The reference behaviour was checked against the reference documentation on 2026-12-07. Where a page is silent the file says so and records an Eidovra decision.

## 1. Files

| File | Gaps closed | Requirements | Decisions |
|---|---|---|---|
| `session-help.md` | Reopen Closed File, Open Recent, Recover Files, Help entries, full reset | REQ-PXL-800 to REQ-PXL-806 | ADR-1150 |
| `view.md` | Zoom presets, hold-key zoom, Tiled Mode setting and display, View > Show toggles | REQ-PXL-807 to REQ-PXL-810, REQ-PXL-877 | ADR-1151, ADR-1152 (partly superseded), ADR-1202 |
| `tiled-drawing.md` | Tiled Mode drawing, selection, move and paste wrap into the canvas | REQ-PXL-874 to REQ-PXL-876 | ADR-1201 |
| `brush-slots.md` | Brush slots with saved-parameter locks, the space-key brush transform | REQ-PXL-872, REQ-PXL-873 | ADR-1199, ADR-1200 |
| `transfer-profile.md` | Copy between files, New Sprite from Selection, colour profile | REQ-PXL-811 to REQ-PXL-816 | ADR-1153 |
| `sequence-cli.md` | Numbered image series, CLI crop and slice | REQ-PXL-817 to REQ-PXL-820 | ADR-1154 |
| `layer-merge.md` | Merge Down (Layer menu) | REQ-PXL-821 to REQ-PXL-823 | ADR-1157 |
| `tool-options.md` | Eyedropper pick mode and sample source, Move tool Auto Select Layer and multi-cel drag, Paint Bucket connectivity, stop at grid and visible layers, Gradient dithering | REQ-PXL-850 to REQ-PXL-857 | ADR-1189 to ADR-1192 |
| `../selection/drop-and-modifiers.md` | Selection Opaque or Transparent drop mode, transparent colour, and the selection action modifiers | REQ-PXL-858 to REQ-PXL-863 | ADR-1193, ADR-1194 |
| `paste-reference.md` | Floating paste with a live preview, paste as reference layer, new reference layer from an image; Feather is not a feature of the reference editor | REQ-PXL-900 to REQ-PXL-903 | ADR-1205, ADR-1206 |
| `resize-rotate.md` | Sprite Size Bilinear and RotSprite, selection rotation Fast or RotSprite | REQ-PXL-904 to REQ-PXL-906 | ADR-1207, ADR-1208 |
| `filters-indexed.md` | Convolution user matrices, adjustments and filters on Indexed sprites, quantisation of a palette range | REQ-PXL-907 to REQ-PXL-911 | ADR-1209, ADR-1210, ADR-1211 |
| `file-commands.md` | Save Copy As, Repeat Last Export, Close All, Export Area | REQ-PXL-930 to REQ-PXL-932, REQ-PXL-1120 | ADR-1215, ADR-1270 |
| `wheel-actions.md` | Mouse wheel actions of the sprite editor, Drag Value targets, numeric drag fields | REQ-PXL-1121 to REQ-PXL-1123 | ADR-1271 |
| `frame-layer-tag-commands.md` | Solo Layer, New Empty Frame, Constant Frame Rate, tag groups, files dropped on the timeline | REQ-PXL-933 to REQ-PXL-937 | ADR-1215 |
| `input-run-command.md` | Run Command window, mouse Back and Forward chords, a key that simulates a mouse button | REQ-PXL-938 to REQ-PXL-941 | ADR-1216 |
| `stabilizer.md` | The Stabilizer: setting, Q16 filter, where it applies | REQ-PXL-1101, REQ-PXL-1102 | ADR-1260 |
| `brush-cursor.md` | Brush preview at the cursor, snap brush to grid | REQ-PXL-1103, REQ-PXL-1104 | ADR-1261 |
| `playback-modes.md` | The reference playback machine, Play All, Play Subtags, Play Once, speed rows | REQ-PXL-1080 to REQ-PXL-1082 | ADR-1254 |
| `editor-options-gaps.md` | Same ink, used palette entries, other-layers opacity, layer stepping, scroll to centre, copy path | REQ-PXL-1076 to REQ-PXL-1079 | ADR-1252 |
| `view-frame-mask-gaps.md` | Frame navigation by tag, Go to Frame, Duplicate View, Full Screen Preview, MSK selection files, script debugger | REQ-PXL-1071 to REQ-PXL-1075 | ADR-1251 |
| `menu-mnemonics.md` | Menu, row and alert-button mnemonics | REQ-PXL-1060 | ADR-1249 |
| `colour-management.md` | ICC profiles, assign and convert, colour preferences, file policy, display transform | REQ-PXL-1050 to REQ-PXL-1056 | ADR-1248 |
| `action-modifiers.md` | Freehand and shape action modifiers | REQ-PXL-1040 to REQ-PXL-1048 | ADR-1245 to ADR-1247 |
| `colour-ui.md` | Colour selector, not-in-palette warning, palette gradient, presets, hex copy, view options, screen pick | REQ-PXL-960 to REQ-PXL-966 | ADR-1223 |
| `slice-ops.md` | Slice copy, paste, duplicate, move with content | REQ-PXL-970 to REQ-PXL-973 | ADR-1224 |
| `timeline-marks.md` | Layer mode and linked-cel indicators, tag end drag | REQ-PXL-974, REQ-PXL-975 | ADR-1225 |
| `scripting.md` | Scripts menu and folder, scripting API, `--script`, `--script-param`, `--shell` | REQ-PXL-1000 to REQ-PXL-1019 | ADR-1237, ADR-1238, ADR-1244 |
| `extensions.md` | Extensions: themes, languages, palettes, dithering matrices, key sets, scripts, custom file formats | REQ-PXL-1020 to REQ-PXL-1039 | ADR-1239 to ADR-1244 |

## 2. Commands and queries defined here

| Identifier | Namespace owner | File |
|---|---|---|
| cmd:sprite.reopen_closed, qry:sprite.closed_documents | PXL `sprite` | `session-help.md` |
| cmd:tool.set_tiled_mode, qry:tool.tiled_mode, cmd:tool.set_show | PXL `tool` | `view.md` |
| cmd:brush.save_slot, cmd:brush.set_slot_lock, cmd:brush.apply_slot, cmd:brush.delete_slot, cmd:brush.transform, qry:brush.slots | PXL `brush` | `brush-slots.md` |
| cmd:sprite.transfer, cmd:sprite.assign_profile, cmd:sprite.convert_profile | PXL `sprite` | `transfer-profile.md` |
| cmd:clipboard.new_sprite_from_selection | PXL `clipboard` | `transfer-profile.md` |
| cmd:sprite.import_sequence, qry:sprite.sequence | PXL `sprite` | `sequence-cli.md` |
| cmd:layer.merge_down | PXL `layer` | `layer-merge.md` |
| cmd:color.pick | PXL `color` | `tool-options.md` |
| cmd:cel.translate | PXL `cel` | `tool-options.md` |
| cmd:tool.set_drop | PXL `tool` | `../selection/drop-and-modifiers.md` |
| cmd:transform.move_drop, cmd:transform.apply_drop | PXL `transform` | `../selection/drop-and-modifiers.md` |
| cmd:clipboard.paste_begin, cmd:clipboard.paste_move, cmd:clipboard.paste_commit, cmd:clipboard.paste_cancel, qry:clipboard.paste_preview, cmd:clipboard.paste_as_reference_layer | PXL `clipboard` | `paste-reference.md` |
| cmd:layer.create_reference | PXL `layer` | `paste-reference.md` |
| cmd:image.convolution_matrix, qry:image.parse_convolution_matrices | PXL `image` | `filters-indexed.md` |
| cmd:sprite.repeat_last_export, cmd:sprite.close_all, qry:sprite.last_export | PXL `sprite` | `file-commands.md` |
| cmd:layer.solo, cmd:frame.create_empty, cmd:sprite.import_drop, qry:tag.groups | PXL `layer`, `frame`, `sprite`, `tag` | `frame-layer-tag-commands.md` |
| cmd:tool.simulate_button, qry:ui.palette_expression | PXL `tool`, UI `ui` (pure query defined by PXL) | `input-run-command.md` |
| cmd:palette.gradient, cmd:palette.apply_library, qry:palette.library | RAS `palette` (defined by PXL) | `colour-ui.md` |
| cmd:color.pick_screen | PXL `color` | `colour-ui.md` |
| cmd:slice.copy, cmd:slice.paste, cmd:slice.duplicate, cmd:slice.move | PXL `slice` | `slice-ops.md` |
| cmd:script.run, cmd:script.abort, cmd:script.rescan, cmd:script.open_folder, qry:script.list, qry:script.status | PXL `script` | `scripting.md` |
| cmd:cel.write_image | PXL `cel` | `scripting.md` |
| cmd:extension.install, cmd:extension.set_enabled, cmd:extension.uninstall, cmd:extension.open_folder, qry:extension.list, qry:extension.get | PXL `extension` | `extensions.md` |

## 3. Work that other owners must do

The requirements here depend on rows and fields of other owners. They are raised as deficiencies in `reviews/resolutions/r4-classic.yaml`: ARCH (session fields `closed_documents` and
the tiled mode, the tick expiry step), PER (record on `cmd:document.close`, retained undo stack, the list and recover commands of crash sessions), UI (menu rows for Reopen Closed File,
Tiled Mode, zoom levels 16 and 32, New Sprite from Selection, the load-sequence confirmation and the Recover Files panel) and the PXL shortcut and preference tables (the keys 1 to 6,
`Mod+Shift+T`, `Mod+Alt+N` and `files.closed_retention_min`). Each requirement is complete without those rows: its acceptance criteria use the existing commands and the behaviour
stated here.

The REQ numbers 960 to 975 are not in the 800 to 899 range of this index; the three files above (WG-6836) use the range allotted to that work and the files
keep the headings of this folder. They also need a session field `SliceClipboardState` (ARCH `SessionState`, `slice-ops.md` §2) and three
icon rows (the effects `Effect::SampleWindowPixel` and `Effect::SampleDesktopPixel` are in the `Effect` enum, ADR-1273) (`ui:icon` rows for the layer modes, `design-system/icons.md`); each is raised in the ledger `tools/eidovra-spec/ledger-WG-6836.md`.

## 4. ADR numbers

The PXL range 0450 to 0499 of `traceability/identifiers.md` section 1.1 is fully allocated, so ADR-1150 to ADR-1154 take the next free numbers. A deficiency asks the principal to assign
the range 1150 to 1159 to PXL or to renumber these records.
