# PNG and GIF import and export (PXL part D)

Owner: PXL (part D). Identifiers: REQ-PXL-620..630, AC-PXL-620..630, TEST-PXL-620..630. Decisions: ADR-0491 (GIF timing), ADR-0492 (PNG and GIF colour mapping). Shared types: `formats/types.md`.

Official basis: pixel editor exports PNG (one image per frame, numbered by file name) and GIF (animation)
through File > Export (S-EXP, https://www.pixel-editor.org/docs/exporting/). The export page states no
default for quality, interlace or colour mode and no GIF option beyond the frame and direction
controls. Everything below that the page does not state is an Eidovra decision.

## 1. Scope

- PNG import (`cmd:sprite.import`, format `Png`) and export (`qry:sprite.encode`, format `Png`).
- GIF import (`cmd:sprite.import`, format `Gif`) and export (`qry:sprite.encode`, format `Gif`).
- Multi-frame output: PNG sequence and GIF animation (`ExportOptions`, `formats/types.md` §2).
- APNG is not an pixel editor feature (verified 2026-12-12: the pixel editor's `src/app/file/` has no APNG reader or writer, the pages https://www.pixel-editor.org/docs/files/ and https://www.pixel-editor.org/docs/exporting/ and the release notes name none, and the feature requests https://github.com/pixel-editor/pixel-editor/issues/246 and /5472 are open); import decodes the default image (§2.3) as pixel editor does, and Eidovra's APNG export (`Apng`, ADR-0754) is an extra beyond pixel editor; out of scope here: compositing rules (RAS, `raster/compositing.md`);
  colour conversion (RAS).

## 2. PNG import

### 2.1 Mapping

| PNG colour type | Bit depth | Sprite mode | Mapping |
|---|---|---|---|
| 0 Gray | 1, 2, 4, 8 | Grayscale | `v8 = v * 255 / (2^d - 1)` (exact integer division) |
| 0 Gray | 16 | Grayscale | `v8 = round_half_even(v16 / 257)` (§2.1 rounding rule) |
| 2 RGB | 8 | RGBA | alpha 255, or 0 for pixels equal to the `tRNS` colour key (8-bit compare) |
| 2 RGB | 16 | RGBA | each channel by the 16-bit rule above; the colour key compares 16-bit values |
| 3 Indexed | 1, 2, 4, 8 | Indexed or RGBA | §2.2 |
| 4 Gray+alpha | 8, 16 | Grayscale | alpha by the 8-bit or 16-bit rule |
| 6 RGBA | 8, 16 | RGBA | channels by the 8-bit or 16-bit rule |

16-bit rounding: `q = v16 / 257`, `r = v16 mod 257`. If `2r > 257`, the result is `q + 1`; if `2r == 257`,
it is the even one of `q` and `q + 1`; otherwise `q`. This is `contracts.md` §10 rule 7 applied exactly.

Interlacing (Adam7) is accepted; the decoder assembles the full image before mapping.

### 2.2 Indexed palettes and the transparent index

Import of colour type 3 chooses the output mode from the `tRNS` chunk. The model has one transparent
index per Indexed buffer (`raster/colour-modes.md` §3: every pixel whose index equals the transparent
index is transparent). A PNG image may have none, so the rule below never makes a pixel transparent
unless PNG makes it transparent.

1. **No `tRNS`, or every value is 255.** The sprite is Indexed. The transparent index `t` is the
   lowest index value (0 to 255) that no pixel of the image uses. No pixel is transparent, so pixels
   are identical. If every value 0 to 255 is used by some pixel, no such index exists and the image is
   expanded to RGBA (each pixel `PLTE[i]` with alpha 255), with warning `PaletteExpandedNoFreeIndex`.
2. **Exactly one `tRNS` value is 0 and every other value is 255.** The sprite is Indexed with
   `t` equal to that entry's index. The pixels with that index are transparent, as PNG defines.
3. **Any `tRNS` value in 1..=254, or two or more values of 0.** The image is expanded to RGBA by
   looking up each index in `PLTE` and taking alpha from `tRNS` (missing entries are 255), with warning
   `PaletteAlphaExpanded`. Reason: an Indexed buffer has one transparent index and no partial alpha
   (ADR-0492), so these tables cannot be represented without changing pixels.

The palette is written to the sprite palette in `PLTE` order; `PLTE` with more than 256 entries, or a
missing `PLTE` in a colour type 3 image, is `err:sprite.format_png_invalid`. In rule 1, the palette
entries of unused indices are kept as stored.

### 2.3 Ancillary chunks (closed classification)

Every ancillary chunk the PNG specification defines, and each chunk named here, has one row. A chunk not in
the table is skipped and counted in `chunks_skipped`. The classification is the one of `untrusted-input.md`
rule P9: a chunk is skipped only when it does not change the decoded pixels or the document, or when it changes
them only as a warned, reported loss.

| Chunk | Classification | Treatment |
|---|---|---|
| `sRGB` | used | `eidovra.colour_profile` = `srgb` (`formats/types.md` §7) |
| `gAMA` (without sRGB, iCCP or cHRM) | used | the profile sRGB with gamma `round_half_even(65536 / g)`, `g = gAMA / 100000`, when that is in `1..=limit.profile_gamma_max`, else no profile and warning `PngGammaIgnored`; the file policy of `classic-gaps/colour-management.md` §7.1 then applies; pixels are never converted by the decoder |
| `iCCP` | used | an `Icc` profile of the decompressed bytes (at most `limit.icc_profile_bytes_max`; zlib failure or invalid bytes: no profile and warning `IccProfileInvalid`); the bytes are stored as the sprite key `eidovra.colour_profile.icc` (`formats/types.md` §7) |
| `cHRM` | used | with or without `gAMA` the synthesised `Icc` profile of `colour-management.md` §7.3 (stored as `iCCP` is) |
| `sBIT`, `bKGD`, `hIST`, `tIME`, `sPLT` | skipped | ignored silently; no pixel or document change |
| `pHYs` | skipped | ignored silently; the pixel ratio is not taken from `pHYs` |
| `sCAL`, `pCAL`, `oFFs`, `eXIf`, `dSIG` | skipped | ignored silently; no pixel or document change |
| `tEXt`, `zTXt`, `iTXt` | skipped | not imported; counted in `chunks_skipped` |
| `acTL`, `fcTL`, `fdAT` (APNG) | skipped, warned (reported loss) | only the default image is decoded; warning `ApngIgnored` (the pixel editor's PNG reader does the same: it has no APNG support, §1) |
| `cICP`, `mDCv`, `cLLi`, `sTER` | refused | these change the meaning of the colour or the picture, and the model has no field for them: `err:sprite.format_png_invalid` |
| `tRNS` | used | §2.2 |
| any other ancillary chunk | skipped | counted in `chunks_skipped`; the decoder reads no data from it |

The rule of `untrusted-input.md` P9 that asks for a closed list is met by this table. `IccProfileInvalid` and
`ApngIgnored` are reported, not silent, so the skipped data is visible in `ImportReport`.

### 2.4 Errors

| Code | When |
|---|---|
| `err:sprite.format_png_invalid` | signature mismatch, bad chunk CRC, missing `IHDR`, `IHDR` values outside §2.1, missing or oversized `PLTE`, zlib failure, short image data, width or height 0, or a pixel count above the canvas limit of `structure/types.md` §3.2 |

A CRC mismatch is an error. A chunk with an unknown critical bit (uppercase first letter) is an error;
an unknown ancillary chunk is skipped.

## 3. PNG export

### 3.1 Encoding is EXP's

The PNG encoder rules (colour types, bit depths, chunk set and order, `PLTE` and `tRNS` layout, filter choice,
zlib level and `IDAT` size, determinism) are those of `export/raster-maps.md` §2, owned by EXP (ruling R6.2,
ADR-0355). This part keeps no copy of them. PXL supplies the image as the `PngImage` of that file: for an
Indexed sprite, its palette, its indices and its transparent index `t`, and for RGBA or Grayscale sprites their
pixels.

### 3.2 Transparency round trip

The contract PXL places on the encoder is that the transparent index `t` of an Indexed sprite is recoverable
from the file. When `t` is below the palette size, the encoder writes `tRNS` so that index `t` is the only
transparent entry; import rule 2 (§2.2) then restores `t` exactly. When `t` is not below the palette size, no
pixel carries it, and import rule 1 gives the lowest unused index, which changes no pixel. AC-PXL-622.2 checks
this round trip.

### 3.3 Output mode

The sprite mode decides the PNG colour type: RGBA gives RGBA, Grayscale gives grey with alpha, and Indexed gives
an Indexed PNG. An Indexed sprite is not converted.

### 3.4 Frames and layers

PNG export writes one image per frame. A single-image export of a multi-frame selection uses the
sequence rule (§6.4). Each image is the composite of the selected layers (`ExportOptions.layers`) at
that frame, computed by RAS compositing in the sprite's own mode.

## 4. GIF import

### 4.1 Decoding and composition

GIF 87a and 89a are accepted. Each image descriptor produces one frame. A descriptor with a graphic
control extension (GCE) uses its disposal and transparency; a descriptor without a GCE is decoded with
disposal 0 and no transparency, with warning `GifNoGraphicControl(i)`. Its delay is 0 centiseconds, so it is stored
as 1 ms with `GifZeroDelay(i)` as well (§4.3); no frame is stored with duration 0.

```text
canvas = transparent everywhere (logical screen size)
for each frame f in order:
    saved = canvas if f.disposal == 3 else none
    for each pixel (x, y) in f.rect (image order, de-interlaced):
        idx = f.indices[...]
        if not (f.has_transparency and idx == f.transparent_index):
            canvas[x, y] = colour(f.local_or_global_table, idx)
    displayed[f] = canvas
    apply disposal of f to canvas:
        0, 1: leave canvas
        2:    clear f.rect to transparent (Eidovra decision, see the note)
        3:    canvas = saved
    f.duration_ms = max(1, delay_cs * 10)   // a zero delay is stored as 1 ms (§4.3)
```

Disposal values 4 to 7 are treated as 0 with warning `GifDisposalUnknown(i)`.

Note on disposal 2. The GIF specification restores the logical screen's background colour. Eidovra's
canvas is transparent by definition, and the background colour index of the GIF is not an Eidovra
value, so disposal 2 clears to transparent (decision; recorded for verification against the GIF
reference corpus in VER).

The displayed image is the frame, so the frame count equals the number of image descriptors, and
every frame is full logical screen size.

### 4.2 Colour output

Let U be the set of `(r, g, b)` values of visible pixels across all displayed frames, in first
appearance order (frames in order, rows top to bottom, pixels left to right).

- If `|U| <= 255`: Indexed sprite. Palette index 0 is the transparent slot `(0, 0, 0, 0)` and `t = 0`.
  Index `i + 1` holds the `i`-th colour of U. Transparent pixels map to index 0. Index 0 is used only by
  transparent pixels, so `t = 0` is exact.
- If `|U| > 255`: RGBA sprite. Each pixel is its exact `(r, g, b, 255)` or `(0, 0, 0, 0)`, with warning
  `GifColoursExpanded`.

GIF import never changes a colour value, and needs no quantisation.

### 4.3 Timing and loop

- `delay_ms = delay_cs * 10`. A delay of 0 centiseconds imports as 1 ms with warning
  `GifZeroDelay(i)`. A delay above 6,553 centiseconds (the GIF field is 16 bits, so it can exceed 65,535 ms)
  imports as 65,535 ms with warning `GifDelayClamped(i)`; no delay is refused for its value. The model holds `1..=65535` ms and a zero is never stored (ruling R6.4, ADR-0483; this
  amends the zero-delay statement of ADR-0491).
- The NETSCAPE 2.0 application extension loop count is stored as the sprite user data property
  `gif.loop` (`Int`, 0 means infinite). Without the extension the property is absent.
- Comment extensions (`0xFE`) and application extensions other than NETSCAPE 2.0 are skipped and counted. Plain-text
extensions (`0x01`) are refused, as §4.5 states, because they change the displayed pixels.

### 4.4 Extension labels (closed classification)

Every block after the header is one of the introducers below. The classification follows `untrusted-input.md`
rule P9: a block is skipped only when it does not change the displayed pixels or the document.

| Block | Classification | Treatment |
|---|---|---|
| Image descriptor, introducer `0x2C` | used | one frame (§4.1) |
| Graphic control extension, label `0xF9` | used | disposal, transparency and delay of the next descriptor (§4.1); disposal 4 to 7 gives `GifDisposalUnknown(i)` |
| Comment extension, label `0xFE` | skipped | counted in `chunks_skipped`; no data is read from it |
| Application extension `NETSCAPE2.0` | used | loop count as `gif.loop` (§4.3) |
| Application extension with any other identifier | skipped | counted in `chunks_skipped`; no pixel or document effect |
| Plain-text extension, label `0x01` | refused | `err:sprite.format_gif_invalid` (§4.5) |
| Any other extension label | skipped | counted in `chunks_skipped`; no data is read from it |
| Trailer `0x3B` | used | ends the stream; bytes after it are ignored with `TrailingBytes` |
| Any other introducer | refused | `err:sprite.format_gif_invalid` (§4.5: a block with an unknown introducer) |

### 4.5 Errors

| Code | When |
|---|---|
| `err:sprite.format_gif_invalid` | signature not `GIF87a` or `GIF89a`, a block with an unknown introducer, LZW code size outside 2..=8, data sub-block not terminated, descriptor rectangle outside the logical screen, no image descriptor, logical screen 0 by 0, or a plain-text extension (label `0x01`), which draws text into the picture and is refused rather than dropped |

A rectangle partly outside the logical screen is clipped to `rect ∩ screen`; a rectangle wholly
outside is `err:sprite.format_gif_invalid`.

## 5. GIF export

### 5.1 Requirements on the sprite

- The sprite must be Indexed. An RGBA or Grayscale sprite returns `err:sprite.export_colour_mode_unsupported`
  with the sprite's mode. The caller converts the sprite first with `cmd:image.convert_mode` (PXL,
  `color-image/convert-replace.md`). The GIF encoder never quantises (ADR-0492).
- The palette has 1..=256 entries, else `err:sprite.export_palette_size`.

### 5.2 Encoding

- Logical screen: the canvas size. Global colour table: the sprite palette, padded to the next power of
  two between 2 and 256 entries (entries beyond the palette are `(0, 0, 0)`).
- Every frame: image descriptor at (0, 0) with the full canvas size; no interlace; no local table.
- Graphic control extension per frame: disposal method 1 (do not dispose); the transparency flag set
  when the sprite has a transparent index, with that index as the transparent index value.
- Frames are full size, with no inter-frame optimisation (lossless full frames, decision).
- LZW: minimum code size `max(2, ceil(log2(colour table size)))`, standard variable-width codes, a clear
  code when the table reaches 4096 entries, sub-blocks of at most 255 bytes.
- Loop: NETSCAPE 2.0 extension with `loop_count` if set, else the `gif.loop` property, else 0.
- Trailer `0x3B`; version string `GIF89a`.

### 5.3 Frame timing

Export rounds each frame delay to whole centiseconds:

```text
cs(ms) = round_half_even(ms / 10)        // ms in 1..=65535 (formats/types.md §5); exact rational arithmetic
if cs == 0: cs = 1                       // a frame never gets zero delay (ruling R6.4)
```

Worked values: 1 gives 1 (half-even gives 0, the never-zero rule gives 1); 5 gives 1 (half-even gives 0, the
never-zero rule gives 1); 10 gives 1; 15 gives 2; 25 gives 2; 35 gives 4; 45 gives 4; 100 gives 10; 1005 gives 100;
1015 gives 102. Each frame where
`cs * 10 != ms` adds a `DurationRounding { frame, from_ms, to_cs }` to `ExportReport.duration_roundings`
(ADR-0491). Values above 65,535 ms are `err:sprite.export_duration_range`.

### 5.4 Errors

| Code | When |
|---|---|
| see `err:sprite.export_colour_mode_unsupported` | the sprite is not Indexed (GIF and PCX) |
| see `err:sprite.export_duration_range` | a delay above 65,535 ms or below 1 ms |
| `err:sprite.export_palette_size` | palette size 0 or above 256 |
| see `err:sprite.export_frame_range` | a frame selection with `from > to`, or a frame index outside the sprite |

## 6. Sequences, direction, scale, pixel ratio and names

The options are the fields of `ExportOptions` (`formats/types.md` §2): `frames`, `layers`, `direction`,
`scale`, `apply_pixel_ratio`, `filename_pattern`, `loop_count`.

### 6.1 Selection and direction

- `Range` is inclusive; `from > to` or out of bounds is `err:sprite.export_frame_range`.
- `Backward` reverses the frame order after selection.
- `PingPong` is the selected frames followed by the same frames in reverse without the first and last
  frame repeated (decision): `1 2 3 2` for three frames; one frame gives `1`; two give `1 2`.
- The delay of each frame moves with its frame.

### 6.2 Pixel ratio (REQ-PXL-630)

With `apply_pixel_ratio` false (default), pixel ratio is not used. With it true and the sprite's
`PixelRatio` `(px, py)` not equal to `(1, 1)`: let `g = gcd(px, py)`, `sx = px / g`, `sy = py / g`.
Each pixel is replicated `sx` times horizontally and `sy` times vertically (integer nearest-neighbour,
exact), before any scale factor. The result is `(w * sx, h * sy)`. The replication is part of the
image, so a sequence and a sheet use the same rule. Output dimensions are checked against §8 before
rendering.

### 6.3 Scaling (integer)

The export scale is the reduced rational `ScaleFactor = num / den` (`formats/types.md` §3). Scaling is
nearest-neighbour and uses integer arithmetic only, so it is exact on every platform and is part of the
integer pipeline of ADR-0016 (ADR-0485). Let `w` and `h` be the dimensions after §6.2.

```text
W = round_half_even(w * num / den)      // q = (w*num) div den, r = (w*num) mod den;
                                        // W = q + 1 if 2r > den, q if 2r < den, and the even of q, q+1 if 2r = den
                                        // a result of 0 becomes 1
H = round_half_even(h * num / den)      // the same rule with h
for X in 0..W, Y in 0..H:
    x = min(w - 1, ((2X + 1) * den) div (2 * num))
    y = min(h - 1, ((2Y + 1) * den) div (2 * num))
    output(X, Y) = source(x, y)
```

For `den = 1` the source index is `X div num` (integer factors copy pixels exactly). All products are computed
in 64-bit unsigned integers. The output pixel count `W * H` must be at most 268,435,456 (2^28), else
`err:sprite.export_size_limit`, and the check is made before any pixel is written. This is the total output
budget of the export (DEF-PXL-R1-629).

### 6.4 Sequence file names

A sequence is written when more than one frame is exported. The name comes from `filename_pattern`, with the
tokens of `sheets/index.md` §6. Numbering is one rule for sequences and for the `{frame}` token:

- The number is the **last run of digits before the extension** of a sequence pattern, or the `{frame}` token of
  a sheet pattern. Its first value is the number written in the pattern; each frame adds 1.
- **Width.** When the pattern states a width (the digit count of the run, or `{frameN}` with `N` digits), that
  width is used, zero-padded, and a longer number is not truncated. Otherwise the width is the digit count of the
  largest number written in the export, at least 1.
- **No digits.** A name with no digits before its extension gets `_` and a number inserted before the extension,
  starting at 0, with width `max(3, digit count of the largest number written)` (decision). `frame.png` gives
  `frame_000.png`, `frame_001.png`, and onward in the same pattern.

| Pattern | Frames 0, 1, 2 produce |
|---|---|
| `frame1.png` | `frame1.png`, `frame2.png`, `frame3.png` |
| `frame001.png` | `frame001.png`, `frame002.png`, `frame003.png` |
| `frame.png` | `frame_000.png`, `frame_001.png`, `frame_002.png` |

`sheets/index.md` §4.4 and §6 apply this same rule to `{frame}`: no digits in the token gives the digit count of
the largest number, at least 1, and `{frameN}` gives width `N`.

## 7. Requirements and acceptance criteria

### REQ-PXL-620 — PNG import mapping

- **Statement:** PNG colour types and depths map to sprite modes as §2.1 states.
- **Priority:** must

#### AC-PXL-620.1 — Pixel mapping

- **Criterion:** For 10,000 generated PNG images over all 15 valid colour type and depth pairs, the imported pixel values equal the reference expansion of §2.1 exactly. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, pxl_png_image_case,
        holds(fmt.imported_pixels(Png(), bytes(I)) == png.reference_expansion(I))).
evidence := sampled(gen.PngImageCase, 10000).
```

#### AC-PXL-620.2 — 16-bit rounding

- **Criterion:** For each of the 65,536 16-bit values, `round_half_even(v / 257)` equals the value of §2.1's procedure. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u16,
        holds(png.sample_16_to_8(V) == math.round_half_even_div(V, 257))).
evidence := exhaustive.
```

### REQ-PXL-621 — PNG palette and transparency

- **Statement:** Indexed PNG import chooses Indexed or RGBA output and the transparent index by the rules of §2.2, and no pixel changes colour or transparency.
- **Priority:** must

#### AC-PXL-621.1 — Mode, index and pixel identity

- **Criterion:** For 1,000 generated colour type 3 images with `tRNS` sets drawn from {none, all 255, one 0 with others 255, two or more 0s, one value in 1..=254}, the chosen mode and transparent index equal §2.2 for every image, and the decoded pixels equal the source under PNG's transparency meaning (an index is transparent exactly in the cases of rule 2). Zero differences. Images that use all 256 indices with no `tRNS` return RGBA with `PaletteExpandedNoFreeIndex` in 100 of 100 cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, pxl_indexed_png_trns_case,
        holds(fmt.imported_mode(Png(), bytes(I)) == png.mode_rule(trns_set(I)))
        & holds(fmt.imported_transparent_index(Png(), bytes(I)) == png.transparent_index_rule(trns_set(I)))
        & holds(fmt.imported_pixels(Png(), bytes(I)) == png.source_pixels_with_transparency(I)))
    & all(I, pxl.png_all_256_indices_case,
        holds(fmt.imported_mode(Png(), bytes(I)) == Rgba())
        & holds(array.any(warnings(fmt.import_report(Png(), bytes(I))), W => W == PaletteExpandedNoFreeIndex()))).
