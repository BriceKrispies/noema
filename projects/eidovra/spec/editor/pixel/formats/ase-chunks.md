# pixel editor .ase / .pixel-editor files (ASE part D)

Owner: ASE (part D). Requirements, acceptance criteria and tests: `formats/ase-chunks-requirements.md`
(REQ-ASE-600..619, TEST-ASE-600..619). Shared types: `formats/types.md`. Decision: ADR-0490.

This file specifies reading and writing the native pixel editor file format: what each chunk maps to in
the part C model, the rules for the data the model has no field for, the decoding and encoding
procedures, and the limits. Byte layouts are those of the official format specification (S-ASE-SPEC,
§14). Everything that the specification does not state is an Eidovra decision and is marked.

## 1. Scope

- Import (`cmd:sprite.import`, format `Ase`) of files whose header magic is `0xA5E0`, and probing
  (`qry:sprite.probe`).
- Export: `qry:sprite.encode` (pure, returns bytes) and `cmd:sprite.export_file` (encodes, then
  asks PLAT to write the bytes to a user-chosen path; §8).
- Out of scope: the sprite model (`structure/types.md`, part C), the document and project lifecycle
  (PER), and the palette model (RAS). This file defines the mapping between the file and those
  types, and the rules that the mapping needs.

## 2. Byte layout as Rust types

These types describe the decoded file. They are internal to the decoder (`pub(crate)` in the
format crate) and never appear in a command payload or in `AppState`.

#### type:AseHeader

- **Owner:** ASE

```rust
/// File header, 128 bytes, little-endian.
pub struct AseHeader {
    pub file_size: u32,            // must be <= the input length (§4.1 step 4)
    pub magic: u16,                // 0xA5E0
    pub frame_count: u16,
    pub width: u16,                // canvas width, 1..=65535
    pub height: u16,               // canvas height, 1..=65535
    pub colour_depth: u16,         // 32 RGBA, 16 Grayscale, 8 Indexed; others refused
    pub flags: u32,                // bit 0 (1): layer opacity valid; bit 1 (2): group blend and opacity valid; bit 2 (4): layers carry a UUID
    pub speed_ms: u16,             // legacy header speed: read and validated, never used for a duration (§4.1 rule 11)
    pub transparent_index: u8,     // Indexed only
    pub palette_colour_count: u16, // 0 means 256
    pub pixel_width: u8,           // 0 with pixel_height 0 means 1:1
    pub pixel_height: u8,
    pub grid_x: i16,
    pub grid_y: i16,
    pub grid_width: u16,           // 0 = no grid (the default grid of part C is 16 x 16)
    pub grid_height: u16,
}

/// Frame header, 16 bytes.
pub struct AseFrameHeader {
    pub byte_count: u32,           // bytes of the frame including this header
    pub magic: u16,                // 0xF1FA
    pub old_chunk_count: u16,      // 0xFFFF means use new_chunk_count
    pub duration_ms: u16,          // file value; 0 is stored as 1 ms with FrameDurationRaised (§4.1 rule 11)
    pub new_chunk_count: u32,
}

/// Chunk header, 6 bytes, followed by size - 6 bytes of data.
pub struct AseChunkHeader { pub size: u32, pub kind: u16 }

/// Chunk kinds named by the specification. Any other value is an unknown chunk (§6.4).
pub enum AseChunkKind {
    OldPalette0004 = 0x0004, OldPalette0011 = 0x0011,
    Layer = 0x2004, Cel = 0x2005, CelExtra = 0x2006, ColorProfile = 0x2007,
    ExternalFiles = 0x2008, Mask = 0x2016, Path = 0x2017, Tags = 0x2018,
    Palette = 0x2019, UserData = 0x2020, Slice = 0x2022, Tileset = 0x2023,
}
```

Pixel encodings: RGBA is 4 bytes (R, G, B, A); Grayscale is 2 bytes (value, alpha); Indexed is
1 byte. Rows are stored top to bottom, left to right, with straight (not premultiplied) alpha, which
matches RAS (`raster/colour-modes.md`).

## 3. Chunk mapping

Each row is the complete rule. "Model" names part C's types (`structure/types.md`, `tilemaps/tilesets.md`).
Where the file holds a value that has no model field, the row names the reserved representation of
§3.3. Every row is exact unless §3.4 lists it as lossy.

