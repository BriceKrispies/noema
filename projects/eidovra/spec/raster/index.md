# Raster core: pixel buffers, colour modes, compositing and raster algorithms

Owner: RAS. Area code `RAS`. Identifier range `REQ-RAS-001`..`999`, ADR range `0350`..`0399`.
Directory: `spec/raster/`. This index covers the 20 template sections of `spec/README.md`, in order.
Each section links to the focused file that holds its detail.

| File | Holds |
|---|---|
| `pixel-buffer.md` | Tiled persistent pixel storage, coordinates, structural sharing, raw and persisted forms |
| `colour-modes.md` | Value types, canonical values, colour mode conversion, OKLab nearest colour |
| `palette.md` | `Palette`, entries, `palette.*` commands and queries, index maps |
| `palette-criteria.md` | Acceptance criteria of REQ-RAS-020 to REQ-RAS-024 (moved from `palette.md` section 20) |
| `palette-formats.md` | Palette file formats `.gpl`, `.pal`, `.act`, `.hex`, `.png`, `.ase-palette` |
| `compositing.md` | Layer and cel opacity, the per-pixel composite pipeline, source-over |
| `blend-modes.md` | Exact integer formulas for the 19 blend modes |
| `dithering.md` | Ordered (Bayer) dithering, error diffusion, `ConvertOptions` |
| `raster-algorithms.md` | Lines, pixel-perfect filter, rectangles, ellipses, outline |
| `fill-and-masks.md` | Flood fill, magic wand tolerance, `RasterMask`, boolean operations |
| `pixel-surface.md` | `PixelSurface`, the payload of the DATA `Surface` component (sprite binding, no texel count) |
| `scaling-rotation.md` | Nearest scaling, Scale2x, RotSprite |
| `errors.md` | Every `err:raster.*` and `err:palette.*` code with its trigger |
| `testing.md` | `TEST-RAS-NNN` requirements and their verification |
| `_interfaces.md` | Consumes, Provides and contract issues with other areas |

## 1. Purpose

RAS defines the pixel data that every raster document holds and the pure functions that transform
it: storage of 2D pixel grids in three colour modes, exact conversions between modes, palettes and
palette files, the integer compositing of layers with pixel editor-compatible blend modes, and the
raster algorithms that drawing, selection and transform tools call. RAS is the single place where
pixel arithmetic is defined. ASE (tools, cels, layers), EDIT (overrides), REN (canonical renderer)
and EXP (export) call RAS; none of them re-implement a blend formula, a conversion or a line.

## 2. Scope

In scope:

- `PixelBuffer`, `Tile`, `TileCoord`, `RasterRect`, `PixelValue` (`pixel-buffer.md`).
- `Rgba8`, `Gray8`, `PaletteIndex`, `ColorMode`, `PaletteLut`, and the conversions between modes
  (`colour-modes.md`).
- `Palette`, `PaletteEntry`, `PaletteName`, `PaletteTarget`, `PaletteIndexMap` and the `palette.*`
  namespace (`palette.md`, `palette-formats.md`).
- `BlendMode`, the composite operator, opacity handling (`compositing.md`, `blend-modes.md`).
- `DitherMode`, `ConvertOptions`, ordered and error-diffusion dithering (`dithering.md`).
- Lines, pixel-perfect filtering, rectangles, ellipses, outlines (`raster-algorithms.md`).
- Flood fill, magic wand, `RasterMask`, boolean mask operations (`fill-and-masks.md`).
- Nearest scaling, Scale2x, RotSprite (`scaling-rotation.md`).

Out of scope: the document model that holds cels and layers (ASE), tool dispatch and tool
settings (ASE), the cel-level history (PER, EDIT), GPU display (REN, UI), and file container
formats other than palette files (ASE, EXP, PER).

## 3. Responsibilities