evidence := [sampled(gen.IndexedPngTrnsCase, 1000), sampled(gen.Png256IndicesCase, 100)].
```

#### AC-PXL-621.2 — Opaque image keeps every pixel

- **Criterion:** For 1,000 generated opaque indexed images (no `tRNS`, or all 255) that use index 0, the imported Indexed sprite has no transparent pixel and every pixel index equals the source index. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_opaque_indexed_png_case,
        holds(png.uses_index(I, 0))
        => (holds(pxl.transparent_pixel_count(fmt.imported_sprite(Png(), bytes(I))) == 0)
            & holds(pxl.index_pixels(fmt.imported_sprite(Png(), bytes(I))) == png.source_indices(I)))).
evidence := sampled(gen.OpaqueIndexedPngCase, 1000).
```

### REQ-PXL-622 — PNG export

- **Statement:** PNG export writes the colour types, palette and transparency of §3; the encoder rules (colour types, filters, chunks, determinism) are those of `export/raster-maps.md` §2 (§3.1).
- **Priority:** must

#### AC-PXL-622.1 — Deterministic bytes

- **Criterion:** For 500 generated sprites in all three modes, encoding twice produces identical bytes, and an independent PNG decoder reads identical pixels. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, sprites(colour_mode(Rgba()))), generated(500, sprites(colour_mode(Grayscale()))), generated(500, sprites(colour_mode(Indexed())))].
do := [fmt.export_bytes(Png(), S)].
golden := fmt.export_bytes(Png(), pxl.rebuilt_sprite(S)).
tolerance := exact.
expect := [png.independent_decode(fmt.export_bytes(Png(), S)) == pxl.flat_pixels(S)].
```

#### AC-PXL-622.2 — Round-trip

- **Criterion:** For 1,000 generated sprites in each mode, import(export(s)) has pixels equal to s, and for Indexed sprites the palette equal to s's palette. The transparent index is equal too when it is below the palette size (§3.2). Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(colour_mode(Rgba()))), generated(1000, sprites(colour_mode(Grayscale()))), generated(1000, sprites(colour_mode(Indexed())))].
forward := [fmt.export(Png(), S)].
backward := [fmt.roundtrip(Png(), S)].
expect := [pxl.flat_pixels(fmt.roundtrip(Png(), S)) == pxl.flat_pixels(S), palette(fmt.roundtrip(Png(), Si)) == palette(Si),
           pxl.transparent_index(Si) < palette.len(palette(Si)) => pxl.transparent_index(fmt.roundtrip(Png(), Si)) == pxl.transparent_index(Si)].
```

