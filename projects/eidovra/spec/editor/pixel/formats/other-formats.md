# Other image formats (PXL part D)

Owner: PXL (part D). Identifiers: REQ-PXL-640..649, AC-PXL-640..649, TEST-PXL-640..649. Decisions: ADR-0493 (format set, superseded by ADR-1229), ADR-1229 (format set after WG-6836), ADR-0494 (flattening, lossy output, BMP transparency). QOI, WebP, CSS, FLI and FLC export, SVG options and Export for Twitter are in `modern-formats.md`. Shared types: `formats/types.md`.

## 1. The format set and its verification status

The official pixel editor pages read on 2026-12-07 name PNG and GIF for export and the `.pixel-editor` format
as native (S-SAVE, S-EXP). They do not list the other formats. A third-party mirror of the pixel editor
documentation and an encyclopaedia entry list BMP, JPEG, TGA, PCX, ICO, FLI/FLC and SVG, with FLI/FLC,
JPEG, PCX, TGA and BMP among legacy imports. Those lists are not authoritative. The mirror's QOI, WebP
and CSS entries were not corroborated by the pages read on 2026-12-07; the pixel editor's source and release notes corroborate them on 2026-12-12 (`modern-formats.md` §1), and ADR-1229 specifies them.

| Format | Import | Export | Status |
|---|---|---|---|
| BMP | yes | yes | provisional (third-party list only) |
| JPEG (JFIF) | yes | yes | provisional |
| TGA | yes | yes | provisional |
| PCX | yes | yes | provisional |
| ICO | yes | yes | provisional |
| FLI, FLC | yes | yes (`modern-formats.md` §5) | provisional |
| SVG | no (pixel editor has no SVG import) | yes | provisional |
| QOI | yes | yes (`modern-formats.md` §2) | verified against the pixel editor's source |
| WebP | yes | yes (`modern-formats.md` §3) | verified against the pixel editor's source |
| CSS | no (pixel editor has no CSS import) | yes (`modern-formats.md` §4) | verified against the pixel editor's source |

**Provisional gate.** A provisional row is implemented and tested against this file, and it is
confirmed or removed by one verification: the comparison with a running pixel editor v1.3.18 install
(owner VER, row PD-FMT-02 of `classic/part-d.md` §2). Each confirmed row has its golden test reference
recorded in the verification corpus manifest. A row whose comparison fails is removed by a new ADR,
and its REQs are retired by a `Withdrawn` heading (`traceability/identifiers.md` §1). Until the
comparison runs, a provisional row carries no claim of parity with pixel editor; it carries only the
criteria of this file.

## 2. Common rules

- Each format is a pure codec in the core, given bytes in and a model out, or the reverse. Codecs use
  the pure-Rust decoders and encoders chosen by PLAT (`platforms/technology-baseline.md`).
- Every import passes through the limits of `pxl-chunks.md` §10 and returns `ImportReport` (`formats/types.md` §4).
- Output colour: an RGBA or Grayscale sprite exported to a format without alpha is flattened over
  `ExportOptions.background` (§4.2). An Indexed sprite exported to a format with a palette writes the
  sprite palette, with the transparency rule of §3.1.
- Options follow `formats/types.md` §2.1. A single-frame format with a multi-frame selection uses the
  sequence rule of `png-gif.md` §6.4.

## 3. Lossless formats: BMP, TGA, ICO

### 3.1 BMP

Import: `BITMAPINFOHEADER` (40 bytes), `BITMAPV4HEADER` (108) and `BITMAPV5HEADER` (124). Bit counts 1,
4, 8 (palette), 24 and 32. Compression `BI_RGB` (0), and `BI_BITFIELDS` (3) for 16 and 32 bits with the
masks of the header. `BI_RLE4`, `BI_RLE8`, `BI_JPEG` and `BI_PNG` are `err:sprite.format_bmp_invalid`.
A positive height is bottom-up, negative is top-down. A 32-bit image without an alpha mask is imported
with alpha 255; with a V4 alpha mask it uses that mask.

Import mode: 24-bit and 32-bit give RGBA. 1, 4 and 8-bit give Indexed with the file palette
(reserved bytes are read as RGB). Their transparency follows `png-gif.md` §2.2 rule 1 exactly: BMP has
no transparency, so `t` is the lowest index that no pixel uses, and an 8-bit image that uses all 256
indices is expanded to RGBA with `PaletteExpandedNoFreeIndex`.

Export:

- Indexed: 8-bit palette BMP (`BITMAPINFOHEADER`, `BI_RGB`, bottom-up, rows padded to 4 bytes). BMP
  has no per-index alpha, so pixels equal to the transparent index `t` are written as the flattening
  colour `ExportOptions.background` (ADR-0494). The palette is not changed, except as follows: if an
  entry with the RGB of the background exists, its index is used; otherwise the background is appended
  at index `palette_size` and warning `BackgroundIndexAdded(index)` is recorded; if the palette has 256
  entries and no entry matches, the export fails with `err:sprite.export_palette_full`. Entries are
  never altered. When no pixel equals `t`, no entry is appended.
