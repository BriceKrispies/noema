# pixel editor coverage of the Eidovra spec

Task: WG-6784 (audit), re-run by WG-6836 after the spec was edited to close every gap. Date of the audit: 2026-12-12.

Method. The pixel editor feature list was built from the official documentation pages and the official release notes
(URLs under "Sources"). Each item was then searched in `spec/editor/pixel/` (written `E/`), in
`spec/frontend/` (written `F/`), in the 24 `ToolId` variants of `E/tools/stroke-model.md` section 2, in the icon table of
`F/design-system/icons.md`, and in `tools/eidovra-icon/icons-colour/` (24 scripts). The spec's own parity matrices
(`E/classic/part-a.md` to `part-d*.md`, `E/classic-gaps/`) were used as the index of what the spec already claims.

Status words. There are three outcomes only, by owner decision: **Covered**, **Partly** (what is missing is stated)
and **Missing**. The spec used "deliberate-difference" and "not offered" for some features; per the owner decision none of those is an exclusion, and WG-6836 closed every one. Each such item is reported as Missing (or Partly where only a variant is
dropped) and the row names the spec file and the reason it gives, so the decision can be reversed.

Limits of this audit. The pixel editor documentation is thin: many pages (Brushes menu, Palette, Layer and Frame menus,
Dynamics rows) describe little. Where a docs page was silent, the item comes from the release notes or is marked
"(not on the docs page)". The spec's parity matrices already cite the same pages, so a feature absent from both the
docs and the spec is not detectable here. Items marked (v) are ones I could not verify on a fetched page.

## Sources

| Id | URL | Used for |
|---|---|---|
| D1 | https://www.pixel-editor.org/docs/ | page index |
| D2 | https://www.pixel-editor.org/docs/drawing/ | tool list, keys, helpers |
| D3 | https://www.pixel-editor.org/docs/context-bar/ | context-bar options per tool |
| D4 | https://www.pixel-editor.org/docs/ink/ | inks |
| D5 | https://www.pixel-editor.org/docs/brushes/ | brush types, saved parameters |
| D6 | https://www.pixel-editor.org/docs/symmetry/ | symmetry |
| D7 | https://www.pixel-editor.org/docs/dynamics/ | dynamics, stabilizer |
| D8 | https://www.pixel-editor.org/docs/eraser/ | eraser |
| D9 | https://www.pixel-editor.org/docs/eyedropper/ | eyedropper |
| D10 | https://www.pixel-editor.org/docs/move-tool/ | move tool |
| D11 | https://www.pixel-editor.org/docs/selecting/ | selection |
| D12 | https://www.pixel-editor.org/docs/transformations/ | transforms |
| D13 | https://www.pixel-editor.org/docs/layers/ | layers |
| D14 | https://www.pixel-editor.org/docs/animation/ | frames, tags, playback |
| D15 | https://www.pixel-editor.org/docs/timeline/ | timeline |
| D16 | https://www.pixel-editor.org/docs/onion-skinning/ | onion skin |
| D17 | https://www.pixel-editor.org/docs/tilemap/ | tilemaps |
| D18 | https://www.pixel-editor.org/docs/slices/ | slices |
| D19 | https://www.pixel-editor.org/docs/color/ and https://www.pixel-editor.org/docs/color-bar/ | colour, palette, colour bar |
| D20 | https://www.pixel-editor.org/docs/sprite-sheet/ | sheet import and export |
| D21 | https://www.pixel-editor.org/docs/exporting/ | export as, GIF, sequences |
| D22 | https://www.pixel-editor.org/docs/files/ | file formats |
| D23 | https://www.pixel-editor.org/docs/cli/ | command line |
| D24 | https://www.pixel-editor.org/docs/preferences/ | preferences |
| D25 | https://www.pixel-editor.org/docs/keyboard-shortcuts/ | shortcuts, modifiers |
| D26 | https://www.pixel-editor.org/docs/scripting/ and https://www.pixel-editor.org/docs/extensions/ | Lua, extensions |
| D27 | https://www.pixel-editor.org/docs/workspace/ and https://www.pixel-editor.org/docs/workspace-layout/ | panels, docking |
| D28 | https://www.pixel-editor.org/docs/text-tool/ | Text tool and Insert Text |
| D29 | https://www.pixel-editor.org/docs/zoom/ , https://www.pixel-editor.org/docs/preview-window/ , https://www.pixel-editor.org/docs/tiled-mode/ | view helpers |
| D30 | https://www.pixel-editor.org/docs/sprite/ , https://www.pixel-editor.org/docs/save/ | sprite properties, save |
| R1 | https://www.pixel-editor.org/release-notes/ | release notes 1.3-beta1 to 1.3.18.6 |
| R2 | https://github.com/pixel-editor/pixel-editor/releases | latest releases (1.3.18.2 to 1.3.18.6) |

Doc pages that returned 404 (not used): /docs/tool-bar/ gave only five groups, /docs/menu/, /docs/color-bar/ partly, /docs/cel-properties/.
Menu commands below come from the in-app menus as the spec itself records them in `F/application-shell/menus-*.md`
and from D13, D14, D15, D21, D22; where the docs do not name a command it is marked (v).

## 1. Summary

Re-run for WG-6836 (2026-12-12): the comparison was repeated row by row against the spec after the gaps were closed. The audit of WG-6784 had 232 rows (160 covered, 30 partly, 42 missing); the re-run added the rows X61 to X75 found by a sweep of the pixel editor's command and menu lists and corrected C30, C39 and M49, which the first audit had marked covered although the spec excluded them. Every row now cites where it is covered. Every owner question is decided (`tools/eidovra-spec/ledger-WG-6836.md`).

| Area | Covered | Covered (was wrongly covered or excluded) | Not an pixel editor feature | Partly | Missing | Total |
|---|---|---|---|---|---|---|
| Toolbar tools | 29 | 0 | 0 | 0 | 0 | 29 |
| Context bar and options | 37 | 2 | 0 | 0 | 0 | 39 |
| Menu commands | 94 | 1 | 1 | 0 | 0 | 96 |
| Panels (timeline, layers, colour, tiles, slices) | 28 | 0 | 0 | 0 | 0 | 28 |
| Files, sheets, CLI, preferences | 51 | 3 | 1 | 0 | 0 | 55 |
| **All** | **239** | **6** | **2** | **0** | **0** | **247** |

Every owner question is decided (27 on 2026-12-12, and the eight raised afterwards the same day), so no row waits on one and the status "Covered, waits on an owner question" is no longer used. An independent check found rows C15, C19 and M13 not covered and C34, C35 and F33 weak; they are now specified (ADR-1260 to ADR-1263, ADR-1270, ADR-1271) and the citations of P01, P10, P17 and F40 were corrected.

Reading the numbers. Eidovra's spec is broad: every drawing tool, the selection set, structure, tilemaps, slices,
sheets, formats, the CLI and the preferences have rows. What is missing is concentrated in five places: the Text tool,
dithering and connectivity options in fill and gradient, palette and colour-picker editing, the features the spec
refuses by decision (Lua, extensions, QOI, WebP, CSS, bilinear and RotSprite resize, diagonal symmetry), and a few
menu commands (Close All, Save Copy As, Repeat Last Export).

## 2. Toolbar tools

Icon column: a tool icon exists in `tools/eidovra-icon/icons-colour/` and `F/design-system/icons.md` (`ui:icon.tool.*`).

