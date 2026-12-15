# Interfaces of ASE part B

Owner: ASE (Part B). This file lists what part B needs from other owners (Consumes), what part B provides (Provides),
where the contracts or the partition disagree with a decision (Contract issues), and how the ADR numbers of part B are
allocated (§4). Part B covers the `mask`, `clipboard`, `transform` and `image` namespaces (contracts §9.1), and the parity
matrix `parity/part-b.md`.

## 1. Identifier partition used by part B

| Item | Range used by part B | Note |
|---|---|---|
| Requirements `REQ-ASE-` | 200 to 261 | The task assigned 200 to 399. Numbers 262 to 399 are free for part B follow-ups. |
| Acceptance criteria | `AC-ASE-<REQ number>.<n>` | |
| Invariants `INV-ASE-` | 200 to 207 | Part A uses 001 to 010. |
| Tests `TEST-ASE-` | 200 to 225 | Part A uses 001 to 072; `baseline.md` and `_interfaces.md` of part A give parts B to D 073 to 199. |
| ADRs | 0467 to 0470, 0473 to 0480, 0486 and 0487 (written by part B) | See §4. 0457 to 0466, 0471, 0472, 0481 to 0485, 0488 and 0489 belong to other authors and are not cited for part B decisions. |

## 2. Consumes