- RGBA and Grayscale: 32-bit `BITMAPV4HEADER` with alpha mask `0xFF000000` and straight alpha. Grayscale
  is written as RGB with the value, and alpha kept.

### 3.2 TGA

Import: image types 1 (colour-mapped), 2 (true colour), 3 (greyscale), 9, 10 and 11 (RLE forms of 1, 2 and 3).
Depths 8, 15, 16, 24 and 32. Mode table:

| TGA image type | Sprite mode | Notes |
|---|---|---|
| 1, 9 colour-mapped | Indexed | colour map entries of 15, 16, 24 or 32 bits expand to 8-bit RGB; their alpha is ignored with `ColourMapAlphaIgnored`; transparency as `png-gif.md` §2.2 rule 1 |
| 2, 10 true colour | RGBA | 15 and 16-bit values expand to 8 bits by `c8 = (c5 * 255 + 15) / 31` (round to nearest, ties up); alpha bit 1 (16-bit) or byte 8 (32-bit) is used when present, else 255 |
| 3, 11 greyscale | Grayscale | the value and alpha 255 |

The origin flag (bit 5 of the descriptor) is honoured: bottom-left rows are reversed. The TGA 2.0
footer is optional on import.

Export: image type 2, uncompressed, 32 bits with alpha, origin top-left (descriptor bit 5 set). RGBA
writes its values. Grayscale writes RGB with the value and alpha. Indexed writes the composite colour
of each pixel, with alpha 0 for transparent pixels, so no background is used. No RLE on export
(deterministic and simple, decision). A TGA 2.0 footer is written with the signature `TRUEVISION-XFILE.\0`.

### 3.3 ICO

Import: the directory of images. Each entry is decoded (BMP DIB or PNG payload). The selected image is
the entry with the greatest area; ties go to the greater bit depth, then the lower index. A zero width
or height in the directory means 256.

Export: one entry with a PNG payload (the form used since Windows Vista), size `w` by `h` with
`w, h <= 256`. A larger sprite returns `err:sprite.export_size_limit`. The directory records each
size with 0 for 256. Only one frame is exported; a multi-frame selection uses the sequence rule. The
PNG payload keeps alpha, so ICO does not flatten.

## 4. Lossy and flattening formats: JPEG, PCX

### 4.1 JPEG

Import: baseline and progressive 8-bit DCT JFIF or Adobe. One component gives Grayscale. Three
components (YCbCr) give RGBA with alpha 255. CMYK and YCCK are `err:sprite.format_jpeg_invalid`.
Sub-sampling is decoded as the codec specifies (4:4:4, 4:2:2, 4:2:0); chroma upsampling is the codec's
default, and the reference of AC-PXL-641.2 uses the same method.

Export: baseline JFIF 1.01, 8-bit, quality `ExportOptions.quality` (1..=100, default 90, ADR-0494),
4:2:0 chroma sub-sampling, standard Huffman tables. Grayscale sprites export one component. Transparent
pixels are flattened over `background` before encoding (§4.2). Indexed sprites export the composite colours.

JPEG is lossy: no round-trip identity is required. The criterion is decoded-pixel fidelity (AC-PXL-641.2).

### 4.2 Flattening background

`ExportOptions.background: Rgba8` has the default opaque white `(255, 255, 255, 255)`. The composite is
the RAS integer Normal-blend rule on encoded values (`raster/compositing.md`): for each channel
`dst = (src * a + bg * (255 - a) + 127) / 255` with integer division, where `a` is the pixel's alpha.
A background alpha below 255 is `err:sprite.export_background_alpha`, because the flattened result
would keep alpha.

### 4.3 PCX

Import: version 5 PCX with 1, 4 and 8-bit planes; RLE by the PCX rules. The 256-entry VGA palette is the
769 bytes at the end of the file when the byte 769 from the end is 0x0C. Without a palette, the default
is the 16-colour CGA palette for 4-bit and a grey ramp for 1-bit (decision). Transparency of 1, 4 and
8-bit images follows the BMP rule of §3.1 (`png-gif.md` §2.2 rule 1).

Export: only for an Indexed sprite; any other mode returns `err:sprite.export_colour_mode_unsupported`
(PCX does not quantise, ADR-0492). 8-bit indexed PCX with the sprite palette padded with black to 256
entries, the 0x0C byte and the 768-byte VGA palette trailer, RLE with runs of 1 to 63 (the standard PCX
run rule). Transparent pixels are written as the background colour by the same rule as BMP (§3.1),
because PCX has no alpha.

## 5. FLI and FLC (import only)

Import: Autodesk FLI (magic `0xAF11`) and FLC (magic `0xAF12`). Frame chunks are decoded as the published
FLIC description states: colour chunks of 256 levels (type 4) and 64 levels (type 11), byte run length
(type 15), delta (type 7), black (type 13), and copy. A 16-bit frame count is in the header. An FLC whose
colour depth is not 8 is `err:sprite.format_fli_invalid`.