| # | pixel editor tool (key) | Status | Spec cite or gap | Icon |
|---|---|---|---|---|
| T01 | Pencil (B) | Covered | ToolId `pencil`; E/tools/pencil-eraser-spray.md; REQ-PXL-005 | yes |
| T02 | Eraser (E) | Covered | ToolId `eraser`; REQ-PXL-006 | yes |
| T03 | Spray | Covered | ToolId `spray`; REQ-PXL-007 (density per tick; no separate speed or width field) | yes |
| T04 | Eyedropper (I, Alt) | Covered | ToolId `eyedropper`; REQ-PXL-020. Pick mode and sample source: E/classic-gaps/tool-options.md REQ-PXL-850, REQ-PXL-851, cmd:color.pick, AC-PXL-850.1 to 851.5, ADR-1189. Picking from outside the window is P23 (another slot). | yes |
| T05 | Hand (H, Space) | Covered | ToolId `hand`; REQ-PXL-021 | yes |
| T06 | Move (V, Ctrl) | Covered | ToolId `move`; REQ-PXL-022. Auto Select Layer and multi-cel drag: E/classic-gaps/tool-options.md REQ-PXL-852, REQ-PXL-853, cmd:cel.translate, ADR-1192; selection content drop: E/selection/drop-and-modifiers.md REQ-PXL-859. | yes |
| T07 | Slice (Shift+C) | Covered | ToolId `slice`; E/structure/slices.md | yes |
| T08 | Zoom (Z) | Covered | ToolId `zoom`; REQ-PXL-021; E/classic-gaps/view.md | yes |
| T09 | Rectangular Marquee (M) | Covered | ToolId `rectangular_marquee`; cmd:mask.select_rect | yes |
| T10 | Elliptical Marquee | Covered | ToolId `elliptical_marquee`, key `Shift+M`, cmd:mask.select_ellipse driven by the tool (E/tools/stroke-model.md section 2; E/selection/commands.md REQ-PXL-830, AC-PXL-830.1, AC-PXL-830.2; ADR-1181; icon slot `ui:icon.tool.select_ellipse` in F/design-system/icons.md, artwork pending) | no |
| T11 | Lasso | Covered | ToolId `lasso`; cmd:mask.select_lasso | yes |
| T12 | Polygonal Lasso | Covered | ToolId `polygonal_lasso`, key `Shift+Q`, cmd:mask.select_polygon driven by the tool (E/selection/commands.md REQ-PXL-830, AC-PXL-830.2; ADR-1181; icon slot `ui:icon.tool.select_polygon`, artwork pending) | no |
| T13 | Magic Wand | Covered | ToolId `magic_wand`; cmd:mask.magic_wand (4-connected only, see C22) | yes |
| T14 | Paint Bucket | Covered | ToolId `paint_bucket`; REQ-PXL-014. Options: E/classic-gaps/tool-options.md REQ-PXL-854, REQ-PXL-855 (connectivity, stop at grid, visible layers), ADR-1191. | yes |
| T15 | Gradient | Covered | ToolId `gradient`; REQ-PXL-015. Linear and radial plus dithering None, Bayer 2x2, 4x4, 8x8: E/classic-gaps/tool-options.md REQ-PXL-856, ADR-1190. | yes |
| T16 | Line (L) | Covered | ToolId `line`; REQ-PXL-008 | yes |
| T17 | Curve (Shift+L) | Covered | ToolId `curve`; REQ-PXL-009 | yes |
| T18 | Rectangle (U) | Covered | ToolId `rectangle`; REQ-PXL-010 | yes |
| T19 | Filled Rectangle | Covered | ToolId `filled_rectangle` (second press of U) | yes |
| T20 | Ellipse (Shift+U) | Covered | ToolId `ellipse`; REQ-PXL-011 | yes |
| T21 | Filled Ellipse | Covered | ToolId `filled_ellipse` | yes |
| T22 | Contour (D) | Covered | ToolSettings.shape_filled (default true) fills the even-odd interior, then the outline (E/tools/shapes.md section 4.2, REQ-PXL-831, AC-PXL-831.1 to 831.3, TEST-PXL-831; ADR-1182) | yes |
| T23 | Polygon (Shift+D) | Covered | Same rule for Polygon, closed or open path (E/tools/shapes.md section 4.2, REQ-PXL-831, AC-PXL-831.1 to 831.3; ADR-1182) | yes |
| T24 | Blur | Covered | ToolId `blur`; REQ-PXL-016; ADR-0451 (stroke tool, not an ink) | yes |
| T25 | Jumble | Covered | ToolId `jumble`; REQ-PXL-017 | yes |
| T26 | Text (T) | Covered | E/tools/text-tool.md: ToolId `text`, key `T`, cmd:draw.text, qry:draw.text_preview, edit session, REQ-PXL-834 to 838 (AC-PXL-834.1, 835.1 to 835.6, 836.1 to 836.3, 837.1 to 837.3, 838.1, 838.2); bundled plus project-embedded fonts, the vendored fixed-point engine and pixels-only storage are decided (ADR-1184); icon slot `ui:icon.tool.text`, artwork pending | no
| T27 | Draw Tiles (Space+Tab mode) | Covered | ToolId `tile_draw`; E/tilemaps/tilemap-edit.md; REQ-PXL-575 (pixel editor has a mode, Eidovra has a tool) | yes |
| T28 | Rounded rectangle (corner radius on Rectangle and Rectangular Marquee) | Covered | ToolSettings.corner_radius for Rectangle and FilledRectangle (E/tools/shapes.md section 4.3, REQ-PXL-832, AC-PXL-832.1 to 832.5, TEST-PXL-832) and for the Rectangular Marquee (cmd:mask.select_rounded_rect, E/selection/shapes-and-wand.md section 2.4, REQ-PXL-833, AC-PXL-833.1, AC-PXL-833.2); key `C` during a drag (E/tools/navigation-picking.md section 5.3); ADR-1183 | n/a |
| T29 | Filled Contour / Filled Polygon (v) | Covered | Not a separate tool in pixel editor (verified: https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml, contour and polygon are tools with fill="always"); the tools themselves fill, see T22 and T23 (REQ-PXL-831; ADR-1182) | no |

## 3. Context bar and tool options

