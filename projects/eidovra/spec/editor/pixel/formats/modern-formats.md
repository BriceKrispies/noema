# QOI, WebP, CSS, FLI and FLC export, SVG options, Export for Twitter (PXL part D)

Owner: PXL (part D). Identifiers: REQ-PXL-980..986, 989, 990, AC-PXL-980.1 onward, TEST-PXL-980..986, 989, 990. REQ-PXL-987 (power-of-two sheet size) is in `sheets/requirements.md`, REQ-PXL-988 (`--noinapp`) is in `classic/part-d.md`. Decisions: ADR-1229 (format set; supersedes ADR-0493), ADR-1230 (Export for Twitter), ADR-1233 (SVG options). Shared types: `formats/types.md`.

This file closes the audit rows F05 to F09 and F14 of `docs/pixel-editor-coverage.md` (WG-6836). It adds to `other-formats.md`; the rules of `other-formats.md` §2 (common rules), §4.2 (flattening) and §7 (errors) apply here unchanged.

## 1. Verification against pixel editor

Every rule below was checked against the pixel editor's own source and release notes on 2026-12-12. Where a page or the source is silent the rule is an Eidovra decision and says so.

| Item | pixel editor behaviour found | Source |
|---|---|---|
| QOI | Load and save. RGB and RGBA only. Added in v1.3-rc1. | release notes 1.3-rc1; `src/app/file/qoi_format.cpp` |
| WebP | Load and save, animated, lossless or lossy options, loop flag. Save refuses sides above 16,383. | release notes 1.3-rc3, 1.3-rc5, 1.3.9; `src/app/file/webp_format.cpp`, `webp_options.h` |
| CSS | Save only (`onLoad` returns false). One `box-shadow` rule, one shadow per pixel. Options: pixel scale, variables, HTML file. Not in the release notes. | `src/app/file/css_format.cpp` |
| SVG | Save only (`onLoad` returns false), so pixel editor has no SVG import. Option: pixel scale. Merges equal-colour pixels into rectangles (release note 1.3.14.3). | `src/app/file/svg_format.cpp` |
| FLI, FLC | Load and save, Indexed only, always writes an FLC header. | `src/app/file/fli_format.cpp`; encoder `pixel-editor/flic` `encoder.cpp` |
| Export for Twitter | A check box in File > Export As that changes GIF delays and the last PNG pixel; an "adjust size" button. | docs page `exporting`; `src/app/ui/export_file_window.cpp`, `file/gif_format.cpp`, `file/png_format.cpp` |

SVG import is not an pixel editor feature. The format table keeps SVG import as `err:sprite.format_unsupported` for that reason, and no longer as a deliberate difference (ADR-1229).

## 2. QOI