| Chunk | Import into model | Export from model | Round-trip |
|---|---|---|---|
| `0x0004`, `0x0011` old palette | Used only when the file has no `0x2019` chunk (§4.3). `0x0011` components `v` (0..=63) become `round_half_even(v * 255 / 63)`. Frame 1 only. | Never written. | Lossy by design: written as `0x2019`. |
| `0x2004` layer | `Layer`. Name: WORD length and UTF-8 bytes, with the rules of §3.5. Kind: 0 `Image`, 1 `Group`, 2 `Tilemap { tileset }` (the tileset index names a tileset of this file). Flags: bit 1 `flags.visible`; bit 2 (editable) gives `locked = !editable`; bit 4 (lock movement) gives `movement_locked`, so the four combinations of the two bits map to the four values of (`locked`, `movement_locked`) and round trip (AC-ASE-416.4); bit 8 `flags.background`; bit 16 `flags.prefer_linked_cels`; bit 32 `flags.collapsed`; bit 64 `flags.reference`. `flags.derived` is not a bit of the .pixel-editor layer flags: it is stored in the Eidovra project encoding of `Layer` (`persistence` owns the encoding), and an .pixel-editor export, or a file written for pixel editor, carries a derived layer as an ordinary image layer with Editable clear (`locked` true), while an import yields `derived` false (AC-ASE-601.4). The UUID (header flag 4) uses §3.3. Blend: §3.4. Opacity: read only when header flag 1 (group: flag 2) is set, else 255. `child_level` builds the tree (§3.1). | Same fields in the same order (§5.4). `locked` writes bit 2 clear. | Exact, with §3.3 keys. |
| `0x2005` cel | `Cel` on `(layer, frame)` where layer and frame are the file's layer index and frame index (§4.2). Position: `x`, `y` (i16) to `Position` (i32). `opacity` to `Cel.opacity`. `z_index` (i16) to `Cel.z_index`. Type 0 or 2 gives `CelContent::Image`; type 1 gives `CelContent::Linked(id)`; type 3 gives `CelContent::Tilemap(id)`. | Type chosen by §5.3. | Exact. |
| `0x2006` cel extra | Flag 1 set: the four FIXED values become `eidovra.cel.precise_*` on the cel (§3.3). Flag 1 clear: ignored. | Written only when the cel has the four keys. | Exact. |
| `0x2007` colour profile | Type 0 gives `none`; type 1 gives `srgb`; type 2 (ICC) gives `Icc`: the chunk is WORD type, WORD flags, FIXED gamma, 8 reserved bytes, then for type 2 a DWORD length `n` and `n` profile bytes; the bytes are stored as the reserved sprite key `eidovra.colour_profile.icc` (§3.3) and `eidovra.colour_profile` is `icc` (ADR-1248, decided by the owner 2026-12-12 as recommended; `parity-gaps/colour-management.md` §2). A type 2 chunk whose bytes fail `cm.parse`, or whose `n` exceeds `limit.icc_profile_bytes_max` or the chunk, gives `none` with the warning `IccProfileInvalid`. Gamma (flag 1) of a type 1 chunk goes to `eidovra.colour_profile.gamma`. Gamma (flag 1) of a type 0 chunk is dropped, because `ColourProfile::None` has no gamma (`parity-gaps/transfer-profile.md` §4): the sprite gets `none`, the key `eidovra.colour_profile.gamma` is not written, and the warning `NoneProfileGammaDropped` is recorded (lossy, §3.4). The gamma flag of a type 2 chunk is ignored (the profile carries its own curves). The mapping of the record to the model is `formats/types.md` §5, type ColourProfileRecord. Stored on the sprite (§3.3). | Written on frame 1 when `eidovra.colour_profile` is `srgb` (type 1), `none` (type 0) or `icc` (type 2 with the bytes of `eidovra.colour_profile.icc`, flags 0, gamma 0); the gamma, with chunk flag 1, only when the kind is `srgb` and `eidovra.colour_profile.gamma` is present; a `none` profile never writes a gamma. | Exact for none without gamma, for srgb, for srgb with gamma and for ICC (the bytes are never rewritten). A type 0 chunk with a gamma is lossy and warned (§3.4). |
| `0x2008` external files | Each entry becomes `ExternalRef` stored on the sprite as `eidovra.external.<id>` (§3.3). Never opened (§6.3). Warning `ExternalUnresolved(id)` is recorded for each entry of kind Palette or Tileset. | Written on frame 1 from the sprite's `eidovra.external.*` keys, in id order. | Exact. |
| `0x2016` mask (deprecated) | Converted into one saved slot of `MaskState.saved` (`selection/state.md`) named by the chunk name, bitmap copied. The import builds the slot as part of the document value, the same state that `cmd:mask.save` produces, so no command runs per mask. At most 16 saved slots exist; further masks are not converted and are counted as skipped. Warning `MaskConverted(name)`. | Never written. | Lossy by design, warned. |
| `0x2017` path | Skipped and counted. No warning. | Never written. | Not applicable. |
| `0x2018` tags | One `Tag` per entry, in file order. `from` and `to` are frame indices, converted to `Id<Frame>` through `Sprite.frame_order` (§3.5). Direction 0 `Forward`, 1 `Reverse`, 2 `PingPong`, 3 `PingPongReverse`, other values refused. Repeat (WORD) to `Tag.repeat` unchanged, 0 meaning unbounded. Colour: RGB plus the extra byte, alpha 255, to `Tag.colour`. Each following `0x2020` chunk attaches to the next tag (§3.2). | Frame 1 only. All tags in tag order. `repeat` is written as the stored `u16`. | Exact. |
| `0x2019` palette | RAS `Palette`: entries `[first, last]` applied in order; size from `new_size`; entries with flag 1 get names (§3.5). | Frame 1 only; one chunk with `first = 0` and `last = size - 1`, flags bit 0 set for each named entry. | Exact for RGBA and names. |
| `0x2020` user data | Attaches per §3.2. Text (flag 1) to `UserData.text`; colour (flag 2) to `UserData.colour`; properties (flag 4) per §3.4. | Written after its object (§5.4). | Exact for text, colour and the four supported property types (§3.4). |
| `0x2022` slice | `Slice`. Name: STRING. Keys: each key's frame index to `Id<Frame>` (§3.5); width 0 or height 0 gives `SliceBounds::Hidden`, otherwise `SliceBounds::Rect`. Flag 1 (nine-patch) gives `nine_slice`; flag 2 (pivot) gives `pivot`. The slice colour is the colour of the chunk's user data (§3.2). | All slices, on frame 1, in slice order. Hidden keys are written with width 0 and height 0 and origin (0, 0). | Exact. |
| `0x2023` tileset | `Tileset`: `tile_width` and `tile_height` (WORD, each 1..=256), `base_index` (SHORT, 0..=65535, negative refused), name, `tiles` (flag 2, zlib-decoded per §4.2). Flag 1 (external) gives an entry `eidovra.tileset.external` (Int, the external entry id) and no tiles, with `ExternalUnresolved`. Tile 0 is always the empty tile: pixels there give warning `TilesetTileZeroCleared`. | All tilesets, on frame 1. Tiles are written inline (flag 2) with flag 4 set; external tilesets are written with flag 1 and their key. | Exact for inline tiles and external keys. |

### 3.1 Layer tree reconstruction

Layer chunks appear bottom to top in file order. `child_level` is 0 for top-level layers and rises by
one per nesting level.

```text
stack = []
for layer in layers_in_file_order:
    require layer.child_level <= stack.len()          // else err:sprite.format_invalid_field
    truncate stack to layer.child_level
    parent = stack.last() or root
    attach layer to parent in file order               // Layer.children of parent, bottom first
    if layer.kind == Group: push layer
```

Group layers have no cels. Group blend and opacity apply only when header flag 2 is set; otherwise
they are read and ignored, and the group has blend `Normal` and opacity 255.

### 3.2 User data attachment (Eidovra decision, ADR-0490)

Each user data chunk attaches to exactly one object. The objects are, in file order:

1. Sprite: a user data chunk that comes before any other chunk of frame 1 belongs to the sprite.
2. Frame: in frame 1, the second such chunk belongs to frame 1; in frame `k > 1`, the first chunk
   before the frame's first other chunk belongs to frame `k`. The encoder therefore writes the sprite's
   user data chunk (empty when there is none) before frame 1's own user data chunk when frame 1 has any.
3. Layer, cel, palette chunk, slice chunk and tileset chunk: the most recent such object of the file
   order attracts the next user data chunk.
4. Tags: the `0x2018` chunk declares N tags. The next N user data chunks attach to the tags in tag
   order, one chunk per tag, consumed sequentially. A chunk with no tag left to take it is an error
   `err:sprite.format_invalid_field`.

Every rule attaches a chunk to a single object, so a user data chunk never has to be guessed. The
golden corpus checks rules 3 and 4 against pixel editor output (`ase-chunks-requirements.md` AC-ASE-605.1).

### 3.3 Reserved representation of data without a model field

