# Dither tiles, patterned dither brushes and dither fills

Owner: RAS. Identifiers: REQ-RAS-100 to REQ-RAS-103, TEST-RAS-100 to TEST-RAS-103, INV-RAS-100 and INV-RAS-101. Decision: ADR-1360. Command namespace `dither` (request to ARCH for `contracts.md` §9.1). This is the owner brief section 8 items "real-time patterned dithering brushes", "configurable dithering patterns" and "custom dithering pattern creation". It does not touch the colour-mode conversion dithers of `dithering.md` (Bayer and error diffusion applied when converting) nor the shading-band dither of ART (`type:DitherPattern`, `BandDither`); it reuses the Bayer matrices of `dithering.md` §8.1 as built-in tiles, and the new function `dither_on` is the one place that decides whether a pixel is on for a tile and a level. The effect stack (`editor/non-destructive/fx-model.md` §4.2), the vector edge mode (`fx-vector.md`) and the brush stage below all call it.

Reference behaviour (own terms): Pro Motion NG and Pixaki dither brushes and fills; PixiEditor patterned fills.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.dither_tile_side_max` | `16` | pixels per axis | `REQ-RAS-100` |
| `limit.dither_tiles_per_project_max` | `256` | library tiles | `REQ-RAS-100` |
| `limit.dither_tile_name_max` | `64` | bytes | `REQ-RAS-100` |
| `limit.dither_fill_area_max` | `16777216` | pixels of one fill region | `REQ-RAS-103` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-RAS-100 | Dither tiles: built-in and custom, the rank rule and `dither_on` |
| Requirement | REQ-RAS-101 | The dither brush stage of a stroke |
| Requirement | REQ-RAS-102 | Creating and editing custom tiles |
| Requirement | REQ-RAS-103 | Dither fills and level ramps |
| Invariant | INV-RAS-100 | `dither_on` is monotone in the level |
| Invariant | INV-RAS-101 | A dither brush adds no colour |
| Command | `cmd:dither.tile_create`, `cmd:dither.tile_update`, `cmd:dither.tile_delete`, `cmd:dither.tile_from_image`, `cmd:dither.fill_region` | §4 |
| Query | `qry:dither.tile_list`, `qry:dither.tile_get`, `qry:dither.level_strip` | §5 |

## 2. Data structures

### type:DitherTile

- **Owner:** RAS

```rust
pub struct DitherTile {
    pub id: DitherTileId,
    pub name: DitherTileName,        // 1..=limit.dither_tile_name_max bytes, no control characters, unique in the library
    pub width: u8,                   // 1..=limit.dither_tile_side_max
    pub height: u8,                  // 1..=limit.dither_tile_side_max
    pub ranks: Vec<u16>,             // row-major, length width * height; a permutation of 0..n where n = width * height
}
pub struct DitherTileId(pub u32);    // per-project counter in Project.dither_tiles; never reused
pub struct DitherTileName(pub SmolStr);
```

The stored form is `Project.dither_tiles: OrdMap<DitherTileId, DitherTile>` (request to DATA, row 9).

### type:DitherTileRef

- **Owner:** RAS

```rust
pub enum DitherTileRef {
    Builtin(BuiltinTile),
    Library(DitherTileId),
}
pub enum BuiltinTile { Bayer2, Bayer4, Bayer8, Checker, HLines, VLines, Diagonal, Dots, Hash { seed: u32 } }
```

The built-in tiles and their ranks (row-major, `n = width * height`):

| Tile | Size | Ranks |
|---|---|---|
| `Bayer2`, `Bayer4`, `Bayer8` | 2, 4, 8 | `dithering.md` §8.1 `bayer_matrix_entry` |
| `Checker` | 2 by 2 | `[0, 3, 2, 1]` (cells (0, 0) and (1, 1) hold ranks 0 and 1, so level 128 gives a checkerboard) |
| `HLines` | 1 by 4 as `width 1, height 4` | `[0, 2, 1, 3]` (every second row first) |
| `VLines` | 4 by 1 | `[0, 2, 1, 3]` |
| `Diagonal` | 4 by 4 | `rank(x, y) = 4 * ((x + y) mod 4) + ((x - y) mod 4)` rearranged to a permutation by sorting the 16 pairs by `((x + y) mod 4, (x - y) mod 4)` and numbering them 0..16 in that order, ties impossible |
| `Dots` | 4 by 4 | the clustered-dot matrix `[[12, 5, 6, 13], [4, 0, 1, 7], [11, 3, 2, 8], [15, 10, 9, 14]]` |
| `Hash { seed }` | 16 by 16 | the permutation of 0..256 produced by the Fisher-Yates shuffle of `0..256` driven by the seeded stream `seed.derive(seed, "dither_hash")` of `architecture/seeds.md`, indices from the end down to 1 |

### type:LevelRamp

- **Owner:** RAS

```rust
pub enum LevelRamp {
    Constant(u8),
    Linear { from: (i32, i32), to: (i32, i32), level_from: u8, level_to: u8 },   // from != to
    Radial { centre: (i32, i32), radius: u32, level_centre: u8, level_edge: u8 }, // radius >= 1
}
pub enum DitherAnchor { Canvas, Stroke }
```

## 3. Rules

1. **The rank rule.** For a tile `T` of `n` ranks, pixel coordinates `(x, y)` (canvas coordinates, any `i32`) and a level `L` in `0..=255`, `dither_on(T, x, y, L)` is true when `L == 255`, or when `rank * 256 < L * n` with `rank = T.ranks[(y mod height) * width + (x mod width)]` and `mod` the non-negative remainder. So level 0 turns no pixel on, level 255 all of them, and a level `L` turns on exactly `ceil(L * n / 256)` of the `n` cells in every tile period (INV-RAS-100: the set of on cells grows with `L`).
2. **Anchor.** `DitherAnchor::Canvas` uses the canvas coordinates of the pixel, so strokes made at different times line up on one pattern; `DitherAnchor::Stroke` subtracts the canvas coordinate of the first stamped pixel of the stroke (so the tile's cell (0, 0) lies there); default `Canvas`.
3. **The brush stage.** A dither brush has these settings, held in `ToolSettings.dither` (request to ASE, row 10) and copied into the stroke payload like the other settings (ADR-0450):

```rust
pub struct DitherBrush {
    pub tile: DitherTileRef,
    pub anchor: DitherAnchor,                // Canvas | Stroke
    pub level: DitherLevelSource,
    pub off: DitherOff,                      // what the pixels that are off receive
}
pub enum DitherLevelSource { Fixed(u8), Pressure { min: u8, max: u8 } }   // Pressure: the level is min + round_half_even((max - min) * p / 1.0) of the curved pressure p (editor/non-destructive/pt-input.md); min <= max
pub enum DitherOff { Skip, Secondary }   // Skip: no write; Secondary: write the secondary colour of the session
```

   In the stroke model (`editor/pixel-editor/tools/stroke-model.md` §4) the stage runs after the stamp has produced its pixel set (step 6) and before the ink is applied (step 7): each pixel of the stamp is kept for the primary colour when `dither_on(tile, x, y, level)`, and with `DitherOff::Secondary` the pixels that are off are kept for the secondary colour (the same stamp, the other colour). With `Skip` they are removed from the stamp. Because the stage only filters the stamp's pixels and chooses between two existing colours, it adds no colour (INV-RAS-101) and every ink, symmetry, brush shape and clipping rule of ASE applies to the result unchanged. Overlapping stamps of one stroke take the same decision for the same pixel (the decision depends on the pixel, tile and level only), so a dither stroke does not accumulate (it is idempotent over a stroke at fixed level; with `Pressure` the last stamp's level decides, as the last stamp's colour does).
4. **Real time.** The decision is per pixel and needs no neighbour, so `qry:draw.preview` shows the dither during the stroke exactly as it will be committed (the preview is a pure function of the payload, ADR-0450).
5. **Tiles.** A tile's ranks are a permutation of `0..n`; a `DitherTile` that is not is refused (`err:dither.invalid_ranks`). Names are unique (`err:dither.name_taken`). A tile that a stack effect, a vector shape or a brush references cannot be deleted without `replace_with` (`err:dither.tile_in_use`, details the count of references); built-in tiles cannot be changed or deleted.
6. **From an image.** `cmd:dither.tile_from_image` reads a rectangle of at most 16 by 16 pixels of a cel; each pixel's grey value is its Rec. 709 luma with integer weights rounded half even (Rgba and Grayscale) or the luma of its palette colour (Indexed); the ranks are the positions of the pixels in the order of ascending luma, ties broken by the raster order (row-major). So "paint a pattern with darker meaning earlier" produces an ordered tile, and a flat image gives the raster order.
7. **Fill.** `cmd:dither.fill_region` fills a region mask with two colours: a pixel of the region takes `colour_a` when `dither_on(tile, x, y, L(x, y))` and `colour_b` otherwise, where `L` is the level ramp: `Constant(L)`, `Linear { from: (x0, y0), to: (x1, y1), level_from, level_to }` (`L = clamp(round_half_even(level_from + (level_to - level_from) * t), 0, 255)` with `t = dot((x - x0, y - y0), (x1 - x0, y1 - y0)) / len2` computed in integers as a rational and clamped to 0..1) or `Radial { centre, radius, level_centre, level_edge }` with `t = isqrt` of the squared distance over the radius. The result contains only `colour_a` and `colour_b` (and the transparent pixels outside the region are unchanged).

## 4. Commands

### cmd:dither.tile_create — Create a custom tile

- **Satisfies:** REQ-RAS-102
- **Payload:** `DitherTileCreate { project: Id<Project>, name: DitherTileName, width: u8, height: u8, ranks: Vec<u16> }`
- **Result:** `DitherTileReceipt { tile: DitherTileId }`.
- **Errors:** err:project.not_found, err:dither.invalid_size, err:dither.invalid_ranks, err:dither.invalid_name, err:dither.name_taken, err:dither.tile_limit
- **Undo:** One entry; undo removes the tile (the id counter is not lowered, H7 of `persistence/history-undo.md`).
- **Surfaces:** `ui:panel.dither_tiles` "New tile"; MCP `dither_tile_create`; CLI `eidovra dither tile-create`.

### cmd:dither.tile_update — Change a custom tile

- **Satisfies:** REQ-RAS-102
- **Payload:** `DitherTileUpdate { project: Id<Project>, tile: DitherTileId, name: Option<DitherTileName>, width: Option<u8>, height: Option<u8>, ranks: Option<Vec<u16>> }`; changing the size requires `ranks`.
- **Result:** `DitherTileReceipt`.
- **Errors:** err:project.not_found, err:dither.tile_not_found, err:dither.invalid_size, err:dither.invalid_ranks, err:dither.invalid_name, err:dither.name_taken
- **Undo:** One entry (a drag on the tile editor coalesces).
- **Surfaces:** `ui:panel.dither_tiles` tile editor; MCP `dither_tile_update`; CLI `eidovra dither tile-update`.

### cmd:dither.tile_delete — Delete a custom tile

- **Satisfies:** REQ-RAS-102
- **Payload:** `DitherTileDelete { project: Id<Project>, tile: DitherTileId, replace_with: Option<DitherTileRef> }`
- **Result:** `DitherTileReceipt`.
- **Errors:** err:project.not_found, err:dither.tile_not_found, err:dither.tile_in_use, err:dither.tile_not_found_replacement
- **Undo:** One entry; the references that were rewritten are rewritten back.
- **Surfaces:** `ui:panel.dither_tiles` "Delete"; MCP `dither_tile_delete`; CLI `eidovra dither tile-delete`.

### cmd:dither.tile_from_image — Create a tile from pixels

- **Satisfies:** REQ-RAS-102
- **Payload:** `DitherTileFromImage { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, rect: RasterRect, name: DitherTileName }`
- **Result:** `DitherTileReceipt`.
- **Errors:** err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:dither.invalid_size, err:dither.invalid_name, err:dither.name_taken, err:dither.tile_limit
- **Undo:** One entry.
- **Surfaces:** `ui:panel.dither_tiles` "From selection" and `ui:menu.edit.dither_tile_from_selection`; MCP `dither_tile_from_image`; CLI `eidovra dither tile-from-image`.

### cmd:dither.fill_region — Fill a region with a dithered two-colour ramp

- **Satisfies:** REQ-RAS-103
- **Payload:** `DitherFillRegion { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, region: RasterMask, tile: DitherTileRef, anchor: DitherAnchor, ramp: LevelRamp, colour_a: PixelValue, colour_b: PixelValue }`
- **Result:** `DrawReceipt` (ASE).
- **Errors:** err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:layer.locked, err:dither.tile_not_found, err:dither.fill_too_large, err:dither.invalid_ramp, err:dither.colour_mode_mismatch
- **Undo:** One entry (the cel change, as `cmd:draw.*`).
- **Surfaces:** the Gradient tool's "Dither" pattern menu and `ui:panel.dither_tiles` "Fill selection"; MCP `dither_fill_region`; CLI `eidovra dither fill`.

## 5. Queries

### qry:dither.tile_list — List tiles

- **Satisfies:** REQ-RAS-102
- **Parameters:** `{ project: Id<Project> }`
- **Result:** `Vec<DitherTileSummary { reference: DitherTileRef, name: SmolStr, width: u8, height: u8, uses: u32 }>`: the built-in tiles first in the order of §2, then the library by name and id.
- **Errors:** err:project.not_found

### qry:dither.tile_get — Read a tile

- **Satisfies:** REQ-RAS-100
- **Parameters:** `{ project: Id<Project>, tile: DitherTileRef }`
- **Result:** `DitherTile` (built-in tiles are returned with their id 0 and generated ranks).
- **Errors:** err:project.not_found, err:dither.tile_not_found

### qry:dither.level_strip — Preview a tile across levels

- **Satisfies:** REQ-RAS-100
- **Parameters:** `{ project: Id<Project>, tile: DitherTileRef, cell: u8, steps: u8 }`; `cell` the preview cell size in pixels 1..=8, `steps` 2..=17 equally spaced levels from 0 to 255.
- **Result:** `LevelStrip { rows: Vec<Vec<bool>>, levels: Vec<u8> }`, the `dither_on` results of a `tile`-periodic block for each level; the panel draws it.
- **Errors:** err:project.not_found, err:dither.tile_not_found, err:dither.invalid_size

## 6. Requirements

### REQ-RAS-100 — Dither tiles and the rank rule
- **Statement:** Every tile is a permutation of ranks on a grid of at most 16 by 16; `dither_on` is the rank rule of §3 rule 1; the built-in tiles are the ones of §2; a custom tile is valid only as a permutation.
- **Priority:** must

#### AC-RAS-100.1 — Rank rule and monotonicity
- **Criterion:** For 1,000 random tiles (permutations of sizes 1 to 16 by 1 to 16), all `(x, y)` in a `3 w` by `3 h` window and all levels 0 to 255, `dither_on` equals the reference of §3 rule 1; level 0 turns on 0 cells, level 255 all of them, and exactly `ceil(L * n / 256)` of the `n` cells of a period are on for `L` in 1..=254; the on set at level `L` is a subset of the on set at level `L + 1`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.dither_tile_case,
        holds(dither.on_set(C) == dither.reference_on_set(C)) & holds(dither.period_count(C) == dither.expected_period_count(C)) & holds(dither.monotone(C))).
evidence := sampled(gen.DitherTileCase, 1000).
```

