# pixel editor parity matrix (aggregate, round 3): tools, brushes, timeline, palette, tilemaps, slices, scripting and preferences

Companion to `pixel-editor.md`, which holds the method, the status vocabulary, the counts, the menu groups
(File to Help) and the Gaps section. Baseline and sources are stated there. Rows name the part file that decided them.

## 1. Tools

Tool keys are from the Drawing page and the Keyboard Shortcuts page. Where those pages disagree, the decision is in
ADR-0455 (Pencil is B).

| Feature (pixel editor page) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Pencil, B (Drawing; the Shortcuts page lists P) | REQ-PXL-005 | cmd:draw.stroke | specified (key B, ADR-0455) |
| Straight line from the last point, angle snap and its preview (Freehand Tool Action Modifiers; preference "Preview straight line immediately on Pencil tool") | REQ-PXL-1040, REQ-PXL-1041, REQ-PXL-1042, REQ-PXL-1043, REQ-PXL-042 | cmd:draw.stroke, qry:draw.preview | specified (`classic-gaps/action-modifiers.md`; preview option on by default, `part-d-preferences.md` §1.6, ADR-1245) |
| Shape Action Modifiers: Square Aspect, Draw From Center, Rotate Shape, Move Origin, on the shape tools and the marquees | REQ-PXL-1044, REQ-PXL-1045, REQ-PXL-1046, REQ-PXL-1047, REQ-PXL-1048 | cmd:draw.stroke, cmd:mask.select_polygon | specified (`classic-gaps/action-modifiers.md`, ADR-1246, ADR-1247) |
| Pixel-perfect pencil (silent in the pages) | REQ-PXL-027 | cmd:draw.stroke | specified (active only for a one-pixel Round or Square brush without a size dynamic, `tools/pencil-eraser-spray.md` §2.2) |
| Eraser, E (Drawing) | REQ-PXL-006 | cmd:draw.stroke | specified (`tools/pencil-eraser-spray.md` §3) |
| Spray (listed in Drawing, behaviour silent) | REQ-PXL-007 | cmd:draw.stroke | specified (tick model and radius rule, `tools/pencil-eraser-spray.md` §4); no default key is listed by the pages |
| Line, L (Drawing) | REQ-PXL-008 | cmd:draw.stroke | specified (`tools/shapes.md` §3.1, Bresenham) |
| Curve, Shift+L (Drawing; control points silent) | REQ-PXL-009 | cmd:draw.stroke | specified (0 to 2 control points, `tools/navigation-picking.md` §4A.2) |
| Rectangle, U (Drawing) | REQ-PXL-010 | cmd:draw.stroke | specified |
| Filled rectangle, second press of U (silent) | REQ-PXL-010 | cmd:draw.stroke | specified (`tools/navigation-picking.md` §6) |
| Ellipse, Shift+U (Drawing) | REQ-PXL-011 | cmd:draw.stroke | specified |
| Filled ellipse (silent) | REQ-PXL-011 | cmd:draw.stroke | specified (degenerate axis rule, `tools/shapes.md` §4) |
| Contour, D (Drawing; the page spells it "Countour") | REQ-PXL-012, REQ-PXL-831 | cmd:draw.stroke | specified (closing rule, `tools/shapes.md` §3.5) |
| Polygon, Shift+D (Drawing) | REQ-PXL-013, REQ-PXL-041 | cmd:draw.stroke | specified (vertex gesture, `tools/navigation-picking.md` §4A.3) |
| Paint Bucket: left foreground, right background (Drawing; no page of its own) | REQ-PXL-014, REQ-PXL-040, REQ-PXL-052, REQ-PXL-854, REQ-PXL-855 | cmd:draw.fill | specified (tolerance metric and region rule, `tools/fill-gradient-effects.md` §1.3; connectivity, stop at grid and visible layers, `classic-gaps/tool-options.md` §6) |
| Gradient, linear and radial (no page of its own) | REQ-PXL-015, REQ-PXL-041, REQ-PXL-856 | cmd:draw.gradient | specified (`tools/fill-gradient-effects.md` §3); dithering None, Bayer 2x2, 4x4, 8x8 (`classic-gaps/tool-options.md` §7, ADR-1190) |
| Blur tool (scripting API tool `blur`; not an ink) | REQ-PXL-016 | cmd:draw.stroke | specified-with-difference: a stroke tool, not an ink (ADR-0451); no official key (`pixel-editor.md` §1) |
| Jumble tool (scripting API tool `jumble`; not an ink) | REQ-PXL-017 | cmd:draw.stroke | specified-with-difference: a stroke tool, not an ink (ADR-0451); no official key |
| Eyedropper, Alt or I (Drawing, Shortcuts) | REQ-PXL-020, REQ-PXL-032, REQ-PXL-850, REQ-PXL-851 | qry:color.sample, cmd:color.pick, cmd:color.set_foreground, cmd:color.set_background, cmd:tool.select | specified (pick mode and sample choice: `classic-gaps/tool-options.md`) |
| Hand, H and Space (Shortcuts) | REQ-PXL-021, REQ-PXL-032 | cmd:tool.select (temporary), cmd:tool.restore | specified |
| Zoom, Z (Drawing) | REQ-PXL-021 | none (viewport state) | specified (display range from 6.25 to 6400 percent, ruling R5.3) |
| Move, Ctrl or Cmd, or V (Drawing; Shortcuts Ctrl selects the layer under the cursor) | REQ-PXL-022, REQ-PXL-032 | cmd:tool.select | specified (`tools/navigation-picking.md` §5.2 and §7) |
| Rectangular Marquee, M (Selecting) | REQ-PXL-201 | cmd:mask.select_rect | specified |
| Slice tool, Shift+C (Slices) | REQ-PXL-500 | cmd:slice.create | specified |
| Tool keys table | REQ-PXL-034 | cmd:tool.select | specified (`tools/navigation-picking.md` §6) |
| Shift and Ctrl constraints on shapes (silent) | REQ-PXL-033 | cmd:draw.stroke | specified (constraint table, ADR-0454) |
| Stabilizer (Dynamics page: the toggle only; factor from the source) | REQ-PXL-1101, REQ-PXL-1102 | none (the UI boundary smooths the samples) | specified (`editor/pixel/classic-gaps/stabilizer.md`, ADR-1260; AC-PXL-030.3 covers the off state) |
| Stylus pressure, tilt and eraser end | REQ-PXL-029, REQ-PXL-030 | cmd:draw.stroke | specified (ruling R5.4; `tools/navigation-picking.md` §4) |
| Tiled Mode, a Drawing helper beside Preview Window and Symmetry (View > Tiled Mode; the pixel editor page gives no description) | REQ-PXL-809, REQ-PXL-810 | cmd:tool.set_tiled_mode, qry:tool.tiled_mode | specified: per-sprite session setting with four modes, never reaching an export or the canonical renderer, and drawing, selection, move and paste wrap across the edges by one rule (`classic-gaps/view.md` §3, `classic-gaps/tiled-drawing.md`; REQ-PXL-874 to REQ-PXL-876; ADR-1201 supersedes ADR-0489, ADR-1152 and ADR-1158 where they excluded it) |

