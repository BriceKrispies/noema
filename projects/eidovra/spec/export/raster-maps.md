# Raster and map encodings: PNG, layered PNG, animated images, depth, normal, masks, palettes

Owner: EXP. Identifiers: REQ-EXP-010..018, INV-EXP-004, TEST-EXP-010..014.
Decisions: ADR-0754 (animated images), ADR-0756 (data channels), ADR-0753 (alpha and sampling).
Consumes: RAS (pixel values, compositing, palettes), REN (render outputs), ASE (sprite model and
sprite encoder), ART (material names), ADR-0355 (palette file layouts).

## 1. Codec ownership

- EXP owns the byte-level PNG encoder and decoder. RAS receives decoded RGBA from EXP for palette import
  (`raster/palette-formats.md`, ADR-0355).
- ASE owns sprite-level import and `qry:sprite.encode` (`editor/pixel-editor/formats/png-gif.md`). Its PNG
  output for a sprite is produced by calling EXP's encoder with the identical rules of section 2; ASE's
  §3.1 and §3.2 are the same rules, and any divergence is a defect in both (`_interfaces.md`, Contract
  issue 2).
- GIF is encoded by ASE (`qry:sprite.encode`, format `Gif`). EXP does not write GIF bytes itself.
- APNG is encoded by EXP (section 3).

## 2. PNG encoding rules

### type:PngImage

- **Owner:** EXP

```rust
pub enum PngImage {
    /// Straight (non-premultiplied) 8-bit sRGB-encoded RGBA. Colour type 6.
    Rgba8 { width: u32, height: u32, pixels: Arc<[Rgba8]> },        // RAS Rgba8, row-major, top-left origin
    /// Value and alpha. Colour type 4. Used for Grayscale sprites.
    GrayAlpha8 { width: u32, height: u32, pixels: Arc<[Gray8]> },     // RAS Gray8
    /// Palette indices with the sprite palette. Colour type 3.
    Indexed8 { width: u32, height: u32, indices: Arc<[u8]>, palette: Arc<[Rgba8]>, transparent: Option<u8> },
}
```

`width` and `height` are `1..=65535` and `width * height <= 4096 * 4096` (section 9 limit). Indexed palettes hold
`1..=256` entries (`err:export.encode_failed`, stage `palette_size`, otherwise).

### 2.0 Output variant of each target

| Source sprite colour mode | `Png` target output | Composition space | `LayeredPng` layer output | `Apng` frame output |
|---|---|---|---|---|
| RGBA | `Rgba8` | RGBA8 straight alpha (RAS composite) | `Rgba8` | `Rgba8` |
| Grayscale | `GrayAlpha8` | value and alpha (RAS composite) | `GrayAlpha8` | `GrayAlpha8` |
| Indexed | `Rgba8`, expanded through the sprite palette after compositing | RGBA8 (RAS palette expansion of each cel, then composite) | `Indexed8` with the sprite palette | `Rgba8` (section 3) |

Indexed sprites are never composited in index space: RAS blend modes are defined on colour values, so composition is
done on the expanded RGBA values and the `Png` output is `Rgba8`. The `Indexed8` variant is used only for layered
PNG layers, where each layer is a single cel and no composition takes place (ADR-0762).

### 2.1 Chunks

The encoder writes exactly these chunks in this order: `IHDR`, `PLTE` (Indexed only), `tRNS` (Indexed only,
when required), `sRGB` (sprite profile sRGB without a gamma; rendering-intent 0 perceptual), `gAMA` (sprite profile sRGB with a gamma, written instead of `sRGB`: `round_half_even(100000 / g)` for the gamma `g`, ADR-1248), `iCCP` (profile ICC only, the profile's name as the keyword,
the ICC bytes deflated at level 6), `IDAT` (one or more), `IEND`. No other ancillary chunk is written:
no `pHYs`, `tEXt`, `tIME`, `cHRM`, and no `gAMA` except as stated; no profile chunk at all when `color.colour_management` is off. The sprite pixel ratio is not representable in PNG and is not
encoded (ASE decision, ADR-0492).

| Image | `IHDR` colour type | Bit depth | Notes |
|---|---|---|---|
| `Rgba8` | 6 | 8 | straight alpha |
| `GrayAlpha8` | 4 | 8 | |
| `Indexed8` | 3 | 8 | `PLTE` has `palette.len()` entries; `tRNS` present only when some entry has alpha below 255 or `transparent` is set |