Import and export. Specification: the QOI format version 1.0 (https://qoiformat.org/qoi-specification.pdf).

**Import.** Header: magic `qoif`, width and height (u32 big-endian, both at least 1), channels (3 or 4), colour space byte. The chunk stream is decoded as the specification states and must end with the 8-byte end marker (seven `0x00` bytes and `0x01`); a decoded pixel count different from `width * height`, a missing end marker, a header value outside range, or a size above the limits of `pxl-chunks.md` §10 is `err:sprite.format_qoi_invalid`. Bytes after the end marker are ignored with `TrailingBytes(n)`.

The sprite is RGBA, one layer, one frame. With 3 channels every pixel has alpha 255; with 4 channels alpha is read. Colour space byte 0 gives colour profile `Srgb { gamma: None }`, byte 1 gives `None`, any other value leaves the profile `None` (as pixel editor does; the QOI specification calls the byte informative).

**Export.** Any colour mode: Indexed and Grayscale sprites are written as their composite colours (the TGA rule of `other-formats.md` §3.2), so QOI export never needs a colour conversion. The composite of the selected frame is encoded with the reference encoder of the QOI specification, so the bytes are fixed by the specification (the encoder has no free choice). Channels: 4 when any pixel of the composite has alpha below 255, else 3 (Eidovra decision; pixel editor decides from the layer structure). Colour space byte: 0 when the sprite colour profile is `Srgb`, else 1 (the pixel editor's rule). A multi-frame selection uses the sequence rule of `png-gif.md` §6.4.

## 3. WebP

Import and export of still and animated WebP. Specification: the WebP container and the VP8 and VP8L bitstreams (RFC 9649).

### 3.1 Import

- Container: simple lossy (`VP8 `), simple lossless (`VP8L`), and extended (`VP8X`, with `ALPH`, `ANIM`, `ANMF`). A file that is not a valid RIFF `WEBP` container, with a canvas side of 0 or above 16,383, or whose bitstream is invalid is `err:sprite.format_webp_invalid`. Unknown chunks are skipped and counted in `chunks_skipped`; `EXIF`, `XMP ` and `ICCP` are skipped, and `ICCP` records `IccProfileDropped`.
- Sprite: RGBA, one layer, canvas size from the container. A still image has one frame. An animation has one frame per `ANMF`; each frame is the full canvas after the animation's blend and dispose rules are applied, as the reference animation decoder composes it (the canvas starts transparent; the `ANIM` background colour is ignored, as the pixel editor's loader ignores it).
- Duration: the `ANMF` duration in milliseconds. 0 is stored as 1 ms with `FrameDurationRaised`. A value above 65,535 is stored as 65,535 with `WebpDelayClamped(frame)`.
- The loop count is not imported (the pixel editor's loader does not read it); the export option `webp.loop_forever` defaults to true.
- `ImportReport.webp_kind` records the kind of the file for the remembered export options of the document: `Lossy` for a file whose image data are all `VP8 `, `Lossless` for all `VP8L`, else `Simple`.

### 3.2 Export

Options (`WebpOptions`, `formats/types.md` §2.2). The image of each selected frame is the RGBA composite of the frame. Frames follow the frame selection and direction of `png-gif.md` §6.1. The timestamp of a frame is the sum of the durations of the frames before it, in milliseconds, with no rounding.

- Types. `Simple` and `Lossless` both encode losslessly; `Simple` always uses compression 6 and hint `Default`. `Lossy` uses `quality` and `preset`.
- Lossless encoding preserves alpha and the RGB values of every pixel with alpha above 0; the RGB values of pixels with alpha 0 are written as 0 (the reference encoder does the same when its `exact` flag is off, which pixel editor does not set).
- Lossy encoding stores alpha losslessly (`ALPH` chunk) and RGB as VP8 at `quality`.
- One selected frame gives a still image (no `ANIM` or `ANMF`). Several give `VP8X` with `ANIM` and one `ANMF` per frame; the animation loop count is 0 (forever) when `webp.loop_forever` is true and 1 when false.
- A canvas side above 16,383 is `err:sprite.export_size_limit`.
- The bytes of the `Lossy` type are produced by the VP8 encoder of §3.3, a pure deterministic encoder written in Noema and emitted as Rust (decided by the owner 2026-12-12 as recommended; ADR-1229). The criteria of §3 compare decoded pixels and container fields, not bytes, except AC-PXL-982.5, which fixes the bytes for one input.

### 3.3 The lossy VP8 encoder

The encoder is a Noema definition set in the codec crate of the core (`formats/index.md`: pure, no I/O, no clock, no random source, integer arithmetic only, so it builds for native and wasm32 and needs no native library). It writes the `VP8 ` bitstream of RFC 9649 (RFC 6386) for the colour of each frame and a lossless `ALPH` chunk for its alpha. The decoder side is the pinned WebP decoder; the encoder shares no code with it.

**Determinism rule.** The output bytes are a function of (the RGBA pixels of the frame, `webp.quality`, `webp.preset`) alone. Every choice below is by integer arithmetic; ties are resolved to the lowest mode number, the lowest coefficient position and the lowest segment index; macroblocks are visited in raster order; there is no search that depends on thread timing, no floating point, no hash-map iteration order. The same input gives the same bytes on every target (AC-PXL-982.5).

**Pipeline.**

1. Colour. Pixels with alpha 0 take, for the purpose of coding, the rounded mean RGB of the pixels of their 16 by 16 macroblock with alpha above 0 (128, 128, 128 when there is none); the decoded RGB of alpha-0 pixels is not compared by any criterion. RGB is converted to YUV 4:2:0 with the integer BT.601 limited-range formulas of RFC 6386 usage (`Y = (16839 R + 33059 G + 6420 B + 1,081,344 + 32,768) >> 16`, `U = (-9719 R - 19081 G + 28800 B + 8,421,376 + 32,768) >> 16`, `V = (28800 R - 24116 G - 4684 B + 8,421,376 + 32,768) >> 16`). Each chroma sample starts as the rounded mean of the 2 by 2 source samples (edge pixels replicated). When `quality >= 90`, two refinement passes follow: for each chroma sample in raster order, `U` then `V` is moved by at most 4 steps of 1, to the value that minimises the sum of squared RGB errors of its four pixels (alpha above 0 only) after the inverse conversion, ties to the smaller value. The refinement is part of the encoder and is what lets quality 100 meet AC-PXL-982.2 on hard-edged pixel art.
2. Quantiser. `qidx = (127 (100 - quality) + 50) / 100` (integer division), the base index of the 128-entry `dc_qlookup` and `ac_qlookup` tables of RFC 6386 §14.1. This linear map is Eidovra's, not libwebp's curve; quality 100 gives index 0 (step 4), quality 0 gives index 127. The chroma DC index is the same, with the RFC limit of 132 on the chroma DC step; the second-order (Y2) steps use the RFC factors (DC times 2, AC times 155 / 100 with a minimum of 8).
3. Presets. `preset` sets four numbers: `sns` (segment spread), `filter` (loop-filter strength), `sharp` (filter sharpness) and `segments`.

| Preset | `sns` | `filter` | `sharp` | `segments` |
|---|---|---|---|---|
| Default | 50 | 60 | 0 | 4 |
| Picture | 80 | 35 | 4 | 4 |
| Photo | 80 | 30 | 3 | 4 |
| Drawing | 25 | 10 | 6 | 4 |
| Icon | 0 | 0 | 0 | 4 |
| Text | 0 | 0 | 0 | 2 |

4. Segments. With `sns = 0` the frame has one segment. Otherwise the macroblocks are ranked by activity (the sum of absolute differences of the luma from its 16 by 16 mean, ties by raster position) and split into `segments` groups of near-equal size, group 0 the flattest. Segment `s` uses `clamp(qidx + ((2 s - (segments - 1)) * sns + 12) / 25, 0, 127)`; flat areas get finer steps. The segment map is coded with probabilities computed from the counts.
5. Prediction and mode choice. Every macroblock is intra coded as the RFC prescribes: 16 by 16 luma with one of DC, V, H, TM or sixteen 4 by 4 luma blocks with the ten sub-block modes, and one 8 by 8 chroma mode of DC, V, H, TM. Prediction uses the unfiltered reconstruction of the encoder, which is bit-exact to the decoder's. Each candidate costs `SSE + lambda * bits`, with `lambda = (step_ac * step_ac * 3) >> 3` and `bits` the cost from the probability tables (fixed-point 1/256 bit units); the lowest cost wins. The 4 by 4 split is taken only when its total cost is lower than the best 16 by 16 cost by at least `lambda * 4`.
6. Transform and quantisation. The forward transform is the integer DCT and Walsh-Hadamard transform of the RFC reference encoder. A coefficient `c` with step `d` gives the level `sign(c) * ((3 |c| + d) / (3 d))` (dead-zone rounding offset one third), clamped to 2,047 in magnitude. Dequantisation, inverse transform and reconstruction are the decoder's, exactly.
7. Entropy coding. One token partition. A first pass collects token counts per (block type, band, context, node); the coefficient probabilities are the RFC defaults where an update would not save bits, else the counts' optimal probabilities (8-bit, clamped to 1..=254) with the update flag, the saving test being the RFC's cost of signalling. The macroblock-skip flag is on with a probability from the counts; mode probabilities are the RFC fixed key-frame ones. The boolean coder is the RFC's, byte for byte.
8. Loop filter. Normal filter, level `min(63, (filter * 63 / 100) * qidx / 127)` (0 turns the filter off), sharpness `sharp`; no per-segment or per-mode adjustments. The encoder does not filter its own reconstruction (VP8 predicts from unfiltered pixels).
9. Alpha. If every alpha is 255 there is no `ALPH` chunk. Otherwise `ALPH` has pre-processing 0, filtering 0 (none) and compression 1: the alpha plane as the green channel of a VP8L bitstream written by the lossless encoder of `Lossless` type at its compression 6. Alpha is exact.
10. Container. A still image is a simple `VP8 ` file, or `VP8X` with `ALPH` and `VP8 ` when alpha is not all 255; frames of an animation are `ANMF` chunks that each hold `ALPH` (when needed) and `VP8 `, with blend and dispose both set to the values the lossless path uses (§3.2 container rules; no sub-rectangle: every frame covers the canvas).

**Bounds.** The frame side is at most 16,383 (`err:sprite.export_size_limit` above, §3.2); the macroblock count is `ceil(w / 16) * ceil(h / 16)`; the token partition must stay below 2^19 bytes per macroblock row of 16,383 pixels by the VP8 limit, and the first partition below 2^19 bytes (the format's limit); the encoder allocates at most 40 bytes per pixel of the frame plus 1 MiB, in one pass of work proportional to the macroblock count times a constant (no iterative rate-control loop: one encoding pass per frame, no retry for a target size). A frame whose first partition would exceed the format limit is refused with `err:sprite.export_size_limit`.

**What the criteria bind.** AC-PXL-982.2 (PSNR at least 40 dB at quality 100 over the pixels with alpha above 0, exact alpha) is the acceptance bar of this encoder; it is not relaxed, and a stratum it cannot meet is a defect of the parameters above, to be changed here. The numbers above are Eidovra's own; no criterion requires equality with libwebp's bytes.

## 4. CSS (export only)

CSS is written, never read: `err:sprite.format_unsupported` for an import (the pixel editor's loader also refuses). The file is one `box-shadow` rule that draws the image, one shadow per pixel.

Options (`ExportOptions`, `formats/types.md` §2): `pixel_scale` `S` (default 1, `1..=10000`), `css_gutter` `G` (default 0, `0..=10000`; the pixel editor's code supports a gutter but offers no control for it, so its value is always 0 there), `css_with_variables` (default false), `css_generate_html` (default false). Let `M = S + G`.

The image is the composite of the selected frame in the sprite's own colour mode. A pixel is included when: RGBA or Grayscale, its alpha is above 0; Indexed, its index is not the transparent index `t`. Pixels are visited row by row from the top, left to right.

Colour text `C`: an opaque colour is `#RRGGBB` in uppercase hexadecimal; any other is `rgba(R, G, B, A)` with `R`, `G`, `B` in decimal and `A` the alpha as `a / 255` rounded half to even to six decimal digits and written with exactly six digits after the decimal point (`0.501961`). pixel editor writes `A` as the raw integer 0 to 255, which is not valid CSS (a browser clamps it to 1); Eidovra writes the valid value (decision, recorded in the ledger; a conformance run against pixel editor differs on translucent pixels only).

Plain form (`css_with_variables` false), with `\t` a tab and `\n` a line feed:

```text
.pixel-art {\n
\tposition: relative;\n
\ttop: 0;\n
\tleft: 0;\n
\theight: {S}px;\n
\twidth: {S}px;\n
\tbox-shadow:\n
{list};\n
}\n
```

`{list}` is, for the included pixel number `k` at column `x`, row `y`: the text `"\n"` when `k` is 0 and `",\n"` otherwise, then `\t{x*M}px {y*M}px {C}`. The empty line after `box-shadow:` is part of the format. With no included pixel the list is empty.

Variable form (`css_with_variables` true): first

```text
:root {\n
\t--blur: 0px;\n
\t--spread: 0px;\n
\t--pixel-size: {S}px;\n
\t--gutter-size: {G}px;\n
\t--shadow-mult: calc(var(--gutter-size) + var(--pixel-size));\n
```

then, for an Indexed sprite only, 256 lines `\t--color-{i}: {C};\n` for `i` in 0 to 255 (entries at or above the palette size are `#000000`), then `}\n\n`. The rule is the plain rule with `\theight: var(--pixel-size);\n\twidth: var(--pixel-size);\n` in place of the two size lines, and the shadow text `\tcalc({x}*var(--shadow-mult)) calc({y}*var(--shadow-mult)) var(--blur) var(--spread) {V}` where `{V}` is `{C}` for RGBA and Grayscale and `var(--color-{i})` for Indexed.

HTML file (`css_generate_html` true): a second output named `{css file name}.html` (the CSS name with `.html` appended), containing exactly

```text
<html><head><link rel="stylesheet" media="all" href="{name}"></head><body><div class="pixel-art"></div></body></html>
```

where `{name}` is the CSS file name without directory, with `&`, `<`, `>` and `"` replaced by `&amp;`, `&lt;`, `&gt;` and `&quot;` (pixel editor writes the full path unescaped; the name only is portable and cannot break out of the attribute: decision). Both files are written by the one `cmd:export.write` request under the capability check of that request, so no path outside the chosen destination is written.

A multi-frame selection uses the sequence rule of `png-gif.md` §6.4 (one CSS file per frame, and one HTML file per CSS file).

## 5. FLI and FLC export

Export of FLI and FLC (import is `other-formats.md` §5). Both format ids write the same bytes, an FLC file (magic `0xAF12`) as the pixel editor's encoder does ("always as FLC file"); the file extension `.fli` or `.flc` is the caller's choice.

Requirements: the sprite must be Indexed, else `err:sprite.export_colour_mode_unsupported` (no quantisation, ADR-0492, the rule of GIF and PCX). The palette has 1 to 256 entries, else `err:sprite.export_palette_size`. Width and height are 1 to 65,535, else `err:sprite.export_size_limit`. Frames are the selected frames in the order of direction (`png-gif.md` §6.1), each the Indexed composite of the frame. Indices are written as they are; FLI has no transparency, so a pixel of the transparent index shows the palette colour of that index (as in pixel editor).

Header (128 bytes, little-endian): file size (u32), magic `0xAF12`, frame count (u16), width, height, depth 8, flags 0, speed (u32, milliseconds), then zero bytes except the offsets of the first and second frame at byte 80 and 84 (u32 each; the second is 0 for a one-frame file).

Speed `P` (decision of the pixel editor's encoder): when every selected frame has the same duration, `P` is that duration; otherwise `P` is the greatest of 1000, 100, 10 and 1 that is at most the shortest duration. A frame of duration `d` is written `max(1, d div P)` times in a row. A frame whose `d` is not a multiple of `P` records `FlcDurationQuantised(frame)`, because its written duration `copies * P` differs. The header frame count is the sum of the copies and must be at most 65,535, else `err:sprite.export_size_limit`.

Frame records (type `0xF1FA`): the first frame carries one colour chunk (type 4, `COLOR_256`, 256 entries, the palette padded with `(0, 0, 0)`, one packet of 256 colours, 8-bit values) and one byte-run chunk (type 15). Every later frame carries one delta chunk (type 7, `DELTA_FLC`) that turns the previous displayed frame into the frame, or a byte-run chunk when that is shorter (ties: delta); a frame equal to the previous one has a delta chunk with zero lines. After the last frame one more frame record, the ring frame, is written; it is the delta back to the first frame and is not counted in the header. Byte-run lines use packets of at most 127 with a repeat packet for any run of 3 or more equal bytes. Delta lines use, per changed line, packets of a skip count and a signed pixel count, with an unchanged gap of 3 pixels or fewer joined into the packet. The choice of packets is an Eidovra decision (the pixel editor's encoder differs in detail); the criterion is the decoded frames (AC-PXL-984.1).

## 6. SVG export options and SVG import

SVG import is not an pixel editor feature (§1) and is not offered. `other-formats.md` §6 gains the following (ADR-1233). Option `pixel_scale` `S` (default 1, `1..=10000`) multiplies every coordinate, every size and the `width`, `height` and `viewBox` of the document. Equal-colour pixels are merged into rectangles by the greedy rule of pixel editor 1.3.14.3: visiting pixels row by row, an unprocessed included pixel starts a rectangle that takes the longest run of unprocessed pixels of the same colour and alpha to its right, then grows downward row by row while the whole row segment is unprocessed and of that colour; the pixels covered are marked processed. The rectangle count limit of `other-formats.md` §6 (1,000,000, `err:sprite.export_size_limit`) counts rectangles.

## 7. Export for Twitter

Option `for_twitter` (default false), honoured for the formats `Png` and `Gif` (single images, sequences and split outputs); any other output with `for_twitter` true is `err:sprite.export_option_unsupported`. pixel editor shows the box for every format and applies it to those two only; the refusal makes the ignored case visible (decision). The option changes the output as follows, and nothing else.

- GIF. After the rounding of `png-gif.md` §5.3 gives each frame's delay `cs`, every frame's delay becomes `max(2, cs)` centiseconds, and the last frame written (after direction) becomes `max(2, cs div 4)`, using its `cs` from §5.3. the pixel editor's source states the reason: the last frame must be a quarter of its duration, and delays must be at least 2, for the Twitter GIF-to-video conversion. Frames whose written delay differs from `ms / 10` are listed in `ExportReport.duration_roundings`.
- PNG. The image passed to the PNG encoder (`export/raster-maps.md` §2.0) always has an alpha channel: an Indexed sprite is composited to `Rgba8` instead of `Indexed8`; RGBA and Grayscale are `Rgba8` and `GrayAlpha8` as usual. When every pixel of the image has alpha 255, the pixel at the bottom right (`x = w - 1`, `y = h - 1`) is written with alpha 254, so that the image is not treated as opaque and converted to a JPEG. Any image with a pixel of alpha below 255 is written unchanged.
- Dialog size hint. Let `f` be the least integer from 1 to 10 for which `canvas_width * f >= 240` and `canvas_height * f >= 240`, or 10 when none is. When `for_twitter` is on and the export scale is below `f`, the dialog shows a button that sets the scale to `f` (`ScaleFactor { num: f, den: 1 }`); the button's label states `100 * f` percent.

## 8. Errors and warnings added by this file

| Code or warning | When |
|---|---|
| `err:sprite.format_qoi_invalid` | bad magic, header value out of range, stream longer or shorter than the pixel count, missing end marker, size above the limits (§2) |
| `err:sprite.format_webp_invalid` | not a valid WebP container or bitstream, canvas side 0 or above 16,383 (§3.1) |
| `err:sprite.export_pixel_scale_range` | `pixel_scale` outside `1..=10000` or `css_gutter` above 10,000; detail `option` |
| `err:sprite.export_webp_range` | `webp.compression` above 9 or `webp.quality` above 100; detail `option` |
| `WebpDelayClamped(frame)` (warning) | a WebP frame duration above 65,535 ms stored as 65,535 |
| `FlcDurationQuantised(frame)` (warning) | an FLC export frame whose duration is not a multiple of the header speed |

Codes used from other files: `err:sprite.format_unsupported` (CSS import, SVG import), `err:sprite.export_size_limit` (WebP side, FLC size, copies, SVG rectangles), `err:sprite.export_colour_mode_unsupported`, `err:sprite.export_palette_size`, `err:sprite.export_option_unsupported`.

## 9. Requirements and acceptance criteria

### REQ-PXL-980 — QOI

- **Statement:** QOI files import as RGBA with the colour profile of their colour space byte, export is the reference encoding of the composite, and bad files return `err:sprite.format_qoi_invalid`.
- **Priority:** must

#### AC-PXL-980.1 — Import mapping

- **Criterion:** For 1,000 generated QOI files over channels 3 and 4 and colour space bytes 0 and 1, the imported pixels equal the pixels of the reference decoder of the QOI specification, alpha is 255 for 3 channels, and the colour profile is `Srgb` for byte 0 and `None` for byte 1. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_qoi_file_case,
        holds(pxl.flat_pixels(fmt.imported_sprite(Qoi(), bytes(F))) == qoi.reference_decode(bytes(F)))
        & (holds(qoi.channels(bytes(F)) == 3) => holds(qoi.all_alpha_255(fmt.imported_sprite(Qoi(), bytes(F)))))
        & holds(colour_profile(fmt.imported_sprite(Qoi(), bytes(F))) == qoi.profile_of_byte(qoi.colour_space(bytes(F))))).
evidence := sampled(gen.QoiFile, 1000).
```

#### AC-PXL-980.2 — Export bytes

- **Criterion:** For 500 generated sprites over the three colour modes, the export bytes equal the bytes of the reference encoder of the QOI specification applied to the composite, with 4 channels exactly when a pixel has alpha below 255 and the colour space byte 0 exactly when the sprite profile is `Srgb`. Zero differing bytes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, sprites(colour_mode_any()))].
do := [fmt.export_bytes(Qoi(), S)].
golden := qoi.reference_encode(pxl.flattened(S), qoi.channels_for(pxl.flattened(S)), qoi.space_byte_for(S)).
tolerance := exact.
expect := [fmt.export_bytes(Qoi(), S) == qoi.reference_encode(pxl.flattened(S), qoi.channels_for(pxl.flattened(S)), qoi.space_byte_for(S))].
```

#### AC-PXL-980.3 — Round trip

- **Criterion:** For 500 RGBA sprites, import(export(s)) equals s on every pixel, including the RGB values of pixels with alpha 0. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Rgba())))].
forward := [fmt.export(Qoi(), S)].
backward := [fmt.roundtrip(Qoi(), S)].
expect := [pxl.flat_pixels(fmt.roundtrip(Qoi(), S)) == pxl.flat_pixels(S)].
```

#### AC-PXL-980.4 — Refusal

- **Criterion:** For 1,000 mutated QOI files that break the magic, a header value, the stream length or the end marker, the import returns `err:sprite.format_qoi_invalid`. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl_qoi_refusal_case,
        holds(fmt.import(Qoi(), bytes(R)) == Err("sprite.format_qoi_invalid"))).
evidence := sampled(gen.QoiRefusal, 1000).
```

### REQ-PXL-981 — WebP import

- **Statement:** WebP files import as RGBA with one frame per animation frame, durations in milliseconds, and the kind of the file recorded.
- **Priority:** must

#### AC-PXL-981.1 — Frames

- **Criterion:** For 200 generated WebP files (still and animated; lossy and lossless; with and without alpha) the imported frames equal the frames of the reference animation decoder, canvas size and frame count equal the container's. Zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, webp_files(still_and_animated(), lossy_and_lossless(), alpha_both()))].
do := [fmt.decoded_frames(WebP(), F)].
golden := webp.reference_decode_frames(F).
tolerance := exact.
expect := [fmt.decoded_frames(WebP(), F) == webp.reference_decode_frames(F), canvas_size(fmt.imported_sprite(WebP(), F)) == webp.canvas_size(F)].
```

#### AC-PXL-981.2 — Durations

- **Criterion:** For 1,000 generated animations with frame durations 0 to 16,777,215 ms, every stored duration is the container duration, 1 with `FrameDurationRaised` for 0, and 65,535 with `WebpDelayClamped` for a value above 65,535. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, pxl_webp_animation_case,
        holds(fmt.frame_durations(WebP(), bytes(A)) == array.map(webp.durations(bytes(A)), D => (D == 0 -> 1 ; (D > 65535 -> 65535 ; D))))
        & holds(array.count(warnings(fmt.import_report(WebP(), bytes(A))), W => W == FrameDurationRaised(0)) == array.count(webp.durations(bytes(A)), D => D == 0))
        & holds(array.count(warnings(fmt.import_report(WebP(), bytes(A))), W => W == WebpDelayClamped(0)) == array.count(webp.durations(bytes(A)), D => D > 65535))).
evidence := sampled(gen.WebpAnimation, 1000).
```

#### AC-PXL-981.3 — Kind and refusal

- **Criterion:** For 300 generated files the recorded kind is `Lossy` when all image data are VP8, `Lossless` when all are VP8L and `Simple` otherwise; for 1,000 mutated files that break the container, a bitstream or the canvas size (0 or above 16,383) the import returns `err:sprite.format_webp_invalid`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, pxl_webp_file_case,
        holds(webp_kind(fmt.import_report(WebP(), bytes(F))) == webp.kind_of_chunks(bytes(F))))
    & all(R, pxl_webp_refusal_case,
        holds(fmt.import(WebP(), bytes(R)) == Err("sprite.format_webp_invalid"))).
evidence := [sampled(gen.WebpFile, 300), sampled(gen.WebpRefusal, 1000)].
```

### REQ-PXL-982 — WebP export

- **Statement:** WebP export writes a still image for one frame and an animation for several, lossless types reproduce the pixels, the lossy type is within a stated fidelity, and options outside their range are refused.
- **Priority:** must

#### AC-PXL-982.1 — Lossless round trip

- **Criterion:** For 500 sprites over the three colour modes, 1 to 16 frames, exported as `Simple` and as `Lossless` at every compression 0 to 9, the import equals the composite of each frame on every pixel with alpha above 0 and in alpha for every pixel; pixels with alpha 0 decode to `(0, 0, 0, 0)`; frame durations are equal in milliseconds. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode_any(), frame_count(1, 16))), webp_types(Simple(), Lossless()), compression(0, 9)].
forward := [fmt.export(WebP(), S)].
backward := [fmt.roundtrip(WebP(), S)].
expect := [webp.pixels_equal_except_rgb_at_alpha_0(fmt.roundtrip(WebP(), S), pxl.flattened_frames(S)), webp.alpha_0_decodes_to_zero(fmt.roundtrip(WebP(), S)), fmt.frame_durations_of(fmt.roundtrip(WebP(), S)) == pxl.frame_durations(S)].
```

#### AC-PXL-982.2 — Lossy fidelity

- **Criterion:** For 200 generated sprites exported as `Lossy` at quality 100, the peak signal-to-noise ratio of the decoded RGB over the pixels with alpha above 0 against the composite is at least 40 dB, and the decoded alpha equals the composite alpha on every pixel. Zero images below the threshold or with an alpha difference.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [generated(200, sprites(colour_mode_any())), webp_type(Lossy()), quality(100)].
do := [fmt.export(WebP(), S)].
golden := pxl.flattened(S).
tolerance := psnr_db_at_least(40.0).
expect := [image.psnr_db_opaque_rgb(fmt.decoded_pixels(WebP(), S), pxl.flattened(S)) >= 40.0, image.alpha_equal(fmt.decoded_pixels(WebP(), S), pxl.flattened(S))].
```

#### AC-PXL-982.3 — Container

- **Criterion:** For 500 generated exports, one selected frame gives a file with no `ANIM` and no `ANMF`; `n > 1` frames give `ANIM` with loop count 0 when `webp.loop_forever` is true and 1 when false, and `n` `ANMF` chunks whose durations equal the frame durations in order of direction; a canvas side of 16,384 returns `err:sprite.export_size_limit`, and 16,383 succeeds. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl_webp_export_case,
        (holds(frame_count(E) == 1) => holds(\+ webp.has_animation_chunks(fmt.export_bytes(WebP(), sprite(E)))))
        & (holds(frame_count(E) > 1)
           => (holds(webp.loop_count(fmt.export_bytes(WebP(), sprite(E))) == (loop_forever(E) -> 0 ; 1))
               & holds(webp.anmf_durations(fmt.export_bytes(WebP(), sprite(E))) == pxl.frame_durations_in_order(sprite(E)))))
        & holds(fmt.export_side_result(WebP(), 16384) == Err("sprite.export_size_limit"))
        & holds(fmt.succeeds_export_side(WebP(), 16383))).
evidence := sampled(gen.WebpExport, 500).
```

#### AC-PXL-982.4 — Options

- **Criterion:** `webp.compression` 0 to 9 and `webp.quality` 0 to 100 succeed, and every value above returns `err:sprite.export_webp_range`; a non-default `compression` or `image_hint` with a type other than `Lossless`, or a non-default `quality` or `preset` with a type other than `Lossy`, returns `err:sprite.export_option_unsupported`. Zero exceptions over the full range of each value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, u8,
        (holds(V =< 9) => holds(fmt.succeeds_export_webp_compression(V)))
        & (holds(V > 9) => holds(fmt.export_webp_compression_result(V) == Err("sprite.export_webp_range")))
        & (holds(V =< 100) => holds(fmt.succeeds_export_webp_quality(V)))
        & (holds(V > 100) => holds(fmt.export_webp_quality_result(V) == Err("sprite.export_webp_range"))))
    & all(T, pxl_webp_option_mismatch_case,
        holds(fmt.export(WebP(), sprite(T), options(T)) == Err("sprite.export_option_unsupported"))).
