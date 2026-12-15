# RAS interfaces: provides, consumes and contract issues

Owner: RAS. This file lists what the raster core provides to other areas, what it needs from them, and the points where
another document conflicts with this one or with `architecture/contracts.md`. RAS does not define any identifier that
belongs to another area; each name below is referenced, not defined, here.

## Provides

### Types (owned by RAS; other areas reference them)

`type:PixelBuffer`, `type:Tile`, `type:TileCoord`, `type:PixelValue`, `type:RasterRect`, `type:Rgba8`, `type:Gray8`,
`type:PaletteIndex`, `type:ColorMode`, `type:PaletteLut`, `type:Palette`, `type:PaletteEntry`, `type:PaletteName`,
`type:LibraryPalette`, `type:PaletteTarget`, `type:PaletteIndexMap`, `type:PaletteSortKey`, `type:PaletteFormat`,
`type:PaletteFileLimits`, `type:BlendMode`, `type:CompositeParams`, `type:CompositeLayer`, `type:IndexedContribution`,
`type:DivisionRule`, `type:RasterMask`, `type:MaskTile`, `type:FillRegion`, `type:PixelSurface`, `type:DitherMode`, `type:BayerSize`,
`type:DiffusionKernel`, `type:ConvertOptions`, `type:OutlineSide`, `type:Connectivity`, `type:PixelPath`, `type:ScaleTarget`,
`type:RotateSpec`, `type:RotSpriteConfig`, `type:RasError`.

The contracts-listed RAS types are `PixelBuffer`, `Tile`, `TileCoord`, `ColorMode`, `Rgba8`, `Gray8`, `PaletteIndex`, `Palette`,
`BlendMode` and `RasterMask` (contracts.md §9.2). The others are RAS's own.

`type:PixelSurface` is the payload of the DATA `Surface` component (`data-model/components.md` §2). It is defined in
`pixel-surface.md`. It holds an optional sprite reference and no texel count: the counts of a part come from GEO's
`SurfaceParam::texel_counts` (rulings-r1 R5.10; `geometry/_interfaces.md` item 3, closed by this file).

`type:CompositeLayer` and `type:IndexedContribution` are the input records of `flatten` and `composite_indexed_pixel`
(`compositing.md` §6). `type:RotateSpec` has the field `similarity` added by ADR-0360.

### Functions (pure; consumed by ASE, EDIT, REN, EXP)

| Function | File |
|---|---|
| `convert_colour(value, from, to, palette)` (`from` is the mode `value` is in) | `colour-modes.md` §7, §8.7 |
| `convert_buffer(buf, target, palette, opts)` | `colour-modes.md` §7, §8.6 |
| `rgba_to_gray`, `gray_to_rgba`, `indexed_to_rgba`, `oklab`, `nearest_index`, `canonical` | `colour-modes.md` §7 |
| `composite_pixel`, `composite_gray`, `composite_buffer`, `composite_indexed_pixel`, `flatten(mode, layers, rect, palette)` | `compositing.md` §7 |
| `flood_mask`, `magic_wand`, `RasterMask` operations, including the method forms `shift(dx, dy)`, `clip_to(rect)` and `count()` | `fill-and-masks.md` §7, §8.4, §8.6, §8.7 |
| `line_pixels`, `pixel_perfect`, `rect_pixels`, `ellipse_pixels`, `outline` | `raster-algorithms.md` §7 |
| `scale_nearest`, `scale2x`, `rotate_rotsprite` | `scaling-rotation.md` §7 |
| `dither_ordered`, `dither_diffuse`, `bayer_threshold` | `dithering.md` §7 |
| `remap_indices`, `index_usage`, `apply_add`, `apply_remove`, `apply_move`, `apply_edit`, `apply_resize`, `apply_sort`, `apply_import` | `pixel-buffer.md` §7; `palette.md` §7 |
| `default_palette(mode)` | `palette.md` §8.8 |
| `parse_palette`, `write_palette(format, palette, name)`, `palette_from_rgba`, `palette_to_rgba` | `palette-formats.md` §8.6, §8.7 |