`tRNS` for Indexed8 has length `last_non_opaque_index + 1`. When `transparent` is `Some(t)`, the transparent index `t` is
written with alpha 0 and every other entry with alpha 255: an Indexed buffer has exactly one transparent index
(`raster/colour-modes.md` section 3), so no other entry is partially transparent. That gives exactly one `tRNS` value of 0,
at `t`, and every other value 255, which is import rule 2 of `editor/pixel-editor/formats/png-gif.md` section 2.2, so `t` is
restored exactly. When `transparent` is `None`, every entry's alpha is written as given. If no entry is non-opaque, `tRNS`
is omitted. Round-trip: `editor/pixel-editor/formats/png-gif.md` section 3.2 (AC-ASE-622.2).

### 2.2 Compression and filters

1. `IDAT` data is the zlib stream of the filtered scanlines at compression level 6, default strategy,
   by `miniz_oxide` (the version pinned by `platforms/technology-baseline.md`).
2. Each row is filtered with the filter of minimum sum of absolute differences: for filter types 0..=4,
   compute the filtered row, sum the absolute value of each byte interpreted as a signed 8-bit value, and
   choose the type with the smallest sum; on ties the lower type wins. This is the heuristic of the PNG
   specification, made deterministic by the tie rule.
3. The zlib stream is split into `IDAT` chunks of exactly 65,536 bytes, except the last, which holds the
   remainder (at least one byte when the stream is non-empty).
4. CRC-32 (ISO 3309, as the PNG specification) is computed over each chunk's type and data.

Output bytes are a pure function of the input image and `EXPORTER_VERSION`.

## 3. APNG encoding

Decision (ADR-0754): APNG is written by EXP from `Rgba8` frames composited by RAS in the sprite's mode.
Indexed sprites are converted to RGBA8 through the palette before encoding. Grayscale sprites use
`GrayAlpha8` frames.

Frame rules:

1. Every frame covers the full canvas: `x_offset = 0`, `y_offset = 0`, `width` and `height` equal to the canvas.
   This is the decision that avoids region optimisation, so every frame equals the composite it represents.
2. `dispose_op = 0` (NONE) and `blend_op = 0` (SOURCE) for every frame. Each frame overwrites the canvas.
3. Frame 0 is also the default image: its `fcTL` precedes the first `IDAT`, so non-APNG decoders show it.
4. `acTL.num_frames` equals the number of frames (each with one `fcTL`). `num_plays` is the loop count:
   `0` for infinite, otherwise `Some(n)`; `None` takes ASE's `gif.loop` property with the same meaning.
5. `delay_num` is the frame duration in milliseconds and `delay_den` is `1000`. A duration above `65535` ms
   fails with `err:export.resource_limit` (`limit = "frame_delay"`, `max = 65535`). A sprite frame holds a duration in `1..=65535` ms (ruling R6.4: ASE stores an imported 0 ms frame as 1 ms), so EXP
   receives no zero duration from a sprite; a duration of `0` handed to the encoder as a bare value is written as `delay_num = 0`
   (the decoder shows the frame as fast as possible), as a defensive behaviour only.
6. Sequence numbers run from 0 without gaps across `fcTL` and `fdAT` chunks. `fdAT` data is the zlib stream of
   the frame's filtered rows, split into chunks of 65,536 bytes, using the rules of section 2.2.

Frame order follows the `FrameSelection` order after `AnimationDirection` (ASE, `ImageExportOptions`). Frame count is at
most 4,096 (`err:export.resource_limit`, `limit = "frames"`).

## 4. Layered PNG

For each selected layer `L` (in `LayerSelection` order) and each selected frame `f`:

0. Reference layers (ASE `reference` flag, ADR-0461) are removed from `LayerSelection` before this section runs. They have no
   file, no `LayerRecord` and no atlas input in any target (AC-EXP-011.2).
1. `L` contributes its cel at frame `f` alone, over a transparent canvas of the sprite size. Layer opacity and
   blend mode are not applied to the pixels; they are recorded in `layers.json` so the consumer applies them.
2. The layer's pixels are written as one `Rgba8` (or `GrayAlpha8`, or `Indexed8` for Indexed sprites so that the
   palette is preserved, section 2.0) PNG at `{t}/{frame:W}/{layer_index:03}-{layer_slug}.png`, where `W` is the frame
   digit width of compile-pipeline.md section 5.
3. Layers without a cel at `f` produce a fully transparent PNG of the canvas size, so every layer has a file for
   every frame.

`{t}/layers.json` is one document per target listing the layers in ASE z-order, bottom first. Its `file_pattern` values
are written with the same frame digit width `W` as the files (numbering rule of compile-pipeline.md section 5):