evidence := [exhaustive, sampled(gen.WebpOptionMismatch, 500)].
```

#### AC-PXL-982.5 — Lossy determinism

- **Criterion:** For 200 generated exports as `Lossy`, the bytes written on the native target and on the wasm32 target are equal, and two exports of the same sprite with the same options are equal; the bytes of the frame depend on no option other than `quality` and `preset`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl_webp_export_case,
        holds(fmt.export_bytes_on(Native(), WebP(), sprite(E), options(E)) == fmt.export_bytes_on(Wasm32(), WebP(), sprite(E), options(E)))
        & holds(fmt.export_bytes(WebP(), sprite(E)) == fmt.export_bytes(WebP(), sprite(E)))).
evidence := sampled(gen.WebpExport, 200).
```

### REQ-PXL-983 — CSS export

- **Statement:** CSS export writes the text of §4 exactly, with the options of §4, and CSS import is refused.
- **Priority:** must

#### AC-PXL-983.1 — Text

- **Criterion:** For 200 generated sprites over the three colour modes with pixel alpha 0 or 255 only, at `pixel_scale` 1, 2 and 10, with and without variables, the export bytes equal the text of §4 and equal the CSS written by pixel editor 1.3.18 for the same sprite and options. Zero differing bytes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, sprites(colour_mode_any(), alpha_values(0, 255))), pixel_scale(1, 2, 10), css_with_variables(false, true)].
do := [fmt.export_bytes(Css(), S)].
golden := css.pixel-editor_reference_text(S).
tolerance := exact.
expect := [fmt.export_bytes(Css(), S) == css.pixel-editor_reference_text(S), fmt.export_bytes(Css(), S) == css.reference_text(S)].
```

#### AC-PXL-983.2 — Translucent colours

- **Criterion:** For every alpha 1 to 254, the text of `A` has exactly six decimal digits and is within `2.6e-4` of `a / 255` in the sense that `round_half_even(A * 255)` returns `a`; alpha 255 gives `#RRGGBB`. Zero exceptions.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, u8,
        (holds(A >= 1 and A =< 254)
         => (holds(css.alpha_digits(A) == 6) & holds(math.round_half_even_div(css.alpha_millionths(A) * 255, 1000000) == A)))
        & (holds(A == 255) => holds(css.colour_text_is_hex(A)))).