### REQ-PXL-623 — GIF timing

- **Statement:** Frame delays round to centiseconds as §5.3 states; a zero delay is stored as 1 ms and warned on import, and no zero delay is written.
- **Priority:** must

#### AC-PXL-623.1 — Full range

- **Criterion:** For every integer ms in 1..=65,535, cs(ms) equals the rule of §5.3, with `DurationRounding` recorded whenever `cs * 10 != ms`. Zero differences over 65,535 values.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(MS, u16,
        holds(1 =< MS)
        => (holds(gif.delay_cs(MS) == (math.round_half_even_div(MS, 10) == 0 -> 1 ; math.round_half_even_div(MS, 10)))
        & (holds(gif.delay_cs(MS) * 10 \== MS)
           => holds(array.any(duration_roundings(fmt.export_report(Gif(), pxl.sprite_with_frame_ms(MS))), R => from_ms(R) == MS and to_cs(R) == gif.delay_cs(MS)))))).
evidence := exhaustive.
```

#### AC-PXL-623.2 — Worked table

- **Criterion:** cs(1)=1, cs(5)=1, cs(10)=1, cs(15)=2, cs(25)=2, cs(35)=4, cs(45)=4, cs(100)=10, cs(1005)=100, cs(1015)=102. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(gif.delay_cs(1) == 1 and gif.delay_cs(5) == 1 and gif.delay_cs(10) == 1 and gif.delay_cs(15) == 2 and gif.delay_cs(25) == 2
        and gif.delay_cs(35) == 4 and gif.delay_cs(45) == 4 and gif.delay_cs(100) == 10 and gif.delay_cs(1005) == 100 and gif.delay_cs(1015) == 102).
evidence := concrete.
```