The part C model has no field for the data below, except `eidovra.layer.continuous`, whose model field is `flags.continuous` and which is a codec carrier only: decode moves its value into `flags.continuous` and does not keep the key in `UserData`, and encode writes the key from `flags.continuous` and ignores a same-named user-data property, so the fact has one representation in the model. Every other item is stored as a user-data property in the
reserved namespace `eidovra.` (ADR-0490, `UserData.properties`, `structure/types.md` §10). The
reserved keys are read back into the model on import and are written back by export. Export never
writes any other `eidovra.` key from this table.

| Key | Object | Property type | Source and rule |
|---|---|---|---|
| `eidovra.layer.uuid` | layer | `Text` | Header flag 4 and the layer's UUID, 16 bytes, as 36 lowercase hex characters with hyphens (8-4-4-4-12). Written when present. |
| `eidovra.layer.continuous` | layer | `Bool(true)` | `flags.continuous` (carrier, see above). Not in the file's layer flags. Written when true. |
| `eidovra.cel.precise_x`, `_y`, `_w`, `_h` | cel | `Float` | Cel extra chunk, FIXED values divided by 65536 (exact in f64). All four or none; written as one `0x2006` chunk with `round_half_even(v * 65536)`, which is exact for values from a FIXED field. |
| `eidovra.colour_profile` | sprite | `Text` | `none`, `srgb` or `icc` (§3, `0x2007`; `parity-gaps/colour-management.md` §2). |
| `eidovra.colour_profile.icc` | sprite | `Blob` | The bytes of the ICC profile, exactly as in the chunk or the PNG `iCCP`, 132 to `limit.icc_profile_bytes_max` bytes. Written exactly when `eidovra.colour_profile` is `icc`; absent otherwise. `Blob` is the property value of `structure/types.md` §10 that is allowed under this one key only; a user property of any `.pixel-editor` file never decodes to a `Blob` (§3.4). The profile name is derived from the bytes by `cm.name` and not stored. |
| `eidovra.colour_profile.gamma` | sprite | `Float` | Gamma of the colour profile chunk, when present (REQ-ASE-815). The `Float` is `q / 65536` for the 16.16 fixed-point value `q` (exact in f64, `q` of 1 to 1048576 since `Srgb { gamma: Option<u32> }` carries `q`). Written back as `round_half_even(value * 65536)` into the `0x2007` chunk's gamma field with chunk flag 1 set. |
| `eidovra.external.<id>` | sprite | `Text` | External entry `id`: `"<kind code>:<name>"`, kind code 0 to 3 (`formats/types.md` §5). |
| `eidovra.tileset.external` | tileset | `Int` | External entry id of an external tileset. |

The slice colour has no key: the file stores it in the user data of the slice. On import the colour
moves to `Slice.colour` and `Slice.user_data.colour` is set to `None`. On export `Slice.colour` is
written as the colour of the slice's user data chunk, and a slice's `user_data.colour` is always
`None` in a decoded value (an invariant of this part; `structure/types.md` §9 keeps the field).

Keys under `eidovra.` that are not in this table are read as user properties and kept (ADR-0490,
§6.2).

### 3.4 Supported content and lossy content

REQ-ASE-611 and REQ-ASE-619 apply to **supported content**, which is the set below. Content outside
the set is either refused or lossy as the row states.

| Feature | Status | Notes |
|---|---|---|
| Layers, kinds, flags, blend (values 0..=18), opacity, names, tree | exact | §3, §3.5 |
| Cels: raw, compressed, linked, tilemap; position, opacity, z-index | exact | §4.2, §5.3 |
| Cel extra (precise bounds) | exact | §3.3 |
| Palette (new chunk), palette names | exact | §4.3 |
| Old palette chunks, when no new palette chunk exists | lossy by design (written as new) | §3 |
| Tags (name, range, direction, repeat, colour) | exact | §3 |
| Slices (keys, bounds, nine-patch, pivot, colour) | exact | §3 |
| Tilesets (inline tiles, base index, external key) | exact | §3 |
| Mask chunk 0x2016 | lossy by design, warned | §3 |
| Colour profile none and srgb, gamma | exact | §3 |
| Colour profile ICC | exact | §3 |
| Colour profile type 0 with a gamma | lossy, warned (`NoneProfileGammaDropped`) | §3 |
| User data text and colour | exact | §3.2 |
| User data properties of types bool, int (all widths), fixed, float, double, string | exact (integers that fit `i64`; fixed and float as `f64`) | §3.4 table below |
| User data properties of types point, size, rect, vector, nested map, UUID, uint64 above `i64::MAX`, and non-finite floats | lossy, warned (`UnsupportedPropertyType(code)`) | the value is dropped |
| Eidovra-only data (§6.1) | refused on export unless `allow_drop` | ADR-0490 |
| Frame durations | exact for 1..=65,535 ms; a zero frame duration is stored as 1 ms with a diagnostic (§4.1 rule 11) | §4.1 |
| Canvas and cel sizes | exact within §10 | §10 |

Property type codes map to `PropertyValue` (`structure/types.md` §10) as follows: `0x0001` to `Bool`;
`0x0002` to `0x0009` (int and uint, widths 8 to 64) to `Int(i64)`; `0x000A` (FIXED) to `Float`;
`0x000B` and `0x000C` to `Float`; `0x000D` (string) to `Text`. Strings must be valid UTF-8, else
`err:sprite.format_invalid_field`. A property key must be 1 to 64 bytes, else
`err:sprite.format_invalid_field`. The remaining codes are the lossy rows above. Nested maps are
skipped with their nesting depth counted against §10.

### 3.5 Names, indices and identifiers

- **Layer names** (part C `LayerName`, 1..=128 bytes UTF-8, no control characters): an empty name
  becomes `Layer N` (N is the 1-based file order of the layer) with `LayerNameDefaulted(N)`; a name
  longer than 128 bytes is cut at the last character boundary at or below 128 bytes with
  `LayerNameTruncated(N)`; each control character (U+0000..U+001F, U+007F) is replaced by U+FFFD with
  `LayerNameControlReplaced(N)`. Invalid UTF-8 is `err:sprite.format_invalid_field`. Names are not
  unique in part C, so duplicates are kept.
- **Tag names** (`TagName`, 1..=64 bytes, unique within the sprite): empty, longer than 64 bytes, or
  a duplicate name is `err:sprite.format_invalid_field`.
- **Slice names** (`SliceName`, 1..=128 bytes, unique within the sprite): empty, longer, or duplicate
  is `err:sprite.format_invalid_field`.
- **Palette entry names** (RAS `PaletteName`, 1..=64 bytes, no control characters): an invalid name
  is `palette.name_invalid` (RAS code), refused.
- **Frame indices** (file) to `Id<Frame>`: index `i` is `Sprite.frame_order[i]`. An index at or above
  the frame count is `err:sprite.format_invalid_field`.
- **Layer indices** (file) are positions in the file's layer chunk order, bottom to top; an index
  outside the layers read so far is `err:sprite.format_invalid_field`.