### Commands and queries (namespace `palette`, owned by RAS)

`cmd:palette.add`, `cmd:palette.remove`, `cmd:palette.move`, `cmd:palette.edit`, `cmd:palette.resize`, `cmd:palette.sort`,
`cmd:palette.import`, `cmd:palette.library_create`, `qry:palette.get`, `qry:palette.nearest`, `qry:palette.usage`,
`qry:palette.export` (`palette.md` §6.5, §6.6).

### Errors

`err:raster.*` and `err:palette.*` codes of `errors.md` §8, and the `RasError` type. New codes of the round 1 fix:
`err:raster.path_not_connected`, `err:raster.empty_colour`. Round 7 adds `err:palette.library_not_found` (`errors.md` §8);
a missing Sprite target returns ASE's `err:sprite.not_found`.

### Prefix

`LibraryPalette` is the only palette type with an id, and its prefix is `pal_`. `Palette` is a value and has no prefix.
DATA must register `pal_` for `LibraryPalette` and remove the `pal` row that names `Palette` (DEF-DATA-R7-750).

### Decisions this file relies on

ADR-0350 to ADR-0359 as before; ADR-0360 (resource limits, job boundary, RotSprite similarity setting).

## Consumes

| Owner | Identifier or item | What RAS needs |
|---|---|---|
| DATA | `type:Id`, `type:ContentHash`, `type:Provenance` | `Id<T>` for `LibraryPalette` and `Sprite`; `ContentHash` for `DerivedStore` keys of palette LUTs and composites; the `pal_` prefix in the prefix table |
| DATA | `Component::Surface` and its restrictions (`data-model/components.md` §2; `data-model/references.md` R12) | the `PixelSurface` payload of `pixel-surface.md`; the same-document rule for its sprite reference |
| GEO | `SurfaceParam::texel_counts(pixels_per_metre)` (`geometry/surface.md` REQ-GEO-072) | the only source of the texel counts of a part; RAS stores no second count (rulings-r1 R5.10) |
| ARCH | decisions ADR-0015 and ADR-0016 (Noema authoring, integer canonical pipeline) | RAS's emitted code is the Noema definition of this area; the fixed-point OKLab tables and integer dithering of ADR-0361 are emitted constants |
| EDIT | `remap_pixel_payloads(document, sprite, &M)` (`editor/non-destructive/reconciliation.md`) and `err:override.palette_remap_invalid` (`editor/non-destructive/errors.md`) | RAS-2 (DEF-RAS-R2-490): every `cmd:palette.*` command that returns a `PaletteIndexMap` calls the remap with its map inside its own transaction, before reconciliation, and stores the result in the same revision (`palette.md` section 8.4; ADR-0512 section 4, ADR-0516). EDIT's Indexed Pixel payloads are the consumer; RAS counts them in the usage checks of `palette.md` sections 8.3, 8.6 (step 1) and 8.7. The RAS-2 call names `remap_pixel_payloads` and `palette.md` §8.4 names it for `cmd:palette.import` too |
| DATA | canonical encoding (ADR-0006) | serde plus postcard encoding of `PixelBufferRecord` and the palette value, with ordered maps only |
| ARCH | `type:Command`, `type:CommandError`, `type:QueryError`, `type:QueryRequest`, `type:QueryResult` | the command and query enums that the `palette` namespace extends; the error envelope of contracts.md §16 |
| ARCH | `type:SessionState` | session-level colour and tool state, which holds RAS values (`convert_colour` results) |
| ARCH | transaction semantics (contracts.md §4) | atomic failure of a sprite-target palette command that changes the palette and several cel buffers in one transition |
| ARCH | `type:JobKind`, `type:JobRequest` | the job kinds of the canonical render (REN) that call RAS functions (ADR-0360); the transform command (ASE) has no job kind |
| ASE | `type:Sprite` | a field `palette: Palette` (RAS type) and the colour mode of the sprite, which gives the transparent index |
| ASE | cel buffer enumeration and write (`cel_buffers(sprite: &Sprite) -> Result<Vec<PixelBuffer>, AseError>` and `set_cel_buffers(sprite: Sprite, buffers: Vec<PixelBuffer>) -> Result<Sprite, AseError>`, both pure, threaded through one transition) | every cel buffer of a sprite, read and written in the transition of a sprite-target palette command (`palette.md` §8.4). ASE must provide both; they are not yet in `editor/pixel-editor/_interfaces.md`, which is the subject of DEF-ASE-R11-750 (superseding DEF-ASE-R7-750). RAS decides the transaction shape, inherits `sprite.not_found`, `raster.mode_mismatch` and `sprite.buffer_set_mismatch`, and bounds the step by `PALETTE_REMAP_BUFFERS_MAX` and `PALETTE_REMAP_TILES_MAX` (ADR-0364) |
| ASE | `PaletteTarget::Sprite { document, sprite }` | ASE and UI construct the sprite target with the document that holds the sprite (rulings-r1 R3.6, DEF-RAS-R11-201); DEF-ASE-R11-750 covers ASE's call sites |
| ASE | layer and cel properties | each layer's `visible`, `opacity`, `blend` and cel `opacity`, to build `CompositeLayer` values (`compositing.md` §8.5); the group intermediate buffer of `compositing.md` §8.7 |
| ASE | `type:ColorState`, drawing payloads (`editor/pixel-editor/colour.md` §2, §5) | ASE calls `convert_colour(value, from, to, palette)` for every colour payload, with `from` the sprite's colour mode, and the palette of the sprite |
| ASE | `type:SampleSource`, `type:Brush` | `flood_mask` is called with the source buffer ASE selects (`colour.md` §2); stroke tools call `pixel_perfect` and `line_pixels` |
| ASE | `mask.*` commands | `RasterMask` is stored in document state as `mask.*` selection; RAS does not define those commands |
| ASE | transform command | `rotate_rotsprite` runs inline in the transition of `cmd:transform.apply`, a bounded synchronous call (ROTSPRITE_MAX_SIDE 256, ROTSPRITE_MAX_CELS 4, and the sample bound of `scaling-rotation.md` §9), with no job step and no `JobKind` |
| ASE | stroke model | `line_pixels` and `pixel_perfect` are the only line and pixel-perfect algorithms; ASE checks `LINE_MAX_PIXELS` and `PATH_MAX_ENTRIES` (2^20 each, `raster-algorithms.md` §15) before calling them, and wraps them with its canonical direction rule |
| PER | revisions and content hashes | undo of every RAS-backed command is one revision; cache keys for `DerivedStore` |
| REN | canonical renderer and render job | consumes `flatten` and `composite_buffer` for the canonical render of frames; REN's render job checks cancellation between layers (`compositing.md` §15) |
| EXP | PNG codec | decodes PNG to the RGBA input of `palette_from_rgba` and encodes `palette_to_rgba` output |
| UI | `ui:panel.palettes`, `ui:menu.file.import_palette` | the surfaces named in `palette.md` §6.5; both are defined by UI (`frontend/panels/palettes.md`, `frontend/application-shell/menus-file-edit-view-image-layer-select.md`) |
| MCP and AUTO | generated tool and CLI names | every `palette.*` command is exposed as an MCP tool and a CLI subcommand (ADR-0010) |
| VER | pixel editor 1.3.18 fixtures | recorded outputs for `Addition`, `Subtract`, `Divide` (AC-RAS-035.2), the opacity order (AC-RAS-035.3) and the palette chunk (AC-RAS-025.1 extension); the parity states of `palette-formats.md` §7 |
| VER | test budget | one suite per stack, within the Eidovra test plan (`testing.md` §19.1) |
| SEC | capability for file access | palette import bytes come from `Effect::PickFile` under SEC permissions |