evidence := exhaustive.
```

#### AC-PXL-983.3 — HTML file and import

- **Criterion:** With `css_generate_html` true the export has two outputs, the second named `{css name}.html` with the content of §4 and the name escaped as stated, for 200 generated names containing `&`, `<`, `>` and `"`; with it false there is one output. An import of CSS returns `err:sprite.format_unsupported`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, pxl_css_name_case,
        holds(css.outputs(N, true) == [css.name(N), str.concat(css.name(N), ".html")])
        & holds(css.html_text(N) == str.concat("<html><head><link rel=\"stylesheet\" media=\"all\" href=\"", str.concat(css.escaped_name(N), "\"></head><body><div class=\"pixel-art\"></div></body></html>")))
        & holds(array.len(css.outputs(N, false)) == 1)
        & holds(fmt.import(Css(), bytes(N)) == Err("sprite.format_unsupported"))).
evidence := sampled(gen.CssName, 200).
```

### REQ-PXL-984 — FLI and FLC export

- **Statement:** FLI and FLC export writes the FLC file of §5 for an Indexed sprite, with the speed and frame repetition of §5, and refuses other sprites.
- **Priority:** must

#### AC-PXL-984.1 — Decoded frames

- **Criterion:** For 500 Indexed sprites with 1 to 64 frames, import(export(s)) has, for every written frame, the composite colours of the sprite frame, in order, each frame repeated `max(1, d div P)` times. Zero differing pixels.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(colour_mode(Indexed()), palette_entries(1, 256), frame_count(1, 64)))].
forward := [fmt.export(Flc(), S)].
backward := [fmt.roundtrip(Flc(), S)].
expect := [pxl.flat_frames(fmt.roundtrip(Flc(), S)) == flc.expanded_frames(S), fmt.export_bytes(Fli(), S) == fmt.export_bytes(Flc(), S)].
```