```rust
pub struct LayersDocument {
    pub schema: SmolStr,                 // "eidovra.export.layers/1"
    pub canvas: (u32, u32),
    pub layers: Vec<LayerRecord>,        // z-order, bottom first
}

pub struct LayerRecord {
    pub index: u32,                      // ASE layer index in the sprite
    pub z_order: u32,                    // 0 is the bottom layer
    pub name: SmolStr,
    pub visible: bool,
    pub opacity: u8,                     // ASE layer opacity 0..=255
    pub blend: SmolStr,                  // RAS BlendMode name, e.g. "normal", "multiply"
    pub group_path: Vec<SmolStr>,        // ASE group names, outermost first
    pub depth_order: Option<i32>,        // index of the ENV DepthBand named like the layer (§4.1)
    pub file_pattern: SmolStr,           // "{frame:W}/{layer_index:03}-{layer_slug}.png", W as section 4 states
}
```

### 4.1 Depth order

`depth_order` is defined from the ENV band list (`environments/depth-render.md` section 1, `LayerPartition.bands`, `DepthBand.name`;
no `depth_order` field exists in ENV). It is the index `i` (as `i32`, 0 = farthest band, the order of `bands`) of the band whose
`name` equals the layer's name, when the profile's sources include a scene whose objects use the sprite's asset
(`SceneObjectDecl.asset`). When several such scenes exist the one with the lowest `source_id` text is used. It is `None` when no
scene applies or no band of the partition has the layer's name; the consumer then uses `z_order`. This is the only place
where depth ordering of 2D layers is exported; the engine rule is in `engine-interop.md` section 3.

Partition rule: the layers of one sprite in one target are either all partitioned (every `depth_order` is `Some`) or
none is. A mixed set is `err:export.scene_invalid` (rule `mixed_depth_order`), so the relative order of partitioned and
unpartitioned layers is never needed (ADR-0762).

## 5. Depth map

Decision (ADR-0756, amended by ADR-0432 for the code): depth is exported losslessly as raw data, never as a quantised image.

- Source: REN `DepthImage` (`rendering/pipeline.md` section 6): the unsigned 32-bit depth code `DC = D + 2^31` of
  `rendering/rasterization.md` section 1.2 (ADR-0432) per pixel, row-major, top-left origin, where `D` is the signed
  depth in units of `2^-16` metre (`DEPTH_QUANTUM`). `NO_DEPTH = 0` where no surface covers the pixel; every covered code is at
  least 65, so a covered pixel never equals `NO_DEPTH`.
- File `{t}/{frame:W}.depth.bin` (`W` as compile-pipeline.md section 5): `width * height` values as `u32` little-endian, each the
  code `DC` copied unchanged, rows top to bottom, no header. Its byte length is `4 * width * height`. The ERF element type of this
  payload is `u32le` (runtime-format.md section 5).
- Signed depth. A consumer that wants the signed depth `D` computes `D = DC - 2^31` in 64-bit arithmetic for every pixel with
  `DC != NO_DEPTH`; the exporter writes no signed variant, so the file never holds two representations of one depth. The depth in
  metres is `D * 2^-16`. A larger code is nearer to the viewer (contracts §7.3), and `NO_DEPTH` is below every covered code.
- Sidecar `{t}.json` (one per target):

```rust
pub struct DepthSpec {
    pub schema: SmolStr,                 // "eidovra.export.depth/1"
    pub width: u32,
    pub height: u32,
    pub unit_m: f64,                     // 1.0 / 65536.0 exactly: metres per count of D = DC - code_offset
    pub no_depth: u32,                   // 0 (REN NO_DEPTH)
    pub code_offset: u32,                // 2147483648 (2^31): D = DC - code_offset for covered pixels
    pub code_min: u32,                   // 65: least covered code (rasterization.md section 1.2)
    pub code_max: u32,                   // 4294967231: greatest covered code
    pub nearer_is_larger: bool,          // true: REN convention (contracts §7.3)
    pub zoom: u8,                        // binding camera zoom, 1..=8 (camera.md §3)
}
```

Export zoom applies as camera.md §3: each canonical pixel becomes a `zoom x zoom` block of equal values, computed
by `export_pixel(X, Y) = canonical(floor(X / z), floor(Y / z))`. The export is produced as a new buffer.

## 6. Normal map

Decision (ADR-0756): normals are exported as RGBA8 PNG, colour type 6, straight alpha. The colour data is linear
data, not sRGB: the file carries no `sRGB` or `iCCP` chunk, and the ERF manifest declares `colour_space = "data"`
for it (`runtime-format.md` section 5).

Per pixel, with `code = (cx, cy)` the REN octahedral code of `RenderOutput.normal` (`rendering/rasterization.md`
§4.3):