### 3.6 Blend mode codes

The layer blend field is a WORD. The values are those of the specification's blend list (S-ASE-SPEC,
§14), mapped to the RAS `BlendMode` variants of `raster/compositing.md`:

| Code | Blend | Code | Blend | Code | Blend |
|---|---|---|---|---|---|
| 0 | Normal | 7 | ColorBurn | 14 | Color |
| 1 | Multiply | 8 | HardLight | 15 | Luminosity |
| 2 | Screen | 9 | SoftLight | 16 | Addition |
| 3 | Overlay | 10 | Difference | 17 | Subtract |
| 4 | Darken | 11 | Exclusion | 18 | Divide |
| 5 | Lighten | 12 | Hue | | |
| 6 | ColorDodge | 13 | Saturation | | |

Any other value reads as `Normal` with warning `UnknownBlendMode(value)`. Export writes the code of
the variant; the table is the only mapping and it is bijective on 0..=18.

```noema ase.blend_code
def ase.blend_of_code :: int -> blend_mode.
ase.blend_of_code(C) := ( C == 0 -> Normal() ; C == 1 -> Multiply() ; C == 2 -> Screen() ; C == 3 -> Overlay() ; C == 4 -> Darken() ; C == 5 -> Lighten() ; C == 6 -> ColorDodge() ; C == 7 -> ColorBurn() ; C == 8 -> HardLight() ; C == 9 -> SoftLight() ; C == 10 -> Difference() ; C == 11 -> Exclusion() ; C == 12 -> Hue() ; C == 13 -> Saturation() ; C == 14 -> Color() ; C == 15 -> Luminosity() ; C == 16 -> Addition() ; C == 17 -> Subtract() ; C == 18 -> Divide() ; unreachable("ase.blend_code.unmapped") ).

def ase.code_of_blend :: blend_mode -> int.
ase.code_of_blend(V) := case(V, [ Normal() => 0, Multiply() => 1, Screen() => 2, Overlay() => 3, Darken() => 4, Lighten() => 5, ColorDodge() => 6, ColorBurn() => 7, HardLight() => 8, SoftLight() => 9, Difference() => 10, Exclusion() => 11, Hue() => 12, Saturation() => 13, Color() => 14, Luminosity() => 15, Addition() => 16, Subtract() => 17, Divide() => 18 ]).
```

## 4. Decoding

### 4.1 Header, frames and durations

```text
decode_ase(bytes, options, limits) -> Result<(Sprite, ImportReport), CommandError>:
  1. len(bytes) <= limits.max_input_bytes (256 MiB), else err:sprite.format_limit_exceeded
  2. len(bytes) >= 128, else err:sprite.format_truncated
  3. header.magic == 0xA5E0, else err:sprite.format_magic
  4. header.file_size <= len(bytes); if file_size < len(bytes): warning TrailingBytes(len - file_size);
     if file_size > len(bytes): err:sprite.format_truncated
  5. colour_depth in {32, 16, 8}, else err:sprite.format_invalid_depth
  6. width, height >= 1 and width * height <= limits.max_canvas_pixels (67,108,864, the part C
     SpriteSize limit), else err:sprite.format_limit_exceeded
  7. frame_count >= 1, else err:sprite.format_invalid_field
  8. for each frame i:
       frame header at cursor; byte_count >= 16 and cursor + byte_count <= file_size, else err:sprite.format_truncated
       magic == 0xF1FA, else err:sprite.format_frame_magic
       chunk_count = (old == 0xFFFF) ? new : (new != 0 ? new : old); chunk_count <= 1,048,576
       read chunk_count chunks; size >= 6 and within byte_count, else err:sprite.format_truncated
       duration_ms(i) = the value of rule 11
       cursor += byte_count
  9. cursor == file_size after the last frame, else warning TrailingBytes(file_size - cursor)
 10. apply chunks in the order of §3 with the attachment rules of §3.2; resolve linked cels (§4.2);
     build the Sprite; validate it with the part C invariants (INV-ASE-400..404) before returning
 11. Frame duration rule (ruling R6.4): the frame's own duration is stored as read when it is non-zero. A zero
     frame duration is stored as 1 ms and `FrameDurationRaised(i)` is recorded, whatever the header speed is,
     because the model range is `1..=65535` (`formats/types.md` §6) and a 0 ms frame is not representable in
     the pixel editor's interface. The header speed is read and validated, and is not used for any duration. A zero is
     never stored.
```

Options: when `options.first_frame_only`, step 8 still validates every frame header and chunk size,
and steps 10 and 11 apply to frame 1 only.

### 4.2 Pixel decoding and cel types

For cel types 0 (raw) and 2 (compressed image), the uncompressed byte count is `w * h * bpp`, with
`bpp` 4, 2 or 1 from the depth. Type 2 uses zlib (RFC 1950), decompressed with a hard output limit of
`w * h * bpp`. A stream that would produce more is `err:sprite.format_zlib`; a stream that produces
fewer or more than exactly `w * h * bpp` bytes is `err:sprite.format_cel_size_mismatch`. The decoder
stops reading the stream at the limit, so the bytes it reads are bounded by `w * h * bpp + 1`.

A cel with `w = 0` or `h = 0` has no pixels: it is an image cel with an empty buffer at its position.
Each cel's `w * h` must be at most 67,108,864 (§10), else `err:sprite.format_limit_exceeded`, and the
running total of decoded bytes (§10) is checked before each allocation.

Type 1 (linked): the file gives a frame index. The target is the cel of the same layer at that frame;
the target must exist and must be an image cel (type 0 or 2). Targets are resolved after all frames
are read, so forward references are allowed. `CelContent::Linked(target_id)` is produced. A missing
target, a target that is itself linked, or a target on another layer is `err:sprite.format_invalid_field`.
A linked cel has no pixel data of its own in the file.

Type 3 (compressed tilemap): dimensions in tiles (WORD each) and the bits per tile are read from the
chunk. The tile words are zlib-decompressed and split by the masks stored in the chunk
(`tile_id = word & id_mask`, and the X, Y and diagonal flags from their masks), giving
`Tilemap { width, height, cells }` with `TileCell` values of `structure/types.md` §8. A tile id not
present in the referenced tileset is `err:sprite.format_invalid_field`.

### 4.3 Palette resolution

After all frames, the palette is the palette of the last `0x2019` chunk applied in file order (each
index keeps its last written value). If no `0x2019` chunk exists, the old palette chunk of §3 is
used. If neither exists, the palette is the default palette of the colour mode (part C), and warning
`NoPalette` is recorded for indexed sprites only.

## 5. Encoding

### 5.1 Header