#### AC-PXL-984.2 — Header and speed

- **Criterion:** For 1,000 generated duration lists of 1 to 64 durations of 1 to 65,535 ms, the header speed is the common duration when all are equal and otherwise the greatest of 1000, 100, 10 and 1 that is at most the shortest duration; the header frame count is the sum of `max(1, d div P)`; the magic is `0xAF12`; the file holds one more frame record than the header counts; `FlcDurationQuantised` is recorded for exactly the frames with `d` not a multiple of `P`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, pxl_flc_duration_case,
        holds(flc.header_speed(fmt.export_bytes(Flc(), sprite(L))) == flc.speed_rule(durations(L)))
        & holds(flc.header_frames(fmt.export_bytes(Flc(), sprite(L))) == flc.copy_total(durations(L)))
        & holds(flc.magic(fmt.export_bytes(Flc(), sprite(L))) == 44818)
        & holds(flc.frame_records(fmt.export_bytes(Flc(), sprite(L))) == flc.copy_total(durations(L)) + 1)
        & holds(array.count(warnings(fmt.export_report(Flc(), sprite(L))), W => W == FlcDurationQuantised(0)) == flc.quantised_count(durations(L)))).
evidence := sampled(gen.FlcDurations, 1000).
```

#### AC-PXL-984.3 — Refusals

- **Criterion:** For 500 RGBA and Grayscale sprites the export returns `err:sprite.export_colour_mode_unsupported`; an Indexed sprite with 257 palette entries returns `err:sprite.export_palette_size`; a width or height of 65,536 and a copy total of 65,536 return `err:sprite.export_size_limit`. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(colour_mode(S) == Rgba() or colour_mode(S) == Grayscale())
        => holds(fmt.export(Flc(), S) == Err("sprite.export_colour_mode_unsupported")))
    & holds(fmt.export(Flc(), pxl.indexed_sprite_with_palette(257)) == Err("sprite.export_palette_size")
            and fmt.export(Flc(), pxl.indexed_sprite_of_size(65536, 1)) == Err("sprite.export_size_limit")
            and fmt.export(Flc(), pxl.indexed_sprite_with_copy_total(65536)) == Err("sprite.export_size_limit")).
evidence := [sampled(gen.RgbaOrGrayscaleSprite, 500), concrete].
```