Trackpad input has no row. The pixel editor pages used as sources do not describe trackpad gestures, and no requirement
states a trackpad gesture mapping: REQ-PXL-030 defines the stylus and pointer input model and REQ-PXL-031 defines the
colour-button rule. The row was removed rather than cited to a requirement that does not state it. A trackpad gesture
mapping is raised as a new gap only if the feature is wanted.

## 2. Brushes, inks, dynamics and symmetry

| Feature (Brushes, Ink, Shading, Dynamics, Symmetry pages) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Brush Round, the default (Brushes) | REQ-PXL-023 | cmd:tool.set_settings, cmd:brush.set_active | specified |
| Brush Square with angle (Brushes) | REQ-PXL-023, REQ-PXL-024 | cmd:tool.set_settings | specified (rotation within the diameter window) |
| Brush Line with angle (Brushes) | REQ-PXL-023, REQ-PXL-024 | cmd:tool.set_settings | specified (size dynamic changes length) |
| Brush default size and angle (silent) | REQ-PXL-024 | cmd:tool.set_settings | specified (defaults in `colour.md` §4) |
| Image brush type (Brushes lists no image type; the scripting API is not fetched) | REQ-PXL-023 | cmd:brush.set_active | specified: no image brush type; provisional until the API page is read (`baseline.md` §2.2) |
| Custom brush from the selection, New Brush (Brushes, Ctrl+B) | REQ-PXL-025 | cmd:brush.create_custom | specified (`brushes.md` §2 BrushArea) |
| Custom brush colour: foreground, background, image colour (Brushes) | REQ-PXL-025, REQ-PXL-026, REQ-PXL-045 | cmd:brush.recolour | specified (tint model, ADR-0452) |
| Brush pattern alignment: source, destination, paint brush (Brushes) | REQ-PXL-026 | cmd:brush.set_active | specified (`brushes.md` §3.7) |
| Brush library undo and active brush (silent) | REQ-PXL-045 | cmd:brush.create_custom, cmd:brush.delete, cmd:brush.set_active, qry:brush.list | specified |
| Ink Simple, the default (Ink) | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink Alpha Compositing (Ink) | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink Copy Alpha and Color (Ink) | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink Lock Alpha (Ink) | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink Shading (Ink, Shading page) | REQ-PXL-019 | cmd:draw.stroke, cmd:draw.fill | specified-with-difference: applied once per stroke, threshold 128 (ADR-0456) |
| Indexed colour in drawing (silent) | REQ-PXL-018 | cmd:draw.stroke | specified (`tools/ink-modes.md` §2.3) |
| Pressure drives size, shape and ink alpha (Dynamics; pen only) | REQ-PXL-029 | cmd:draw.stroke | specified (`tools/symmetry-dynamics.md` §3) |
| Velocity dynamics (Dynamics; pen or mouse) | REQ-PXL-029 | cmd:draw.stroke | specified (sensor thresholds and min and max, `symmetry-dynamics.md` §3) |
| Dynamics rows for angle and opacity (not documented) | REQ-PXL-029 | cmd:draw.stroke | excluded: the pages name size, shape and gradient only; no angle or opacity dynamic is specified (`baseline.md` §2.1) |
| Symmetry horizontal and vertical, axis handle, reset (Symmetry) | REQ-PXL-028 | cmd:tool.set_symmetry, cmd:draw.stroke | specified (half-pixel axis, `symmetry-dynamics.md` §2.1) |
| Symmetry diagonal mode (not documented) | REQ-PXL-028 | cmd:tool.set_symmetry | excluded: no diagonal mode exists in the pages; the four settings are the copy set (AC-PXL-028.1) |
| Symmetry per sprite or per session (silent) | REQ-PXL-028, REQ-PXL-037 | cmd:tool.set_symmetry, qry:tool.state | specified-with-difference: one session value (ADR-0472) |
| Foreground and background colour, left and right click (Drawing, Color) | REQ-PXL-031, REQ-PXL-035 | cmd:color.set_foreground, cmd:color.set_background, cmd:color.swap, cmd:color.reset | specified |
| Colour mode conversion of session colours (silent) | REQ-PXL-051 | cmd:color.set_foreground, cmd:color.set_background | specified (boundary conversion, ADR-0453) |
| Undo of a drawing operation (silent) | REQ-PXL-004, REQ-PXL-049 | cmd:draw.stroke, cmd:draw.fill, cmd:draw.gradient | specified |
| Deterministic fills and shapes on every platform (silent) | REQ-PXL-047, REQ-PXL-048 | all draw commands | specified (ADR-0008) |