Speed and duration (verified against the published description, S-FLIC):

- FLI: the header `speed` field is in jiffies (1/70 s). Every frame has that duration:
  `ms = round_half_even(jiffies * 1000 / 70)`. A result of 0 ms (speed 0) is stored as 1 ms with
  `FrameDurationRaised` (ruling R6.4, `formats/types.md` §6), the same rule as the FLC paragraph below. A result
  above 65,535 ms (speed above 4,587, since `round_half_even(4587 * 1000 / 70)` is 65,529 and speed 4,588 gives 65,543)
  is refused with `err:sprite.format_invalid_field`; no duration is clamped silently.
- FLC: the header `speed` field is in milliseconds. Every frame has that duration. A frame header
  `delay` in milliseconds overrides it when non-zero; a zero delay keeps the header speed. The FLIC timing rule is
  the format's own. A frame whose effective duration is still 0 (header speed 0 and no delay) is stored as 1 ms
  with `FrameDurationRaised` (ruling R6.4, `formats/types.md` §6), so no stored duration is 0.

Palette: colour chunks are expanded to 8-bit: 64-level values `v` become `round_half_even(v * 255 / 63)`.
The sprite palette is the union of the colours of the visible pixels of all displayed frames, in first
appearance order, with the rule of `png-gif.md` §4.2: at most 255 distinct colours give Indexed, more
give RGBA with warning `FliColoursExpanded`. The displayed image of a frame is the framebuffer after
its chunks, which starts as palette index 0 for every pixel of a new file. FLI has no transparency, so
every pixel is opaque.

Export of FLI and FLC is `modern-formats.md` §5 (ADR-1229).

## 6. SVG (export only)

The SVG writer emits one composite frame (the selected frame of the flattened layers). Output is one
document, with the fixed structure below.

```text
<svg xmlns="http://www.w3.org/2000/svg" width="W" height="H" viewBox="0 0 W H" shape-rendering="crispEdges">
<rect x="x" y="y" width="run" height="1" fill="#rrggbb" fill-opacity="a"/>   (one per run)
</svg>
```

- Rectangles are formed by the greedy merge of `modern-formats.md` §6 (equal colour and alpha, row by row from the top, left to right); a rectangle is one `rect` with `height` of its row count. Every coordinate and size is multiplied by `pixel_scale`.
- Transparent runs (alpha 0) are omitted.
- Colours are lowercase `#rrggbb`. Alpha below 255 is written as `fill-opacity` with six decimal digits,
  `a / 255` rounded to six digits by round-half-even (decision). Opaque runs omit `fill-opacity`.
- Attribute order and whitespace are fixed, so the output is byte-stable (AC-PXL-646.1).
- More than 1,000,000 rects: `err:sprite.export_size_limit`.
- The `width`, `height` and `viewBox` of the document are the canvas size times `pixel_scale`.

SVG import is not offered because pixel editor has none (verified in its source, `modern-formats.md` §1; ADR-1229). The pixel scale and the rectangle merge are `modern-formats.md` §6 (ADR-1233); the run structure above applies at `pixel_scale` 1 only as the special case of the merge rule that visits a row of one-pixel-high rectangles, and the structure, attribute order and numeric forms of this section stay.

## 7. Errors

| Code | When |
|---|---|
| `err:sprite.format_bmp_invalid` | bad header, unsupported compression, or truncated pixel data |
| `err:sprite.format_tga_invalid` | bad header, unknown image type, or truncated data |
| `err:sprite.format_ico_invalid` | empty directory, or no decodable entry |
| `err:sprite.format_jpeg_invalid` | decoder rejects the stream, or CMYK input |
| `err:sprite.format_pcx_invalid` | bad header, RLE overrun, or a palette trailer length mismatch |
| `err:sprite.format_fli_invalid` | bad magic, colour depth not 8, or frame chunk overrun |
| `err:sprite.format_unsupported` | an import of Svg or of Css |
| `err:sprite.export_size_limit` | ICO side above 256, or SVG rect count above 1,000,000 |
| `err:sprite.export_background_alpha` | the flattening background has alpha below 255 |
| `err:sprite.export_palette_full` | BMP or PCX export of an Indexed sprite whose palette has 256 entries and no entry for the background colour (§3.1) |
| `err:sprite.export_colour_mode_unsupported` | PCX export of a non-Indexed sprite (`png-gif.md` §5.4) |

## 8. Requirements and acceptance criteria

### REQ-PXL-640 — Format set

- **Statement:** The formats of §1 are imported or exported as the table states, and every other format id returns err:sprite.format_unsupported.
- **Priority:** must

#### AC-PXL-640.1 — Support matrix