- Define each pixel value type and its canonical form (INV-RAS-010).
- Store pixel grids sparsely in immutable tiles with structural sharing (INV-RAS-001..004).
- Define every conversion between colour modes as an exact function (REQ-RAS-011..015).
- Define the palette value, its limits, its index-preserving operations and its file formats.
- Define the integer composite of one layer onto a backdrop, including layer and cel opacity.
- Define each raster algorithm used by tools so that two implementations produce identical pixels.
- Define every error code RAS returns (`errors.md`).

## 4. Explicit non-responsibilities

- RAS does not decide which tool runs, what the user's brush is, or where a stroke starts (ASE).
- RAS does not store undo history; undo of a pixel change is a PER revision (`pixel-buffer.md` §10).
- RAS does not apply colour profiles; every value is a sRGB-encoded number (`colour-modes.md` §16).
- RAS does not render to a screen or GPU texture; REN consumes RAS output.
- RAS does not define the pixel editor file container (`.pixel-editor` chunks other than palette data).
- RAS does not provide a scripting surface: the script API is a binding over the commands (ADR-1237).

## 5. Dependencies

Consumed from other areas (full list in `_interfaces.md`):

- DATA: `Id`, `ContentHash`, canonical encoding and schema version rules (ADR-0006).
- ARCH: `Command`, `CommandError`, `Transaction` semantics, `SessionState` (contracts.md §4, §16).
- ASE: `Sprite`, `Cel`, `Layer`, `LayerKind` and `Brush`, where raster algorithms are called.
- PER: revisions and content hashes, which provide undo for pixel changes.
- VER: the fixture set that captures pixel editor 1.3.18 outputs for the parity checks.
- MCP and AUTO: command surfaces are generated from the registry (ADR-0010).

Provided to other areas: the types and functions listed in `_interfaces.md` under "Provides".

## 6. Data structures

The data structures are defined in the files named in §1. The principal ones:

| Type | File | Summary |
|---|---|---|
| `type:PixelBuffer` | `pixel-buffer.md` | Sparse map of `TileCoord` to `Arc<Tile>` with one colour mode |
| `type:Tile` | `pixel-buffer.md` | 64 by 64 immutable payload of one mode |
| `type:TileCoord` | `pixel-buffer.md` | Signed tile address |
| `type:RasterRect` | `pixel-buffer.md` | Half-open pixel rectangle |
| `type:Rgba8`, `type:Gray8`, `type:PaletteIndex` | `colour-modes.md` | Pixel value components |
| `type:ColorMode` | `colour-modes.md` | `Rgba`, `Grayscale`, `Indexed { transparent }` |
| `type:PaletteLut` | `colour-modes.md` | Derived OKLab coordinates of a palette |
| `type:Palette`, `type:PaletteEntry`, `type:PaletteName` | `palette.md` | Palette value |
| `type:PaletteTarget`, `type:PaletteIndexMap` | `palette.md` | Command target and index remap |
| `type:PaletteFormat` | `palette-formats.md` | Supported file formats |
| `type:BlendMode` | `blend-modes.md` | The 19 blend modes |
| `type:RasterMask`, `type:MaskTile` | `fill-and-masks.md` | Sparse one-bit-per-pixel selection |
| `type:ConvertOptions`, `type:DitherMode` | `dithering.md` | Conversion options |

## 7. Public interfaces

Pure functions are listed in each file's "Public interface" table. Commands and queries are defined
in `palette.md` (namespace `palette`). Every command lists its errors, undo behaviour and surfaces.

## 8. Functional transformations

Every RAS operation maps explicit inputs to a new value or a typed error. Buffers, palettes and
masks are never mutated. Each file's "Functional transformations" content states the operation's
input, output, failure behaviour and whether the input is shared with the output.

## 9. Algorithms