`magic = 0xA5E0`; `file_size` is the final length; `frame_count` is the number of frames; width and
height are the canvas; `colour_depth` is 32 for `Rgba`, 16 for `Grayscale`, 8 for `Indexed`. Flags
are 1 and 2 set, plus 4 when any layer has a UUID. `speed_ms` is 0. `transparent_index` is the
sprite's transparent index for Indexed, else 0. `palette_colour_count` is the palette size, with 0
written for 256. Pixel ratio and grid follow the model; reserved bytes are zero.

### 5.2 Frames

Each frame writes a 16-byte header with `old_chunk_count = 0xFFFF` and the count in
`new_chunk_count`. `duration_ms` is the frame duration. The model holds `1..=65535` ms (`formats/types.md`
§6), so every written duration is non-zero and the decoder reads it unchanged (§4.1 rule 11 stores it without
change). The encoder writes speed 0 in the header, which the decoder ignores for durations.

### 5.3 Cel type choice

1. A cel with an empty buffer is type 0 with width 0 and height 0.
2. A `Linked` model cel is type 1 with the frame index of its target.
3. An `Image` cel is type 2 (zlib level 6, the Eidovra default for deterministic output, AC-ASE-610.1),
   or type 0 when `ExportOptions.cel_content` is `Raw`.
4. A `Tilemap` cel is type 3.

The encoder never creates a linked cel of its own: links exist only where the model has them. This
keeps the file exact and avoids the format's frame-order inheritance rule.

### 5.4 Chunk order

Frame 1 starts with the sprite user data chunk (rule 3.2), then frame 1's user data if any; then the
palette `0x2019` (full), the colour profile `0x2007`, the external files `0x2008`, layers `0x2004`
bottom to top, each followed by its user data; then per layer in the same order its cels, each cel
with `0x2006` before its user data; then tags `0x2018` followed by each tag's user data in tag order;
then tilesets `0x2023` with their user data; then slices `0x2022` with their user data. Frames 2..n
start with the frame's user data chunk when it has any, then the cels in layer order. Chunk counts are
exact. Mask `0x2016` and path `0x2017` are never written.

### 5.5 Determinism

For a fixed sprite model and a fixed encoder version, the output bytes are identical on every
platform: zlib level and chunk order are fixed. The encoder version is a constant of this part and
is recorded in `ExportReport.encoder`.

### 5.6 Zlib route

The zlib codec of cel (§4.2) and tileset (§5.3) streams is in `eidovra-pixel-editor` and uses `miniz_oxide`
directly, pure Rust, for deflate and inflate only (ADR-1156). It does not go through `eidovra-export`,
which has no edge to this crate, and it does not use `png` or `flate2`. The route is allow-listed: the
`miniz_oxide` row of `architecture/crate-graph.md` §4 names `eidovra-pixel-editor` as a direct dependent, and the
`deny.toml` wrapper list of `architecture/enforcement-lints.md` §5 names `eidovra-pixel-editor` beside `eidovra-export`,
`png` and `flate2`, so the dependency check passes with no further row. The crate version is the one pinned by
PLAT (`platforms/technology-baseline.md`) and is part of the encoder version of §5.5. The PLAT pin row still
says that this route is missing; that text is raised as DEF-PLAT-R9-465.

## 6. Eidovra-only data

### 6.1 Data the file cannot hold

Document data with no pixel editor representation is never written to a `.pixel-editor` file. The categories
are the variants of `type:DroppedOnExport` (`formats/types.md` §4): other sprites of the document and
the assets, generators, scenes, clips, overrides, conflicts, art direction and export profiles of
`contracts.md` §3.1. The encoder fills `ExportReport.dropped` with each category present. With
`allow_drop` false the query returns `err:sprite.export_would_drop_data` and no bytes; with
`allow_drop` true the bytes are written without that data. The native project format (PER) keeps
everything, so a project save never drops data.

### 6.2 Data kept as user data

Eidovra data that belongs to a sprite and has a user-data home is written as user data on the object
it describes, under the reserved namespace `eidovra.` (ADR-0490). Example: a sprite created by a
generator keeps `eidovra.generator` as a property of the sprite. Keys read back are placed in the
model. Unknown keys under `eidovra.` are kept as user properties; a user property of another
namespace that the reader does not know is kept too, and when the caller asks for the report it is
listed as `UnknownProperty(key)`.

### 6.3 External references

Chunk `0x2008` names external palettes, tilesets and extension namespaces. A file reader in the core
has no ambient authority (`contracts.md` §2 rule 5), so external files are never opened on import. The
reference is kept (§3.3), `ExternalUnresolved` is recorded for each palette and tileset entry, and an
external tileset is empty until the user relinks it through a boundary command owned by PLAT. Export
writes every reference back.

### 6.4 Warnings

Warnings are the variants of `AseFormatWarning` (`formats/types.md` §4). They never make an operation
fail. The variants this file emits are `TrailingBytes`, `UnknownChunk`, `UnknownFlagBits`,
`MaskConverted`, `ExternalUnresolved`, `NoPalette`, `UnknownBlendMode`, `UnknownProperty`,
`UnsupportedPropertyType`, `LayerNameDefaulted`, `LayerNameTruncated`, `LayerNameControlReplaced`,
`IccProfileDropped`, `NoneProfileGammaDropped` and `TilesetTileZeroCleared`.

`UnknownChunk(kind)` is produced for a chunk kind outside §2, including kinds added by later pixel editor
releases. `UnknownFlagBits { chunk, bits }` is produced when a known chunk sets a flag bit that this
part does not define (for example layer flag bits above 64): the bits are ignored and the rest of
the chunk is read as specified (§7).

## 7. Version handling

- The format has no version field. Compatibility is decided by the magic values and chunk structure.
- The decoder accepts every file with the magic values of §4.1. Chunk kinds not named in §2 are
  skipped with `UnknownChunk`, so a newer file opens with its known content.
- A known chunk whose data is shorter than its layout requires is `err:sprite.format_truncated`. A
  longer one is accepted and its extra bytes are ignored.
- A known chunk with unknown flag bits reads its defined fields and warns `UnknownFlagBits`. A
  change of meaning of an existing flag bit by a later release is not detected by this part; the
  claim of REQ-ASE-615 is limited to the corpus versions named there.
- The encoder writes the layout of §3 only. Eidovra writes no extension chunks.

## 8. Operations