## 3. Timeline

Frame, layer and cel rows are in `pixel-editor.md` §4.4 and §4.5. The timeline-specific rows follow.

| Feature (Timeline, Animation pages) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Timeline grid of layers as rows and frames as columns (Sprite page) | REQ-PXL-400 | qry:sprite.info | specified (`structure/types.md` §1) |
| Timeline selection of frames and cels, shift-click and drag (preferences) | REQ-PXL-550, REQ-PXL-552 | cmd:frame.move, cmd:cel.move | specified (`timeline/index.md`) |
| Timeline drag copy with Ctrl (Animation) | REQ-PXL-551 | cmd:frame.duplicate, cmd:cel.move | specified-with-difference: Ctrl-drag copies (ADR-0462) |
| New layer and new frame keys, Shift+N and Alt+N | REQ-PXL-410, REQ-PXL-440 | cmd:layer.create, cmd:frame.create | specified (`timeline/index.md` §3) |
| Timeline default first frame, rewind on stop, keep selection (preferences) | REQ-PXL-721 | none (UI prefs) | specified (`part-d-preferences.md` §1.8) |
| Timeline auto-show when adding a frame or layer (Workspace) | REQ-PXL-721 | none (UI prefs) | specified (`timeline.show_auto`) |
| Onion skin toggle in the timeline (Onion Skinning) | REQ-PXL-540 | cmd:onion.set | specified |
| Undo cursor and history panel (Workflow) | REQ-PXL-767 | history.* (PER) | specified (`part-d-session.md` §4.3) |