| Algorithm | File and section |
|---|---|
| Tile coordinate mapping (floor division) | `pixel-buffer.md` §8.1 |
| Point write with copy-on-write tile | `pixel-buffer.md` §8.2 |
| Exact rounded multiply `MUL` | `compositing.md` §8.1 |
| Premultiplied source-over with unpremultiply | `compositing.md` §8.3 |
| Integer blend formulas (separable and non-separable) | `blend-modes.md` §8 |
| Fixed-point OKLab coordinates and nearest colour (ADR-0361) | `colour-modes.md` §8.4, §8.5 |
| Bayer ordered dithering | `dithering.md` §8.1 |
| Floyd-Steinberg and Atkinson error diffusion | `dithering.md` §8.2 |
| Integer Bresenham line | `raster-algorithms.md` §8.1 |
| Pixel-perfect corner removal | `raster-algorithms.md` §8.2 |
| Ellipse by exact inside test | `raster-algorithms.md` §8.4 |
| Scanline flood fill with tolerance | `fill-and-masks.md` §8.1 |
| Scale2x (three applications) | `scaling-rotation.md` §8.2 |
| RotSprite (Scale2x x3, nearest rotation, block vote) | `scaling-rotation.md` §8.3 |

## 10. State transitions

RAS has no state of its own. The only stateful object in the palette area is the palette value
inside a sprite or library, which changes only through `palette.*` commands (`palette.md` §6).
`PixelBuffer` values change by producing new values (`pixel-buffer.md` §10).

## 11. Mathematical semantics

- A pixel buffer is a total function from pixel coordinates to values of its mode; absent tiles
  return the empty value (`pixel-buffer.md` §11).
- Compositing is defined on 8-bit encoded values with the integer `MUL` (`compositing.md` §8.1).
- Blend functions are the W3C Compositing and Blending Level 1 functions, rewritten as exact integer
  operations on 0..255 (`blend-modes.md` §3). The reference real-valued functions are the definition
  the integer forms approximate to within a stated bound (`blend-modes.md` §5).
- Nearest colour is the argmin of squared OKLab distance with lowest-index ties (`colour-modes.md` §8.5).

## 12. Invariants

The invariants are defined in the owning file: `INV-RAS-001` to `INV-RAS-004` in
`pixel-buffer.md`, `INV-RAS-010` and `INV-RAS-011` in `colour-modes.md`, `INV-RAS-020` and
`INV-RAS-021` in `palette.md`, `INV-RAS-022` in `palette-formats.md`, `INV-RAS-030` in `compositing.md`,
`INV-RAS-031` in `blend-modes.md`, `INV-RAS-040` in `dithering.md`, `INV-RAS-050` in `raster-algorithms.md`,
`INV-RAS-060`, `INV-RAS-061`, `INV-RAS-062` and `INV-RAS-063` in `fill-and-masks.md`, `INV-RAS-070` in `scaling-rotation.md`,
`INV-RAS-080` in `errors.md`, and `INV-RAS-090` in `pixel-surface.md`.

## 13. Error behaviour

Every failure is a typed value. No RAS function panics on any input. The codes and triggers are in
`errors.md`. A failed command leaves its input unchanged (contracts.md §4).

## 14. Edge cases

Each file lists its own edge cases. The cross-cutting ones are: coordinates at the range limits,
zero-size rectangles, the transparent index 255 in a three-entry palette, alpha exactly 127, 128
and 255, and empty masks. Each has a test in `testing.md`.

## 15. Resource constraints