#### AC-RAS-100.2 — Built-in tiles
- **Criterion:** Each of the 9 built-in tiles (`Hash` with 20 random seeds) has ranks that are a permutation of `0..n`; `Bayer2`, `Bayer4` and `Bayer8` equal `bayer_matrix_entry`; at level 128 a `Bayer4` block of 8 by 8 pixels has exactly 32 pixels on.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, builtin_tile_instance,
        holds(dither.builtin_is_permutation(B)) & holds(dither.builtin_bayer_matches(B))) & holds(dither.bayer4_level_128_count() == 32).
evidence := [exhaustive, concrete].
```

#### AC-RAS-100.3 — Tile validation
- **Criterion:** A tile with a rank list that is not a permutation (a repeat, a missing value, a value at or above `n`), a side of 0 or above 16, a rank list of the wrong length, a name over 64 bytes or with a control character is refused with `err:dither.invalid_ranks`, `err:dither.invalid_size` or `err:dither.invalid_name`; the library does not change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.dither_invalid_tile_case,
        holds(dither.create_code(C) == dither.expected_refusal(C)) & holds(dither.library_unchanged(C))).
evidence := sampled(gen.DitherInvalidTileCase, 500).
```

### REQ-RAS-101 — The dither brush stage
- **Statement:** A dither brush filters each stamp's pixels by `dither_on` at the stroke's level (`Fixed` or the curved pressure), writes the primary colour on the pixels that are on and, with `DitherOff::Secondary`, the secondary colour on the others; it adds no colour; anchoring is by canvas or by stroke; the live preview equals the committed result.
- **Priority:** must

