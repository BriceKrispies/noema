# Interfaces of the PXL area (part A)

Owner: PXL. This file lists what part A needs from other owners (Consumes), what part A provides to them
(Provides), and where the contracts disagree with a decision (Contract issues). It also lists the edits that other
owners must make to their own files because of decisions taken here.

## Partition of the PXL area

This is the partition of rulings-r1 R6.3 for REQ, AC, INV and TEST numbers, and the allocation of the ADR numbers
0450–0499 (rulings-r1 R6.3) by part. It replaces the earlier table (DEF-PXL-R1-434 and DEF-PXL-R2-434).

| Part | REQ, AC, INV and TEST numbers | ADR numbers (`decisions/`) |
|---|---|---|
| A (this part) | 001–199 (in use: REQ 002–054, TEST 001–076) | 0450–0456, 0471–0472, 0489, 1156, 1158 |
| B | 200–399 | 0467–0470, 0473–0480, 0486–0487, 1159 |
| C | 400–599 | 0457–0466, 0483, 0488 |
| D | 600–799 | 0481–0482, 0484–0485, 0490–0499, 1150–1155, 1157 |

Every ADR number 0450–0499 and every overflow number 1150–1159 (identifiers.md section 1.1) is in exactly one row above; ADR-1152 (the Tiled Mode session setting, `classic-gaps/view.md`; superseded by ADR-1201 where it excluded drawing into the copies) is part D's and ADR-1158 (it amended ADR-0489 items 1 and 2; superseded by ADR-1201) is part A's, ADR-1197 to ADR-1202 (diagonal symmetry, the gradient dynamic, brush slots, the space-key brush transform, Tiled Mode drawing, the View > Show toggles) are part A's, ADR-1159 (OpScope names cels by `CelTarget`, amending ADR-0473 item 4) is part B's, and every number of that range has a file on disk. The ranges
are taken from the decision files in `decisions/` and from the citations of each part's documents:
ADR-0483 (frame duration, rulings-r1 R6.4) is cited by `structure/frames.md` and is part C's; ADR-0481 (the Steam flag),
ADR-0482 (keyboard rows without an official default), ADR-0484 (sheet packing, EXP's compiler) and ADR-0485 (the export
scale) are cited by `formats/`, `sheets/`, `shortcuts/` and `classic/part-d.md` and are part D's; ADR-0489 (Tiled Mode,
REQ-PXL-053; superseded by ADR-1201) is part A's. ADR-0470 (canvas size) is part B's and is cited by part C's `structure/` files. Part B's
`selection/` files cite ADR-0483 for the clipboard limits, whose decision is ADR-0487 (DEF-PXL-R4-480, part B corrects
the citation). `structure/_interfaces.md` still assigns ADR-0481 and ADR-0482 to part A and must say part D (raised as
DEF-PXL-R5-420). The zero-byte file `decisions/ADR-0464` (no extension) is not an ADR; `decisions/ADR-0464.md` is part
C's decision. Its deletion is a file outside this part's write scope and remains with DEF-PXL-R3-302 for the
coordinator. ADR-0471 and ADR-0472 are part A's records (R2.8 and tool state).

## Consumes