#### AC-PXL-623.3 — Zero delay on import

- **Criterion:** For 1,000 generated GIF files with 1 to 256 frames, each frame with a delay of 0 centiseconds (graphic control extension present) imports with duration 1 ms and one `GifZeroDelay(i)` warning per such frame, and no imported duration is 0; for delays 1..=6,553 cs the duration is `delay * 10` with no warning; for delays 6,554..=65,535 cs the duration is 65,535 ms with one `GifDelayClamped(i)` warning. Zero differences in 1,000 of 1,000 files.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_gif_timing_case,
        holds(fmt.frame_durations(Gif(), bytes(F)) == array.map(delays(F), Dl => (Dl == 0 -> 1 ; Dl =< 6553 -> Dl * 10 ; 65535)))
        & holds(gif.warned_frames("GifZeroDelay", warnings(fmt.import_report(Gif(), bytes(F)))) == pxl.indices_where(delays(F), Dl => Dl == 0))
        & holds(gif.warned_frames("GifDelayClamped", warnings(fmt.import_report(Gif(), bytes(F)))) == pxl.indices_where(delays(F), Dl => Dl > 6553))).
evidence := sampled(gen.GifTimingCase, 1000).
```

### REQ-PXL-624 — GIF import composition

- **Statement:** Frames are composed with the disposal rules of §4.1 and output as full-size frames; descriptors without a GCE are frames with disposal 0.
- **Priority:** must

#### AC-PXL-624.1 — Disposal equivalence

- **Criterion:** For 1,000 generated GIFs with random disposal values 0..=3, random sub-rectangles and transparency, the composed frames equal a reference compositor implementing §4.1 exactly. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_gif_disposal_case,
        holds(gif.composed_frames(bytes(F)) == gif.reference_compose(bytes(F)))).
evidence := sampled(gen.GifDisposalCase, 1000).
```