### REQ-PXL-985 — SVG options

- **Statement:** SVG export merges equal pixels into rectangles by the rule of §6 and honours `pixel_scale`; SVG import is refused because pixel editor has none.
- **Priority:** must

#### AC-PXL-985.1 — Scale and merge

- **Criterion:** For 500 generated sprites at `pixel_scale` 1 to 8, reading the rectangles back with the rect reader of `other-formats.md` AC-PXL-646.2 (coordinates divided by the scale) gives the flattened composite, the rectangle list equals the greedy rule of §6 applied to the composite, and `width`, `height` and `viewBox` are the canvas size times the scale. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, pxl_svg_scale_case,
        holds(svg.rect_reader_scaled(fmt.export_bytes(Svg(), sprite(S)), scale(S)) == pxl.flattened(sprite(S)))
        & holds(svg.rect_list(fmt.export_bytes(Svg(), sprite(S)), scale(S)) == svg.greedy_rects(pxl.flattened(sprite(S))))
        & holds(svg.document_size(fmt.export_bytes(Svg(), sprite(S))) == svg.scaled_canvas(sprite(S), scale(S)))).
evidence := sampled(gen.SvgScale, 500).
```

#### AC-PXL-985.2 — Import refusal

- **Criterion:** An import of `Svg` returns `err:sprite.format_unsupported` for 100 generated files. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl_import_request_case,
        holds(cmd:sprite.import(sprite_import_request(Svg(), source(R), project(R), options(R)), state(R)) == Err("sprite.format_unsupported"))).
evidence := sampled(gen.ImportRequestOfFormat, 100).
```