| Owner | Identifier | What part A needs |
|---|---|---|
| ARCH | `SessionState` | Three fields, none persisted in documents: `tool: ToolState` (`colour.md` §3, defined here), `tool_settings: OrdMap<ToolId, ToolSettings>` (one entry per `ToolId`, `colour.md` §3) and `colour: ColorState` (`colour.md` §2). These replace the single `tool_settings`, the missing active tool and the `ColourPicks` fields of `architecture/state-model.md` §2 (DEF-ARCH-R1-001, ARCH's file) |
| ARCH | `Command::Draw`, `Command::Brush`, `Command::Tool`, `Command::Color` (`architecture/commands.md`) | Variant names that route `draw.*`, `brush.*`, `tool.*` (including `tool.restore`, `tool.set_symmetry`) and `color.*` to part A |
| ARCH | `Seed`, `draw_u64`, `draw_unit_f64` (contracts.md §12) | Stroke seed for spray and jumble (`stroke-model.md` §2 rule 5) |
| ARCH | `CommandError`, `ExecutionMode::DryRun` (contracts.md §4, §16) | Error and dry-run semantics for every part-A command |
| ARCH | `Effect::Notify` | Point-limit notification (`navigation-picking.md` §4 rule 5) |
| ARCH | `Effect::Log` | Dropped samples and dropped out-of-range coordinates (`navigation-picking.md` §4 rules 1 and 7) |
| RAS | `line_pixels`, `pixel_perfect` (`raster/raster-algorithms.md` §8.1, §8.2) | The only line rasteriser and the only pixel-perfect filter of this part: `bresenham` of `tools/stroke-model.md` §4 step 6 is `line_pixels` in a canonical direction, and the pixel-perfect Pencil and Eraser call `pixel_perfect` on the centre path (`tools/pencil-eraser-spray.md` §2.2; DEF-PXL-R7-263). Both RAS limits (2^20 cells, 2^20 path entries) are checked in `stroke-model.md` §6 |
| RAS | `PixelValue`, `Rgba8`, `Gray8`, `PaletteIndex`, `ColorMode` (`raster/colour-modes.md`, `raster/pixel-buffer.md`) | Colour value types; part A defines none |
| RAS | `RasterRect` (half-open, `raster/pixel-buffer.md`) | Bounds of changed pixels in `DrawReceipt`, `BrushArea::Rect` and the bounds of `BrushArea::Mask` |
| RAS | `RasterMask` | The bits of `BrushArea::Mask`, copied by the boundary |
| RAS | `PixelBuffer` (tiles, copy-on-write) | Cel image storage written by the stamp pipeline |
| RAS | `rgba_to_gray`, `gray_to_rgba`, `indexed_to_rgba`, `nearest_index`, `canonical` (`raster/colour-modes.md`) | Colour conversion and canonical form (colour.md §5, ink-modes.md §2, stroke-model §4.1) |
| RAS | `flatten(mode, layers, rect, palette)` (`raster/compositing.md` §8.5) | Sample image of the paint bucket and eyedropper for `SampleSource::VisibleComposite`. PXL passes the sprite's colour mode, the visible layers bottom to top, the canvas rectangle, and the sprite palette when the mode is Indexed (`None` otherwise). `compositing.md` defines no `composite` function (DEF-PXL-R1-706) |
| RAS | `Palette`, `PaletteLut` | Palette lookup for indexed gradients |
| GEO | `Vec2` | Gradient endpoints (`fill-gradient-effects.md` §3) |
| DATA | `Id<T>`, `IdKind`, prefixes `spr`, `frm`, `lay`, `cel`, `brs` (`data-model/prefixes.md`) | Identifiers of targets and brushes |
| DATA | `ContentHash`, canonical encoding of payloads (`data-model/serialization.md`) | Payload round-trip and golden hashes; the size of the request body (`stroke-model.md` §6) |
| PER | `history entry` and `undo cursor` (`persistence/`) | One history entry per draw, fill, gradient and brush-library command; pre- and post-tile contents |
| PER | `Revision` of a brush library change | Brush library is part of `ProjectState`; its undo |
| SEC | `Capability` for drawing and tool commands | Permission to issue `draw.*` and `tool.*` through MCP |
| PLAT | `PointerSample` (with `pos`, `pressure`, `source`, `tilt`, `eraser`, `phase`) and `PointerKind` (`platforms/types.md` §5; rulings-r1 R5.4, R5.5) | Input samples; PXL defines no input type. The boundary builds `StrokeSample` from them, carrying phase, tilt and eraser (`navigation-picking.md` §4, `stroke-model.md` §2); `PointerKind::Trackpad` is the trackpad device of §4 |
| EDIT | `OverrideLayer`, `RenderBinding` (REN), `override.pixel_paint` with `PixelPatch` and `PixelMode::Replace`, and the `err:override.*` codes of `editor/non-destructive/errors.md` | `DrawTarget::Override` and its translation (`stroke-model.md` §4.2; DEF-PXL-R1-705) |
| UI | Viewport transform, zoom levels, pan, stabiliser settings and the stabilised sample stream (`classic-gaps/stabilizer.md`), shortcut bindings (`frontend/`) | Viewport-to-canvas mapping, Hand and Zoom effects, key bindings of `navigation-picking.md` §6 |
| UI | Tool options bar (including the shape angle field for `settings.shape_rotation`), Brush panel, Dynamics popup, View > Symmetry Options | Callers of `tool.set_settings`, `tool.set_symmetry`, `brush.set_active` |
| UI | `frontend/design-system/icons.md` §5 | Must map each icon to the serial name of `ToolId` (`stroke-model.md` §2, <!--n:variants:ToolId-->29 variants; the last three, `elliptical_marquee`, `polygonal_lasso` and `text`, have reserved icon rows, ADR-1181). The current names `fill`, `rect`, `brush`, `select_rect`, `select_lasso`, `select_wand` are not variants (DEF-PXL-R1-010, open for UI) |
| UI | `frontend/application-shell/types.md` | `active_tool` is `ToolState.active` (`colour.md` §3) |
| UI | `frontend/interactions/input-mapping.md` | Trackpad mapping of `navigation-picking.md` §4 (the one-finger drag maps like the mouse; two-finger gestures are viewport gestures) |
| MCP | Generated tool names from commands (ADR-0010) | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `brush.*`, `color.*`, `tool.select`, `tool.restore`, `tool.set_settings`, `tool.set_symmetry`, `tool.list`, `tool.state` |
| MCP | Result transport | Up to 20,000,000 bytes for one `draw.preview` result (`stroke-model.md` §6); request bodies up to 4,194,304 bytes, one command envelope (rulings-r1 R2.11; `stroke-model.md` §6) |
| Part B | `Mask` (the active selection mask of a sprite; `cmd:mask.*`) | Clip of every stamp and fill region (`stroke-model.md` §4 step 9, `fill-gradient-effects.md` §1.3); the source of `BrushArea::Mask`; the behaviour of `ToolId::RectangularMarquee`, `Lasso` and `MagicWand` |
| Part B | `selection/shapes-and-wand.md` line 127 | Alt as the centre modifier of the marquee conflicts with `navigation-picking.md` §5.2 (Alt is the Eyedropper). Part B must cite §5 and choose a non-conflicting modifier (DEF-PXL-R1-012) |
| Part C | `Sprite`, `Frame`, `Layer` (with `LayerKind`), `Cel`, cel creation and cel growth rule, `CelContent::Linked` holder rule, layer lock, layer visibility | `DrawTarget` resolution; `err:draw.layer_locked`, `err:draw.layer_not_paintable`; the cel-creation rule of `stroke-model.md` §4 step 2. Part C must state that a hidden image layer is paintable (AC-PXL-040.1) |
| Part C | `ToolId::Slice`, `ToolId::TileDraw` | Their behaviour (slices, tile drawing), toolbar surfaces and defaults (`navigation-picking.md` §6) |
| Part C | `Sprite.palette` and the sprite colour mode | Palette and mode of the target for conversions and palette-index checks |
| Part D | `shortcuts/index.md` lines 169, 177, 178, 190, 226, 227 | These lines conflict with `navigation-picking.md` §5 and §6 (Pencil with Shift, Ctrl+Shift angle snap, Alt as a shape-rotate modifier, Space during a shape drag, Ctrl with Move to `layer.select_under_cursor`, Ctrl on Eyedropper and Zoom). Part D must cite §5 and §6 and correct them (DEF-PXL-R1-012) |
| Part D | Shortcut configuration (`keymap` data) | Storage of the default key table of `navigation-picking.md` §6, including `Shift+C` for Slice |
| Part D | File format of brush libraries (`.pxl` brush chunks) | Serialisation of `Brush` and `BrushBody` |

## Provides

| To | Identifier | What is provided |
|---|---|---|
| ARCH | `ToolId` (complete registry, `stroke-model.md` §2), `ToolState`, `ToolSettings`, `ColorState`, `SampleSource`, `PointerButton` | Session state types (`SessionState` fields, Consumes above) |
| ARCH | `draw.*`, `brush.*`, `tool.*`, `color.*` command variants (§7 of `index.md`) | Command enums of `Command` |
| RAS | `DrawTarget` usage of `cmd:draw.stroke` as the first RAS consumer of `PixelBuffer` writes | Requirement: writes are copy-on-write per tile |
| RAS | `cel_buffers(sprite) -> Result<Vec<PixelBuffer>, PxlError>` and `set_cel_buffers(sprite, buffers) -> Result<(), PxlError>` (pure state functions, not commands; REQ-PXL-054, `classic/part-a.md`) | Every image holder buffer and every tileset tile buffer of a sprite, read and written in the one transition of a sprite-target `palette.*` command (`raster/palette.md` §8.4). Errors: `err:sprite.not_found` (both), `err:raster.mode_mismatch` (`set_cel_buffers`, an entry whose colour mode differs from the sprite's), `err:sprite.buffer_set_mismatch` (`set_cel_buffers`, wrong length or size; `tools/errors.md` §1.6). RAS lists the three codes in the Errors of its sprite-target commands. Closes DEF-RAS-R7-200 and DEF-PXL-R7-750 |
| EDIT | `sprite_add_raster_layer(project, replica, sprite, name) -> Result<(ProjectState, Id<Layer>), PxlError>` and `sprite_write_cel(project, replica, sprite, layer, frame, origin, pixels) -> Result<(ProjectState, Id<Cel>), PxlError>` (pure state functions, not commands; `structure/pure-functions.md` §3 and §4; the PXL-3 need of `editor/non-destructive/_interfaces.md`) | The bodies that `cmd:bake.raster_detach` (`editor/non-destructive/bake.md` §6) calls inside its own transition. Error type `type:PxlError`. Errors of `sprite_add_raster_layer`: `err:sprite.not_found`, `err:layer.invalid_name`, `err:layer.limit_exceeded`, `err:validate.id_exhausted`. Errors of `sprite_write_cel`: `err:sprite.not_found`, `err:layer.not_found`, `err:cel.wrong_layer_kind`, `err:layer.locked`, `err:frame.not_found`, `err:cel.exists`, `err:cel.invalid_size`, `err:cel.invalid_position`, `err:raster.mode_mismatch`, `err:cel.limit_exceeded`, `err:sprite.pixel_budget_exceeded`, `err:validate.id_exhausted`. `sprite_add_raster_layer` applies the name, layer-limit and sprite checks of `cmd:layer.create`; `sprite_write_cel` applies the layer, frame, occupancy, size, position, mode, cel-limit and pixel-budget checks of `cmd:cel.create`. `err:validate.id_exhausted` is the DATA code returned unchanged from `alloc_authored` (DATA `identity.md` §4.1); PXL defines no code of its own for id exhaustion. The EDIT gates are not part of either function. Closes DEF-PXL-R7-870, DEF-PXL-R8-480 and DEF-PXL-R8-510 |
| UI | `cmd:tool.select` (with `temporary`), `cmd:tool.restore`, `cmd:tool.set_settings`, `cmd:tool.set_symmetry`, `qry:tool.list`, `qry:tool.state`, `cmd:color.*`, `qry:color.sample` | Surfaces for the toolbar, the option bar, the colour bar and the View menu |
| UI | `qry:brush.list`, `qry:brush.get`, `cmd:brush.*` | Brush panel data and actions |
| UI | The gesture states of `navigation-picking.md` §4A | The state machines the boundary runs per tool |
| MCP | Schemas of every payload in this part (`StrokeInput`, `FillInput`, `GradientInput`, `BrushKindRequest`, `BrushArea`, `ToolSettings`, `ToolState`, `SymmetrySettings`) | Generated MCP and CLI schemas (AC-PXL-044.1) |
| VER | Golden suites: 50 strokes (AC-PXL-047.1), 50 fills, 50 gradients, 50 shape strokes (AC-PXL-048.1, TEST-PXL-072), 50 spray strokes (AC-PXL-007.2) | Cross-platform hash suites |
| PERF | Reference workload: 10,000 stroke points, 16-pixel round brush, 1024 × 1024 cel, p95 50 ms on HW-A; largest stroke 50,000,000 cells, p95 2,000 ms (AC-PXL-039.1, AC-PXL-039.2, TEST-PXL-049) | Stroke commit budgets (ADR-0471) |
| PART B, C | `ToolSettings.fill_sample`, `SampleSource`, `ShapeConstraint`, `PointerButton`, `DrawTarget`, `StrokeInput` | Shared types |
| PART B, C | `ToolId` variants `RectangularMarquee`, `Lasso`, `MagicWand`, `Slice`, `TileDraw` | Registry entries they behave under |
| PART B, C | `CelTarget` (the cel form of `DrawTarget`) | Part B's `OpScope::Cels` is `Vec<CelTarget>`, and every Part B command that names a target takes a `CelTarget` (`selection/state.md` §2; done in round 7, DEF-PXL-R7-265) |
| EDIT | `DrawTarget` with `Override { layer, binding, frame }`, and the `draw.*` commands that accept it (`stroke-model.md` §2, §4.2, §5) | PXL-2 of EDIT's `_interfaces.md`: one `override.pixel_paint` per stroke, fill and gradient |
| UI (viewport) | `StrokeSample`, `PointerButton` | The press mapping of the viewport (`frontend/viewport/_interfaces.md`, CI-UI-06) |

## Contract issues

1. **Stroke self-containment and the brush library.** contracts.md §3 says the brush library is a project library,
   and §4 requires payloads to be replayable. A stroke that names a library brush by id is not replayable without
   the library. Resolved by ADR-0452: the boundary copies the body into `StrokeInput.brush_body`. No contract text
   changes; the contract is followed.
2. **Colour value type.** contracts.md §11 names the three colour modes without a value type. RAS's `PixelValue`
   (`raster/pixel-buffer.md`) is the single owner. Part A uses it and defines no colour type of its own (colour.md §2).
3. **Rounding of `f64` to integer.** contracts.md §10.7 gives round-half-even as the default. Dynamics, shading and
   fill tolerance use the same rule explicitly, so no part relies on the default silently.
4. **Synchronous drawing commands and contracts §14.** contracts.md §14 routes expensive pure work through
   `Effect::Job`. ADR-0471 records that `cmd:draw.stroke`, `cmd:draw.fill` and `cmd:draw.gradient` are synchronous
   transitions bounded by counts computed before any write, and that §14 does not apply to them. ADR-1063 (bounded
   inline work, rulings-r1 R2.8) is the general rule they rely on. contracts.md §14 already cites both (rulings-r1
   R2.8), so this part needs no further change; `stroke-model.md` §4 cites both.
5. **Session tool state.** `architecture/state-model.md` §2 has no active tool, one `ToolSettings` value rather
   than a map by `ToolId`, and colour picks as `Rgba8` (DEF-ARCH-R1-001). ADR-0472 and `colour.md` §2 and §3 define the
   types that the ARCH owner must hold. This is ARCH's edit, not part A's.

## Coordinator notes

- Decisions records: `decisions/README.md` (owned by the principal) must list ADR-0471 and ADR-0472. Part A did not
  edit it.
- Deficiency files: the duplicate identifiers across deficiency files (DEF-PXL-R1-001 in `r1-pxl-a.yaml` and in
  `r1-ras.yaml`, DEF-PXL-R1-201 in `r1-edit.yaml`) are the coordinator's to merge. The type collision behind
  DEF-PXL-R1-001 and DEF-PXL-R1-047 is resolved in this part by the rename to `BrushImage` (rulings-r1 R6.6).
- Entries still open after part A's round-2 work, with the reason: DEF-PXL-R1-010 (`icons.md` §5 and the shortcut
  table belong to UI and part D), DEF-PXL-R1-012 (`shapes-and-wand.md` line 127 belongs to part B, and
  `shortcuts/index.md` lines 169 to 227 to part D), DEF-PXL-R1-610 (the complete shortcut table is part D's),
  DEF-PXL-R1-611 (the `shortcuts/index.md` Ctrl-hold row is part D's; the resolution rule is in
  `navigation-picking.md` §5.2), and DEF-PXL-R1-242 (the empty file is outside this part's write scope). Their
  required edits are listed in the Consumes table and in `reviews/resolutions/r2-pxl-a.yaml`.