| Resource | Limit | Source |
|---|---|---|
| Tile side | 64 pixels | `pixel-buffer.md` §6 |
| Tiles per buffer | 65 536 | `pixel-buffer.md` §15 |
| Pixel coordinate range | `[-2^30, 2^30 - 1]` | `pixel-buffer.md` §6 |
| Raw import dimension | 1..=65 535 per axis | `pixel-buffer.md` §8.5 |
| Palette entries | 1..=256 | `palette.md` §4 |
| Palette entry name | 1..=64 bytes UTF-8 | `palette.md` §4 |
| Raster area for masks and fills | 2^28 pixels | `fill-and-masks.md` §15 |
| Fill stack | 2^28 bytes, 12 bytes per span | `fill-and-masks.md` §15 |
| Raw output bytes (`to_raw`) | 2^28 bytes | `pixel-buffer.md` §6, §15 |
| Dithering width | 65 535 pixels | `dithering.md` §15 |
| RotSprite source side | 1..=256 pixels | `scaling-rotation.md` §15 |
| Ellipse and rectangle axis | 1..=65 535 pixels | `raster-algorithms.md` §15 |
| Rectangle and ellipse box area | 2^24 pixels | `raster-algorithms.md` §8.6 |
| Line length | 2^20 pixels | `raster-algorithms.md` §8.1 |
| Pixel-perfect path length | 2^20 entries | `raster-algorithms.md` §8.2 |

## 16. Platform considerations

All results are bit-identical on native x86-64, native aarch64 and wasm32 (contracts.md §10). Integer
arithmetic is exact by construction. No floating point is on the canonical render path (ADR-0016): OKLab
coordinates are fixed-point integers from generated tables (`colour-modes.md` §8.4, ADR-0361), and ordered dithering is
integer (`dithering.md` §8.2). RAS has two f64 uses, both outside the canonical render path: the hue angle of the palette
sort (`palette.md` §8.5) and the angle, trigonometry and source point of RotSprite (`scaling-rotation.md` §8.3, called inline by the
transform command). ADR-0362 records both. RAS does not depend on pointer width; byte layouts are defined per
mode (`pixel-buffer.md` §7).

## 17. Security considerations

Pixel data, palette bytes and palette text arrive from files and commands and are untrusted. Every
size, count and coordinate is checked before allocation, and every deserialiser enforces the limits
of §15 before reading payloads (`pixel-buffer.md` §17, `palette-formats.md` §17).

## 18. Interaction behaviour

RAS defines no user interface. Surfaces of RAS commands are listed in `palette.md` §6. Interaction
with tools (stroke, fill click, wand drag) is owned by ASE.

## 19. Testing requirements

`testing.md` lists `TEST-RAS-NNN` items, each with `Verifies` and `Method`. Under ADR-0015 the core's tests are agreement
checks between the emitted code and Noema's reference machine, plus these acceptance criteria; RAS adds no hand-written
test harness for the core. The gate for RAS is the
cheap check `python tools/specval.py --check --area RAS`, plus the test suite named in `testing.md`
when the implementation exists.

## 20. Acceptance criteria

Each requirement carries its acceptance criteria in the file that defines it. The requirement list
and the requirement-to-test map are generated into `traceability/requirements-index.md`.

| Requirement group | Requirements | File |
|---|---|---|
| Pixel storage | REQ-RAS-001..006 | `pixel-buffer.md` |
| Colour modes | REQ-RAS-010..015 | `colour-modes.md` |
| Palette values and commands | REQ-RAS-020..024 | `palette.md` |
| Palette files | REQ-RAS-025..026 | `palette-formats.md` |
| Compositing | REQ-RAS-030..032 | `compositing.md` |
| Blend modes | REQ-RAS-033..035 | `blend-modes.md` |
| Dithering | REQ-RAS-040..042 | `dithering.md` |
| Lines, shapes, outline | REQ-RAS-050..054 | `raster-algorithms.md` |
| Fill, wand, masks | REQ-RAS-055..057 | `fill-and-masks.md` |
| Scaling and rotation | REQ-RAS-060..062 | `scaling-rotation.md` |
| Errors | REQ-RAS-080 | `errors.md` |
| Pixel surface payload | REQ-RAS-090..091 | `pixel-surface.md` |