#### AC-RAS-101.1 — Stroke equals the reference
- **Criterion:** For 500 random strokes with random brushes, tiles, levels, anchors and both `DitherOff` forms on Rgba and indexed sprites, the committed pixels equal an independent reference that stamps the brush and filters by `dither_on`; the set of colours written is a subset of the primary and secondary colours; and `qry:draw.preview` of the same payload equals the committed change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ras.dither_stroke_case,
        holds(dither.stroke_hash(S) == dither.reference_stroke_hash(S)) & holds(dither.colours_subset(S)) & holds(dither.preview_equals_commit(S))).
evidence := sampled(gen.DitherStrokeCase, 500).
```

#### AC-RAS-101.2 — Anchors and re-strokes
- **Criterion:** With `Canvas` anchoring, two strokes that cover the same pixels at the same level produce the same pixels at those places whatever their order and start; with `Stroke` anchoring, translating a stroke payload by `(dx, dy)` translates its result by `(dx, dy)`; repainting over the same pixels with the same brush does not change them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ras.dither_stroke_case,
        holds(dither.canvas_anchor_order_independent(S)) & holds(dither.stroke_anchor_translates(S)) & holds(dither.repaint_idempotent(S))).
evidence := sampled(gen.DitherStrokeCase, 300).
```

#### AC-RAS-101.3 — Pressure maps to level
- **Criterion:** With `Pressure { min: 32, max: 224 }` and pressures 0.0, 0.5 and 1.0 the levels are 32, 128 and 224; a `Fixed(0)` brush with `Skip` writes no pixel and with `Secondary` writes the secondary colour on every stamped pixel; `Fixed(255)` writes the primary colour on every stamped pixel.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(dither.level_for_pressure(32, 224, 0.0) == 32) & holds(dither.level_for_pressure(32, 224, 0.5) == 128) & holds(dither.level_for_pressure(32, 224, 1.0) == 224)
        & holds(dither.fixed_zero_skip_writes() == 0) & holds(dither.fixed_zero_secondary_all_secondary()) & holds(dither.fixed_full_all_primary()).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