## 4. Palette

| Feature (Color, Color Mode pages) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Palette of an Indexed sprite, up to 256 colours (Color Mode) | REQ-PXL-241, REQ-PXL-244 | cmd:image.convert_mode | specified (`convert-replace.md` §3, §7) |
| Palette edits that act on pixels: add, remove, move, resize, sort (Color Mode) | REQ-PXL-243 | RAS palette commands (`raster/palette-criteria.md` §8.4) | specified (index map applied to every cel and transparent index) |
| Palette edit of colour and name only (Color Mode) | REQ-PXL-243 | RAS palette commands | specified (`raster/palette-criteria.md`, edit changes colour and name only) |
| Palette loaded from a file (CLI `--palette` and the interactive load) | REQ-PXL-684 | cmd:palette.import (RAS) | specified (`part-d.md` §3.2; formats in `raster/palette-formats.md`) |
| Transparent index of an Indexed sprite (Color Mode) | REQ-PXL-244 | cmd:sprite.set_properties | specified (`color-image/convert-replace.md` §7) |
| Colour quantisation to a palette (silent in the pages) | REQ-PXL-242, REQ-PXL-909 | cmd:image.quantize | specified-with-difference: the default algorithm is octree (ADR-0478); useRange is the field `replace` (ADR-1210) |
| Colour picker and foreground and background palette swatches (Color) | REQ-PXL-031, REQ-PXL-035 | cmd:color.set_foreground, cmd:color.set_background | specified (`colour.md`) |
| Palette file export | REQ-PXL-683 | cmd:sprite.export_file | specified (palette formats; no separate palette export requirement) |

## 5. Brush and tile specific rows

Brushes are in section 2. Tilemaps follow.

| Feature (Tilemap page) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Tilemap layer, a grid of tile references (Tilemap, since v1.3) | REQ-PXL-571, REQ-PXL-570 | cmd:tilemap.create | specified |
| Tileset with tile 0 as the empty tile (Tilemap) | REQ-PXL-560, REQ-PXL-565 | cmd:tileset.create | specified |
| Draw Pixels and Draw Tiles, Space+Tab (Tilemap) | REQ-PXL-575 | cmd:tilemap.set_edit_mode, cmd:tilemap.set_cells | specified |
| Tileset Manual, Space+1 (Tilemap) | REQ-PXL-564 | cmd:tileset.write_tile | specified (`tilemaps/tilesets.md` §4.2) |
| Tileset Auto, Space+2, the default (Tilemap) | REQ-PXL-564 | cmd:tileset.write_tile | specified (`tilesets.md` §4.2) |
| Tileset Stack, Space+3 (Tilemap) | REQ-PXL-564 | cmd:tileset.write_tile | specified (`tilesets.md` §4.2) |
| Auto removes unused tiles (Tilemap) | REQ-PXL-566 | cmd:tileset.remove_unused | specified |
| Tileset in use cannot be deleted (silent) | REQ-PXL-562 | cmd:tileset.delete | specified |
| Tile flips and rotation bits (file format masks) | REQ-PXL-568, REQ-PXL-578 | cmd:tilemap.set_cells | specified-with-difference: rotation is a flag combination (ADR-0464; fixture AC-PXL-578.5) |
| Tileset base index (silent) | REQ-PXL-563 | cmd:tileset.set_properties | specified-with-difference: the base index is an export offset (ADR-0464) |
| Convert layer to tilemap (Tilemap, Layer > Convert To) | REQ-PXL-576 | cmd:layer.convert_to_tilemap | specified (`tilemaps/tilemap-edit.md` §3) |
| Export tilesets of visible tilemap layers (CLI `--export-tileset`) | REQ-PXL-680 | CLI | specified-with-difference: referenced to the tileset part (`part-d.md` §3.2) |