#### AC-PXL-624.2 — Descriptor without GCE

- **Criterion:** For 500 generated GIFs in which some descriptors have no GCE, each such frame equals the descriptor's pixels over an empty canvas with no transparency, has duration 1 ms, and both `GifNoGraphicControl(i)` and `GifZeroDelay(i)` are recorded. No stored frame has duration 0. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_gif_no_gce_case,
        holds(array.all(no_gce_frames(F), I => gif.composed_frame(bytes(F), I) == gif.descriptor_over_empty_canvas(bytes(F), I)
                                              and array.any(gif.frame_warnings(bytes(F), I), W => W == GifNoGraphicControl(I))
                                              and array.any(gif.frame_warnings(bytes(F), I), W => W == GifZeroDelay(I))))
        & holds(array.all(fmt.frame_durations(Gif(), bytes(F)), D => D > 0))).
evidence := sampled(gen.GifNoGceCase, 500).
```

#### AC-PXL-624.3 — Closed extension labels

- **Criterion:** For 500 generated GIFs, each with one skipped block of §4.4 (a comment extension, an application extension other than NETSCAPE2.0, or an extension with an unlisted label) inserted between blocks at a random position, the import equals the import without it, with the block counted in `chunks_skipped`. For 500 generated GIFs each with one plain-text extension (label `0x01`) inserted, the import returns `err:sprite.format_gif_invalid`. Zero differences and zero acceptances of a plain-text extension.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_gif_skipped_block_case,
        holds(fmt.import_model(Gif(), bytes(F)) == fmt.import_model(Gif(), bytes_without_block(F)))
        & holds(chunks_skipped(fmt.import_report(Gif(), bytes(F))) == chunks_skipped(fmt.import_report(Gif(), bytes_without_block(F))) + 1))
    & all(F, pxl_gif_plain_text_case,
        holds(fmt.import(Gif(), bytes(F)) == Err("sprite.format_gif_invalid"))).
evidence := [sampled(gen.GifSkippedBlockCase, 500), sampled(gen.GifPlainTextCase, 500)].
```