## Contract issues and conflicts

These are conflicts with other documents or with `architecture/contracts.md`. RAS follows the contract in every case and
records the conflict here. The owner of the other document must change it.

1. **RGBA to Grayscale formula: resolved.** `editor/pixel-editor/colour.md` §5 now defers all conversions to RAS and no longer
   states `round_half_even((R + G + B) / 3)`. RAS defines `rgba_to_gray` as the integer luminance
   `(54 R + 183 G + 19 B + 128) >> 8` (`colour-modes.md` §8.2, ADR-0353). ASE calls RAS `convert_colour`; this item is closed
   with that evidence (DEF-RAS-R1-039).

2. **Alpha threshold for the transparent index: resolved.** `editor/pixel-editor/colour.md` §5 now defers the transparent-index rule
   to RAS. RAS maps alpha below 128 to the transparent index (`colour-modes.md` §8.5, §8.7 step 3, ADR-0353). Closed as item 1.

3. **Exact-match rule (compatible, stated for ASE).** `colour.md` §5 says an exact four-channel match is tried first. RAS
   `convert_colour` does this (`colour-modes.md` §8.7 step 4), after the transparent cases of step 3. ASE's text is correct
   after these additions are reflected.

4. **Rounding rule (clarification of contracts.md §10 rule 7).** contracts.md §10 rule 7 names round half to even as the default
   for `f64 -> integer`. RAS integer divisions use round half up (`compositing.md` §6, `DivisionRule`). Ordered dithering
   rounds half to even in integer arithmetic (`dithering.md` §8.2 step 3, ADR-0361), so no f64 step remains in the render
   path (ADR-0016). Both are stated by the owner; no integer rounding ambiguity remains, because `div255` has no ties.