## 6. Slices

| Feature (Slices page) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Slice tool, Shift+C, press, drag and release (Slices) | REQ-PXL-500 | cmd:slice.create | specified |
| Slice bounds and touching an existing slice selects it (Slices) | REQ-PXL-501 | cmd:slice.set_key | specified |
| Select multiple slices, drag to move, drag corners to resize (Slices) | REQ-PXL-501 | cmd:slice.set_key | specified (UI interaction over the slice model) |
| Delete selected slices, Delete key and Edit > Delete (Slices) | REQ-PXL-226 | cmd:image.clear, cmd:slice.delete_key | specified (`selection/commands.md` §5a for the key) |
| Slice name and user information, Slice Properties (Slices) | REQ-PXL-503 | cmd:slice.set_properties | specified (unique names, ADR-0465) |
| Nine-slice centre (Slices) | REQ-PXL-501 | cmd:slice.set_key | specified (relative centre, ADR-0465) |
| Slice pivot (Slices) | REQ-PXL-501 | cmd:slice.set_key | specified (inside bounds, ADR-0465) |
| Slice keys per frame (Slices, file format) | REQ-PXL-500, REQ-PXL-502, REQ-PXL-578 | cmd:slice.set_key, cmd:slice.delete_key | specified (fixture AC-PXL-578.4) |
| Slice export: split slices, data, JSON name, colour, keys (Slices, CLI) | REQ-PXL-662, REQ-PXL-667 | cmd:sheet.export | specified (`part-d.md` §3.2 `--split-slices`) |

## 7. Scripting and CLI

The per-option rows of the CLI page are in `pixel-editor-cli.md`; the grouped rows below remain for the scripting and extension features.

| Feature (CLI, Scripting, Extensions pages) | REQ-PXL | cmd: | Status |
|---|---|---|---|
| Batch mode `-b`, `--batch`, and the output options (CLI) | REQ-PXL-680, REQ-PXL-681 | CLI | specified (`part-d.md` §3; one row per option in `pixel-editor-cli.md`) |
| Save and export options: `--save-as`, `--sheet`, `--data`, `--scale`, `--color-mode`, `--palette`, dithering (CLI) | REQ-PXL-682, REQ-PXL-683, REQ-PXL-684 | CLI, cmd:sheet.export | specified (every option has its own row in `pixel-editor-cli.md`) |
| Sheet layout options: `--sheet-type`, `--sheet-pack`, width, height, rows, columns (CLI) | REQ-PXL-650, REQ-PXL-682 | CLI, cmd:sheet.export | specified (`--sheet-columns` and `--sheet-rows` meanings are Eidovra decisions, `part-d.md` §3.2) |
| Padding, extrude, merge duplicates, ignore empty, trim (CLI) | REQ-PXL-655, REQ-PXL-656, REQ-PXL-657, REQ-PXL-658, REQ-PXL-659 | CLI, cmd:sheet.export | specified |
| Frame, layer, tag selection (CLI `--frame-range`, `--tag`, `--layer`, `--ignore-layer`, `--all-layers`) | REQ-PXL-688, REQ-PXL-689 | CLI | specified |
| Listing options `--list-layers`, `--list-layer-hierarchy`, `--list-tags`, `--list-slices` (CLI) | REQ-PXL-685 | CLI | specified |
| Preview and dry run, `--preview` and `--dry-run` (CLI) | REQ-PXL-692 | CLI | specified (`ExecutionMode::DryRun`) |
| Stdout data, `--data=""` and `--data -` (CLI) | REQ-PXL-691 | CLI | specified |
| Scripting: `--script`, `--script-param`, `--shell`, the scripting API, script folders, `app.useTool` | REQ-PXL-1000 to REQ-PXL-1019 | `cmd:script.run` | specified (`classic-gaps/scripting.md`; ADR-1237) |
| Extensions: add, disable, uninstall, open folder (Extensions, Preferences) | REQ-PXL-724, REQ-PXL-1020 to REQ-PXL-1039 | `cmd:extension.*` | specified (`classic-gaps/extensions.md`; ADR-1239, ADR-1244) |
| Steam in-game flag, `--noinapp` (CLI) | REQ-PXL-988 | none | specified-with-difference: accepted with no effect (ADR-1231) |
| Eidovra additions `--json`, `--continue`, `--dry-run` (not on the pages) | REQ-PXL-687, REQ-PXL-692 | CLI | specified (`part-d.md` §3.4) |