### REQ-PXL-625 — GIF import colour

- **Statement:** GIF colours are kept exactly, in Indexed mode when at most 255 distinct visible colours exist, otherwise in RGBA (§4.2).
- **Priority:** must

#### AC-PXL-625.1 — No colour change

- **Criterion:** For 1,000 generated GIFs with 1 to 400 distinct colours, every visible pixel of the import has exactly the colour of the source pixel, and the mode equals the §4.2 choice. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_gif_colour_case,
        holds(gif.visible_pixel_colours(fmt.imported_sprite(Gif(), bytes(F))) == gif.source_visible_colours(F))
        & holds(fmt.imported_mode(Gif(), bytes(F)) == gif.mode_rule(F))).
evidence := sampled(gen.GifColourCase, 1000).
```

### REQ-PXL-626 — GIF export

- **Statement:** GIF export writes the structure of §5.2 from an Indexed sprite and refuses other modes.
- **Priority:** must

#### AC-PXL-626.1 — Round-trip of indexed animations

- **Criterion:** For 500 generated indexed animations with 1 to 256 palette entries and 1 to 64 frames, import(export(s)) equals s on frames and palette, and frame durations equal the §5.3 rounding of s. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Indexed()), palette_entries(1, 256), frame_count(1, 64)))].
forward := [fmt.export(Gif(), S)].
backward := [fmt.roundtrip(Gif(), S)].
expect := [pxl.flat_frames(fmt.roundtrip(Gif(), S)) == pxl.flat_frames(S), palette(fmt.roundtrip(Gif(), S)) == palette(S),
           pxl.frame_durations(fmt.roundtrip(Gif(), S)) == array.map(pxl.frame_durations(S), D => gif.delay_cs(D) * 10)].
```

#### AC-PXL-626.2 — Mode refusal

- **Criterion:** For 500 RGBA and Grayscale sprites, `qry:sprite.encode` with format Gif returns err:sprite.export_colour_mode_unsupported. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(colour_mode(S) == Rgba() or colour_mode(S) == Grayscale())
        => holds(fmt.export(Gif(), S) == Err("sprite.export_colour_mode_unsupported"))).
evidence := sampled(gen.RgbaOrGrayscaleSprite, 500).
```

### REQ-PXL-627 — Animation direction

- **Statement:** Direction and PingPong order frames as §6.1 states.
- **Priority:** must

#### AC-PXL-627.1 — Order table

- **Criterion:** For frame counts 1 to 8, PingPong order equals the sequence of §6.1 (for n = 3, `1 2 3 2`; for n = 2, `1 2`; for n = 1, `1`). Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, u8,
        holds(1 =< N and N =< 8)
        => holds(gif.pingpong_order(N) == array.concat(array.tabulate(N, I => I + 1), array.tabulate((N > 2 -> N - 2 ; 0), I => N - 1 - I)))).
evidence := exhaustive.
```

### REQ-PXL-628 — Scaling

- **Statement:** Scaling is nearest-neighbour as §6.3 states; integer factors copy pixels.
- **Priority:** must

#### AC-PXL-628.1 — Integer factors

- **Criterion:** For integer factors 1..=16 on 500 generated sprites, each output pixel equals the source pixel at `(x / f, y / f)` with integer division. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, pxl_integer_factor, all(S, pixel_buffer,
        holds(array.all(ras.coords(png.scale_image(S, pxl.factor_value(F))), P =>
                ras.pixel_at(png.scale_image(S, pxl.factor_value(F)), fst(P), snd(P)) == ras.pixel_at(S, fst(P) / pxl.factor_value(F), snd(P) / pxl.factor_value(F)))))).
evidence := sampled_each(gen.PixelBufferForFactor, 500).
```

#### AC-PXL-628.2 — Fractional factors

- **Criterion:** For 500 reduced rationals `num / den` with `0 < num / den <= 16` and `den <= 1,000,000` on generated sprites, the output size and every output pixel equal the integer formulas of §6.3 (the source index `((2X + 1) * den) div (2 * num)`, clamped). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_fractional_scale_case,
        holds(math.gcd(num(K), den(K)) == 1 and 0 < num(K) and num(K) =< 16 * den(K) and den(K) =< 1000000)
        => (holds(fmt.scaled_size(K) == ((math.round_half_even_div(width(K) * num(K), den(K)) == 0 -> 1 ; math.round_half_even_div(width(K) * num(K), den(K))),
                                         (math.round_half_even_div(height(K) * num(K), den(K)) == 0 -> 1 ; math.round_half_even_div(height(K) * num(K), den(K)))))
            & holds(fmt.scaled_pixels(K) == png.scale_reference(sprite(K), num(K), den(K))))).
evidence := sampled(gen.FractionalScaleCase, 500).
```

#### AC-PXL-628.3 — Output budget

- **Criterion:** For 200 generated scaled outputs whose `W * H` is one above 268,435,456 and 200 whose `W * H` equals it, the first returns `err:sprite.export_size_limit` before any pixel is written and the second succeeds. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_scaled_output_case,
        holds(area(K) == 268435457) => holds(fmt.export_scaled(K) == Err("sprite.export_size_limit") and fmt.pixels_written(K) == 0))
    & all(K, pxl_scaled_output_case,
        holds(area(K) == 268435456) => holds(fmt.succeeds_export_scaled(K))).
evidence := [sampled(gen.ScaledOutputAboveLimit, 200), sampled(gen.ScaledOutputAtLimit, 200)].
```

### REQ-PXL-629 — Sequence file names

- **Statement:** Sequence names are numbered and padded as §6.4 states.
- **Priority:** must

#### AC-PXL-620.3 — Ancillary chunks

- **Criterion:** For 500 generated PNG files, each with one skippable chunk of §2.3 inserted at a random position, the import equals the import without it, with the chunk counted in `chunks_skipped` (or the warning of §2.3 recorded). For each refused chunk of §2.3 (`cICP`, `mDCv`, `cLLi`, `sTER`) the import returns `err:sprite.format_png_invalid`. Zero differences and zero acceptances of a refused chunk.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_png_ancillary_case,
        holds(fmt.import_model(Png(), bytes(F)) == fmt.import_model(Png(), bytes_without_chunk(F)))
        & holds(chunks_skipped(fmt.import_report(Png(), bytes(F))) == chunks_skipped(fmt.import_report(Png(), bytes_without_chunk(F))) + 1
                or array.len(warnings(fmt.import_report(Png(), bytes(F)))) == array.len(warnings(fmt.import_report(Png(), bytes_without_chunk(F)))) + 1))
    & all(C, pxl_png_refused_chunk,
        holds(fmt.import(Png(), png.file_with_chunk(C)) == Err("sprite.format_png_invalid"))).
evidence := [sampled(gen.PngAncillaryCase, 500), exhaustive].
```