### REQ-RAS-102 — Creating and editing custom tiles
- **Statement:** Tiles are created from explicit ranks or from pixels (§3 rule 6), updated, renamed and deleted with the reference rule of §3 rule 5; every tile command is one history entry.
- **Priority:** must

#### AC-RAS-102.1 — From image
- **Criterion:** For 300 random images up to 16 by 16 in each colour mode, `cmd:dither.tile_from_image` gives ranks that sort the pixels by luma ascending with raster-order ties; a flat image gives `0..n` in raster order; the result is a valid permutation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, ras.dither_image_case,
        holds(dither.tile_from_image_ranks(I) == dither.reference_ranks(I)) & holds(dither.is_permutation(dither.tile_from_image_ranks(I)))).
evidence := sampled(gen.DitherImageCase, 300).
```

#### AC-RAS-102.2 — Delete with replacement and undo
- **Criterion:** Deleting a tile that 1 to 10 brush settings, effects and vector shapes reference without `replace_with` is `err:dither.tile_in_use` with `count` equal to the number of references; with `replace_with` every reference holds the replacement and one undo restores every reference and the tile; a built-in tile cannot be updated or deleted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.dither_delete_case,
        holds(dither.delete_without_replacement_code(C) == Err("dither.tile_in_use")) & holds(dither.in_use_count(C) == dither.reference_count(C))
        & holds(dither.delete_with_replacement_rewrites(C)) & holds(dither.undo_restores(C))).
evidence := sampled(gen.DitherDeleteCase, 200).
```