### REQ-PXL-986 — Export for Twitter

- **Statement:** With `for_twitter`, GIF delays and the last PNG pixel follow §7, other outputs refuse the option, and the dialog hint follows §7.
- **Priority:** must

#### AC-PXL-986.1 — GIF delays

- **Criterion:** For every delay 1 to 6,553 centiseconds as `cs` of §5.3 and for animations of 1 to 20 frames, every written delay is `max(2, cs)` except the last frame, which is `max(2, cs div 4)`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, u16,
        holds(C >= 1 and C =< 6553)
        => (holds(gif.twitter_delay(C, false) == math.max(2, C))
            & holds(gif.twitter_delay(C, true) == math.max(2, C / 4)))).
evidence := exhaustive.
```

#### AC-PXL-986.2 — PNG pixel

- **Criterion:** For 500 generated images, the exported PNG has an alpha channel; when every pixel has alpha 255 the bottom-right pixel has alpha 254 and every other pixel is unchanged; when some pixel has alpha below 255 no pixel changes; an Indexed sprite is encoded as `Rgba8`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl_twitter_png_case,
        holds(png.has_alpha(png.twitter_image(image(I))))
        & (holds(png.all_opaque(image(I)))
           => (holds(png.alpha_at(png.twitter_image(image(I)), png.last_x(image(I)), png.last_y(image(I))) == 254)
               & holds(png.same_except_last(png.twitter_image(image(I)), image(I)))))
        & (holds(\+ png.all_opaque(image(I))) => holds(png.twitter_image(image(I)) == png.with_alpha(image(I))))).
evidence := sampled(gen.TwitterPngCase, 500).
```

#### AC-PXL-986.3 — Refusal and size hint

- **Criterion:** For each output format other than `Png` and `Gif`, `for_twitter` true returns `err:sprite.export_option_unsupported`. For every canvas width and height 1 to 300 the hint factor `f` is the least integer in 1 to 10 with both sides times `f` at least 240 (10 when none), the button shows exactly when the scale is below `f`, and pressing it sets the scale to `f`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, format_id,
        holds(F \== Png() and F \== Gif() and fmt.table_says_yes(F, OpExport()))
        => holds(fmt.export_with_for_twitter(F) == Err("sprite.export_option_unsupported")))
    & all(D, pxl_canvas_size_case,
        holds(export_dialog.twitter_factor(width(D), height(D)) == export_dialog.twitter_factor_rule(width(D), height(D)))).
evidence := [exhaustive, exhaustive].
```

### REQ-PXL-989 — Options of the added formats

- **Statement:** `pixel_scale`, `css_gutter` and the fields of `WebpOptions` are validated as `formats/types.md` §2 states, and an option that an output does not honour with a non-default value is `err:sprite.export_option_unsupported`.
- **Priority:** must

#### AC-PXL-989.1 — Ranges and honour rule

- **Criterion:** `pixel_scale` 1 to 10,000 succeeds for `Svg` and `Css` and 0 or above 10,000 returns `err:sprite.export_pixel_scale_range`; `css_gutter` 0 to 10,000 succeeds and above returns the same code; each of `pixel_scale`, `css_gutter`, `css_with_variables`, `css_generate_html`, `webp` and `for_twitter` at a non-default value for an output that does not honour it returns `err:sprite.export_option_unsupported` with detail `option` and `format`. Zero exceptions over every pair of option and format.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, pxl_added_option, all(F, format_id,
        holds(fmt.table_says_yes(F, OpExport()) and \+ fmt.honours_added_option(F, O))
        => holds(fmt.export_with_added_option(F, O) == Err("sprite.export_option_unsupported"))))
    & all(V, u32,
        (holds(V >= 1 and V =< 10000) => holds(fmt.succeeds_export_pixel_scale(V)))
        & (holds(V == 0 or V > 10000) => holds(fmt.export_pixel_scale_result(V) == Err("sprite.export_pixel_scale_range")))).
evidence := [exhaustive, sampled(gen.PixelScaleValue, 1000)].
```

### REQ-PXL-990 — Export dialog fields

- **Statement:** The export dialog of `cmd:sprite.export_file` shows the option fields of §10 for the chosen format, enables the Export for Twitter box only for `Png` and `Gif`, and remembers the options of each format for the session.
- **Priority:** should

#### AC-PXL-990.1 — Fields by format