These are the entry points of this file. The codes of §8.4 are the only errors they return, plus the
format codes of the other files of this part (listed in `formats/index.md`).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ase_input_bytes_max` | `268435456` | bytes | `REQ-ASE-613` |
| `limit.ase_canvas_pixels_max` | `67108864` | pixels | `REQ-ASE-613` |
| `limit.ase_chunks_per_frame_max` | `1048576` | chunks | `REQ-ASE-613` |
| `limit.ase_cel_pixels_max` | `67108864` | pixels | `REQ-ASE-613` |
| `limit.ase_decoded_bytes_max` | `1073741824` | bytes | `REQ-ASE-613` |
| `limit.ase_encode_output_max` | `536870912` | bytes | `REQ-ASE-613` |

### type:SpriteCommand — Payload enum of the `sprite` namespace

- **Owner:** ASE

One variant per `cmd:sprite.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SpriteCommand {
    Import { format: FormatId, source: ContentHash, project: Id<Project>, options: ImportOptions },
    ExportFile { sprite: Id<Sprite>, options: ExportOptions },
    ImportSequence { project: Id<Project>, files: Vec<SequenceFile> },
    ReopenClosed { document: Option<Id<Document>> },
    Transfer { source_document: Id<Document>, source_sprite: Id<Sprite>, target_document: Id<Document>, target_sprite: Id<Sprite>, items: TransferItems, after_frame: Option<Id<Frame>>, above_layer: Option<Id<Layer>> },
    AssignProfile { document: Id<Document>, sprite: Id<Sprite>, profile: ColourProfile },
    ConvertProfile { document: Id<Document>, sprite: Id<Sprite>, target: ColourProfile },
    Create { document: Id<Document>, name: SpriteName, size: SpriteSize, colour_mode: ColorMode, pixel_ratio: PixelRatio, background: Option<PixelValue> },
    Delete { document: Id<Document>, sprite: Id<Sprite> },
    Duplicate { document: Id<Document>, sprite: Id<Sprite>, name: SpriteName },
    ResizeCanvas { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, patch: SpritePatch },
}
```

### cmd:sprite.import — Create a document from staged bytes

- **Satisfies:** REQ-ASE-600, REQ-ASE-611, REQ-ASE-613, REQ-ASE-615, REQ-ASE-619
- **Gating:** REQ-ASE-600, REQ-ASE-601, REQ-ASE-602, REQ-ASE-603, REQ-ASE-604, REQ-ASE-605, REQ-ASE-606, REQ-ASE-607, REQ-ASE-608, REQ-ASE-609, REQ-ASE-611, REQ-ASE-613, REQ-ASE-614, REQ-ASE-615, REQ-ASE-616, REQ-ASE-617, REQ-ASE-618, REQ-ASE-619
- **Effects:** none
- **Limits:** limit.ase_input_bytes_max, limit.ase_canvas_pixels_max, limit.ase_chunks_per_frame_max, limit.ase_cel_pixels_max, limit.ase_decoded_bytes_max
- **Payload:** `SpriteImportRequest { format: FormatId, source: ContentHash, project: Id<Project>, options: ImportOptions }`.
  `source` is a blob placed in the store by a boundary (`contracts.md` §5, PickFile result). `project`
  is the project that owns the new document (§8.5). `format` is `Ase` here.
- **Result:** `SpriteImportResult { document: Id<Document>, report: ImportReport }`.
- **Errors:** `err:sprite.format_magic`, `err:sprite.format_truncated`, `err:sprite.format_frame_magic`, `err:sprite.format_invalid_depth`, `err:sprite.format_invalid_field`, `err:sprite.format_zlib`, `err:sprite.format_cel_size_mismatch`, `err:sprite.format_limit_exceeded`, `err:sprite.corrupt_structure` (structure/errors.md), `err:sprite.import_source_missing`, `err:project.not_found`, `err:document.limit_exceeded` (PER).
- **Undo:** none. The command creates a document; closing it is a PER operation.
- **Surfaces:** `ui:menu.file.import_sprite` (the file pick, then `qry:sprite.probe` selects the format); MCP tool `sprite.import`; CLI `eidovra --batch <file>` (`parity/part-d.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ blob_present(State, Source)` | `err:sprite.import_source_missing` | `REQ-ASE-600` |
| 2 | `\+ map.has(projects(session(State)), Project)` | `err:project.not_found` | `REQ-ASE-600` |
| 3 | `bytes_len(blob.bytes(State, Source)) > limit.ase_input_bytes_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 4 | `bytes_len(blob.bytes(State, Source)) < 128` | `err:sprite.format_truncated` | `AC-ASE-600.1` |
| 5 | `\+ header_magic_ok(blob.bytes(State, Source))` | `err:sprite.format_magic` | `AC-ASE-600.1` |
| 6 | `header_file_size(blob.bytes(State, Source)) > bytes_len(blob.bytes(State, Source))` | `err:sprite.format_truncated` | `REQ-ASE-615` |
| 7 | `\+ header_depth_ok(blob.bytes(State, Source))` | `err:sprite.format_invalid_depth` | `REQ-ASE-600` |
| 8 | `header_width(blob.bytes(State, Source)) < 1 or header_height(blob.bytes(State, Source)) < 1 or header_width(blob.bytes(State, Source)) * header_height(blob.bytes(State, Source)) > limit.ase_canvas_pixels_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 9 | `header_frame_count(blob.bytes(State, Source)) < 1` | `err:sprite.format_invalid_field` | `REQ-ASE-600` |
| 10 | `frame_header_short(blob.bytes(State, Source))` | `err:sprite.format_truncated` | `REQ-ASE-600` |
| 11 | `\+ frame_magic_ok(blob.bytes(State, Source))` | `err:sprite.format_frame_magic` | `REQ-ASE-600` |
| 12 | `frame_chunk_count(blob.bytes(State, Source)) > limit.ase_chunks_per_frame_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 13 | `chunk_short(blob.bytes(State, Source))` | `err:sprite.format_truncated` | `REQ-ASE-600`, `REQ-ASE-615` |
| 14 | `max_cel_pixels(blob.bytes(State, Source)) > limit.ase_cel_pixels_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 15 | `decoded_bytes_total(blob.bytes(State, Source)) > limit.ase_decoded_bytes_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 16 | `zlib_invalid(blob.bytes(State, Source))` | `err:sprite.format_zlib` | `AC-ASE-602.3` |
| 17 | `cel_size_mismatch(blob.bytes(State, Source))` | `err:sprite.format_cel_size_mismatch` | `AC-ASE-602.2` |
| 18 | `field_invalid(blob.bytes(State, Source))` | `err:sprite.format_invalid_field` | `REQ-ASE-601`, `REQ-ASE-602`, `REQ-ASE-603`, `REQ-ASE-604`, `REQ-ASE-605`, `REQ-ASE-606`, `REQ-ASE-607` |
| 19 | `structure_invalid(blob.bytes(State, Source))` | `err:sprite.corrupt_structure` | `INV-ASE-400` |
| 20 | `document_count_exceeded(State, Project)` | `err:document.limit_exceeded` | `REQ-ASE-600` |
| 21 | `true` | `ok(sprite.imported_state(State, Project, blob.bytes(State, Source), Options), sprite.import_result(State, Project, blob.bytes(State, Source), Options), [])` | `REQ-ASE-600`, `REQ-ASE-611`, `REQ-ASE-615` |