### REQ-RAS-103 — Dither fills and level ramps
- **Statement:** `cmd:dither.fill_region` follows §3 rule 7: the region receives only the two colours, the level follows the ramp, constant, linear and radial ramps are integer functions, and regions over `limit.dither_fill_area_max` pixels are refused.
- **Priority:** must

#### AC-RAS-103.1 — Fill equals the reference
- **Criterion:** For 500 random regions, tiles, ramps and colours in each colour mode, every pixel of the region equals `colour_a` or `colour_b` exactly as the reference says, pixels outside the region are unchanged, a linear ramp's on-count is non-decreasing along its axis when `level_from <= level_to`, and a region of `limit.dither_fill_area_max` plus 1 pixels is `err:dither.fill_too_large` with no change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, ras.dither_fill_case,
        holds(dither.fill_hash(F) == dither.reference_fill_hash(F)) & holds(dither.outside_unchanged(F)) & holds(dither.linear_ramp_monotone(F))).
evidence := sampled(gen.DitherFillCase, 500).
```

### INV-RAS-100 — `dither_on` is monotone in the level
- **Statement:** For every tile and pixel, `dither_on(T, x, y, L)` implies `dither_on(T, x, y, L')` for `L'` at least `L`.
- **Verification:** exhaustive

### INV-RAS-101 — A dither brush adds no colour
- **Statement:** The colours that a dither stroke or fill writes are among the primary and secondary colours of the call.
- **Verification:** property

## Tests

### TEST-RAS-100 — Tiles and the rank rule
- **Verifies:** AC-RAS-100.1, AC-RAS-100.2, AC-RAS-100.3, INV-RAS-100
- **Method:** property and exhaustive tests against an independent reference.

### TEST-RAS-101 — Dither brush
- **Verifies:** AC-RAS-101.1, AC-RAS-101.2, AC-RAS-101.3, INV-RAS-101
- **Method:** property tests of strokes against a reference stamper; unit tests of the pressure mapping.

### TEST-RAS-102 — Custom tiles
- **Verifies:** AC-RAS-102.1, AC-RAS-102.2
- **Method:** property tests.

### TEST-RAS-103 — Dither fills
- **Verifies:** AC-RAS-103.1
- **Method:** property test.

## Terms

- **Dither tile** (`term:dither-tile`): A grid of distinct ranks that decides, for a level, which pixels of a repeating pattern are on.
- **Dither brush** (`term:dither-brush`): A brush setting that filters each stamp's pixels through a dither tile at a level.

## Generated cases of the criteria

### type:RasDitherTileCase

- **Owner:** RAS

```rust
pub struct RasDitherTileCase { pub tile: DitherTile, pub window_x: i32, pub window_y: i32 }
```

### type:RasDitherInvalidTileCase

- **Owner:** RAS

```rust
pub struct RasDitherInvalidTileCase { pub name: String, pub width: u8, pub height: u8, pub ranks: Vec<u16> }
```

### type:RasDitherStrokeCase

- **Owner:** RAS

```rust
pub struct RasDitherStrokeCase { pub sprite: Id<Sprite>, pub stroke: StrokeInput, pub brush: DitherBrush }
```

### type:RasDitherImageCase

- **Owner:** RAS

```rust
pub struct RasDitherImageCase { pub image: PixelBuffer, pub palette: Option<Palette>, pub rect: RasterRect }
```

### type:RasDitherDeleteCase

- **Owner:** RAS

```rust
pub struct RasDitherDeleteCase { pub project: Id<Project>, pub tile: DitherTileId, pub references: u32, pub replacement: Option<DitherTileRef> }
```

### type:RasDitherFillCase

- **Owner:** RAS

```rust
pub struct RasDitherFillCase { pub sprite: Id<Sprite>, pub region: RasterMask, pub tile: DitherTileRef, pub ramp: LevelRamp, pub colour_a: PixelValue, pub colour_b: PixelValue }
```