#### AC-PXL-629.1 — Numbering table

- **Criterion:** For each row of the §6.4 table, and for 1,000 generated patterns with digits, with no digits, and with a number longer than its width, the produced names equal the rule's output. The sheet `{frame}` cases (no width: digit count of the largest number, at least 1; `{frame3}`: width 3) are included, and the same generated numbers give the same width under both patterns. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl_numbering_table_row,
        holds(fmt.sequence_names(pattern(R), 3) == expected_names(R)))
    & all(P, pxl_sequence_pattern_case,
        holds(fmt.sequence_names(pattern(P), count(P)) == png.numbering_rule(pattern(P), count(P)))
        & holds(sheet.frame_token_width(P) == png.sequence_width(P))).
evidence := [exhaustive, sampled(gen.SequencePatternCase, 1000)].
```

### REQ-PXL-630 — Apply pixel ratio

- **Statement:** With `apply_pixel_ratio` true, each output is replicated by the reduced pixel ratio before scaling, as §6.2 states; with it false, pixel ratio has no effect.
- **Priority:** must

#### AC-PXL-630.1 — Replication

- **Criterion:** For 500 generated sprites with pixel ratios `(px, py)` with px and py in 1..=4, the output of a PNG with `apply_pixel_ratio` true has size `(w * px / g, h * py / g)` and each pixel equals the source pixel at `(x / sx, y / sy)` with integer division. For `apply_pixel_ratio` false the output equals the output of a sprite with ratio (1, 1). Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, pxl_pixel_ratio_case,
        (holds(apply_pixel_ratio(K) == true)
         => (holds(fmt.output_size(K) == (width(K) * px(K) / math.gcd(px(K), py(K)), height(K) * py(K) / math.gcd(px(K), py(K))))
             & holds(fmt.output_pixels(K) == png.replicate_pixels(sprite(K), px(K) / math.gcd(px(K), py(K)), py(K) / math.gcd(px(K), py(K))))))
        & (holds(apply_pixel_ratio(K) == false)
           => holds(fmt.output_pixels(K) == fmt.output_pixels_with_ratio_one(K)))).
evidence := sampled(gen.PixelRatioCase, 500).
```

## 8. Testing

### TEST-PXL-620 — Verification of the PNG import criteria

- **Verifies:** AC-PXL-620.1, AC-PXL-620.2, AC-PXL-620.3
- **Method:** exhaustive generation over colour type and depth pairs; exhaustive 16-bit loop.

### TEST-PXL-621 — Verification of the PNG palette criteria

- **Verifies:** AC-PXL-621.1, AC-PXL-621.2
- **Method:** exhaustive `tRNS` set generation; property test on opaque images.

### TEST-PXL-622 — Verification of the PNG export criteria

- **Verifies:** AC-PXL-622.1, AC-PXL-622.2
- **Method:** golden hashes; independent decoder cross-check; round-trip.

### TEST-PXL-623 — Verification of the GIF timing criteria

- **Verifies:** AC-PXL-623.1, AC-PXL-623.2, AC-PXL-623.3
- **Method:** exhaustive loop; unit table.

### TEST-PXL-624 — Verification of the GIF composition criteria

- **Verifies:** AC-PXL-624.1, AC-PXL-624.2, AC-PXL-624.3
- **Method:** property test against the reference compositor; unit test on descriptors without GCE; unit test on extension labels.

### TEST-PXL-625 — Verification of AC-PXL-625.1

- **Verifies:** AC-PXL-625.1
- **Method:** property test on colour identity.

### TEST-PXL-626 — Verification of the GIF export criteria

- **Verifies:** AC-PXL-626.1, AC-PXL-626.2
- **Method:** round-trip property test; refusal unit test.

### TEST-PXL-627 — Verification of AC-PXL-627.1

- **Verifies:** AC-PXL-627.1
- **Method:** exhaustive order test.

### TEST-PXL-628 — Verification of the scaling criteria

- **Verifies:** AC-PXL-628.1, AC-PXL-628.2, AC-PXL-628.3
- **Method:** exhaustive integer test; property test for fractional factors.

### TEST-PXL-629 — Verification of AC-PXL-629.1

- **Verifies:** AC-PXL-629.1
- **Method:** unit table plus generated patterns.

### TEST-PXL-630 — Verification of AC-PXL-630.1

- **Verifies:** AC-PXL-630.1
- **Method:** exhaustive ratio loop against the replication rule.

## 9. Resource constraints

| Limit | Value |
|---|---|
| Maximum PNG or GIF input bytes | 256 MiB (`commands.md` §2) |
| Maximum GIF frames | 65,535 image descriptors |
| Maximum scale factor | 16.0 |
| Maximum output pixels per image (after §6.2 and §6.3) | 67,108,864 (the canvas limit of `structure/types.md` §3.2) |
| Maximum total output pixels per export | 268,435,456 (2^28), checked before rendering |

## 10. Platform, security and interaction notes

- Platform: all arithmetic of this file is integer (§6.3, ADR-0485); output is identical on native and wasm32.
- Security: decoders observe the bounds of `commands.md` §2. A GIF LZW stream that produces more indices than the frame rectangle needs is an error.
- Interaction: the export dialog exposes the options of `formats/types.md` §2 for the chosen format; Frames offers All, Range, Tag and Selected, as the official export dialog does. Apply pixel ratio is off by default.

## 11. References