- **Criterion:** For each of the 11 format ids of the table in §1 (BMP, JPEG, TGA, PCX, ICO, FLI, FLC, SVG, QOI, WebP, CSS) and each of the operations import and export, the command returns Ok where the table says yes and err:sprite.format_unsupported where it says no. Zero mismatches in 22 checks. Data refused by one format's own reader or writer returns that format's code of §4 (err:sprite.format_bmp_invalid, err:sprite.format_tga_invalid, err:sprite.format_ico_invalid, err:sprite.format_jpeg_invalid, err:sprite.format_pcx_invalid, err:sprite.format_fli_invalid, err:sprite.format_qoi_invalid, err:sprite.format_webp_invalid, err:sprite.export_palette_full), and an export option outside its range returns err:sprite.export_scale_range, err:sprite.export_quality_range, err:sprite.export_name_conflict or err:sprite.export_palette_size, as `formats/types.md` and `png-gif.md` define them; the `.pixel-editor` commands `sprite.import`, `qry:sprite.encode` and `cmd:sprite.export_file` do not return these codes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, format_id, all(OP, pxl_format_operation,
        (holds(fmt.table_says_yes(F, OP)) => holds(fmt.succeeds(F, OP)))
        & (holds(\+ fmt.table_says_yes(F, OP)) => holds(fmt.run(F, OP) == Err("sprite.format_unsupported")))))
    & all(R, pxl_reader_refusal_case,
        holds(fmt.import(format(R), bytes(R)) == Err(fmt.invalid_code(format(R)))))
    & all(O, pxl_export_option_case,
        holds(fmt.export(format(O), sprite(O), options(O)) == Err(fmt.option_range_code(options(O)))))
    & all(B, array(u8),
        holds(array.count(fmt.format_specific_codes(), K => array.any(pxl.returned_codes(B), K2 => K2 == K)) == 0)).
evidence := [exhaustive, universal, universal, universal].
```

### REQ-PXL-641 — JPEG fidelity

- **Statement:** JPEG export at quality 90 is decoded by a reference decoder with pixel fidelity matching a reference encoding of the same input.
- **Priority:** must

#### AC-PXL-641.1 — Quality default

- **Criterion:** An export without a quality option encodes with quality 90, observable in the quantisation tables (the luminance table at quality 90 has each entry equal to the reference table scaled by 20 percent, computed by the IJG rule). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, u8,
        holds(E =< 63)
        => holds(jpeg.luminance_entry(fmt.export_without_options(Jpeg()), E) == jpeg.ijg_scale(jpeg.reference_luminance(E), 20))).
evidence := exhaustive.
```

#### AC-PXL-641.2 — Decoded fidelity

- **Criterion:** For 200 generated sprites at quality 90, the peak signal-to-noise ratio of the decoded export against the flattened source is at least 35 dB, and against the reference encoding of the same input made by libjpeg-turbo 3.2.1 (the official release tagged `3.2.1` at github.com/libjpeg-turbo/libjpeg-turbo, quality 90, 4:2:0, standard IJG tables) is at least 45 dB. Zero images below either threshold. The encoder version is named here until PLAT pins it (DEF-PLAT-R2-460).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [generated(200, sprites(export_quality(90)))].
do := [fmt.export(Jpeg(), S), jpeg.reference_encode(S, "libjpeg-turbo 3.2.1", 90, "4:2:0", "standard_ijg_tables")].
golden := jpeg.reference_encode(S, "libjpeg-turbo 3.2.1", 90, "4:2:0", "standard_ijg_tables").
tolerance := psnr_db_at_least(45.0).
expect := [image.psnr_db(fmt.decoded_pixels(Jpeg(), S), pxl.flattened(S)) >= 35.0, image.psnr_db(fmt.decoded_pixels(Jpeg(), S), jpeg.decoded_reference(S)) >= 45.0].
```

### REQ-PXL-642 — Lossless bitmap round-trip

- **Statement:** BMP and TGA export followed by import gives identical pixels for RGBA sprites, and for Indexed sprites identical indices except pixels equal to the transparent index, which take the background colour (§3.1).
- **Priority:** must

#### AC-PXL-642.1 — BMP round-trip

- **Criterion:** For 500 RGBA sprites, import(export_bmp(s)) equals s on every pixel. For 500 Indexed sprites, every pixel that is not the transparent index of s has the same index in the import, and every pixel that is the transparent index has the index of the background colour in the import's palette (the exception set of §3.1). Zero differences outside the exception set.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Rgba()))), generated(500, sprites(colour_mode(Indexed())))].
forward := [fmt.export(Bmp(), S)].
backward := [fmt.roundtrip(Bmp(), S)].
expect := [pxl.flat_pixels(fmt.roundtrip(Bmp(), Sr)) == pxl.flat_pixels(Sr),
           array.all(pxl.non_transparent_positions(Si), P => pxl.index_at(fmt.roundtrip(Bmp(), Si), P) == pxl.index_at(Si, P)),
           array.all(pxl.transparent_positions(Si), P => pxl.index_at(fmt.roundtrip(Bmp(), Si), P) == pxl.background_index(fmt.roundtrip(Bmp(), Si)))].
```