1. Decode the integer vector `(x, y, z)` by the REN integer decode of `rendering/rasterization.md` section 4.3: `cx`
   and `cy` are `i16` codes in `[-32767, 32767]` at scale `S_N = 32767`; `z = 32767 - |cx| - |cy|`, `x = cx`, `y = cy`;
   when `z < 0` the fold is `x = (32767 - |cy|) * sign(cx)`, `y = (32767 - |cx|) * sign(cy)` and `z` keeps its sign.
   That decode is exact integer arithmetic and uses no square root. Then convert the three integers to f64 and
   normalise them with one `sqrt`: `n = (x, y, z) / sqrt(x^2 + y^2 + z^2)`. The decoded normal is in world space
   (contracts §7.2; REQ-REN-025 and ruling R5.6, `rendering/rasterization.md` section 4.3). The f64 normalisation is
   the reference normal of AC-EXP-014.1; the code error of the REN code itself (at most 0.005 degrees, AC-REN-022.2)
   is inside the reference, not inside the tolerance.
2. For covered pixels (`depth != NO_DEPTH`): channel `c = round_half_even((n_i * 0.5 + 0.5) * 255)` clamped to
   `0..=255` for `i` in x, y, z, and alpha 255.
3. For uncovered pixels: `(0, 0, 0, 0)`.

Consumers decode a normal from the 8-bit channels as `n_i = c_i / 127.5 - 1` and renormalise. The channel quantisation
error is at most `0.5 / 127.5` per component, so the decoded direction differs from the reference normal by at most
`sqrt(3) * 0.5 / 127.5` radians, which is 0.389 degrees (AC-EXP-014.1 uses 0.40 degrees).

The map is in world space. A consumer converts it to its own convention with the matrix of
`runtime-format.md` section 4 when it uses the normal for lighting. Tangent-space normals are not produced in v1.

## 7. Part and material index

Decision (ADR-0756): part and material indices are raw `u16` little-endian buffers.

- File `{t}/{frame:W}.part.bin` and `{t}/{frame:W}.material.bin`, `2 * width * height` bytes each, rows top to
  bottom. Value `0` means no part or no material. Source: REN `RenderOutput.part` and `.material`
  (`pipeline.md` section 6), indices as REN defines them (`1..=4095` for parts and materials).
- Names: `{t}.json` holds `MaterialTable { schema: "eidovra.export.materials/1", entries: Vec<MaterialEntry> }`,
  where `MaterialEntry { index: u16, name: SmolStr, part_names: Vec<SmolStr> }`. `name` is the ART `Material` name;
  `part_names` lists the GRM region names of that material's parts (`synthesis/grammars/fauna/02-pipeline.md`,
  `RegionRecord.name`), in part order.
- `zoom` scales these buffers as §5.

## 8. Collision masks

A collision mask is a binary silhouette for 2D collision tests in an engine.

- Source: `MaskSource::Layer { index }` (alpha of the cel of the layer with that ASE layer index at the frame; the
  index identifies the layer, names need not be unique) or `MaskSource::Composite` (alpha of the RAS composite of the
  visible layers). A `Layer` index that is a reference layer or out of range is `err:export.target_invalid`
  (reason `mask_source`).
- A pixel is solid when its alpha is greater than or equal to `threshold` (`u8`, default `128`).
- Packing: one bit per pixel, rows top to bottom, stride `ceil(width / 8)` bytes. Within a byte, the leftmost pixel
  is bit 7 (most significant first). Solid = 1, empty = 0. Trailing bits of each row are 0. File length is
  `stride * height`.
- File `{t}/{frame:W}.mask.bin`. Sidecar `{t}.json` holds `MaskSpec { schema: "eidovra.export.mask/1", width, height,
  stride, bit_order: "msb-first", threshold }`.

The MSB-first bytes are packed from the logical value: the bit of pixel `(x, y)` is the value that a `RasterMask` holding
the solid pixels would report from `contains(x, y)` (RAS `raster/fill-and-masks.md` section 6). RAS defines no byte form of `RasterMask` and its logical bit order (least significant
bit first per row word) is not visible to this format, so no field depends on the RAS word layout. The mask carries no
collider shape; physical colliders are exported with the rig (`rig-physics-scene.md` section 6).

### 8.1 Material masks

`MaterialMask { binding, material }` (compile-pipeline.md section 2) writes one 1-bit mask per frame of the binding for the
single material index `material` (`1..=4095`):

- Solid = 1 exactly where `RenderOutput.material` equals `material`; empty = 0. Packing and bit order are those of section 8.
- File `{t}/{frame:W}.material-{material:04}.mask.bin`, sidecar `{t}/material-{material:04}.json` holding `MaskSpec` with
  `threshold` 0, which is not used by this target (the solid predicate is equality with `material`). A material that does
  not occur in a frame gives an all-zero mask.
- Export zoom of section 5 applies to the mask (each canonical pixel becomes a `zoom x zoom` block).

## 9. Palette exports

`Palette` targets write the sprite palette (RAS `Palette`) in the formats of ADR-0355:

| `PaletteFormat` | File | Layout (owned by ADR-0355 and `raster/palette-formats.md`) |
|---|---|---|
| `Gpl` | `{t}.gpl` | GIMP palette text |
| `Pal` | `{t}.pal` | JASC-PAL text |
| `Act` | `{t}.act` | Adobe colour table, 772-byte extended layout on export |
| `Hex` | `{t}.hex` | One colour per line, six or eight hexadecimal digits |
| `AsePalette` | `{t}.ase-palette` | pixel editor palette chunk layout |

```rust
pub enum PaletteFormat { Gpl, Pal, Act, Hex, AsePalette }
```

`Palette` targets require a non-empty `formats` list with no repeated format (`err:export.target_invalid`, reason
`palette_formats`). Palettes with more than 256 entries are never produced (sprite palettes are at most 256). Entry order is the
palette index order. The transparent index of an Indexed sprite is written with its alpha in formats that carry
alpha and is listed in the palette's `transparent` note in formats that do not (`Gpl`, `Pal`, `Act`, `Hex`
carry colours only; the transparent index is not marked there).

## 10. Export zoom and sampling of raster targets

- `Png` and `LayeredPng` apply `ZoomLevel` (1..=8) as §5. Scale is nearest-neighbour and integer; no filter.
- Binding channels (depth, normal, material) use the binding camera's zoom, applied by the export path of
  `rendering/camera.md` section 3 (nearest-neighbour blocks of `z x z`, `z` in `1..=8`).
- Animated images (`Gif`, `Apng`) carry `zoom: ZoomLevel` (1..=8) and pass `ScaleFactor(zoom as f64)` to ASE's encoder
  for GIF (compile-pipeline.md section 2, _interfaces.md Contract issue 4). For APNG the frames are scaled by section 5
  with the same `export_pixel` rule before encoding, so both animated formats scale by the same integer factor.
- Export never resamples a canonical buffer in place (camera.md §3).

## 11. Requirements

### REQ-EXP-010 — PNG output is deterministic and lossless

- **Statement:** Every PNG written by EXP follows section 2 exactly, decodes to the same pixels, and has output bytes
  that depend only on the input image and `EXPORTER_VERSION`.
- **Priority:** must

#### AC-EXP-010.1 — Round trip

- **Criterion:** For 10,000 generated images (all three `PngImage` variants, widths and heights 1..=300, random pixels
  and palettes of 1..=256 entries), `decode(encode(img))` equals `img` in pixel values and palette in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_images(10000, png_variants(3), widths_heights(1, 300), palette_entries(1, 256))].
forward := [encode].
backward := [decode].
expect := [pixel_values_equal == true, palette_equal == true].
```

#### AC-EXP-010.2 — Byte determinism

- **Criterion:** For 1,000 images encoded twice in separate processes, the output bytes are equal in 100% of cases,
  and every chunk CRC verifies.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [images(1000), encoded_twice_in_separate_processes].
reference := encoded_bytes_first_run.
expect := [output_bytes_equal == true, every_chunk_crc_verifies == true].
```

#### AC-EXP-010.4 — Output variant table

- **Criterion:** For 300 sprites in each colour mode (RGBA, Grayscale, Indexed), the `Png` target writes the variant of section
  2.0 in 100% of cases, and the composite of an Indexed sprite equals the RAS composite of its expanded RGBA cels in 100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.sprite_in_colour_mode,
        holds(export.png_target_variant(S) == export.section_2_0_variant(S))
        & (holds(export.colour_mode(S) == Indexed()) => holds(export.indexed_composite(S) == export.ras_composite_of_expanded_rgba_cels(S)))).
evidence := sampled(gen.SpriteInColourMode(300), 900).
```

#### AC-EXP-010.3 — Chunk set

- **Criterion:** For 1,000 encodings, the chunk types appear exactly in the order of section 2.1, no other ancillary chunk
  occurs, and every `IDAT` except the last has length 65,536.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, export.png_encoding,
        holds(export.chunk_types(E) == export.section_2_1_chunk_order(E) and export.other_ancillary_chunk_types(E) == [])
        & all(C, export.idat_chunk_except_last, holds(export.idat_length(C) == 65536))).
evidence := sampled(gen.PngEncoding, 1000).
```

### REQ-EXP-011 — Layered PNG exports each layer's own pixels

- **Statement:** Layered PNG files contain each layer's cel alone, and `layers.json` records every layer in z-order.
- **Priority:** must

#### AC-EXP-011.1 — Layer isolation

- **Criterion:** For 200 generated sprites (1 to 16 layers, 1 to 8 frames, some layers without cels), each layer PNG equals
  the cel pixels of that layer at that frame over a transparent canvas, in 100% of files.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.sprite_1_to_16_layers,
        all(F, export.frame_of_sprite, all(L, export.layer_of_sprite,
            holds(export.layer_png(S, L, F) == export.cel_pixels_over_transparent(S, L, F))))).