The payload fields are `Source` (the staged blob), `Project` and `Options`; `blob.bytes(State, Source)` is the blob read from the store, and `sprite.import_document(State, Project, Source, Options)` is the id of the document the import creates (the `document` of `SpriteImportResult`), and `Format` is `Ase` for this table. The rows are the checks of section 4.1 in their step order: the blob and project checks first, then steps 1 to 9, then the chunk checks of step 10, in the order that makes each limit checked before the memory it protects is allocated (section 10), then the per-format codes, then the document limit of the project (section 8.5). The per-format codes of `other-formats.md` §7 belong to the format commands of that file and are not returned by this path. The random byte strings of AC-ASE-600.1 are test inputs and need no generator.

Outcome 27 creates the document in the project; that creation is recorded as one history entry of the import, which the transition appends (ADR-1171, decision D1).


### type:ProbeResult

- **Owner:** ASE

```rust
pub struct ProbeResult {
    pub format: Option<FormatId>,   // None when no supported format recognises the content
    pub width: u32,                 // 0 when format is None
    pub height: u32,
    pub frames: u32,
    pub depth: u16,                 // colour depth in bits (32, 16, 8 for Ase); 0 when format is None
}
```

The result of `qry:sprite.probe` (below). `FormatId` is `formats/types.md` §1.

### type:SpriteQuery — Payload enum of the `sprite` namespace

- **Owner:** ASE

One variant per `qry:sprite.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SpriteQuery {
    Probe { bytes: ContentHash },
    Encode { sprite: Id<Sprite>, options: ExportOptions },
    Sequence { name: SmolStr, listing: Vec<SmolStr> },
    ClosedDocuments,
    Validate { sprite: Id<Sprite> },
    Info { sprite: Id<Sprite> },
}
```

### qry:sprite.probe — Identify a file format from its first bytes

- **Satisfies:** REQ-ASE-600
- **Gating:** REQ-ASE-600
- **Limits:** none
- **Parameters:** `{ bytes: ContentHash }`. Reads at most the first 128 bytes and the first frame header.
- **Result:** `ProbeResult { format: Option<FormatId>, width: u32, height: u32, frames: u32, depth: u16 }`. `format` is `None` when no supported format recognises the content. Width, height, frames and depth are 0 when `format` is `None`.
- **Errors:** `err:sprite.import_source_missing` when the blob is absent. Unknown content is not an error.