#### AC-PXL-642.2 — TGA round-trip

- **Criterion:** For 500 RGBA sprites, import(export_tga(s)) equals s on every pixel. For 500 Grayscale sprites, the import equals s on every pixel and is Grayscale. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Rgba()))), generated(500, sprites(colour_mode(Grayscale())))].
forward := [fmt.export(Tga(), S)].
backward := [fmt.roundtrip(Tga(), S)].
expect := [pxl.flat_pixels(fmt.roundtrip(Tga(), Sr)) == pxl.flat_pixels(Sr), pxl.flat_pixels(fmt.roundtrip(Tga(), Sg)) == pxl.flat_pixels(Sg), colour_mode(fmt.roundtrip(Tga(), Sg)) == Grayscale()].
```

#### AC-PXL-642.3 — TGA mode table

- **Criterion:** For 500 generated TGA files of each image type in {1, 2, 3, 9, 10, 11}, the imported mode equals the table of §3.2, and colour-map alpha produces `ColourMapAlphaIgnored` for type 1 and 9 in every case. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_tga_image_type, all(F, pxl_tga_file_case,
        holds(fmt.imported_mode(Tga(), bytes(F)) == fmt.tga_mode_of_type(T))
        & (holds(pxl.tga_type_code(T) == 1 or pxl.tga_type_code(T) == 9)
           => holds(array.any(warnings(fmt.import_report(Tga(), bytes(F))), W => W == ColourMapAlphaIgnored()))))).
evidence := sampled_each(gen.TgaFileOfType, 500).
```

### REQ-PXL-643 — ICO selection and size

- **Statement:** ICO import selects the entry of §3.3, and export refuses sizes above 256.
- **Priority:** must

#### AC-PXL-643.1 — Selection rule

- **Criterion:** For 1,000 generated directories with 1 to 16 entries of random sizes and depths, the selected entry equals the rule of §3.3. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, pxl_ico_directory_case,
        holds(fmt.selected_ico_entry(D) == fmt.ico_selection_rule(D))).
evidence := sampled(gen.IcoDirectory, 1000).
```

#### AC-PXL-643.2 — Size limit

- **Criterion:** Export of a 257-pixel side returns err:sprite.export_size_limit; export of 256 by 256 succeeds and its directory size field is 0. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fmt.export(Ico(), pxl.square_sprite(257)) == Err("sprite.export_size_limit")
        and fmt.succeeds_export(Ico(), pxl.square_sprite(256))
        and pxl.ico_directory_size_field(fmt.export_bytes(Ico(), pxl.square_sprite(256))) == 0).
evidence := concrete.
```

### REQ-PXL-644 — Flattening

- **Statement:** Formats without alpha flatten over `ExportOptions.background` (§4.2), with the default white.
- **Priority:** must

#### AC-PXL-644.1 — Composite rule

- **Criterion:** For all 256 alpha values and 500 random colours, the flattened colour equals `(src * a + bg * (255 - a) + 127) / 255` with integer division by the rule of §4.2 for every channel. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u8, all(C, pxl_flatten_colour_case,
        holds(array.all([R(), G(), B()], Ch =>
                image.channel_value(pxl.flatten_pixel(image.with_channel(colour(C), A(), V), background(C)), Ch)
                == (image.channel_value(colour(C), Ch) * V + image.channel_value(background(C), Ch) * (255 - V) + 127) / 255)))).
evidence := sampled_each(gen.FlattenColourCase, 500).
```

#### AC-PXL-644.2 — Alpha background refusal

- **Criterion:** Background alpha values 0..=254 return err:sprite.export_background_alpha; 255 succeeds. Zero exceptions in 255 checks.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, u8,
        (holds(A =< 254) => holds(fmt.export_with_background_alpha(A) == Err("sprite.export_background_alpha")))
        & (holds(A == 255) => holds(fmt.succeeds_export_with_background_alpha(A)))).
evidence := exhaustive.
```

### REQ-PXL-645 — PCX

- **Statement:** PCX export writes RLE indexed images with the VGA trailer, and export refuses non-indexed sprites.
- **Priority:** must

#### AC-PXL-645.1 — Round-trip

- **Criterion:** For 500 Indexed sprites with 1 to 256 entries and no transparent pixels, import(export(s)) equals s on indices and palette, with the palette padded with black entries to 256 that are dropped on import when they follow the sprite's last entry. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Indexed()), palette_entries(1, 256), no_transparent_pixels()))].
forward := [fmt.export(Pcx(), S)].
backward := [fmt.roundtrip(Pcx(), S)].
expect := [pxl.index_pixels(fmt.roundtrip(Pcx(), S)) == pxl.index_pixels(S), palette(fmt.roundtrip(Pcx(), S)) == palette(S)].
```

#### AC-PXL-645.2 — Refusal of non-indexed sprites

- **Criterion:** For 500 RGBA and Grayscale sprites, PCX export returns err:sprite.export_colour_mode_unsupported. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(colour_mode(S) == Rgba() or colour_mode(S) == Grayscale())
        => holds(fmt.export(Pcx(), S) == Err("sprite.export_colour_mode_unsupported"))).
evidence := sampled(gen.RgbaOrGrayscaleSprite, 500).
```