5. **Palette index changes on sprite targets: decided in RAS.** `palette.md` §8.4 decides the transaction shape: a sprite-target
   command produces one new palette and one new set of cel buffers in one transition (ADR-0352). It needs the ASE cel buffer
   enumeration and write of the Consumes table. The requirement on ASE is that these two interfaces exist and run inside one
   transition; the choice of per-cel commands is not used.

6. **Namespace `palette` also used for errors.** The `palette.*` names are both command namespace and error-code prefix. contracts.md §9.1
   gives `palette` to RAS, so this is consistent; the namespace grants no permission to other areas.

7. **Sprite palette name (for the GPL export).** A sprite palette has no name (`palette.md` §6.3), so `write_palette` writes
   `Name: Untitled` for it and the library name for a library target. Consistent with `palette-formats.md` §8.1.

8. **Collision mask bit order (closes EXP Contract issue 5; DEF-RAS-R1-040).** The logical `RasterMask` stores column `lx` of
   a tile in bit `lx` of its row word, least significant bit first (`fill-and-masks.md` §6). RAS defines no byte form, so
   MSB-first packing is not a RAS property. EXP packs its 1-bit collision mask MSB-first from `RasterMask::contains`
   (`export/raster-maps.md` §8), and no EXP field depends on the RAS word layout. EXP's own step to state this is raised as
   DEF-EXP-R2-282 (`reviews/resolutions/r2-ras.yaml`).

## Deficiencies raised against other areas

- `editor/pixel-editor/_interfaces.md` line 30 names `composite` as the RAS function for the eyedropper and paint bucket sample. RAS
  defines `flatten(mode, layers, rect, palette)` and `composite_buffer`; there is no `composite`. Filed as DEF-ASE-R1-001 in
  `reviews/deficiencies/r1-ras.yaml` (subsystem ASE, left open for ASE).

## References

- `architecture/contracts.md` §4, §9, §10, §11, §14, §16, §17.
- `editor/pixel-editor/colour.md` §2, §5 (ASE, consumed).
- ADR-0006, ADR-0008, ADR-0009, ADR-0010, ADR-0352, ADR-0353, ADR-0355, ADR-0359, ADR-0360 in `spec/decisions/`.