Criteria added by the round 1 fix are listed in the files above (for example `AC-RAS-003.3`, `AC-RAS-006.3`, `AC-RAS-006.4`,
`AC-RAS-015.3`, `AC-RAS-015.4`, `AC-RAS-021.4`..`AC-RAS-021.6`, `AC-RAS-025.3`, `AC-RAS-031.3`..`AC-RAS-031.5`, `AC-RAS-032.3`,
`AC-RAS-032.4`, `AC-RAS-034.3`, `AC-RAS-035.3`, `AC-RAS-050.3`, `AC-RAS-051.4`, `AC-RAS-052.2`, `AC-RAS-054.3`,
`AC-RAS-055.4`, `AC-RAS-055.5`, `AC-RAS-057.3`, `AC-RAS-060.3`, `AC-RAS-062.4`, `AC-RAS-062.5`).

## Exactness classes

Every RAS acceptance criterion is `exact` except the following `approximate` criteria, each with its tolerance stated
in its Criterion:

| Criterion | Tolerance | Why it is approximate |
|---|---|---|
| `compositing.md` AC-RAS-031.5 | colour 1.0 unit, alpha 0.5 unit | compares with the real-valued W3C formula in f64 |
| `blend-modes.md` AC-RAS-033.2 | 1 unit (bound derived in `blend-modes.md` §5) | compares with the real-valued W3C functions |
| `blend-modes.md` AC-RAS-034.1 | 3 units, unclipped results only (bound derived in `blend-modes.md` §5) | compares with the real-valued W3C functions |

RAS has no `subjective` requirements. The exact criteria of `compositing.md` AC-RAS-031.2 and AC-RAS-031.4 state the
integer bound `|C - N/D| <= 1/2` exactly, so the colour rounding is checked without tolerance.

## Cost model and job boundary

RAS functions are pure and bounded synchronous calls (ADR-0360). Each file states the cost of its functions in its §9 and
the limit that bounds it in its §15. No RAS function is a `JobKind`. Callers run them inside jobs: the canonical render
(REN) calls `flatten`, `composite_buffer`, `convert_buffer` and the dither functions, and checks cancellation between
layers; the transform command (ASE) calls `rotate_rotsprite` inline in its transition, a bounded synchronous call with no job step.
A sprite-target palette command remaps every cel buffer and Indexed payload inline, bounded by `PALETTE_REMAP_BUFFERS_MAX` and
`PALETTE_REMAP_TILES_MAX` (`palette.md` §8.4, §15; ADR-0364). Every allocation is checked against its limit
before it is made (`pixel-buffer.md` §8.3, §8.5; `raster-algorithms.md` §8.6; `fill-and-masks.md` §8.2 step 0, §8.5, §8.6).

## Parity status

The parity state of every format and mode is recorded in `palette-formats.md` §7 and `blend-modes.md` §1. Items not yet
verified by fixtures are `specified, unverified`: the Addition, Subtract and Divide formulas, the opacity order (cel then
layer), the group compositing order, the palette file formats other than the verified pixel editor palette chunk, and the
RotSprite constants.

## References

- W3C, Compositing and Blending Level 1, https://www.w3.org/TR/compositing-1/ (blend functions, source-over).
- Björn Ottosson, OKLab, https://bottosson.github.io/posts/oklab/.
- IEC 61966-2-1:1999, sRGB.
- Scale2x, Andrea Mazzoleni, https://www.scale2x.it/algorithm (rules quoted in `scaling-rotation.md`).
- Bayer, B. (1973), dithering matrices (cited in `dithering.md`).
- Floyd, R. W. and Steinberg, L. (1976), error diffusion; Atkinson, B., Macintosh dithering weights.
- Zingl, A. (2012), A Rasterizing Algorithm for Drawing Curves, https://zingl.github.io/bresenham.html.
- pixel editor documentation, https://www.pixel-editor.org/docs/ (layers and color mode pages, read 2026-12-07).
- pixel editor file specification, https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md (palette chunk).
- Decisions: ADR-0008, ADR-0009, ADR-0010, ADR-0350..0359 in `spec/decisions/`.