### REQ-PXL-646 — SVG export

- **Statement:** SVG export writes one rect per run as §6 states, byte-stably, and covers every visible pixel.
- **Priority:** must

#### AC-PXL-646.1 — Byte stability

- **Criterion:** For 500 generated sprites, encoding twice gives identical bytes. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, sprites())].
do := [fmt.export_bytes(Svg(), S)].
golden := fmt.export_bytes(Svg(), pxl.rebuilt_sprite(S)).
tolerance := exact.
expect := [fmt.export_bytes(Svg(), S) == fmt.export_bytes(Svg(), S)].
```

#### AC-PXL-646.2 — Coverage and alpha

- **Criterion:** For 500 generated sprites, reading the SVG back with the rect reader of the test crate (a pure function that parses the fixed structure of §6 and writes each `rect` run onto a transparent buffer, `round_half_even(fill-opacity * 255)` for alpha) gives pixels equal to the flattened composite on every pixel: the colour of every opaque pixel, and the alpha of every partly transparent pixel, exactly (the six-digit `fill-opacity` is within 2.6e-4 of `a / 255`, which rounds back to `a`). No external rasteriser is used, so the check is the same on every machine. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(svg.rect_reader(fmt.export_bytes(Svg(), S)) == pxl.flattened(S))).
evidence := sampled(gen.SvgSprite, 500).
```

### REQ-PXL-647 — FLI and FLC import

- **Statement:** FLI and FLC files import per §5, with the speed units, the palette union and the mode rule.
- **Priority:** should

#### AC-PXL-647.1 — Reference animations

- **Criterion:** For the reference FLI and FLC corpus of VER (20 files), every decoded frame equals the frame recorded from the reference product. Zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [corpus("VER", reference_fli_flc_files(20))].
do := [fmt.decoded_frames(F)].
golden := reference_product_frames(F).
tolerance := exact.
expect := [fmt.decoded_frames(F) == reference_product_frames(F)].
```

#### AC-PXL-647.2 — Speed units

- **Criterion:** For 1,000 generated FLI headers with speed S in 0..=4,587, every frame has duration `max(1, round_half_even(S * 1000 / 70))` (a result of 0 gives 1 ms and one `FrameDurationRaised` warning); for 1,000 generated FLI headers with S in 4,588..=65,535, the import is refused with `err:sprite.format_invalid_field`. For 1,000 FLC headers, every frame has duration S, or 1 ms with `FrameDurationRaised` when S is 0 and no delay is set, unless a non-zero delay overrides it. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(H, pxl_fli_header_case,
        holds(0 =< speed(H) and speed(H) =< 4587)
        => (holds(fmt.frame_durations(Fli(), bytes(H)) == array.tabulate(frame_count(H), I => (math.round_half_even_div(speed(H) * 1000, 70) == 0 -> 1 ; math.round_half_even_div(speed(H) * 1000, 70))))
            & holds(array.count(warnings(fmt.import_report(Fli(), bytes(H))), W => W == FrameDurationRaised(0)) == (math.round_half_even_div(speed(H) * 1000, 70) == 0 -> frame_count(H) ; 0))))
    & all(H, pxl_fli_header_case,
        holds(4588 =< speed(H) and speed(H) =< 65535)
        => holds(fmt.import(Fli(), bytes(H)) == Err("sprite.format_invalid_field")))
    & all(H, pxl_flc_header_case,
        holds(fmt.frame_durations(Flc(), bytes(H)) == array.map(frame_delays(H), Dl => (Dl > 0 -> Dl ; (speed(H) == 0 -> 1 ; speed(H)))))
        & holds(array.count(warnings(fmt.import_report(Flc(), bytes(H))), W => W == FrameDurationRaised(0)) == (speed(H) == 0 -> array.count(frame_delays(H), Dl => Dl == 0) ; 0))).
evidence := [sampled(gen.FliHeaderLowSpeed, 1000), sampled(gen.FliHeaderHighSpeed, 1000), sampled(gen.FlcHeader, 1000)].
```

#### AC-PXL-647.3 — Palette union

- **Criterion:** For 500 generated FLC files with at most 255 visible colours in total, the import is Indexed; for 500 with 256 or more, the import is RGBA and `FliColoursExpanded` is recorded. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_flc_file_case,
        holds(fmt.visible_colours(F) =< 255) => holds(fmt.imported_mode(Flc(), bytes(F)) == Indexed()))
    & all(F, pxl_flc_file_case,
        holds(fmt.visible_colours(F) >= 256)
        => (holds(fmt.imported_mode(Flc(), bytes(F)) == Rgba()) & holds(array.any(warnings(fmt.import_report(Flc(), bytes(F))), W => W == FliColoursExpanded())))).