## 8. Preferences

The 17 categories of the pixel editor preferences page map one to one onto the Eidovra preference groups (REQ-PXL-720).
Keys, types, ranges and defaults are in `editor/pixel/classic/part-d-preferences.md`.

| pixel editor category | REQ-PXL | cmd: | Status |
|---|---|---|---|
| General (UI mode, theme, screen and UI scaling, language, crash data) | REQ-PXL-720, REQ-PXL-721 | none (UI prefs) | specified (the macOS-only menu bar option is inert elsewhere) |
| Tablet (no named options on the page) | REQ-PXL-720 | none | specified (pressure and pen buttons are PLAT input) |
| Files (default extensions, recent items, recover files) | REQ-PXL-720, REQ-PXL-721, REQ-PXL-802, REQ-PXL-801 | none | specified; the recover interval default is 60 s and equals the PER default (the documented default is 2 minutes); closed-document retention is `files.closed_retention_min` (REQ-PXL-801) |
| Color (alpha and opacity ranges, colour management) | REQ-PXL-720 | none | specified (colour management is PLAT, ICC handling in `formats/pxl-chunks.md` §3) |
| Alerts (don't show again, per alert id) | REQ-PXL-720 | none | specified |
| Editor (zoom and pan options, downsampling, right click) | REQ-PXL-720, REQ-PXL-721 | none | specified; zoom and pan are viewport state |
| Selection (adjust mode, keep after delete, snap, RotSprite on right angles) | REQ-PXL-720 | none | specified; behaviours belong to part B |
| Timeline (show automatically, rewind on stop, first frame, selection) | REQ-PXL-720 | none | specified; behaviours belong to part C |
| Cursors (native, scale, crosshair, brush preview, edge colour) | REQ-PXL-720 | none | specified |
| Background (new document background and active document) | REQ-PXL-720 | none | specified (part C, UI) |
| Grid (grid for new and active documents, pixel grid) | REQ-PXL-720 | none | specified (part C grid model) |
| Guides and Slices (layer edge colour, auto guides colour, default slice colour) | REQ-PXL-720 | none | specified |
| Undo (limit, go to modified, non-linear history, tooltip) | REQ-PXL-720, REQ-PXL-771, REQ-PXL-773 | none | specified; non-linear history is off by default (ADR-0499) |
| Theme (font, mini font) | REQ-PXL-720 | none | specified (design-system tokens) |
| Extensions | REQ-PXL-724, REQ-PXL-1023 | none | specified (the group runs `cmd:extension.*`, ADR-1244) |
| pixel editor Format (cel content format) | REQ-PXL-720, REQ-PXL-725 | none | specified (compressed by default; decision in ADR-0498) |
| Experimental (no named options) | REQ-PXL-720 | none | specified as an empty group; feature flags belong to UI |
| Reset of one group to its defaults (Preferences, reset) | REQ-PXL-722 | cmd:prefs.reset (one scope) | specified. The full reset, `ui:menu.settings.reset_preferences` (cmd:prefs.reset, scope All), is REQ-PXL-806: it rewrites the preferences file with defaults and does not delete it (ADR-1150) |
| Keymap customisation (Keyboard Shortcuts page, Action Modifiers) | REQ-PXL-702, REQ-PXL-703, REQ-PXL-704, REQ-PXL-707, REQ-PXL-708 | UI prefs | specified (`shortcuts/index.md`; ADR-0497) |