- **Criterion:** For each of the 14 format ids the dialog shows exactly the option rows of §10 for that format and no other format option. Zero mismatches.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("export-dialog-formats", 14)].
do := [select_format(F)].
expect := [shown_option_rows(F) == export_dialog.rows_of_format(F), twitter_box_enabled(F) == (F == Png() or F == Gif())].
```

## 10. Export dialog fields

The dialog is the surface of `cmd:sprite.export_file` (`pxl-chunks.md` §8.3). Fields common to every raster format are those of `png-gif.md` §6. Fields added per format:

| Format | Option rows |
|---|---|
| `Png` | Export for Twitter |
| `Gif` | Loop, Export for Twitter |
| `Jpeg` | Quality, Background colour |
| `WebP` | Type (Simple, Lossless, Lossy), Loop, Compression and Image hint (Lossless), Quality and Preset (Lossy) |
| `Svg` | Pixel scale |
| `Css` | Pixel scale, Gutter, Use variables, Generate HTML file |
| `Qoi`, `Bmp`, `Tga`, `Ico`, `Pcx`, `Fli`, `Flc`, `Pxl` | none |

The values chosen are kept for the session per format (the remembered export options of `SessionState`, `formats/_interfaces.md`) and are not stored in a project or a preference file.

## 11. Testing

### TEST-PXL-980 — Verification of the QOI criteria

- **Verifies:** AC-PXL-980.1, AC-PXL-980.2, AC-PXL-980.3, AC-PXL-980.4
- **Method:** reference decoder and encoder of the QOI specification; round-trip property; mutation unit tests.

### TEST-PXL-981 — Verification of the WebP import criteria

- **Verifies:** AC-PXL-981.1, AC-PXL-981.2, AC-PXL-981.3
- **Method:** reference animation decoder comparison; duration unit tests; mutation tests.

### TEST-PXL-982 — Verification of the WebP export criteria

- **Verifies:** AC-PXL-982.1, AC-PXL-982.2, AC-PXL-982.3, AC-PXL-982.4, AC-PXL-982.5
- **Method:** lossless round trip, PSNR comparison, container parse, range unit tests.

### TEST-PXL-983 — Verification of the CSS criteria

- **Verifies:** AC-PXL-983.1, AC-PXL-983.2, AC-PXL-983.3
- **Method:** byte comparison with the reference product and the in-repo reference text; exhaustive alpha loop; name unit test.

### TEST-PXL-984 — Verification of the FLI and FLC export criteria

- **Verifies:** AC-PXL-984.1, AC-PXL-984.2, AC-PXL-984.3
- **Method:** round trip through the importer of `other-formats.md` §5; header unit tests; refusal tests.

### TEST-PXL-985 — Verification of the SVG option criteria

- **Verifies:** AC-PXL-985.1, AC-PXL-985.2
- **Method:** rect reader and greedy reference; refusal test.

### TEST-PXL-986 — Verification of the Export for Twitter criteria

- **Verifies:** AC-PXL-986.1, AC-PXL-986.2, AC-PXL-986.3
- **Method:** exhaustive delay loop; PNG pixel unit tests; dialog factor loop.

### TEST-PXL-989 — Verification of AC-PXL-989.1

- **Verifies:** AC-PXL-989.1
- **Method:** exhaustive option and format matrix; range unit tests.

### TEST-PXL-990 — Verification of AC-PXL-990.1

- **Verifies:** AC-PXL-990.1
- **Method:** dialog interaction test over the 14 formats.

## 12. References

- S-REL: pixel editor release notes, https://www.pixel-editor.org/release-notes/ (fetched 2026-12-12; QOI 1.3-rc1, WebP 1.3-rc3, 1.3-rc5, 1.3.9, SVG 1.3.14.3, `-noinapp` 1.3.5 and 1.3.15.5, power of two 1.3.18-beta2 and 1.3.18)
- S-EXP: pixel editor exporting, https://www.pixel-editor.org/docs/exporting/ (fetched 2026-12-12; Export for Twitter is named, its effect is not described)
- pixel editor source, https://github.com/pixel-editor/pixel-editor/tree/main/src/app/file (`qoi_format.cpp`, `webp_format.cpp`, `webp_options.h`, `css_format.cpp`, `svg_format.cpp`, `fli_format.cpp`, `gif_format.cpp`, `png_format.cpp`) and `src/app/ui/export_file_window.cpp` (read 2026-12-12; descriptions in this file are in the spec's own words)
- pixel editor FLIC encoder, https://github.com/pixel-editor/flic (`encoder.cpp`)
- QOI specification 1.0, https://qoiformat.org/qoi-specification.pdf
- WebP container and bitstreams, RFC 9649
- FLIC format description, https://www.compuphase.com/flic.htm
- CSS Color Module Level 4 (`rgba()` alpha as a number from 0 to 1)

## Names of the strata of the criteria

```noema formats.modern_strata
def pxl.added_option_name :: pxl_added_option -> str.
pxl.added_option_name(O) := case(O, [ OptPixelScale() => "pixel_scale", OptCssGutter() => "css_gutter", OptCssWithVariables() => "css_with_variables", OptCssGenerateHtml() => "css_generate_html", OptWebp() => "webp", OptForTwitter() => "for_twitter" ]).
```

## Generated cases of the criteria

### type:PxlQoiFileCase

- **Owner:** PXL

```rust
/// A QOI file (AC-PXL-980.1).
pub struct PxlQoiFileCase { pub bytes: Vec<u8> }
```

### type:PxlQoiRefusalCase

- **Owner:** PXL

```rust
/// A mutated QOI file (AC-PXL-980.4).
pub struct PxlQoiRefusalCase { pub bytes: Vec<u8> }
```

### type:PxlWebpFileCase

- **Owner:** PXL

```rust
/// A WebP file (AC-PXL-981.3).
pub struct PxlWebpFileCase { pub bytes: Vec<u8> }
```

### type:PxlWebpRefusalCase

- **Owner:** PXL

```rust
/// A mutated WebP file (AC-PXL-981.3).
pub struct PxlWebpRefusalCase { pub bytes: Vec<u8> }
```

### type:PxlWebpAnimationCase

- **Owner:** PXL

```rust
/// An animated WebP file with its frame durations (AC-PXL-981.2).
pub struct PxlWebpAnimationCase { pub bytes: Vec<u8>, pub durations: Vec<u32> }
```

### type:PxlWebpExportCase

- **Owner:** PXL

```rust
/// A sprite, its frame count and the loop flag of a WebP export (AC-PXL-982.3).
pub struct PxlWebpExportCase { pub sprite: Id<Sprite>, pub frame_count: u32, pub loop_forever: bool }
```

### type:PxlWebpOptionMismatchCase

- **Owner:** PXL

```rust
/// A WebP export whose options include a field the chosen type does not use (AC-PXL-982.4).
pub struct PxlWebpOptionMismatchCase { pub sprite: Id<Sprite>, pub options: ExportOptions }
```

### type:PxlCssNameCase

- **Owner:** PXL

```rust
/// A CSS output file name (AC-PXL-983.3).
pub struct PxlCssNameCase { pub name: String, pub bytes: Vec<u8> }
```

### type:PxlFlcDurationCase

- **Owner:** PXL

```rust
/// An Indexed sprite and its frame durations in milliseconds (AC-PXL-984.2).
pub struct PxlFlcDurationCase { pub sprite: Id<Sprite>, pub durations: Vec<u32> }
```

### type:PxlSvgScaleCase

- **Owner:** PXL

```rust
/// A sprite and a pixel scale (AC-PXL-985.1).
pub struct PxlSvgScaleCase { pub sprite: Id<Sprite>, pub scale: u32 }
```

### type:PxlTwitterPngCase

- **Owner:** PXL

```rust
/// An image given to the PNG encoder under Export for Twitter (AC-PXL-986.2).
pub struct PxlTwitterPngCase { pub image: PngImage }
```

### type:PxlCanvasSizeCase

- **Owner:** PXL

```rust
/// A canvas size (AC-PXL-986.3).
pub struct PxlCanvasSizeCase { pub width: u32, pub height: u32 }
```

### type:PxlAddedOption

- **Owner:** PXL

```rust
/// The export options added by this file (AC-PXL-989.1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlAddedOption { OptPixelScale, OptCssGutter, OptCssWithVariables, OptCssGenerateHtml, OptWebp, OptForTwitter }
```