evidence := [sampled(gen.FlcFileAtMost255, 500), sampled(gen.FlcFileAtLeast256, 500)].
```

### REQ-PXL-648 — Withdrawn

- **Statement:** Withdrawn. ADR-1229 specifies QOI, WebP and CSS (`modern-formats.md`), so the refusal is gone; superseded by REQ-PXL-980. The identifier is kept so that the number is not reused.
- **Priority:** must

### REQ-PXL-649 — Limits and robustness

- **Statement:** Every codec in this file returns its error code for malformed input and never panics.
- **Priority:** must

#### AC-PXL-649.1 — Fuzz

- **Criterion:** 1 million mutated inputs per codec produce only Ok or CommandError, with zero panics. Zero violations.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(F, pxl_other_codec, all(B, array(u8),
        holds(\+ arch.panics(pxl.codec_run(pxl.other_codec_id(F), B))))).
evidence := sampled_each(gen.MutatedCodecInput, 1000000).
```

## 9. Testing

### TEST-PXL-640 — Verification of AC-PXL-640.1

- **Verifies:** AC-PXL-640.1
- **Method:** unit matrix test.

### TEST-PXL-641 — Verification of the JPEG criteria

- **Verifies:** AC-PXL-641.1, AC-PXL-641.2
- **Method:** table check of quantisation output; PSNR comparison against the reference encoder.

### TEST-PXL-642 — Verification of the lossless round-trip criteria

- **Verifies:** AC-PXL-642.1, AC-PXL-642.2, AC-PXL-642.3
- **Method:** round-trip property tests with the exception set; TGA mode table unit tests.

### TEST-PXL-643 — Verification of the ICO criteria

- **Verifies:** AC-PXL-643.1, AC-PXL-643.2
- **Method:** exhaustive directory generator; boundary unit test.

### TEST-PXL-644 — Verification of the flattening criteria

- **Verifies:** AC-PXL-644.1, AC-PXL-644.2
- **Method:** exhaustive alpha loop; unit test.

### TEST-PXL-645 — Verification of the PCX criteria

- **Verifies:** AC-PXL-645.1, AC-PXL-645.2
- **Method:** round-trip property test; refusal unit test.

### TEST-PXL-646 — Verification of the SVG criteria

- **Verifies:** AC-PXL-646.1, AC-PXL-646.2
- **Method:** golden hashes; round trip through the in-repo rect reader.

### TEST-PXL-647 — Verification of the FLI and FLC criteria

- **Verifies:** AC-PXL-647.1, AC-PXL-647.2, AC-PXL-647.3
- **Method:** golden corpus of 20 files; unit tests on speed units; property test on the palette union.

### TEST-PXL-648 — Withdrawn

- **Verifies:** AC-PXL-640.1
- **Method:** Withdrawn with REQ-PXL-648; superseded by TEST-PXL-980. The identifier is kept so that the number is not reused.

### TEST-PXL-649 — Verification of AC-PXL-649.1

- **Verifies:** AC-PXL-649.1
- **Method:** fuzz campaign per codec.

## 10. Resource constraints

Input and pixel limits as `pxl-chunks.md` §10. ICO sides at most 256. SVG rects at most 1,000,000.
JPEG quality 1..=100. Flattening background alpha 255 only for formats without alpha.

## 11. Platform, security and interaction notes

- Platform: codecs are pure and bit-identical on native and wasm32. JPEG is compared by PSNR (§8), not by bytes.
- Security: every header field is bounds-checked; ICO and BMP offsets are checked against the input
  length before reads. No codec opens an external file.
- Interaction: the format choice in the export dialog lists the formats of §1 with yes for the chosen
  operation. JPEG quality and background colour are export options with the defaults of this file.

## 12. References

- S-SAVE: pixel editor save page, https://www.pixel-editor.org/docs/save/ (fetched 2026-12-07; names PNG, GIF and `.pixel-editor` only)
- S-EXP: pixel editor exporting, https://www.pixel-editor.org/docs/exporting/ (fetched 2026-12-07)
- S-FLIC: Autodesk Animator FLIC format description, https://www.compuphase.com/flic.htm (fetched 2026-12-07; magic values, speed units, chunk types, palette depths)
- S-PXL-SPEC: https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched 2026-12-07; `.pixel-editor` only)
- Third-party format list, pixel editor documentation mirror, https://mintlify.wiki/pixel-editor/pixel-editor/import-export/file-formats (not authoritative; used only for the candidate list of §1)
- Format list, encyclopaedia entry for pixel editor, https://en.wikipedia.org/wiki/pixel editor (candidate list only)
- BMP: Microsoft Windows bitmap structures (BITMAPINFOHEADER, BITMAPV4HEADER, BITMAPV5HEADER)
- TGA: Truevision TGA File Format Specification, version 2.0
- ICO: Microsoft icon file format (directory and PNG payload rules)
- JPEG: ITU-T T.81 and JFIF 1.02; quantisation scaling as in the IJG reference
- PCX: ZSoft PCX file format, version 5 (RLE and VGA palette trailer)
- SVG 1.1, W3C Recommendation: `rect`, `fill-opacity`, `shape-rendering`