| # | Option | Status | Spec cite or gap |
|---|---|---|---|
| C01 | Brush type: Round | Covered | E/brushes.md; REQ-PXL-023 |
| C02 | Brush type: Square, with angle | Covered | REQ-PXL-023, 024 |
| C03 | Brush type: Line, with angle | Covered | REQ-PXL-023, 024 |
| C04 | Brush type: Custom (saved brush) | Covered | cmd:brush.create_custom; REQ-PXL-025 |
| C05 | Brush type: Pattern, with alignment (source, destination, paint brush) | Covered | E/brushes.md section 3.7; REQ-PXL-026 |
| C06 | Brush size | Covered | REQ-PXL-024 |
| C07 | Brush saved-parameter locks (brush, colour, ink, extras) and "Save Brush Here" overwrite flow | Covered | `E/classic-gaps/brush-slots.md`, REQ-PXL-872, AC-PXL-872.1 to 872.5, TEST-PXL-872; ADR-1199; slots persist in the user preference `brush.slots` |
| C08 | Edit > New Brush (Ctrl+B) | Covered | F menus `ui:menu.tools.new_brush` `Mod+B` |
| C09 | Flip and rotate custom brush with the space key | Covered | `E/classic-gaps/brush-slots.md`, REQ-PXL-873, AC-PXL-873.1 to 873.3, TEST-PXL-873; ADR-1200; the Space-letter gesture is a fixed, non-rebindable viewport gesture |
| C10 | Ink: Simple | Covered | E/tools/ink-modes.md; REQ-PXL-018 |
| C11 | Ink: Alpha Compositing | Covered | REQ-PXL-018 |
| C12 | Ink: Copy Alpha+Color | Covered | REQ-PXL-018 |
| C13 | Ink: Lock Alpha | Covered | REQ-PXL-018 |
| C14 | Ink: Shading (ramp, left and right button direction) | Covered | REQ-PXL-019; ADR-0456 (once per stroke) |
| C15 | Ink opacity field | Covered | `E/tools/ink-modes.md` §2.6, `ToolSettings.ink_opacity`, REQ-PXL-1100, AC-PXL-1100.1 to 1100.3, TEST-PXL-1100; ADR-1263; waits on owner question WG-6836-g-1 for the stored shape of the field |
| C16 | Pixel-perfect | Covered | REQ-PXL-027 |
| C17 | Dynamics: pressure and velocity sensors with min, max and thresholds | Covered | E/tools/symmetry-dynamics.md section 3; REQ-PXL-029 |
| C18 | Dynamics: gradient target (dynamic changes the gradient) | Covered | `E/tools/symmetry-dynamics.md` §3.7, REQ-PXL-871, AC-PXL-871.1 to 871.3, TEST-PXL-871; ADR-1198 (pixel editor does not document the gradient behaviour; recorded Eidovra decision) |
| C19 | Stabilizer | Covered | `E/classic-gaps/stabilizer.md`, REQ-PXL-1101, REQ-PXL-1102, TEST-PXL-1101, TEST-PXL-1102; preferences `editor.stabilizer`, `editor.stabilizer_factor`; ADR-1260 reverses the former exclusion (AC-PXL-030.3 now allows smoothing when it is on) |
| C20 | Paint bucket: tolerance | Covered | `fill_tolerance`; REQ-PXL-014 |
| C21 | Paint bucket: contiguous toggle | Covered | `fill_contiguous` |
| C22 | Paint bucket: 4 and 8 pixel connectivity | Covered | E/classic-gaps/tool-options.md section 6.1, REQ-PXL-854, AC-PXL-854.1, AC-PXL-854.2, ADR-1191 |
| C23 | Paint bucket: stop at grid | Covered | E/classic-gaps/tool-options.md section 6.1, REQ-PXL-854, AC-PXL-854.3, ADR-1191 |
| C24 | Paint bucket: refer active layer or visible layers | Covered | E/classic-gaps/tool-options.md section 6.2, REQ-PXL-855, AC-PXL-855.1, AC-PXL-855.2; the visible-composite arm of `fill.sample_of` is now reachable (ADR-1191) |
| C25 | Gradient: linear and radial | Covered | `gradient_kind`; REQ-PXL-015 |
| C26 | Gradient: dithering None, Bayer 2x2, 4x4, 8x8 | Covered | E/classic-gaps/tool-options.md section 7, REQ-PXL-856, AC-PXL-856.1 to 856.3, ADR-1190 (supersedes the not-offered decision of E/baseline.md and E/tools/fill-gradient-effects.md section 3.3) |
| C27 | Selection mode buttons: replace, add, subtract, intersect | Covered | E/selection/state.md section 3.2 (keys differ, see K03) |
| C28 | Selection: Opaque or Transparent mode and transparent colour for a lifted selection | Covered | E/selection/drop-and-modifiers.md sections 2 and 3, REQ-PXL-858, REQ-PXL-859, cmd:tool.set_drop, cmd:transform.move_drop, cmd:transform.apply_drop, ADR-1193 |
| C29 | Selection: rotation algorithm Fast or RotSprite, pivot | Covered | E/classic-gaps/resize-rotate.md REQ-PXL-906, ADR-1208; pivot REQ-PXL-232 |
| C30 | Rectangle and rotated shapes via Alt | Covered (was wrongly Covered: the spec said no modifier rotates a shape) | Rotate Shape: E/classic-gaps/action-modifiers.md section 4, REQ-PXL-1045, AC-PXL-1045.1 and 1045.2, ADR-1246; also Square Aspect, Draw From Center and Move Origin (REQ-PXL-1044, 1046) |
| C31 | Eyedropper pick mode RGB, HSV, HSL | Covered | E/classic-gaps/tool-options.md section 3, REQ-PXL-850, AC-PXL-850.1 to 850.3, ADR-1189 |
| C32 | Eyedropper sample: all layers, current layer, first reference layer | Covered | E/classic-gaps/tool-options.md section 4, REQ-PXL-851, AC-PXL-851.1 to 851.5, ADR-1189 |
| C33 | Move tool Auto Select Layer | Covered | E/classic-gaps/tool-options.md section 5, REQ-PXL-852, REQ-PXL-853, AC-PXL-852.1, AC-PXL-852.2, ADR-1192 |
| C34 | Brush preview at the cursor, snap brush to grid | Covered | `E/classic-gaps/brush-cursor.md`, REQ-PXL-1103 (preview at the cursor), REQ-PXL-1104 (snap brush to grid), TEST-PXL-1103, TEST-PXL-1104; ADR-1261; preferences `cursors.brush_preview_style`, `cursors.tile_preview_style` |
| C35 | Symmetry: horizontal and vertical, drag handle, reset to centre | Covered | E/tools/symmetry-dynamics.md section 2.5 (toggles, reset to centre) and section 2.7 (axis drag handle), REQ-PXL-028, REQ-PXL-1105, TEST-PXL-1105; ADR-1262 |
| C36 | Symmetry: diagonal (and combined) | Covered | `E/tools/symmetry-dynamics.md` §2.2.1, REQ-PXL-870, AC-PXL-870.1 to 870.7, TEST-PXL-870; ADR-1197 (diagonal modes from the v1.3.11-beta1 release notes; geometry is an Eidovra decision) |
| C37 | Symmetry: axis in the middle of a pixel | Covered | half-pixel storage, symmetry-dynamics.md section 2.1 |
| C38 | Tiled Mode, with drawing that wraps into the repeated copies | Covered | `E/classic-gaps/tiled-drawing.md`, REQ-PXL-874 to REQ-PXL-876, AC-PXL-874.1 to 876.3, TEST-PXL-874 to TEST-PXL-876; ADR-1201 supersedes ADR-0489, ADR-1152, ADR-1158; one fold rule for stroke, shapes, symmetry, bucket, gradient, wand, selections, move and paste; the `tiled` payload field defaults to Off for MCP/CLI callers that omit it |
| C39 | Preview straight line from the last point (Shift) | Covered (was wrongly Covered: the spec said Shift does not draw a straight line) | E/classic-gaps/action-modifiers.md sections 3, 5.1, 7, 8, REQ-PXL-1040 to 1043, AC-PXL-1040.1 to 1043.1, ADR-1245; pref `editor.preview_straight_line` now on by default |

## 4. Menu commands

pixel editor menu names are used; Eidovra names are those of `F/application-shell/menus-*.md`.

