# Errors of the raster core

Owner: RAS. Every error code RAS returns, with the condition that raises it. Codes are `err:` identifiers in the
`raster` and `palette` namespaces, which RAS owns (contracts.md §16). Each command in `palette.md` and each function in
the other files of this directory lists the codes it can return.

## 6. Data structures

### type:RasError

- **Owner:** RAS

The typed error of every RAS function. It maps one-to-one onto the `err:` codes of §8 (contracts.md §16). It carries the
code and a `details` payload with the offending values, which serialises to JSON for MCP.

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RasError {
    CoordOutOfRange { x: i64, y: i64 },
    OutOfBounds { x: i64, y: i64 },       // a pixel outside the size of its buffer (ADR-1171, decision D6)
    ModeMismatch { expected: &'static str, found: &'static str },
    InvalidRect { x: i64, y: i64, w: i64, h: i64 },
    TileLimitExceeded { limit: usize },
    BufferLengthMismatch { expected: u64, found: u64 },
    DimensionLimit { limit: u32, found: u32 },
    RecordNotCanonical { reason: &'static str },
    PaletteRequired,
    NoOpaqueEntry,
    UseRemap,
    IndexUnmapped { index: u8 },
    AreaLimitExceeded { limit: u64 },
    FillOutOfBounds { x: i32, y: i32 },
    InvalidAngle,
    PathNotConnected { index: u32 },   // first entry i of the path with max(|dx|, |dy|) > 1 to entry i + 1
    EmptyColour,
    PaletteIndexOutOfRange { index: u16, len: u16 },
    PaletteSizeLimit { limit: u16, found: u32 },
    PaletteMinSize,
    PaletteNameInvalid,
    PaletteEntryInUse { index: u8, count: u64 },
    PaletteEntryIsTransparent { index: u8 },
    PaletteBadFormat { reason: &'static str },
    PaletteFormatUnsupported { format: u16 },
    PaletteLibraryNotFound,
    PaletteRemapTooLarge { buffers: u64, tiles: u64 },
}
```

`RasError` implements `Display` with the English message of the table in §8. The `code()` method returns the
`err:` identifier. `details` fields are the variant fields above, in the order written.

## 7. Public interface

Each code has one variant of `RasError`. The table of §8 is the complete list; no other code is returned by RAS.

## 8. Error codes

| Code | Trigger | Returned by |
|---|---|---|
| `err:raster.coord_out_of_range` | A pixel coordinate outside `[PIXEL_COORD_MIN, PIXEL_COORD_MAX]`, or a rectangle whose end leaves the range | `pixel-buffer.md` §7; `raster-algorithms.md` §7; `fill-and-masks.md` §7; `compositing.md` §7 |
| `err:raster.mode_mismatch` | A pixel value, buffer or layer whose colour mode differs from the mode it is used with | `pixel-buffer.md`; `colour-modes.md`; `compositing.md`; `raster-algorithms.md` (outline) |
| `err:raster.out_of_bounds` | A write (`set`, `with_tile`, `fill_rect`) of a non-empty pixel, or a rectangle, outside `0 .. width` by `0 .. height` of its buffer (the size is not extended by a write; ADR-1171, decision D6). `details` are the `x` and `y` of the first pixel outside | `pixel-buffer.md` §7, §8.2, §8.3 |
| `err:raster.invalid_rect` | A rectangle with width or height 0, or whose end coordinate leaves the coordinate range | `pixel-buffer.md` §6; `fill-and-masks.md`; `scaling-rotation.md` |
| `err:raster.tile_limit_exceeded` | A result would store more than `MAX_TILES_PER_BUFFER` tiles (a mask, or the candidate tiles of a mask shift or union, counted before any tile is stored) | `pixel-buffer.md` §8.2, §8.5; `palette.md`; `colour-modes.md` §8.6; `fill-and-masks.md` §8.2 step 0, §8.4, §8.5, §8.6 |
| `err:raster.buffer_length_mismatch` | Raw or persisted tile bytes whose length is not `w * h * bytes_per_pixel`, or `4096 * bytes_per_pixel` | `pixel-buffer.md` §8.5, §8.6 |
| `err:raster.dimension_limit` | A raw dimension above 65 535, a dither width above `DITHER_MAX_WIDTH`, a scale target above 65 535, a RotSprite source above 256, or a rectangle or ellipse box axis above `SHAPE_AXIS_MAX` (65 535) | `pixel-buffer.md` §7, §8.5; `dithering.md` §13; `scaling-rotation.md` §8.1, §8.3; `raster-algorithms.md` §8.6 |
| `err:raster.record_not_canonical` | A persisted buffer with unsorted or duplicate tile coordinates, or a tile with only empty pixels | `pixel-buffer.md` §8.6 |
| `err:raster.palette_required` | An Indexed conversion, composite or dither was requested without a palette | `colour-modes.md` §8.6, §8.7; `compositing.md` §7; `dithering.md` |
| `err:raster.no_opaque_entry` | Nearest-colour search over a palette with no index other than the transparent index | `colour-modes.md` §8.5 |
| `err:raster.use_remap` | An Indexed to Indexed conversion that changes the transparent index (`convert_colour` and `convert_buffer`); the pixels are rewritten with `remap_indices`, and the palette change is made by a `cmd:palette.*` command (`palette.md` §6.5) | `colour-modes.md` §8.6, §8.7 |
| `err:raster.index_unmapped` | An index remap that maps a stored index, or the transparent index, to no index | `palette.md` §6.4, §8.4 |
| `err:raster.area_limit_exceeded` | A result, fill, mask or box exceeds its area or length limit: `MAX_RASTER_AREA` (a mask, fill, union, flood clip, fill stack bound), `SHAPE_MAX_PIXELS` (rectangle or ellipse box), `LINE_MAX_PIXELS` (a line), `PATH_MAX_ENTRIES` (a path), `RAW_BYTES_MAX` (a `to_raw` output) | `raster-algorithms.md` §7, §8.6; `fill-and-masks.md` §8.2, §8.4; `scaling-rotation.md` §8.1; `pixel-buffer.md` §7 |
| `err:raster.fill_out_of_bounds` | A flood fill or magic wand seed outside its clip rectangle | `fill-and-masks.md` §8.2 |
| `err:raster.invalid_angle` | A rotation angle that is not finite | `scaling-rotation.md` §8.3 |
| `err:raster.path_not_connected` | A `pixel_perfect` input path with two consecutive entries that are neither equal nor 8-adjacent | `raster-algorithms.md` §8.2 |
| `err:raster.empty_colour` | An `outline` colour that equals the empty value of the buffer's mode after canonicalisation | `raster-algorithms.md` §8.5 |
| `err:palette.index_out_of_range` | A palette index at or beyond the palette length (other than the transparent index); in a composite, any stored index of the stack at or beyond the palette length, whatever its alpha or opacity | `colour-modes.md` §8.3; `palette.md` §7; `compositing.md` §8.6 step 0 |
| `err:palette.size_limit` | A palette of more than 256 entries, a decoded image with more than 256 distinct colours, or an input file longer than `MAX_FILE_BYTES` (1 MiB; this code is the only one for an oversized file) | `palette.md` §6; `palette-formats.md` §8.3, §8.6, §13 |
| `err:palette.min_size` | A palette of zero entries, a resize to zero, or a removal from a one-entry palette | `palette.md` §6.2, §8.3, §8.7 |
| `err:palette.name_invalid` | A name that is empty, longer than 64 bytes, contains a control character, or has leading or trailing whitespace | `palette.md` §6, §6.5; `palette-formats.md` §8 |
| `err:palette.entry_in_use` | A removal, shrink or import that would drop a non-transparent index still used by a pixel, without `remap_to`. Its `details` are `index` and `count` (the usage count of the index, `RasError::PaletteEntryInUse`), so a panel can show the refusal without a second query | `palette.md` §8.3, §8.6, §8.7 |
| `err:palette.entry_is_transparent` | A removal, shrink or import that would drop the transparent index of a sprite's cel buffers (when that index lies inside the old palette), or an add, growth or import that would bring the transparent index inside a longer palette (`palette.md` §8.4) | `palette.md` §8.3, §8.4, §8.6, §8.7 |
| `err:palette.gradient_range` | A gradient whose two indices differ by less than 2, so no entry lies between them (`editor/pixel-editor/parity-gaps/colour-ui.md` §5). | `palette.md` §6.5 (`cmd:palette.gradient`) |
| `err:palette.not_a_sprite_target` | `cmd:palette.apply_library` with a `PaletteTarget::Library` target (`colour-ui.md` §6). | `cmd:palette.apply_library` |
| `err:palette.library_not_found` | A `PaletteTarget::Library` id that is not in the project's palette library. A missing sprite target returns ASE's `err:sprite.not_found` | `palette.md` §6.5, §6.6 |
| `err:palette.remap_too_large` | A sprite-target index-moving command whose sprite has more than `PALETTE_REMAP_BUFFERS_MAX` buffers and payloads, or more than `PALETTE_REMAP_TILES_MAX` stored tiles; `details` are `buffers` and `tiles` | `palette.md` §8.4 step 1, §15 |
| `err:palette.bad_format` | Palette file syntax, a channel outside `0..=255`, a wrong length, a wrong header, a flags word with an unknown bit, or a non-zero reserved byte | `palette-formats.md` §8, §13 |
| `err:palette.format_unsupported` | A format tag that is not one of `PaletteFormat` at the command boundary | `palette.md` §6.5, §6.6 |

`palette.index_out_of_range` also covers a `remap_to` index outside the palette (`palette.md` §8.3 step 5) and a stored
non-transparent pixel index at or beyond the old palette length in `remap_indices` (`palette.md` §6.4).

The codes `raster.tile_limit_exceeded` and `raster.area_limit_exceeded` are each returned before the allocation they guard
(contracts.md §17 rule 5): their checks are listed in the file of each function (`pixel-buffer.md` §8.3, §8.5; `raster-algorithms.md` §8.6;
`fill-and-masks.md` §8.2 step 0).

## 9. Algorithms

Not applicable: this file defines codes only.

## 10. State transitions

Not applicable: errors leave the state unchanged (contracts.md §4).

## 11. Mathematical semantics

Not applicable.

## 12. Invariants

#### INV-RAS-080 — One code per failure
- **Statement:** Every failing RAS function returns exactly one `RasError` variant, and the variant's `code()` is one of the codes of §8.
- **Verification:** exhaustive

```formal
statement := all(E, ras_error_variant,
        holds(array.len(array.filter(ras.section_8_codes(), str.same(ras_error.code(E)))) == 1)).
evidence := exhaustive.
```

## 13. Error behaviour

Errors are values. A failed call returns no partial result. The caller's inputs are unchanged. A command that fails leaves the
state unchanged (contracts.md §4).

## 14. Edge cases

- A remap that fails halfway (for example, an index that is unmapped in the third of five cel buffers) fails the whole transaction;
  no buffer of the transaction is kept.
- `palette.index_out_of_range` and `raster.index_unmapped` differ: the first is a bad index argument, the second is a remap that
  cannot represent a stored pixel.

## 15. Resource constraints

Not applicable.

## 16. Platform considerations

Error codes are identical on every platform and are part of the JSON contract for MCP.

## 17. Security considerations

`details` never echoes file contents beyond the offending numbers. Names and file text are not included in error messages.

## 18. Interaction behaviour

Error messages are English (contracts.md §16). The UI maps codes to localised text outside RAS.

## 19. Testing requirements

`TEST-RAS-080` checks that every variant maps to a code in §8 and that no function returns a code outside the table (`testing.md`).

## 20. Acceptance criteria

### REQ-RAS-080 — Errors are typed and enumerated

- **Statement:** Every RAS error is a `RasError` variant with a stable `err:` code listed in §8, and no RAS function returns any other error.
- **Priority:** must

#### AC-RAS-080.1 — Code table is complete

- **Criterion:** A static scan of the RAS source finds every `RasError` construction, and each maps to a code of §8. The scan finds no construction of a code absent from §8, and every code of §8 is constructed by at least one function.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := (all(C, ras.error_construction_site,
            holds(array.any(ras.section_8_codes(), str.same(construction_code(C))))))
    & (all(K, ras.section_8_code,
            holds(array.any(ras.error_construction_sites(), ras.constructs_code(K))))).
evidence := [static("static scan of the RAS source finds every RasError construction and its code against the codes of section 8"), static("static scan of the RAS source finds a construction of every code of section 8")].
```

## Provides / depends

See `_interfaces.md`. The `RasError` type and the `err:` codes are consumed by ARCH for `CommandError` mapping (contracts.md §16).

## References

- contracts.md §16 (errors), identifiers.md §2.2 (error code form).