## Names of the strata of the format criteria

The enumerations of the criteria of this file name the formats they range over; these functions give the format each stands for.

```noema formats.strata
def pxl.other_codec_id :: pxl_other_codec -> format_id.
pxl.other_codec_id(F) := case(F, [ CodecBmp() => Bmp(), CodecJpeg() => Jpeg(), CodecTga() => Tga(), CodecPcx() => Pcx(), CodecIco() => Ico(), CodecFli() => Fli(), CodecFlc() => Flc(), CodecSvg() => Svg(), CodecQoi() => Qoi(), CodecWebp() => WebP() ]).

def pxl.tga_type_code :: pxl_tga_image_type -> int.
pxl.tga_type_code(T) := case(T, [ TgaTypeColourMapped() => 1, TgaTypeTrueColour() => 2, TgaTypeGreyscale() => 3, TgaTypeRleColourMapped() => 9, TgaTypeRleTrueColour() => 10, TgaTypeRleGreyscale() => 11 ]).
```

## Generated cases of the criteria

The values the generators of the criteria of this file produce. Each is a type of its own so that a statement quantifies one whole case and reads its parts by field name (`traceability/mechanical-forms.md` section 10.2).

### type:PxlExportOptionCase

- **Owner:** PXL

```rust
/// An export request with options outside their range (AC-PXL-640.1).
pub struct PxlExportOptionCase { pub format: FormatId, pub sprite: Id<Sprite>, pub options: ExportOptions }
```

### type:PxlImportRequestCase

- **Owner:** PXL

```rust
/// An import request for a staged file (AC-PXL-985.2).
pub struct PxlImportRequestCase { pub source: ContentHash, pub project: Id<Project>, pub options: ImportOptions, pub state: AppState }
```

### type:PxlFlattenColourCase

- **Owner:** PXL

```rust
/// A source colour and the background it is flattened onto (AC-PXL-644.1).
pub struct PxlFlattenColourCase { pub colour: PixelValue, pub background: PixelValue }
```

### type:PxlFlcFileCase

- **Owner:** PXL

```rust
/// An FLC file (AC-PXL-647.3).
pub struct PxlFlcFileCase { pub bytes: Vec<u8> }
```

### type:PxlFlcHeaderCase

- **Owner:** PXL

```rust
/// An FLC file with its header speed, frame count and per-frame delays (AC-PXL-647.2).
pub struct PxlFlcHeaderCase { pub bytes: Vec<u8>, pub frame_count: u32, pub frame_delays: Vec<u32>, pub speed: u32 }
```

### type:PxlFliHeaderCase

- **Owner:** PXL

```rust
/// An FLI file with its header speed, frame count and per-frame delays (AC-PXL-647.2).
pub struct PxlFliHeaderCase { pub bytes: Vec<u8>, pub frame_count: u32, pub frame_delays: Vec<u32>, pub speed: u32 }
```

### type:PxlIcoDirectoryCase

- **Owner:** PXL

```rust
/// An ICO file with its directory of entries (AC-PXL-643.1).
pub struct PxlIcoDirectoryCase { pub bytes: Vec<u8> }
```

### type:PxlReaderRefusalCase

- **Owner:** PXL

```rust
/// A malformed file of a format (AC-PXL-640.1).
pub struct PxlReaderRefusalCase { pub bytes: Vec<u8>, pub format: FormatId }
```

### type:PxlTgaFileCase

- **Owner:** PXL

```rust
/// A TGA file (AC-PXL-642.3).
pub struct PxlTgaFileCase { pub bytes: Vec<u8> }
```

### type:PxlFormatOperation

- **Owner:** PXL

```rust
/// The two operations of the format table (AC-PXL-640.1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlFormatOperation { OpImport, OpExport }
```

### type:PxlOtherCodec

- **Owner:** PXL

```rust
/// The codecs of other-formats.md that are neither the native file, PNG nor GIF (AC-PXL-649.1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlOtherCodec { CodecBmp, CodecJpeg, CodecTga, CodecPcx, CodecIco, CodecFli, CodecFlc, CodecSvg, CodecQoi, CodecWebp }
```

### type:PxlTgaImageType

- **Owner:** PXL

```rust
/// The TGA image types imported (AC-PXL-642.3).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlTgaImageType { TgaTypeColourMapped, TgaTypeTrueColour, TgaTypeGreyscale, TgaTypeRleColourMapped, TgaTypeRleTrueColour, TgaTypeRleGreyscale }
```