evidence := sampled(gen.SpriteOneToSixteenLayers, 200).
```

#### AC-EXP-011.2 — Reference layers excluded

- **Criterion:** For 200 generated sprites with one or more reference layers, every target kind (`Png`, `LayeredPng`, `Gif`,
  `Apng`, `Atlas` over sprite inputs, `CollisionMask`, `Palette` unaffected) produces no file, `layers.json` entry or atlas
  entry derived from a reference layer, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.sprite_with_reference_layers,
        all(K, export.target_kind,
            holds((\+ export.file_derived_from_reference_layer(S, K)) and (\+ export.layers_json_entry_from_reference(S, K)) and (\+ export.atlas_entry_from_reference(S, K))))).
evidence := sampled(gen.SpriteWithReferenceLayers, 200).
```

#### AC-EXP-011.3 — Partition rule

- **Criterion:** For 300 generated layer sets of a sprite with partitioned and unpartitioned layers mixed, the compile returns
  `err:export.scene_invalid` (rule `mixed_depth_order`) in 100% of cases; for 300 sets that are all partitioned or all
  unpartitioned, it does not.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(L, export.mixed_partition_layer_set_of_sprite,
        holds(cmd:export.compile(L) == Err("export.scene_invalid") and export.error_rule(L) == "mixed_depth_order"))
    & all(L, export.uniform_partition_layer_set_of_sprite,
        holds(not_err(cmd:export.compile(L), "export.scene_invalid"))).
evidence := [sampled(gen.MixedPartitionLayerSetOfSprite, 300), sampled(gen.UniformPartitionLayerSetOfSprite, 300)].
```

### REQ-EXP-012 — Animated images are exact

- **Statement:** GIF output is produced by ASE's encoder; APNG output carries every frame as a full-canvas composite with
  the frame durations and loop count of section 3.
- **Priority:** must

#### AC-EXP-012.1 — APNG frame equality

- **Criterion:** For 300 generated animations (1 to 64 frames, RGBA and Grayscale), decoding the APNG frames yields the
  composite of each frame in 100% of frames, and every `fcTL` has the offsets and ops of section 3.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_animations(300, frames(1, 64), modes(RGBA, Grayscale))].
forward := [encode_apng].
backward := [decode_apng_frames].
expect := [each_frame_composite_equal == true, every_fcTL_offsets_and_ops_match_section_3 == true].
```

#### AC-EXP-012.2 — Delay and loop

- **Criterion:** For 300 animations with durations 1..=65535 ms and loop counts 0 and 1..=65535, the decoded durations
  equal the sprite durations in ms and `num_plays` equals the loop count in 100% of cases. A duration of 65536 ms fails
  with `err:export.resource_limit` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, export.animation_durations_and_loops,
        holds(export.decoded_durations(A) == export.sprite_durations_ms(A) and export.num_plays(A) == export.loop_count(A)))
    & all(A, export.animation_with_duration_65536_ms,
        holds(cmd:export.compile(A) == Err("export.resource_limit"))).
evidence := [sampled(gen.AnimationDurationsAndLoops(1, 65535, 65535), 300), universal].
```

### REQ-EXP-013 — Depth is exported losslessly

- **Statement:** The depth payload is the REN `DepthImage` depth code `DC` as `u32` little-endian with `NO_DEPTH = 0`, and
  `DepthSpec` states the unit, the code offset and the convention.
- **Priority:** must

#### AC-EXP-013.1 — Depth bytes equal the render

- **Criterion:** For 200 render bindings, reading each `.depth.bin` as `u32` little-endian equals the REN `DepthImage`
  values (depth codes, `NO_DEPTH = 0` where uncovered) in 100% of pixels, the file length is `4 * width * height`, and the
  `DepthSpec` of the target holds `no_depth = 0`, `code_offset = 2147483648`, `code_min = 65` and `code_max = 4294967231` (the
  range of `rendering/rasterization.md` section 1.2, ADR-0432) in 100% of cases, and every covered pixel lies in that range.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, export.render_binding,
        all(P, export.pixel_of_binding(B),
            holds(export.depth_file_u32_le(B, P) == export.ren_depth_value(B, P))
            & (holds((\+ export.covered(B, P))) => holds(export.ren_depth_value(B, P) == 0))
            & (holds(export.covered(B, P)) => holds(export.ren_depth_value(B, P) >= 65 and export.ren_depth_value(B, P) =< 4294967231)))
        & holds(export.depth_file_length(B) == 4 * export.width(B) * export.height(B))
        & holds(export.depth_spec_no_depth(B) == 0 and export.depth_spec_code_offset(B) == 2147483648
                and export.depth_spec_code_min(B) == 65 and export.depth_spec_code_max(B) == 4294967231)).
evidence := sampled(gen.RenderBinding, 200).
```