- S-EXP: pixel editor exporting, https://www.pixel-editor.org/docs/exporting/ (formats, frame selection, numbering, direction, resize, pixel ratio; fetched 2026-12-07)
- S-SAVE: pixel editor save page, https://www.pixel-editor.org/docs/save/ (PNG and GIF export; fetched 2026-12-07)
- PNG Specification, W3C Recommendation, https://www.w3.org/TR/PNG/ (colour types, tRNS, filters, Adam7, CRC)
- GIF89a specification, CompuServe, 1989 (block structure, LZW, disposal methods; referenced, not copied)
- APNG is not an pixel editor feature (§1, verified at https://github.com/pixel-editor/pixel-editor/tree/main/src/app/file and issues 246 and 5472); the APNG extension is used only for Eidovra's own export (`export/raster-maps.md`).

## Integer export factors

```noema png.factor
def pxl.factor_value :: pxl_integer_factor -> int.
pxl.factor_value(F) := case(F, [ X1() => 1, X2() => 2, X3() => 3, X4() => 4, X5() => 5, X6() => 6, X7() => 7, X8() => 8, X9() => 9, X10() => 10, X11() => 11, X12() => 12, X13() => 13, X14() => 14, X15() => 15, X16() => 16 ]).
```

## Generated cases of the criteria

The values the generators of the criteria of this file produce. Each is a type of its own so that a statement quantifies one whole case and reads its parts by field name (`traceability/mechanical-forms.md` section 10.2).

### type:PxlFractionalScaleCase

- **Owner:** PXL

```rust
/// A sprite, its size and a reduced rational scale num / den (AC-PXL-628.2).
pub struct PxlFractionalScaleCase { pub sprite: Sprite, pub width: u32, pub height: u32, pub num: u32, pub den: u32 }
```

### type:PxlGifColourCase

- **Owner:** PXL

```rust
/// A GIF file with global and local colour tables (AC-PXL-625.1).
pub struct PxlGifColourCase { pub bytes: Vec<u8> }
```

### type:PxlGifDisposalCase

- **Owner:** PXL

```rust
/// A GIF file whose frames use the four disposal methods (AC-PXL-624.1).
pub struct PxlGifDisposalCase { pub bytes: Vec<u8> }
```

### type:PxlGifNoGceCase

- **Owner:** PXL

```rust
/// A GIF file with frames that have no graphic control extension, and their indices (AC-PXL-624.2).
pub struct PxlGifNoGceCase { pub bytes: Vec<u8>, pub no_gce_frames: Vec<u32> }
```

### type:PxlGifPlainTextCase

- **Owner:** PXL

```rust
/// A GIF file with a plain-text extension block (AC-PXL-624.3).
pub struct PxlGifPlainTextCase { pub bytes: Vec<u8> }
```

### type:PxlGifSkippedBlockCase

- **Owner:** PXL

```rust
/// A GIF file with one skippable block, and the file without it (AC-PXL-624.3).
pub struct PxlGifSkippedBlockCase { pub bytes: Vec<u8>, pub bytes_without_block: Vec<u8> }
```

### type:PxlGifTimingCase

- **Owner:** PXL

```rust
/// A GIF file with the per-frame delays given in centiseconds (AC-PXL-623.3).
pub struct PxlGifTimingCase { pub bytes: Vec<u8>, pub delays: Vec<u32> }
```

### type:PxlIndexedPngTrnsCase

- **Owner:** PXL

```rust
/// An indexed PNG file with a tRNS chunk, and the alpha values of the chunk (AC-PXL-621.1).
pub struct PxlIndexedPngTrnsCase { pub bytes: Vec<u8>, pub trns_set: Vec<u8> }
```

### type:PxlNumberingTableRow

- **Owner:** PXL

```rust
/// A numbering pattern and the three names it yields for three frames (AC-PXL-629.1).
pub struct PxlNumberingTableRow { pub pattern: String, pub expected_names: Vec<String> }
```

### type:PxlOpaqueIndexedPngCase

- **Owner:** PXL

```rust
/// An indexed PNG file without a tRNS chunk (AC-PXL-621.2).
pub struct PxlOpaqueIndexedPngCase { pub bytes: Vec<u8> }
```

### type:PxlPixelRatioCase

- **Owner:** PXL

```rust
/// A sprite, its size, its pixel ratio px : py, and whether the export applies the ratio (AC-PXL-630.1).
pub struct PxlPixelRatioCase { pub sprite: Sprite, pub width: u32, pub height: u32, pub px: u32, pub py: u32, pub apply_pixel_ratio: bool }
```

### type:PxlPngAll256IndicesCase

- **Owner:** PXL

```rust
/// An indexed PNG file that uses all 256 palette indices, with its tRNS alpha values (AC-PXL-621.1).
pub struct PxlPngAll256IndicesCase { pub bytes: Vec<u8>, pub trns_set: Vec<u8> }
```

### type:PxlPngAncillaryCase

- **Owner:** PXL

```rust
/// A PNG file with one skippable chunk, and the file without it (AC-PXL-620.3).
pub struct PxlPngAncillaryCase { pub bytes: Vec<u8>, pub bytes_without_chunk: Vec<u8> }
```

### type:PxlPngImageCase

- **Owner:** PXL

```rust
/// A PNG file of any colour type and bit depth (AC-PXL-620.1).
pub struct PxlPngImageCase { pub bytes: Vec<u8> }
```

### type:PxlScaledOutputCase

- **Owner:** PXL

```rust
/// An export whose scaled output has the area given in pixels (AC-PXL-628.3).
pub struct PxlScaledOutputCase { pub area: u64 }
```

### type:PxlSequencePatternCase

- **Owner:** PXL

```rust
/// A sequence filename pattern and the number of files of the sequence (AC-PXL-629.1).
pub struct PxlSequencePatternCase { pub pattern: String, pub count: u32 }
```

### type:PxlPngRefusedChunk

- **Owner:** PXL

```rust
/// The PNG chunks refused by section 2.3 (AC-PXL-620.3).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlPngRefusedChunk { ChunkCICP, ChunkMDCV, ChunkCLLI, ChunkSTER }
```

### type:PxlIntegerFactor

- **Owner:** PXL

```rust
/// The integer export factors 1 to 16 (AC-PXL-628.1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlIntegerFactor { X1, X2, X3, X4, X5, X6, X7, X8, X9, X10, X11, X12, X13, X14, X15, X16 }
```