| Owner | Identifier or item | What part B needs |
|---|---|---|
| ARCH | `SessionState` (field `clipboard: ClipboardState`) | Holds the clipboard; session, not undone (`clipboard.md` §2) |
| ARCH | `Command::Mask`, `Command::Clipboard`, `Command::Transform`, `Command::Image` (`architecture/commands.md` §1) | Variant routing of the four namespaces to part B |
| ARCH | `CommandError`, `ExecutionMode::DryRun`, `Transaction` (contracts §4, §16) | Error values and dry-run for every part-B command |
| ARCH | `Effect::Clipboard` (contracts §5) | Carries `ClipboardRequest::WriteImage(ClipboardImage { width, height, rgba })` and the read request |
| ARCH | `eidovra-math` `sin`, `cos` (contracts §10.3) | Rotation matrix of `transform.apply` and of the quarter-turn checks |
| PER | Revision and history entry (`persistence/`) | One entry per part-B command; restore of the sprite value on undo |
| PER | Serialisation of the `Sprite.mask: MaskState` field (saved slots included) with the sprite, in ascending slot order | `selection/state.md` §2, `modify-and-slots.md` §3.2 |
| DATA | `Id<T>`, sprite-family prefixes, `RasterRect` serialisation, `Vec2` (GEO) | Identifiers and payload encoding |
| GEO | `Vec2` | Lasso, polygon and pivot coordinates |
| RAS | `PixelBuffer`, `Tile`, `TileCoord`, `RasterRect`, `PixelValue`, `Rgba8`, `Gray8`, `PaletteIndex`, `ColorMode`, `Palette`, `PaletteIndexMap` (`raster/pixel-buffer.md`, `colour-modes.md`, `palette.md`) | Pixel storage and values |
| RAS | `RasterMask` (`raster/fill-and-masks.md`, present) with: `empty()`, `from_rect(RasterRect)`, `contains(x, y)`, `bounds()`, `count()`, `union`, `subtract`, `intersect`, `shift(dx, dy)`, `clip_to(RasterRect)` | Selection representation and boolean combination (`state.md` §3.2) |
| RAS | Flood-fill distance `d` of `fill-and-masks.md` §8.1: integer `0..=255` for RGBA and Grayscale; `0` or `255` for Indexed (equal or different index); the scanline flood fill with tolerance | Magic wand and select by colour (ADR-0476) |
| RAS | `composite_buffer`, `flatten`, `CompositeParams`, `BlendMode` (`raster/compositing.md` §7, §8.5 to §8.7) | Paste, copy merged, flatten |
| RAS | `convert_buffer`, `rgba_to_gray`, `gray_to_rgba`, `indexed_to_rgba`, `nearest_index` (`colour-modes.md` §7) | Colour mode conversion, paste conversion |
| RAS | `ConvertOptions`, `DitherMode` (`raster/dithering.md`) | Conversion options |
| RAS | `remap_indices`, `palette.*` commands and `PaletteIndexMap` (`palette.md` §6.4 to §8.4) | Palette-acting operations (`convert-replace.md` §6) |
| RAS | RotSprite rotation: `rotate_rotsprite` (`raster/scaling-rotation.md` §8.3, present), `MAX_SOURCE_SIDE = 256` (§15) | Rotation of cels and masks (`transform/resampling.md` §3). RAS has no bilinear scaler: Part B defines Bilinear and the RotSprite scaling from RAS `scale2x` and nearest scaling (`parity-gaps/resize-rotate.md` §2, ADR-1207); a request to export the block vote is open. |
| RAS | Nearest scaling of `scaling-rotation.md` §8.1 | Used by the RotSprite sprite size (`parity-gaps/resize-rotate.md` §2.2); the Nearest sprite size is part B's own integer mapping (`canvas-and-size.md` §3.2) |
| RAS | Octree and Rgb5a3 quantisation support | Not requested from RAS: part B specifies both (`convert-replace.md` §4); RAS supplies only the palette type and the nearest search |
| Part A | `CelTarget` (the cel form of `DrawTarget`), `SampleSource` (`colour.md` §2), `DrawReceipt` (`stroke-model.md` §2), `PointerButton` | Targets, sample source, receipts |
| Part A | `ToolSettings` and the Move tool keys (`navigation-picking.md`) | Boundary mapping of Move tool gestures to `transform.move` |
| Part C | `Sprite` with a new field `mask: MaskState` (`selection/state.md` §2) | Holds the selection. Request to part C: add `pub mask: MaskState` to the `Sprite` struct of `structure/types.md` §2 and list it in `structure/_interfaces.md` Provides. Until then this file is the only definition of the field name. |
| Part C | `Sprite` canvas width and height; `Sprite` palette and colour mode | Canvas and mode of every operation |
| Part C | `Frame`, `Layer` with `LayerKind` of `Image`, `Group`, `Tilemap` (`structure/types.md` §2), `Layer.locked`, `Layer.visible`, opacity and blend, and the reference flag of `structure/layers.md` §5 | Scope validation; flatten. A reference layer is an image layer whose flag makes it non-paintable (ADR-0461). |
| Part C | `Cel` with origin and stored pixels | Clipboard cut, paste, canvas and crop cel rules (`clipboard.md` §3.2, §4.1 step 2a, `canvas-and-size.md` §2 to §6) |
| EDIT | Whether a layer of a bound sprite is an override or a plain layer, `contracts.md` §3.1 (the derived flag itself is defined by part B, `derived-layers.md` §2) | Part B skips or refuses derived layers (REQ-ASE-213) |
| Part C | Cel creation and cel removal with identifiers. Request: state the cel-growth rule, the write-creates-cel rule (`clipboard.md` §4.1 step 2a gives part B's own size and origin for created cels) and the removal of a cel whose pixels become all transparent (`clipboard.md` §3.2), in `structure/cels.md` §4 | Filters, paste and cut name these rules; they have no identifier in part C's files yet |
| Part C | Layer constructor for paste as new layer and flatten (name, kind Image, Normal blend, opacity 255) | `clipboard.md` §4.2, `canvas-and-size.md` §6 |
| Part C | `cmd:sprite.resize_canvas` (`structure/sprite.md`): the position and size rule of a canvas change, with cel origins, grid origin, guides and slice bounds moved and nothing clipped. Part B's `cmd:image.canvas_size` applies it with an explicit offset `(left, top)`, which the anchor form does not express, and adds the mask clip and the trimming step (`canvas-and-size.md` §2.1). Request: DEF-ASE-R2-401 | `canvas-and-size.md` §2, §4, `transform.md` §5 (sprite targets change the canvas size) |
| Part C | Refusal of a canvas change on a sprite with a derived layer (`selection/index.md` §13) | `canvas-and-size.md` §2.2, §3.4 |
| ARCH | `CommandReceipt` variants for `mask.*`, `clipboard.*`, `transform.*` and `image.*` (`rulings-r1` R2.12). Requested: DEF-ARCH-R2-400 | Every command's Result in this part |
| PER | `Id<Document>` on every payload (`rulings-r1` R3.6) | Each payload of `selection/commands.md`, `clipboard.md`, `transform.md`, `color-image/*` |
| Part C | Rule that tilesets and tilemap layers are not resized (`err:image.tileset_present`) | `canvas-and-size.md` §3.4 |
| Part D | Pure document constructor for `SpriteCreate`, document creation with one history entry, and the id `Id<Document>` returned | `clipboard.md` §4.3: paste as new sprite creates the document in the same transition as the paste value |
| Part D | Keymap for the shortcuts named in `parity/part-b.md` | Shortcuts are not fixed here |
| PLAT | `ClipboardRequest::WriteImage(ClipboardImage { width, height, rgba })`, the read request, and the limit `width, height ≤ 4096` (`platforms/types.md` lines 29 and 54 to 67; `platforms/errors.md`) | `clipboard.md` §5 |
| UI | Modifier mapping (`selection/state.md` §3.2), timeline selection to `OpScope`, pivot placement, aspect-ratio lock, tool gestures | Boundary rules (`shapes-and-wand.md` §6) |
| SEC | Capability for reading and writing mask, clipboard, transform and image commands | Permission for MCP use |
| MCP | Generated tools from the registry (ADR-0010) | `commands.md` §10 |
| VER | Golden suites and differential references | Test identifiers of §9 of each file |
| PERF | Work limits of part B (`canvas-and-size.md` §8) | Budget checks |

## 3. Provides

| To | Identifier | What is provided |
|---|---|---|
| ARCH | `ClipboardState` | Session field type |
| ARCH | `CommandReceipt::Mask(MaskInfo)`, `CommandReceipt::Clipboard(ClipboardReceipt)`, `CommandReceipt::Transform(ScopeReceipt)` (every `transform.*` command), `CommandReceipt::Image(ImageReceipt)` (every `image.*` command, as `ImageReceipt::Scope` or `ImageReceipt::Convert`) | Receipt variants of the four namespaces, one per namespace (`state.md` §2, `clipboard.md` §2; ADR-0141) |
| ARCH | `mask.*`, `clipboard.*`, `transform.*`, `image.*` command enums (`commands.md`, `clipboard.md` §6, `transform.md` §5, `color-image/*`) | Command variants |
| Part C | `MaskState` (`selection/state.md` §2) | The field type of `Sprite.mask` |
| Part C | `OpScope`, `ConvertTarget`, `ResizeMethod`, `Affine2` | Shared types |
| Part D | `ConvertReceipt`, `ClipboardInfo`, `MaskInfo` | Result types of queries and commands |
| UI | `qry:mask.get`, `qry:clipboard.get`, `qry:transform.preview` | Status bar and live preview |
| MCP | Schemas of every payload of part B | Generated schemas |
| RAS | `ChannelSet` use in colour processing (none; RAS is consumer only) | Not provided |
| VER | Golden suites for the algorithms of `shapes-and-wand.md`, `modify-and-slots.md`, `transform/resampling.md`, `color-image/*` | Cross-platform hashes |

## 4. ADR allocation

Part B's decisions and the numbers of the ADR files that record them:

| Number | Title (file) | Replaces the citation |
|---|---|---|
| 0473 | Mask state, operation scope and combine rules | `ADR-0457` (cited by `state.md`, `commands.md`) |
| 0474 | Saved selection slots | `ADR-0458` (`modify-and-slots.md`, `commands.md`) |
| 0475 | Morphology of Expand, Contract and Border | `ADR-0459` (`modify-and-slots.md`) |
| 0476 | Wand tolerance metric and select-by-colour equality | `ADR-0460` (`shapes-and-wand.md`, `convert-replace.md`) |
| 0477 | Atomic paste and clipboard independence | `ADR-0461` (`clipboard.md`) |
| 0478 | Conversion and quantisation defaults | `ADR-0462` (`clipboard.md`, `convert-replace.md`) |
| 0479 | Sprite size: Nearest only until RAS provides a scaler; partly supersedes ADR-0470 item 2 | none (new decision) |
| 0480 | Polygon and lasso coordinate snapping for the exact degeneracy test | none (new decision) |
| 0467 to 0470 | Adjustments, convolution, transforms, canvas and size (already written by part B) | unchanged |
| 0018 | Selection combine modifiers (Shift adds; secondary drag subtracts; Shift with secondary intersects; Alt and Ctrl are tool switches); superseded by ADR-1194. Principal range because 0450 to 0499 is full | none (new decision; `state.md` §3.2) |
| 0486 | Bound sprites: scoped writes refuse or skip derived layers; whole-sprite writes refuse on any derived layer | none (new decision; `index.md` §13, `state.md` REQ-ASE-213) |
| 0487 | Clipboard limits: internal copy limits, the 4096 system write, and the import size in the command envelope | none (new decision; `clipboard.md` §5) |

ADR-0482 (keyboard rows, part D) and ADR-0483 (frame duration, parts C and D) are not part B decisions. No file of part B
cites them for a part B rule.

The files `decisions/ADR-0457.md` to `ADR-0462.md` are the sprite layer-tree, cel z-index, linked cels, background layer,
reference layers and frame durations decisions of part A and part C. They are not part B decisions. Every citation of
`ADR-0457` to `ADR-0462` in part B's files was replaced by the number in the table above. Part B does not own
`ADR-0463` to `ADR-0466` (tag cycles, tile references, slices, onion skin) or `ADR-0471` to `ADR-0472` (drawing work
bound, symmetry). `ADR-0464.md` is one ADR file; the zero-byte file of the same name is not part B's and is outside this
file's scope.

## 5. Contract issues

1. **Partition.** `editor/pixel-editor/_interfaces.md` (part A) gives parts B to D the requirement range 060 to 199 (written
   without the identifier prefix here) and tests 073 to 199, and gives parts B to D the ADR range 0450 to 0499. The task
   assigned part B `REQ-ASE-200` to `399`. Part B follows the task. The coordinator must confirm that part C and part D
   stay out of `200` to `399` for requirements, acceptance criteria, invariants and tests (ruling R6.3), and out of `0473` to
   `0480`, `0486` and `0487` for ADRs.
2. **Mask location.** contracts §9.1 says `mask.*` is document state. The field of `Sprite` that holds `MaskState` is named
   here (Consumes, Part C) because `Sprite` is part C's type.
3. **Clipboard location.** contracts §3 has no clipboard layer. Part B puts `ClipboardState` in `SessionState` (session
   state, not persisted, not undone), which matches contracts §3's session row.
4. **Scaling.** `raster/scaling-rotation.md` provides no bilinear scaler and states that smooth filters are not provided.
   Sprite size has three methods, all defined by Part B (ADR-1207): Nearest (`canvas-and-size.md` §3.2), Bilinear (an exact
   integer rule, `parity-gaps/resize-rotate.md` §2.1) and RotSprite (RAS `scale2x` and nearest scaling with the RAS block
   vote, §2.2). If RAS later specifies a scaler, a superseding ADR may move a method there.
5. **Tileset resizing gap.** Sprites with tilesets or tilemap layers are refused by sprite size, flatten and mode conversion
   (`err:image.tileset_present`), as `canvas-and-size.md` §3.4 and `convert-replace.md` §3.4 state. The gap is recorded here,
   so ADR-0470's consequences refer to it.
6. **Pointer modifiers.** the pixel editor's documented selection modifiers are Shift (add), Alt+Shift (subtract), Ctrl+Shift
   (intersect) and right-button drag (subtract) (pixel-editor.org/docs/selecting/). Eidovra follows them: the boundary rule is
   ADR-1194, recorded in `selection/state.md` §3.2 and `selection/drop-and-modifiers.md` §5 (ADR-0018 is superseded). A primary drag with Shift
   adds, with Alt and Shift subtracts, with Ctrl and Shift intersects, and a secondary drag subtracts (with Shift, intersects). The conflict with the
   press-phase switches of `tools/navigation-picking.md` §5.2 is resolved by the exact-chord rule for the selection tools: a switch applies only when its modifier
   is held alone. PLAT and UI own the actual key tables.
7. **pixel editor pages not available.** Several API command pages returned 404 on 2026-12-07 (`parity/part-b.md` §3). The
   clipboard behaviour rests on search-result text. If a later audit finds a different documented behaviour, the parity row
   is revised.
8. **Canvas resizing (DEF-ASE-R1-409, DEF-ASE-R2-435).** `cmd:sprite.resize_canvas` (Part C) is the only command that changes
   the canvas offset of a sprite. Part B's `cmd:image.canvas_size`, `cmd:image.crop` and `cmd:image.trim` delegate the move to
   it with `CanvasPlacement::Insets` (`canvas-and-size.md` §2.1, §4, §5) and keep only their own steps: the trimming of
   `canvas_size`, the crop's deletion and selection clip, and the trim's selection clip. Part C's command moves the cels, grid,
   guides, slices and selection, and clips and deletes nothing (`structure/sprite.md`, AC-ASE-496.2 and AC-ASE-496.5). Part C
   refuses derived layers of a bound sprite with the part B code `err:image.derived_layer`, which DEF-ASE-R3-321 asks it to
   list (DEF-ASE-R2-401 and DEF-ASE-R2-406 remain open for their own owners). The sprite size command changes the size by
   resampling and is raised as DEF-ASE-R3-322 for the part C statement that resize is the only canvas-size change.
9. **Receipts (`rulings-r1` R2.12).** The `mask`, `clipboard`, `transform` and `image` namespaces return `MaskInfo`,
   `ClipboardReceipt`, `ScopeReceipt` and `ImageReceipt`, which `architecture/commands.md` §4.2 does not list (DEF-ARCH-R2-400).
10. **Paste in place (formats).** `formats/_interfaces.md` names a paste-in-place command that Part B does not define.
    The paste in place is `cmd:clipboard.paste` without a position, which places the clipboard at its copied origin
    (`clipboard.md` §4.1 step 2). The referrer is asked to change its id (DEF-ASE-R2-402).
11. **Legacy mask (formats).** `formats/_interfaces.md` names a legacy mask type and a mask clear command, and lists the palette commands as
    Part B's. The mask is `type:MaskState` (`state.md` §2); the clear that a legacy record implies is `cmd:mask.deselect`
    (`commands.md` §5); the palette commands are RAS's (`convert-replace.md` §6). Requested: DEF-ASE-R2-403.
12. **Modifiers (DEF-ASE-R1-012).** The key meanings of selection gestures are those of `tools/navigation-picking.md` §5, the
    single source for every part. The combine modifiers are the boundary rule of `state.md` §3.2, recorded in ADR-1194 (which supersedes ADR-0018), with the press rule of `drop-and-modifiers.md` §5. The shortcut document still disagrees with §5 on several
    keys (DEF-ASE-R2-404).