#### AC-EXP-013.2 — Signed depth conversion

- **Criterion:** For 200 render bindings, `D = DC - 2^31` computed in 64-bit arithmetic for every covered pixel equals the signed
  depth `round_half_even(depth_m * 65536)` that REN formed before adding the offset (the `D` of `rendering/rasterization.md`
  section 1.2), in 100% of covered pixels, and no covered pixel has `DC = 0`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, export.render_binding,
        all(P, export.covered_pixel(B),
            holds(export.depth_code(B, P) - 2147483648 == export.round_half_even(export.depth_m(B, P) * 65536.0))
            & holds(export.depth_code(B, P) \== 0))).
evidence := sampled(gen.RenderBinding, 200).
```

### REQ-EXP-014 — Normal maps follow the encoding

- **Statement:** Normal maps encode each covered pixel's world-space normal as section 6 states.
- **Priority:** must

#### AC-EXP-014.1 — Normal encoding

- **Criterion:** For 200 render outputs, every covered pixel's channels equal the section 6 formula applied to the f64
  normalisation of the REN integer decode of the code (section 6 step 1, `rendering/rasterization.md` section 4.3, scale
  32767) in 100% of pixels; the normal decoded from the 8-bit channels (section 6) differs from that reference normal by
  at most 0.40 degrees in 100% of covered pixels.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** angular error at most 0.40 degrees (bound 0.389 degrees of section 6); channel values exact.

```formal
statement := all(R, export.render_output,
        all(P, export.covered_pixel_of_output(R),
            holds(export.channels(R, P) == export.section_6_channels(export.f64_normalisation_of_ren_decode(R, P)))
            & holds(export.normal_angular_error_degrees(R, P) =< 0.40))).
evidence := sampled(gen.RenderOutput, 200).
```

#### AC-EXP-014.2 — Uncovered pixels

- **Criterion:** For 200 render outputs, every pixel with `depth = NO_DEPTH` is `(0, 0, 0, 0)` in 100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.render_output,
        all(P, export.pixel_with_no_depth(R), holds(export.pixel_rgba(R, P) == rgba(0, 0, 0, 0)))).
evidence := sampled(gen.RenderOutput, 200).
```

### REQ-EXP-015 — Index buffers are lossless

- **Statement:** Part and material index files equal the REN channel values, and names are listed per section 7.
- **Priority:** must

#### AC-EXP-015.1 — Index equality

- **Criterion:** For 200 render outputs, the `u16` little-endian values of the part and material files equal the REN channel
  values in 100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.render_output,
        all(P, export.pixel_of_output(R), holds(export.part_and_material_u16_le(R, P) == export.ren_channel_value(R, P)))).
evidence := sampled(gen.RenderOutput, 200).
```

### REQ-EXP-016 — Collision masks follow the threshold and bit order

- **Statement:** A mask pixel is 1 exactly when its alpha is at least `threshold`, packed MSB-first per section 8.
- **Priority:** must

#### AC-EXP-016.1 — Mask bits

- **Criterion:** For 300 generated sprites and thresholds in 0..=255, unpacking each mask yields the solid predicate of
  section 8 in 100% of pixels; trailing bits are zero in 100% of rows.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.sprite_and_threshold,
        all(P, export.pixel_of_sprite(S), holds(export.mask_unpacked(S, P) == export.solid_predicate(S, P)))
        & all(R, export.mask_row_of_sprite(S), holds(export.trailing_bits_zero(R)))).
evidence := sampled(gen.SpriteAndThreshold, 300).
```

#### AC-EXP-016.2 — Material mask bits

- **Criterion:** For 200 render outputs and every material index occurring in them, unpacking the `MaterialMask` file yields 1
  exactly where `RenderOutput.material` equals that index, in 100% of pixels; trailing bits are zero in 100% of rows.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.render_output_material_index,
        all(P, export.pixel_of_render_output(R), holds((export.material_mask_unpacked(R, P) == 1) == (export.material_of(R, P) == export.material_index(R))))
        & all(Q, export.mask_row_of_render_output(R), holds(export.trailing_bits_zero(Q)))).
evidence := sampled(gen.RenderOutputMaterialIndex, 200).
```

### REQ-EXP-017 — Palette files follow ADR-0355

- **Statement:** Every palette format is written with the layout of ADR-0355 and round-trips the palette colours.
- **Priority:** must

#### AC-EXP-017.1 — Palette round trip

- **Criterion:** For 500 palettes of 1..=256 entries in each format, reading the file back yields the same colours in index
  order in 100% of cases, and the `.act` file is 772 bytes for each palette with at most 256 entries.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_palettes(500, entries(1, 256), formats(all))].
forward := [write_palette_file].
backward := [read_palette_file].
expect := [colours_same_in_index_order == true, act_file_length_772_bytes_for_each_palette_with_at_most_256_entries == true].
```