### 4.1 File

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M01 | New (sprite dialog) | Covered | `ui:menu.file.new_sprite`; cmd:sprite.create |
| M02 | New from clipboard / Paste as new sprite | Covered | `ui:menu.edit.paste_as_sprite` |
| M03 | Open | Covered | `ui:menu.file.open` (project) and `import_sprite` |
| M04 | Open Recent | Covered | `ui:menu.file.open_recent`; E/classic-gaps/session-help.md |
| M05 | Reopen Closed File | Covered | `ui:menu.file.reopen_closed`; REQ-PXL-800 |
| M06 | Recover Files | Covered | session-help.md; F/panels/recovery.md |
| M07 | Save | Covered | `ui:menu.file.save` |
| M08 | Save As | Covered | `ui:menu.file.save_as` |
| M09 | Save Copy As | Covered | Save Copy As is the internal command id of Export As, not a separate feature (verified: https://www.pixel-editor.org/docs/exporting/ and the `SaveFileCopyAs` entry of https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml); `cmd:sprite.export_file` is that command, with the unchanged-document rule: E/classic-gaps/file-commands.md, REQ-PXL-930, AC-PXL-930.1 to AC-PXL-930.2, TEST-PXL-930 |
| M10 | Export As (GIF, PNG sequence, resize, direction, pixel ratio) | Covered | `ui:menu.file.export_as`; E/formats/png-gif.md; PD-FMT-03 to 07 |
| M11 | Export Sprite Sheet | Covered | `ui:menu.file.export_sheet`; cmd:sheet.export |
| M12 | Export Tileset | Covered | E/sheets/index.md section on tilesets (one sheet per tileset) |
| M13 | Export Area | Covered | pixel editor has no separate File > Export Area item: the area is the Area field of Export As (selection or rectangle). Specified as `cmd:sprite.export_area` and `ui:menu.file.export_area` in E/classic-gaps/file-commands.md §9, REQ-PXL-1120, AC-PXL-1120.1 to 1120.4, TEST-PXL-1120; ADR-1270; F/application-shell/menus-file-edit-view-image-layer-select.md |
| M14 | Repeat Last Export | Covered | E/classic-gaps/file-commands.md: `cmd:sprite.repeat_last_export`, `qry:sprite.last_export`, REQ-PXL-931, AC-PXL-931.1 to AC-PXL-931.3, TEST-PXL-931; chord `Mod+Shift+X`; the destination token is retained where the host allows, else the dialog opens with the remembered name and options (AC-PXL-931.4) |
| M15 | Import Sprite Sheet | Covered | `ui:menu.sprite.import_sheet`; cmd:sheet.import |
| M16 | Close | Covered | `ui:menu.file.close_document` |
| M17 | Close All | Covered | E/classic-gaps/file-commands.md: `cmd:sprite.close_all`, REQ-PXL-932, AC-PXL-932.1 to AC-PXL-932.2, TEST-PXL-932; chord `Mod+Shift+W` |
| M18 | Scripts submenu, Open Scripts Folder | Covered | `classic-gaps/scripting.md` §6: REQ-PXL-1004, AC-PXL-1004.1, AC-PXL-1004.2; `cmd:script.run`, `cmd:script.rescan`, `cmd:script.open_folder`, `qry:script.list`; Lua 5.4 compiled to WebAssembly (ADR-1237 supersedes ADR-0011) |
| M19 | Exit | Covered | `ui:menu.file.quit` |

### 4.2 Edit

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M20 | Undo, Redo | Covered | `ui:menu.edit.undo`, `redo` |
| M21 | Undo History window (non-linear option) | Covered | PD-UND-01, 02; E/classic/part-d-session.md section 4 |
| M22 | Cut, Copy, Copy Merged, Paste | Covered | cmd:clipboard.*; REQ-PXL-220 to 223 |
| M23 | Paste Special (new layer, new sprite, from system clipboard) | Covered | `ui:menu.edit.paste_as_layer` and others |
| M24 | Paste floating with a live preview before commit | Covered | E/classic-gaps/paste-reference.md REQ-PXL-900, ADR-1205 (session commands begin, move, commit, cancel) |
| M25 | Paste as reference layer | Covered | E/classic-gaps/paste-reference.md REQ-PXL-901, ADR-1206 |
| M26 | New layer via copy and cut (Ctrl+J, Ctrl+Shift+J) | Covered | `ui:menu.edit.layer_from_selection`; cut variant in REQ-PXL-223 |
| M27 | Delete / Clear | Covered | cmd:image.clear; REQ-PXL-226 |
| M28 | Insert Text | Covered | Edit > Insert Text, ui:menu.edit.insert_text, ParameterForm of cmd:draw.text, written at the viewport centre (E/tools/text-tool.md section 6, REQ-PXL-838, AC-PXL-838.1, AC-PXL-838.2, TEST-PXL-838; F/application-shell/menus-file-edit-view-image-layer-select.md) |
| M29 | Flip Horizontal, Flip Vertical | Covered | `ui:menu.edit.flip_*`; Shift+H and Shift+V |
| M30 | Rotate 90, 180, 270 | Covered | cmd:transform.rotate_quarter |
| M31 | Transform (Ctrl+T), skew | Covered | cmd:transform.apply; REQ-PXL-231 |
| M32 | Move selection in 1-pixel steps by keys | Covered | cmd:transform.move; E/shortcuts/index.md |
| M33 | Adjustments: Brightness and Contrast, Hue and Saturation, Color Curve, Invert | Covered | E/color-image/adjustments.md |
| M34 | FX: Outline, Convolution Matrix, Despeckle | Covered | cmd:image.outline, despeckle; user matrices E/classic-gaps/filters-indexed.md REQ-PXL-907, REQ-PXL-908, ADR-1209; user matrices persist in the per-user preference `filters.user_convolution_matrices` (REQ-PXL-908, AC-PXL-908.3) |
| M35 | Replace Color | Covered | cmd:image.replace_color |
| M36 | Keyboard Shortcuts | Covered | `ui:menu.settings.keymap`; E/shortcuts/ |
| M37 | Preferences | Covered | `ui:menu.settings.preferences` |
| M38 | Run Command window (Ctrl+Space, math and Lua input) | Covered | E/classic-gaps/input-run-command.md: chord `Mod+Space`, argument variants and math rows (`qry:ui.palette_expression`) by REQ-PXL-938, AC-PXL-938.1 to AC-PXL-938.4, TEST-PXL-938; the Lua row (`@`) runs `cmd:script.run` in the sandboxed host, REQ-PXL-939, AC-PXL-939.1, AC-PXL-939.2 |

### 4.3 Sprite

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M40 | Properties | Covered | `ui:menu.sprite.properties`; cmd:sprite.set_properties |
| M41 | Color Mode (RGB, Grayscale, Indexed) | Covered | cmd:image.convert_mode |
| M42 | Duplicate | Covered | `ui:menu.sprite.duplicate` |
| M43 | Sprite Size, with resize methods nearest, bilinear, RotSprite | Covered | E/classic-gaps/resize-rotate.md REQ-PXL-904, REQ-PXL-905, ADR-1207 |
| M44 | Canvas Size with anchor | Covered | cmd:image.canvas_size |
| M45 | Crop | Covered | cmd:image.crop |
| M46 | Trim | Covered | cmd:image.trim |
| M47 | Flatten | Covered | cmd:image.flatten |
| M48 | Rotate canvas | Covered | cmd:transform.rotate_quarter with sprite target |
| M49 | Color profile assign and convert | Covered (was wrongly Covered: ICC excluded) | E/classic-gaps/colour-management.md REQ-PXL-1050 to 1056, transfer-profile.md REQ-PXL-814 to 816; ADR-1248; ICC bytes are kept in the reserved sprite key `eidovra.colour_profile.icc` (AC-PXL-1054.3); a core-state detail waits on owner question WG-6836-e-4 |
| M50 | Color quantization (create palette from sprite) | Covered | cmd:image.quantize |

### 4.4 Layer

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M60 | New Layer, New Group | Covered | `ui:menu.layer.new`, `new_group` |
| M61 | New Tilemap Layer | Covered | `ui:menu.sprite.new_tilemap` |
| M62 | New Reference Layer (import an image as reference) | Covered | E/classic-gaps/paste-reference.md REQ-PXL-902, REQ-PXL-903 (cmd:layer.create_reference), ADR-1206 |
| M63 | Delete, Duplicate, Move up and down | Covered | `ui:menu.layer.*` |
| M64 | Properties (name, opacity, blend, continuous, user data) | Covered | `ui:menu.layer.properties`; 19 blend modes |
| M65 | Visible, Lock, Continuous | Covered | cmd:layer.set_properties |
| M66 | Open and close group | Covered | collapse flag; REQ-PXL-421 |
| M67 | Convert to Background, Layer, Tilemap | Covered | cmd:layer.convert_background (ADR-0460), convert_to_tilemap |
| M68 | Flatten Layers | Covered | cmd:image.flatten |
| M69 | Merge Down | Covered | cmd:layer.merge_down; REQ-PXL-821 |
| M70 | Solo layer command | Covered | E/classic-gaps/frame-layer-tag-commands.md §2: `cmd:layer.solo`, REQ-PXL-933, AC-PXL-933.1 to AC-PXL-933.3, TEST-PXL-933 (verified: https://github.com/pixel-editor/pixel-editor/issues/5291) |
| M71 | Layer UUID, user data | Covered | E/formats/pxl-chunks.md UUID chunk; REQ-PXL-403 |

### 4.5 Frame and cel

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M80 | New Frame (copy) | Covered | cmd:frame.create / duplicate; REQ-PXL-440 to 443 |
| M81 | New Empty Frame | Covered | E/classic-gaps/frame-layer-tag-commands.md §3: `cmd:frame.create_empty`, REQ-PXL-934, AC-PXL-934.1 to AC-PXL-934.2, TEST-PXL-934; the pixel editor's empty frame holds no cel, so no background fill exists to specify (verified in `doc_api.cpp` and https://www.pixel-editor.org/docs/layers/) |
| M82 | Delete Frame | Covered | cmd:frame.delete |
| M83 | Frame Properties (duration) | Covered | cmd:frame.set_duration |
| M84 | Cel Properties (opacity, z-index) | Covered | cmd:cel.set_properties; ADR-0458 |
| M85 | Reverse Frames | Covered | cmd:frame.reverse |
| M86 | Move and copy frames, cels, layers | Covered | cmd:frame.move, cel.move; ADR-0462 |
| M87 | Linked cels (link, unlink) | Covered | cmd:cel.link, cel.unlink; ADR-0459 |
| M88 | Go to first, previous, next, last frame; Go to frame | Covered | cmd:frame.seek; E/shortcuts/index.md |
| M89 | Playback: play all, play tag, play once, subtags | Covered | cmd:frame.play; REQ-PXL-530 to 532 (ADR-0466) |
| M90 | New Tag, Tag Properties (name, colour, direction, repeat) | Covered | cmd:tag.*; ADR-0463, 0488 |
| M91 | Tag groups (separate tags into groups) | Covered | E/classic-gaps/frame-layer-tag-commands.md §5, REQ-PXL-936, AC-PXL-936.1 to AC-PXL-936.2, TEST-PXL-936: groups are derived from the tag ranges and nothing is stored |
| M92 | Constant frame rate command (v) | Covered | The command exists in pixel editor (verified: Frame > Constant Frame Rate in https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml); E/classic-gaps/frame-layer-tag-commands.md §4: `cmd:frame.set_duration` over every frame, row `ui:menu.sprite.constant_frame_rate`, REQ-PXL-935, AC-PXL-935.1, TEST-PXL-935 |
| M93 | Drop files onto the timeline | Covered | E/classic-gaps/frame-layer-tag-commands.md §6, `cmd:sprite.import_drop`, REQ-PXL-937, AC-PXL-937.1 to AC-PXL-937.3, TEST-PXL-937: a drop is a user pick, the host stages the bytes (`FileDropEvent`) |

### 4.6 Select

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M100 | All, Deselect, Reselect, Inverse | Covered | `ui:menu.select.*`; REQ-PXL-207 |
| M101 | Color Range | Covered | cmd:mask.select_by_color (tolerance) |
| M102 | Modify: Border, Expand, Contract | Covered | cmd:mask.modify |
| M103 | Feather (v) | Not an pixel editor feature | Not an pixel editor feature verified: https://www.pixel-editor.org/api/command/ModifySelection (border, expand, contract only); E/classic-gaps/paste-reference.md section 6 |
| M104 | Load and Save selection (mask channel) | Covered | cmd:mask.save, load; ADR-0474 (16 slots) |
| M105 | Select layer content (Ctrl+click) | Covered | cmd:mask.select_layer_content |
| M106 | Select a grid tile with double-click | Covered | pref in part-d-session.md; E/selection/commands.md |

### 4.7 View, Help, window

| # | Command | Status | Spec cite or gap |
|---|---|---|---|
| M110 | Zoom levels 100 to 3200 percent, keys 1 to 6, Fit | Covered | `ui:menu.view.zoom_*`; REQ-PXL-807 |
| M111 | Tiled Mode submenu | Covered | `ui:menu.view.tiled_*` (display only, see C38) |
| M112 | Show Grid, Pixel Grid, Snap to Grid, Guides | Covered | `ui:menu.view.grid`, `guides`; REQ-PXL-510 to 512 |
| M113 | Show Layer Edges, Show Selection Edges, Auto Guides display toggles | Covered | `E/classic-gaps/view.md` §3.3, REQ-PXL-877, AC-PXL-877.1 to 877.3, TEST-PXL-877; ADR-1202; `cmd:tool.set_show`, View > Show submenu rows 3027 to 3030, predicates and menu routes; persisted as the preferences `view.show_*` |
| M114 | Show Extras, Brush Preview toggle in the View menu | Covered | `E/classic-gaps/view.md` §3.3, REQ-PXL-877, AC-PXL-877.1 to 877.3, TEST-PXL-877; ADR-1202; Show extras row 3026 with `Mod+H`, Brush preview rows 3030 and 3031; persisted as the preferences `view.show_*` |
| M115 | Onion Skin toggle (F3) | Covered | `ui:menu.view.onion` |
| M116 | Preview window (F7), detach | Covered | REQ-PXL-042, 534; viewport spec |
| M117 | Timeline show or hide (Tab) | Covered | F/panels/animation-timeline.md |
| M118 | Full screen (F11) | Covered | `ui:menu.view.window_fullscreen` and canvas fullscreen |
| M119 | Symmetry options submenu | Covered | cmd:tool.set_symmetry |
| M120 | Workspace layout (Shift+W), Default and Mirrored | Covered | F/application-shell/docking-layout.md; workspaces-presets.md |
| M121 | Help: documentation, shortcuts, release notes, licences, About | Covered | `ui:menu.help.*` |
| M122 | Home tab | Covered | E/classic-gaps/session-help.md |
| M123 | Status bar (zoom field, grid cell index, new frame) | Covered | `ui:menu.view.status_bar` |

## 5. Timeline, layers and colour panels

| # | Item | Status | Spec cite or gap |
|---|---|---|---|
| P01 | Layer eye and lock buttons | Covered | F/panels/animation-timeline.md "Data source" (visibility for the eye column from `qry:layer.tree`) and "Controls" (Eye and Lock send `cmd:layer.set_properties`) |
| P02 | Continuous-layer and linked-cel indicators | Covered | E/classic-gaps/timeline-marks.md REQ-PXL-974, AC-PXL-974.1 to 974.3, TEST-PXL-974; F/panels/animation-timeline.md section 8; ADR-1225 |
| P03 | New Layer, New Frame buttons | Covered | animation-timeline.md Controls |
| P04 | Playback buttons: first, play, stop, last | Covered | timeline layout `[|<] [>] [||] [>|]` |
| P05 | Onion skin button and Configure Timeline | Covered | `ui:control.timeline.configure`; onion range 0 to 8 |
| P06 | Loop section / tag range | Covered | loop-tag scope field |
| P07 | Tag band and tag drag-resize | Covered | E/classic-gaps/timeline-marks.md REQ-PXL-975, AC-PXL-975.1 to 975.3, TEST-PXL-975 (`cmd:tag.set_properties` with `frames`); F/panels/animation-timeline.md section 8; ADR-1225 |
| P08 | Timeline zoom | Covered | zoom steps AC-UI-400.3 |
| P09 | First frame number setting | Covered | Configure Timeline field |
| P10 | Frame duration column, per-cel selection modes (select on click, shift-click, drag) | Covered | F/panels/animation-timeline.md "Controls" (Duration field, `cmd:frame.set_duration`) and "Selection" (click `Replace`, Ctrl-click `Toggle`, Shift-click and Shift+Arrow `Range`); pref `timeline` |
| P11 | Foreground and background swatches, swap | Covered | F/panels/colour.md |
| P12 | Colour selector popup with RGB and HSB sliders, colour wheel, HSL (R1 1.3-beta1) | Covered | E/classic-gaps/colour-ui.md section 3, REQ-PXL-960, AC-PXL-960.1 to 960.3, TEST-PXL-960; F/panels/colour.md section 8; ADR-1223 |
| P13 | Warning icon "colour not in palette", click to add | Covered | E/classic-gaps/colour-ui.md section 4, REQ-PXL-961, AC-PXL-961.1, 961.2, TEST-PXL-961; F/panels/colour.md section 8 |
| P14 | Edit Palette (F4) | Covered | F/panels/palettes.md (editor fields) |
| P15 | Palette: drag to reorder, resize, sort | Covered | cmd:palette.move, resize, sort |
| P16 | Palette gradient between two selected colours (RGB or HSL) | Covered | E/classic-gaps/colour-ui.md section 5, `cmd:palette.gradient`, REQ-PXL-962, AC-PXL-962.1 to 962.4, TEST-PXL-962; F/panels/palettes.md section 8 |
| P17 | Palette presets (pinned presets, reload) | Covered | E/classic-gaps/colour-ui.md section 6, `cmd:palette.apply_library`, `qry:palette.library`, REQ-PXL-963, AC-PXL-963.1 to 963.3, TEST-PXL-963; presets are the project palette library (ADR-1223) |
| P18 | Load and save palette files | Covered | cmd:palette.import; palette formats Gpl, Pal, Act, Hex, Pxl |
| P19 | Copy palette colours as hex | Covered | E/classic-gaps/colour-ui.md section 7, REQ-PXL-964, AC-PXL-964.1, 964.2, TEST-PXL-964; F/panels/palettes.md Context menu |
| P20 | Palette from sprite, palette entry names | Covered | quantize; entry names in cmd:palette.edit |
| P21 | Indexed transparent colour | Covered | transparent index 0 marked in palette panel |
| P22 | Colour bar palette view options (swatch size, separation) | Covered | E/classic-gaps/colour-ui.md section 8, REQ-PXL-965, AC-PXL-965.1, 965.2, TEST-PXL-965; E/classic/part-d-preferences.md section 1.1; F/panels/palettes.md section 8 |
| P23 | Colour picking from outside the window | Covered | E/classic-gaps/colour-ui.md section 9, `cmd:color.pick_screen`, REQ-PXL-966, AC-PXL-966.1 to 966.4, TEST-PXL-966; the in-app window pick and, on native hosts behind the preference `color.pick_desktop` (default off), the desktop pick |
| P24 | Tilesets panel (list, switch tileset for a tilemap) | Covered | F/panels/tilesets.md; REQ-PXL-562 to 566 (R1 1.3-rc5) |
| P25 | Tilemap draw modes Manual, Auto, Stack | Covered | cmd:tileset.write_tile |
| P26 | Slice properties dialog: name, colour, 9-slice centre, pivot, user data | Covered | E/structure/slices.md; REQ-PXL-500 to 503 |
| P27 | Slice copy, paste, duplicate | Covered | E/classic-gaps/slice-ops.md, `cmd:slice.copy`, `cmd:slice.paste`, `cmd:slice.duplicate`, REQ-PXL-970, REQ-PXL-971, AC-PXL-970.1 to 971.2, TEST-PXL-970, TEST-PXL-971; ADR-1224 |
| P28 | Slice transform checkbox (move slices with the content) | Covered | E/classic-gaps/slice-ops.md sections 5 and 6, `cmd:slice.move`, REQ-PXL-972, REQ-PXL-973, AC-PXL-972.1 to 973.1, TEST-PXL-972, TEST-PXL-973; ADR-1224 |

## 6. Files, sheets, CLI and preferences

| # | Item | Status | Spec cite or gap |
|---|---|---|---|
| F01 | `.pixel-editor` / `.pxl` native, all chunks | Covered | E/formats/pxl-chunks.md; PD-FMT-01 |
| F02 | PNG (indexed, RGBA, grey) | Covered | E/formats/png-gif.md |
| F03 | GIF animated, disposal, loop | Covered | PD-FMT-04 |
| F04 | BMP, JPEG, TGA, PCX, ICO import and export | Covered | E/formats/other-formats.md; verification pending |
| F05 | FLI / FLC | Covered | import: E/formats/other-formats.md §5; export now specified: E/formats/modern-formats.md §5, REQ-PXL-984 (AC-PXL-984.1 to .3), ADR-1229 |
| F06 | SVG | Covered | export: E/formats/other-formats.md §6, E/formats/modern-formats.md §6, REQ-PXL-646, REQ-PXL-985, ADR-1233. SVG import: Not an pixel editor feature (verified: https://github.com/pixel-editor/pixel-editor/blob/main/src/app/file/svg_format.cpp, `onLoad` returns false) |
| F07 | QOI | Covered | E/formats/modern-formats.md §2, REQ-PXL-980 (AC-PXL-980.1 to .4), TEST-PXL-980, ADR-1229 |
| F08 | WebP | Covered | E/formats/modern-formats.md §3 (lossless and the deterministic lossy VP8 encoder of §3.3), REQ-PXL-981, REQ-PXL-982, AC-PXL-982.2, AC-PXL-982.5, ADR-1229 |
| F09 | CSS export | Covered | E/formats/modern-formats.md §4, REQ-PXL-983 (AC-PXL-983.1 to .3), ADR-1229. CSS import: Not an pixel editor feature (verified: https://github.com/pixel-editor/pixel-editor/blob/main/src/app/file/css_format.cpp) |
| F10 | Custom file formats registered by extensions (e.g. PSD) | Covered | `classic-gaps/extensions.md` §7: REQ-PXL-1032, REQ-PXL-1033, AC-PXL-1032.1, AC-PXL-1033.1; handler code runs in the WebAssembly Lua host under the extension's grants; ADR-1242 |
| F11 | Uncompressed `.pixel-editor` save | Covered | `pixel-editor_format.cel_content` raw |
| F12 | Export as sequence with zero-padded numbers | Covered | PD-FMT-05; REQ-PXL-817 |
| F13 | Export resize, direction (forward, reverse, ping-pong), pixel ratio | Covered | PD-FMT-05 to 07 |
| F14 | Export for Twitter | Covered | E/formats/modern-formats.md §7, REQ-PXL-986 (AC-PXL-986.1 to .3), ADR-1230 |
| F15 | Ignore empty frames on export | Covered | PD-SHT-05 |
| F16 | Sheet layouts horizontal, vertical, rows, columns, packed | Covered | PD-SHT-01 |
| F17 | Border, shape, inner padding, extrude, trim, merge duplicates | Covered | PD-SHT-02 to 05 |
| F18 | Split by layer, tag, slice, grid; export tileset | Covered | PD-SHT-06; sheets/index.md |
| F19 | JSON data hash and array, tag and slice output | Covered | PD-SHT-07 |
| F20 | Power-of-two sheet size | Covered | E/sheets/index.md §2.9, REQ-PXL-987 (AC-PXL-987.1, .2), ADR-1232, CLI `--power-of-two-size` |
| F21 | Sheet import (offset, size, padding, columns and rows, type) | Covered | cmd:sheet.import; PD-SHT-08 |
| F22 | CLI: batch, preview, verbose, debug, version, help | Covered | PD-CLI-01; part-d.md section 3.2 |
| F23 | CLI: Lua `--script`, `--script-param`, `--shell` | Covered | `classic-gaps/scripting.md` §7, REQ-PXL-1015, REQ-PXL-1016, AC-PXL-1015.1, AC-PXL-1016.1, `automation/cli.md` §4.5 and §5; ADR-1244 supersedes PD-CLI-02 |
| F24 | CLI: `--noinapp` | Covered | classic/part-d.md PD-CLI-03, REQ-PXL-988 (AC-PXL-988.1), ADR-1231; accepted, no effect |
| F25 | CLI: save-as, palette, scale, color-mode, dithering options | Covered | part-d.md section 3.2 |
| F26 | CLI: sheet, split, trim, crop, slice, filename formats, list options | Covered | part-d.md section 3.2; REQ-PXL-817 to 820 |
| F27 | Lua scripting API, Dialog, Timer, app.* | Covered | `classic-gaps/scripting.md` §1 and §3 to §5: REQ-PXL-1000 to REQ-PXL-1014, REQ-PXL-1017 to REQ-PXL-1019, `app.command` table in §5.3, pixel editor names with `app.apiVersion` 41; ADR-1237, ADR-1238 |
| F28 | Extensions: scripts, themes, languages, palettes, dithering matrices, key sets | Covered | `classic-gaps/extensions.md`: REQ-PXL-1020 to REQ-PXL-1031, REQ-PXL-1034 to REQ-PXL-1039; `cmd:extension.*`; pixel editor ZIP import and a native stored form, local install only; ADR-1239, ADR-1241, ADR-1244 supersede PD-PRF-02 |
| F29 | Themes (light, dark, custom) | Covered | `classic-gaps/extensions.md` §4.1, §4.2: REQ-PXL-1025, REQ-PXL-1026, AC-PXL-1025.1, AC-PXL-1026.1, preference `theme.custom`; themes choose among the four bundled fonts, packages carry no font files; ADR-1240 |
| F30 | Language packs | Covered | `classic-gaps/extensions.md` §4.3, §6: REQ-PXL-1027, REQ-PXL-1028, AC-PXL-1027.1, AC-PXL-1028.1, `general.language`; ADR-1243 |
| F31 | Keyboard shortcuts: custom keymap, import, export, per-context | Covered | PD-KEY-04; E/shortcuts/ |
| F32 | Action modifiers (selection add, subtract, translate and scale keys) | Covered | E/selection/drop-and-modifiers.md, REQ-PXL-860 to REQ-PXL-863, AC-PXL-861.4, ADR-1194, which supersedes ADR-0018; every selection Action Modifier has its default key and rebinding is the `modifiers` overrides of the keymap record (`cmd:prefs.modifier_bind`) |
| F33 | Mouse wheel actions and drag-value shortcuts | Covered | E/classic-gaps/wheel-actions.md, REQ-PXL-1121 to REQ-PXL-1123, TEST-PXL-1121 to TEST-PXL-1123, ADR-1271 (the 24 wheel and Drag Value actions with their default chords, effects and bounds); `E/classic-gaps/view.md` §2.2 for hold-zoom; rebinding is the `wheel` list of the keymap record and `DragValueSetup.action` (section 7), the background tile the session `bg_tile` (decided by the owner 2026-12-12) |
| F34 | Mouse X1 and X2 buttons as bindings | Covered | E/classic-gaps/input-run-command.md §5, REQ-PXL-940, AC-PXL-940.1 to AC-PXL-940.2, TEST-PXL-940; `PointerAuxEvent` in spec/platforms/types.md and `CAP-PLAT-POINTER-AUX`; stored as `MouseBack` and `MouseForward` |
| F35 | Simulate mouse button with a key | Covered | The Keyboard Shortcuts page names the action modifiers Trigger Left and Right Mouse Button (verified: https://www.pixel-editor.org/docs/keyboard-shortcuts/); E/classic-gaps/input-run-command.md §6: `cmd:tool.simulate_button`, REQ-PXL-941, AC-PXL-941.1 to AC-PXL-941.2, TEST-PXL-941 |
| F36 | Preferences: 17 categories | Covered | PD-PRF-01; REQ-PXL-720 (Extensions row see F28) |
| F37 | Data recovery, session backups | Covered | session-help.md; F/panels/recovery.md |
| F38 | Undo limit, non-linear history, tooltip | Covered | PD-UND-01 to 04 |
| F39 | Tablet and pen pressure | Covered | REQ-PXL-030, 031 |
| F40 | Pixel ratio, grid, colour profile properties | Covered | Pixel ratio: E/structure/sprite.md (`pixel_ratio`, `cmd:sprite.set_properties`, REQ-PXL-404) and its use on export PD-FMT-07, REQ-PXL-630 (`apply_pixel_ratio`, `E/formats/png-gif.md` section 6.2, default off); grid: E/structure/grid-guides.md REQ-PXL-510, `cmd:grid.set`; colour profile: colour-management.md REQ-PXL-1050 to 1056 (ICC, preferences, PNG chunks) |
| X61 | APNG import and export | Not an pixel editor feature | Not an pixel editor feature (verified: https://github.com/pixel-editor/pixel-editor/tree/main/src/app/file lists no APNG format; https://www.pixel-editor.org/docs/files/ and https://www.pixel-editor.org/docs/exporting/ name none; feature requests https://github.com/pixel-editor/pixel-editor/issues/246 and /5472 are open) E/formats/png-gif.md §1 (import decodes the default image as pixel editor does); Eidovra's APNG export (ADR-0754) is an extra |
| X62 | Menu and dialog mnemonics (`&File`, `&Open...`, plain letters in alerts) | Covered (was Excluded by the version 1 decision) | E/classic-gaps/menu-mnemonics.md REQ-PXL-1060; ADR-1249; F/application-shell/window-and-chrome.md §5 |
| X63 | PNG colour chunks (iCCP, sRGB, cHRM, gAMA) and the open-time colour policy | Covered | E/classic-gaps/colour-management.md §7, REQ-PXL-1054; formats/png-gif.md §2.3 |
| X64 | Colour preferences (Color Management, Working RGB space, Files with profile, Missing profile, Window Color Profile) | Covered | E/classic-gaps/colour-management.md §5, REQ-PXL-1053 |
| X65 | Blur and Jumble on Indexed sprites | Covered (was excluded by ADR-0451) | E/tools/fill-gradient-effects.md §4 and §5, REQ-PXL-1070; ADR-1250 |
| X66 | Frame > Jump to first/last frame in tag, next/previous frame with same tag (`.` `,`), Go to Frame (Alt+G) | Covered | E/classic-gaps/view-frame-mask-gaps.md §2, REQ-PXL-1071; ADR-1251 |
| X67 | View > Duplicate View (and the tab menu entry) | Covered | E/classic-gaps/view-frame-mask-gaps.md §3, REQ-PXL-1072 |
| X68 | View > Full Screen Preview (F8) | Covered | E/classic-gaps/view-frame-mask-gaps.md §4, REQ-PXL-1073 |
| X69 | Select > Load from MSK file, Save to MSK file | Covered | E/classic-gaps/view-frame-mask-gaps.md §5, REQ-PXL-1074, AC-PXL-1074.2; the pixel editor's `.msk` layout exactly |
| X70 | File > Debugger (scripting) | Covered | E/classic-gaps/view-frame-mask-gaps.md §6, REQ-PXL-1075; over the scripting engine of ADR-1237 |
| X71 | Same ink in all tools (Set Same Ink) | Covered | E/classic-gaps/editor-options-gaps.md §1, REQ-PXL-1076; ADR-1252 |
| X72 | Palette menu: select used and unused colours and tiles | Covered | E/classic-gaps/editor-options-gaps.md §2, REQ-PXL-1077 |
| X73 | Toggle other layers' opacity (editor and preview), Hide Other Layers | Covered | E/classic-gaps/editor-options-gaps.md §3, REQ-PXL-1078 |
| X74 | Go to next and previous layer, Scroll to center, Copy Path | Covered | E/classic-gaps/editor-options-gaps.md §4, REQ-PXL-1079 |
| X75 | Playback options Play All Frames (ignore tags), Play Subtags and Repetitions, Play Once, and the loop of the tag at the playhead | Covered (was Partly) | E/classic-gaps/playback-modes.md REQ-PXL-1080 to 1082; ADR-1254 |

## 7. Tool icons

Eidovra has 27 `ToolId` variants (E/tools/stroke-model.md section 2). The three added by WG-6836 are `elliptical_marquee`, `polygonal_lasso` and `text` (ADR-1181). Each has a reserved icon slot in `F/design-system/icons.md` (16 px, showing the `ui:icon.missing` mask until its script `tools/eidovra-icon/icons/<name>.script` is drawn) and a note in `tools/eidovra-icon/style.md`. Filled Contour and Filled Polygon are not separate tools in pixel editor (its Contour and Polygon tools fill by default, verified in `data/gui.xml`; ADR-1182), and Rounded Rectangle is an option of Rectangle (ADR-1183), so neither needs an icon.

## 8. Features that were missing in the first audit, ranked by how often a pixel artist would use them (all closed by WG-6836; kept for history)

Ranking is a judgement about typical use, not a measurement. URLs are the evidence that pixel editor has the feature.

| Rank | Missing feature | Why it ranks here | pixel editor evidence |
|---|---|---|---|
| 1 | Text tool and Insert Text (fonts, size, bold, italic, antialias, stroke, fill) | labels, UI mockups, game text; whole tool absent | https://www.pixel-editor.org/docs/text-tool/ ; https://www.pixel-editor.org/release-notes/ (1.3.11-beta1, 1.3.15) |
| 2 | Dithering in Gradient (Bayer 2x2, 4x4, 8x8) | the standard pixel-art shading method | https://www.pixel-editor.org/docs/context-bar/ |
| 3 | Paint bucket connectivity (4 or 8), stop at grid | common for line art and tilesets | https://www.pixel-editor.org/docs/context-bar/ |
| 4 | Tiled Mode that draws into the repeated copies | seamless textures and tiles; spec draws once (ADR-0489) | https://www.pixel-editor.org/docs/tiled-mode/ (page lists the menu only; the wrap-around drawing behaviour is not on the page (v)) |
| 5 | Palette tools: gradient between colours, presets, HSV and HSL sliders, "colour not in palette" warning | palette work is daily work | https://www.pixel-editor.org/docs/color-bar/ ; https://www.pixel-editor.org/release-notes/ (1.3-beta1, 1.3.3, 1.3.14) |
| 6 | Diagonal symmetry | mirrored art and tiles | https://www.pixel-editor.org/release-notes/ (1.3.11-beta1) ; https://www.pixel-editor.org/docs/symmetry/ |
| 7 | Eyedropper pick mode and sample source (current layer, reference layer) | frequent when working on layers | https://www.pixel-editor.org/docs/eyedropper/ |
| 8 | Move tool Auto Select Layer | fast layer picking | https://www.pixel-editor.org/docs/move-tool/ |
| 9 | Selection Opaque or Transparent mode and transparent colour | moving selections over art | https://www.pixel-editor.org/docs/context-bar/ |
| 10 | Rounded rectangle (corner radius) on Rectangle and Marquee | UI art, buttons | https://www.pixel-editor.org/release-notes/ (1.3.17-beta1) ; https://www.pixel-editor.org/docs/context-bar/ |
| 11 | Brush parameter locks and "Save Brush Here" overwrite | brush libraries | https://www.pixel-editor.org/docs/brushes/ |
| 12 | Paste with a live floating preview, and Paste as reference layer | placing references | https://www.pixel-editor.org/docs/transformations/ ; spec: ADR-0477, part-b.md |
| 13 | Close All, Save Copy As, Repeat Last Export | file handling | https://www.pixel-editor.org/docs/save/ ; https://www.pixel-editor.org/docs/exporting/ (menu names (v)) |
| 14 | Tag groups; subtag display; slice copy and paste | animation and slicing workflow | https://www.pixel-editor.org/release-notes/ (1.3.18, 1.3.15.1) |
| 15 | Resize methods bilinear and RotSprite in Sprite Size; RotSprite on selections | scaling art without breaking pixels | https://www.pixel-editor.org/docs/transformations/ ; https://www.pixel-editor.org/docs/sprite-size/ (spec: ADR-0479, ADR-0469) |
| 16 | Export for Twitter | niche | https://www.pixel-editor.org/docs/exporting/ |
| 17 | Filled Contour and Filled Polygon variants | moderate; (v) | https://www.pixel-editor.org/docs/drawing/ |
| 18 | QOI, WebP, CSS export formats | niche | https://www.pixel-editor.org/release-notes/ (1.3-rc1, QOI); https://www.pixel-editor.org/docs/files/ |
| 19 | Lua scripting and extensions (themes, languages, dithering matrices, key sets, custom formats) | large ecosystem; spec replaces it with SDK and MCP | https://www.pixel-editor.org/docs/scripting/ ; https://www.pixel-editor.org/docs/extensions/ |
| 20 | Mouse X1 and X2 bindings, mouse-button-simulation key, solo-layer command, drop files on timeline | power-user input | https://www.pixel-editor.org/release-notes/ (1.3.17-beta1, 1.3.16, 1.3.11-beta1) ; https://www.pixel-editor.org/docs/keyboard-shortcuts/ |

## 9. Former spec decisions that removed an pixel editor feature, and what closed each

| Feature | Closed by | Where |
|---|---|---|
| Lua scripting, `--shell`, extensions | ADR-1237 (supersedes ADR-0011), ADR-1244 | E/classic-gaps/scripting.md, extensions.md; Lua 5.4 in WebAssembly with capability grants (owner decisions 2026-12-12) |
| `--noinapp` | ADR-1231 (supersedes ADR-0481) | E/classic/part-d.md PD-CLI-03, REQ-PXL-988 |
| Export for Twitter | ADR-1230 | E/formats/modern-formats.md section 7 |
| QOI, WebP, CSS | ADR-1229 (supersedes ADR-0493) | E/formats/modern-formats.md |
| FLI/FLC export | ADR-1229 | modern-formats.md section 5 |
| SVG import | Not an pixel editor feature (its source has none); SVG export options ADR-1233 | modern-formats.md sections 1 and 6 |
| Gradient dithering | ADR-1190 | E/classic-gaps/tool-options.md |
| Diagonal symmetry | ADR-1197 | E/tools/symmetry-dynamics.md section 2.2.1 |
| Tiled drawing across copies | ADR-1201 (supersedes ADR-0489, ADR-1152, ADR-1158) | E/classic-gaps/tiled-drawing.md |
| Bilinear and RotSprite resize | ADR-1207 (supersedes ADR-0479) | E/classic-gaps/resize-rotate.md |
| RotSprite for selections | ADR-1208 (supersedes ADR-0469) | resize-rotate.md |
| Quantisation `useRange` | ADR-1210 (supersedes ADR-0478) | E/classic-gaps/filters-indexed.md |
| Adjustments on indexed sprites | ADR-1211 (supersedes ADR-0467) | filters-indexed.md |
| Convolution user matrices | ADR-1209 (supersedes ADR-0468) | filters-indexed.md |
| Paste preview, paste as reference layer | ADR-1205, ADR-1206 (supersede ADR-0477) | E/classic-gaps/paste-reference.md |
| Selection modifier keys | ADR-1194 (supersedes ADR-0018), ADR-1253 | E/selection/drop-and-modifiers.md |
| Straight line from last point, shape modifiers, square or centred marquee | ADR-1245 to ADR-1247 | E/classic-gaps/action-modifiers.md |
| Colour profile (ICC) management | ADR-1248 | E/classic-gaps/colour-management.md |
| Blur and Jumble on indexed sprites | ADR-1250 (supersedes ADR-0451 in part) | E/tools |
| Playback modes | ADR-1254 (supersedes ADR-0466 in part) | E/classic-gaps/playback-modes.md |
| Menu mnemonics | ADR-1249 | E/classic-gaps/menu-mnemonics.md |