The query is pure and changes no state. Format detection looks at magic values only (§11).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ blob_present(State, Bytes)` | `err:sprite.import_source_missing` | `REQ-ASE-600` |
| 2 | `true` | `ok(sprite.probe_result(Bytes))` | `REQ-ASE-600`, `AC-ASE-600.1` |

The parameter is `Bytes` (a `ContentHash`). Row 2 is taken for every content, so unknown content is not an error: it gives `format` `None` and zero width, height, frames and depth (ProbeResult).


### qry:sprite.encode — Encode a sprite into a format

- **Satisfies:** REQ-ASE-610, REQ-ASE-611, REQ-ASE-612, REQ-ASE-614
- **Gating:** REQ-ASE-610, REQ-ASE-611, REQ-ASE-612, REQ-ASE-613, REQ-ASE-614
- **Limits:** limit.ase_encode_output_max
- **Parameters:** `{ sprite: Id<Sprite>, options: ExportOptions }` (`formats/types.md` §2) with `format: Ase`. Other formats use the same query with their own `format` (`png-gif.md` §5, `other-formats.md`).
- **Result:** `EncodeResult { bytes: ContentHash, report: ExportReport }`. The bytes are stored as a blob by the caller.
- **Errors:** `err:sprite.not_found`, `err:sprite.export_would_drop_data`, `err:sprite.format_limit_exceeded` (output above 512 MiB), `err:sprite.export_option_unsupported`, `err:sprite.export_frame_range`, `err:sprite.export_layer_not_found`.

The query is pure. The same sprite and options always produce the same bytes (REQ-ASE-610).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-ASE-610` |
| 2 | `options_allow_drop(Options) == false and eidovra_only_data_present(State, Sprite)` | `err:sprite.export_would_drop_data` | `AC-ASE-612.1` |
| 3 | `encoded_output_bytes(State, Sprite, Options) > limit.ase_encode_output_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 4 | `option_unsupported(Options, ase)` | `err:sprite.export_option_unsupported` | `REQ-ASE-610` |
| 5 | `frame_selection_invalid(State, Sprite, Options)` | `err:sprite.export_frame_range` | `REQ-ASE-610` |
| 6 | `layer_selection_not_unique(State, Sprite, Options)` | `err:sprite.export_layer_not_found` | `REQ-ASE-610` |
| 7 | `true` | `ok(sprite.encode_result(State, Sprite, Options))` | `REQ-ASE-610`, `REQ-ASE-611`, `REQ-ASE-612`, `REQ-ASE-614` |

The parameters are `Sprite` and `Options` (`ExportOptions` with `format` `Ase`). The rows follow the order of the `Errors` field. The encoder runs no check after a refusal and writes no bytes. `frame_selection_invalid` and `layer_selection_not_unique` are the selection rules of `formats/types.md` section 3, and `option_unsupported` the rule of section 2.1 of that file, as the detail of the code names. Row 3 is checked while writing, so the output bound applies to the encoded size (section 10).




### cmd:sprite.export_file — Encode and write a file

- **Satisfies:** REQ-ASE-610, REQ-ASE-612
- **Gating:** REQ-ASE-610, REQ-ASE-611, REQ-ASE-612, REQ-ASE-613, REQ-ASE-614
- **Limits:** limit.ase_encode_output_max
- **Payload:** `SpriteExportFileRequest { sprite: Id<Sprite>, options: ExportOptions }`.
- **Result:** `SpriteExportFileResult { report: ExportReport }`.
- **Effects:** eff:PickFile, eff:WriteFiles. `Effect::PickFile` with a save request asks PLAT for a destination token (PLAT names the save variant, `formats/_interfaces.md` contract issue 11). The encoded bytes, with their SHA-256, are then written by `Effect::WriteFiles(FileWriteRequest)` (ruling R2.6; `contracts.md` §5). The command never names a path (`contracts.md` §2 rule 5). The capability `export.write` gates the write (SEC).
- **Errors:** `err:sprite.not_found`, `err:sprite.export_would_drop_data`, `err:sprite.format_limit_exceeded`, `err:sprite.export_option_unsupported`, `err:sprite.export_frame_range`, `err:sprite.export_layer_not_found` (every code of `qry:sprite.encode`).
- **Undo:** none. The document is not changed.
- **Surfaces:** `ui:menu.file.export_as`, `ui:menu.file.save_copy_as` (Save copy as: this command is the pixel editor's Save Copy As, which leaves the document, its location and its dirty state unchanged, `parity-gaps/file-commands.md` §2); MCP tool `sprite.export_file`; CLI `--save-as <file>` (`parity/part-d.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-ASE-610` |
| 2 | `options_allow_drop(Options) == false and eidovra_only_data_present(State, Sprite)` | `err:sprite.export_would_drop_data` | `AC-ASE-612.1` |
| 3 | `encoded_output_bytes(State, Sprite, Options) > limit.ase_encode_output_max` | `err:sprite.format_limit_exceeded` | `REQ-ASE-613` |
| 4 | `option_unsupported(Options, ase)` | `err:sprite.export_option_unsupported` | `REQ-ASE-610` |
| 5 | `frame_selection_invalid(State, Sprite, Options)` | `err:sprite.export_frame_range` | `REQ-ASE-610` |
| 6 | `layer_selection_not_unique(State, Sprite, Options)` | `err:sprite.export_layer_not_found` | `REQ-ASE-610` |
| 7 | `true` | `ok(State, sprite.export_file_result(State, Sprite, Options), [PickFile(sprite.save_request(Sprite, Options)), WriteFiles(sprite.file_write(State, Sprite, Options))])` | `REQ-ASE-610`, `REQ-ASE-612` |

A successful export also replaces the document's remembered export (`LastExport`, `parity-gaps/file-commands.md` §3), which Repeat Last Export runs again. The payload fields are `Sprite` and `Options`. The rows are those of `qry:sprite.encode` (the same codes, the same guards), so a refused export changes no state and emits no effect. Row 7 is the only successful row: the bytes are encoded, a destination token is asked of PLAT (`eff:PickFile`) and the bytes are written (`eff:WriteFiles`). The command never names a path.


### 8.4 Errors of this file

| Code | When |
|---|---|
| `err:sprite.format_magic` | header magic is not 0xA5E0 |
| `err:sprite.format_truncated` | input shorter than the header or the declared file size, a frame or chunk past its container, or a chunk shorter than its layout |
| `err:sprite.format_frame_magic` | a frame header magic is not 0xF1FA |
| `err:sprite.format_invalid_depth` | colour depth not 32, 16 or 8 |
| `err:sprite.format_invalid_field` | a field outside its valid range: zero frame count, child level skip, a linked target that is missing, linked or on another layer, tile id absent from its tileset, palette size above 256, tag or slice name invalid or duplicate, frame or layer index out of range, tag direction above 3, invalid UTF-8, external kind above 3, a user data chunk with no object to take it |
| `err:sprite.format_zlib` | zlib stream invalid, or expanding past the cel's size |
| `err:sprite.format_cel_size_mismatch` | a decompressed cel is not exactly `w * h * bpp` bytes |
| `err:sprite.format_limit_exceeded` | a limit of §10 is exceeded |
| `err:sprite.export_would_drop_data` | save without `allow_drop` while Eidovra-only data is present (§6.1) |
| `err:sprite.export_option_unsupported` | an option at a non-default value that the output does not honour (`formats/types.md` §2.1); detail `option` and `format` |
| `err:sprite.export_frame_range` | a frame selection that is empty, reversed, out of range, or names an unknown tag (`formats/types.md` §3) |
| `err:sprite.export_layer_not_found` | a layer selection that matches no layer or matches two (`formats/types.md` §3) |
| `err:sprite.import_source_missing` | the staged content hash names no blob in the store |

### 8.5 Project of an imported document

A document created by `cmd:sprite.import` belongs to the project named in the request. The UI and the
CLI always supply one. The UI supplies the session's scratch project, which PER creates with
`cmd:project.new` when the session starts and which holds every untitled document of the session. The
CLI creates one project per invocation. A document is therefore never without a project
(`persistence/commands-project-document.md` `cmd:document.create`).

## 9. Requirements and acceptance criteria

The requirements, acceptance criteria and tests are in `formats/ase-chunks-requirements.md`.

## 10. Resource constraints

Each limit is checked before the memory it protects is allocated (REQ-ASE-613). Every limit is a named constant, so
the decode and encode work bounded by them is pure work of bounded size that may run inside `transition` under ADR-1063
and ADR-0471; a request beyond a limit is refused before any decoding or encoding starts.

| Limit | Value | Enforced at |
|---|---|---|
| Maximum input bytes | 268,435,456 (256 MiB) | §4.1 step 1 |
| Maximum canvas pixels (`width * height`) | 67,108,864 (8192 x 8192; the part C `SpriteSize` limit) | §4.1 step 6 |
| Maximum canvas width or height | 65,535 (format WORD) | §4.1 step 5 |
| Maximum pixels of one cel (`w * h`) | 67,108,864 | §4.2 |
| Maximum decoded bytes per import (sum of all cel buffers, tile buffers and palette bytes) | 1,073,741,824 (1 GiB) | §4.2, checked before each allocation |
| Maximum frames | 65,535 | §4.1 step 7 |
| Maximum chunks per frame | 1,048,576 | §4.1 step 8 |
| Maximum decompressed bytes per cel | `w * h * bpp` of that cel | §4.2 |
| Maximum user data nesting | 128 | §3.4 |
| Maximum properties per object | 256 (the part C `UserData.properties` limit); a larger map is `err:sprite.format_limit_exceeded` | §3.4 |
| Maximum user data text per object | 4,096 bytes (part C) | §3.2 |
| Maximum encoder output | 536,870,912 bytes (512 MiB), checked while writing | §8 `qry:sprite.encode` |

The decoded-bytes budget is per import. A sprite whose cels together exceed it is refused as a whole.

## 11. Platform, security and interaction notes

- Platform: identical on native and wasm32 (`contracts.md` §10). The wasm build runs the decoder on a
  worker (ADR-0005); no file is read on the main thread.
- Security: every length field is bounds-checked before a read; no field names a path, a process or a
  URL (§6.3). Blob contents are untrusted and fully validated before any model value is built.
- Format detection by magic only. The export dialog shows the format chosen by the user, and the
  extension never decides the import format (`ui:menu.file.import_sprite`).

## 12. Testing

TEST-ASE-600..619 are in `formats/ase-chunks-requirements.md` under the heading "Testing".

## 13. Requirement-to-test coverage

Every REQ of `ase-chunks-requirements.md` has at least one AC, and every AC has one TEST.

## 14. References

- S-ASE-SPEC: pixel editor file format specification, https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md (layouts, chunk kinds, flags, blend codes, tag directions and repeat, property codes, legacy frame speed; fetched 2026-12-07)
- RFC 1950 (zlib) and RFC 1951 (DEFLATE), https://www.rfc-editor.org/rfc/rfc1950
- Baseline and sources: `editor/pixel-editor/baseline.md`