### REQ-EXP-018 — Export zoom is integer nearest-neighbour

- **Statement:** Every raster output scaled by zoom equals `export_pixel` of section 5.
- **Priority:** must

#### AC-EXP-018.1 — Zoom equality

- **Criterion:** For 200 buffers and zoom values 1..=8, every exported pixel equals `canonical(floor(X/z), floor(Y/z))` in
  100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, export.buffer_and_zoom,
        all(P, export.exported_pixel_coordinate(B),
            holds(export.exported_pixel(B, P) == export.canonical(B, export.floor_div(export.x(P), export.zoom(B)), export.floor_div(export.y(P), export.zoom(B)))))).
evidence := sampled(gen.BufferAndZoom(1, 8), 200).
```

#### AC-EXP-018.2 — Animated zoom equality

- **Criterion:** For 200 animations and zoom values 1..=8, every frame of the `Apng` output equals the `export_pixel` of its
  unscaled composite, and the `Gif` output is produced with `ScaleFactor(z as f64)`, in 100% of frames.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, export.animation_and_zoom,
        all(F, export.frame_of_apng, holds(export.apng_frame(A, F) == export.export_pixel_of_unscaled(A, F)))
        & holds(export.gif_scale_factor(A) == export.scale_factor(export.zoom(A)))).
evidence := sampled(gen.AnimationAndZoom, 200).
```

## 12. Invariants

### INV-EXP-004 — Encoders never change pixel values

- **Statement:** For every encoder of this file, decoding the output yields the input pixel values and palette exactly.
  Every colour type of `PngImage` is representable, so no lossy mapping exists in v1.
- **Verification:** round-trip

```test
kind := round_trip.
given := [every_encoder_of_raster_maps, every_colour_type_of_png_image].
forward := [encode].
backward := [decode].
expect := [decoded_pixel_values_equal_input == true, decoded_palette_equal_input == true].
```

## 13. Testing requirements

### TEST-EXP-010 — PNG codec suite

- **Verifies:** AC-EXP-010.1, AC-EXP-010.2, AC-EXP-010.3, AC-EXP-010.4, INV-EXP-004
- **Method:** round-trip and conformance over generated images; decoder cross-checked against the PNG reference images
  of the PNG specification test suite.

### TEST-EXP-011 — Layered and animated suite

- **Verifies:** AC-EXP-011.1, AC-EXP-011.2, AC-EXP-011.3, AC-EXP-012.1, AC-EXP-012.2
- **Method:** generated sprites and animations; decoded frames compared to the RAS compositor output.

### TEST-EXP-012 — Data channel suite

- **Verifies:** AC-EXP-013.1, AC-EXP-013.2, AC-EXP-014.1, AC-EXP-014.2, AC-EXP-015.1
- **Method:** exhaustive comparison of buffers against REN outputs of the golden scenes (`rendering/testing.md`).

### TEST-EXP-013 — Mask and zoom suite

- **Verifies:** AC-EXP-016.1, AC-EXP-016.2, AC-EXP-018.1, AC-EXP-018.2
- **Method:** exhaustive over generated sprites, thresholds and zoom values.

### TEST-EXP-014 — Palette format suite

- **Verifies:** AC-EXP-017.1
- **Method:** round trip through the palette reader of RAS and the formats of ADR-0355.

## 14. Platform and security notes

- All encodings are byte-exact on native and wasm32, because the deflate crate and CRC tables are pure Rust.
- Decoders reject any PNG chunk whose length exceeds 2^31 - 1 and any image whose decoded size exceeds section 2 limits,
  before allocating (`err:export.resource_limit`). Imported PNG bytes are untrusted input.
- Decoded PNG pixels never enter the core as anything but RAS values.

## 15. Acceptance criteria summary

Each requirement lists its ACs in §11; all are exact except AC-EXP-014.1, which is approximate with the 0.40 degree
tolerance of section 6.

## 16. References

- PNG (Portable Network Graphics) Specification, Version 1.2, W3C Recommendation, 2003: https://www.w3.org/TR/PNG/
- APNG Specification (Mozilla): https://wiki.mozilla.org/APNG_Specification (chunks, `fcTL` ops, default image rule
  verified 2026-12-07)
- ISO/IEC 3309 CRC-32 as used by the PNG specification's CRC rules.
- camera.md §3, rasterization.md §4.3, pipeline.md §6 (REN, in this repository).
- ADR-0355 (palette formats), ADR-0492 (ASE pixel ratio), `editor/pixel-editor/formats/png-gif.md` (ASE, in this repository).
