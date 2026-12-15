# Requirements and tests for pxl-chunks.md (PXL part D)

This file holds the requirements of `pxl-chunks.md` §9, their acceptance criteria and the tests of §12.
Owner: PXL (part D). Identifiers: REQ-PXL-600..619, AC-PXL-600..619, TEST-PXL-600..619.

## 9. Requirements and acceptance criteria

### REQ-PXL-600 — Header and frame recognition

- **Statement:** Import recognises a file by its magic values and rejects anything else with the codes of `pxl-chunks.md` §4.1; export writes the header of §5.1.
- **Priority:** must

#### AC-PXL-600.1 — Magic rejection

- **Criterion:** For 10,000 random byte strings of 128 bytes or more, and 1,000 mutations of a valid file's first 128 bytes whose magic is not 0xA5E0, every input returns err:sprite.format_magic. Random strings shorter than 128 bytes return err:sprite.format_truncated, in 10,000 of 10,000 cases. Zero exceptions.
- **Verification:** fuzz
- **Class:** exact
```formal
statement := all(B, array(u8),
        holds(array.len(B) >= 128 and magic(pxl.decode_header(B)) \== 0xA5E0) => holds(pxl.import(B) == Err("sprite.format_magic")))
    & all(B, array(u8),
        holds(array.len(B) >= 128 and magic(pxl.decode_header(B)) \== 0xA5E0) => holds(pxl.import(B) == Err("sprite.format_magic")))
    & all(B, array(u8),
        holds(array.len(B) < 128) => holds(pxl.import(B) == Err("sprite.format_truncated"))).
evidence := [sampled(gen.RandomBytesAtLeast128, 10000), sampled(gen.MutatedHeaderBytes, 1000), sampled(gen.RandomBytesBelow128, 10000)].
```

#### AC-PXL-600.2 — Header round-trip

- **Criterion:** For 500 generated sprites of each depth (32, 16, 8), the encoded header's width, height, depth, frame count, transparent index and colour count equal the model values. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(depth(32))), generated(500, sprites(depth(16))), generated(500, sprites(depth(8)))].
forward := [pxl.encode(S)].
backward := [pxl.decode_header(pxl.encode(S))].
expect := [width(pxl.decode_header(pxl.encode(S))) == width(size(S)), height(pxl.decode_header(pxl.encode(S))) == height(size(S)),
           colour_depth(pxl.decode_header(pxl.encode(S))) == pxl.depth_bits(colour_mode(S)), frame_count(pxl.decode_header(pxl.encode(S))) == array.len(frame_order(S)),
           transparent_index(pxl.decode_header(pxl.encode(S))) == pxl.transparent_index(S), palette_colour_count(pxl.decode_header(pxl.encode(S))) == palette.len(palette(S))].
```

### REQ-PXL-601 — Layer tree, names and flags

- **Statement:** Layer chunks produce the layer tree, names, kinds, flags, blend mode and opacity of `pxl-chunks.md` §3, §3.1, §3.5 and §3.6, and export writes them in the same order.
- **Priority:** must

#### AC-PXL-601.1 — Layer round-trip

- **Criterion:** For 1,000 generated sprites with nested groups up to depth 8, decode(encode(sprite)) yields the same tree, names, kinds, flags (`derived` excepted, AC-PXL-601.4), blend modes and opacities, with `locked` and `movement_locked` generated independently so that all four combinations occur. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(group_nesting(0, 8), layer_flag(locked, independent), layer_flag(movement_locked, independent)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [root_layers(pxl.decode(pxl.encode(S))) == root_layers(S), pxl.layers_without_derived(pxl.decode(pxl.encode(S))) == pxl.layers_without_derived(S)].
```

#### AC-PXL-601.2 — Child level rejection

- **Criterion:** A layer chunk whose child level exceeds the stack depth returns err:sprite.format_invalid_field, for 1,000 mutated files. Zero accepted.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(C, pxl_layer_chunk_case,
        holds(child_level(C) > stack_depth(C)) => holds(pxl.import(bytes(C)) == Err("sprite.format_invalid_field"))).
evidence := sampled(gen.LayerChunkCase, 1000).
```

#### AC-PXL-601.3 — Name rules

- **Criterion:** For 1,000 generated layer names of the cases empty, longer than 128 bytes, containing U+0001 and containing invalid UTF-8: an empty name imports as `Layer N` with `LayerNameDefaulted(N)`; a 200-byte name imports as its first 128 bytes cut at a character boundary with `LayerNameTruncated(N)`; U+0001 is replaced by U+FFFD with `LayerNameControlReplaced(N)`; invalid UTF-8 returns err:sprite.format_invalid_field. Zero differences over the 1,000 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_layer_name_case,
        (holds(array.len(raw(C)) == 0) => holds(pxl.import_layer_name(raw(C), index(C)) == Ok((str.concat("Layer ", str.of_int(index(C))), [LayerNameDefaulted(index(C))]))))
        & (holds(array.len(raw(C)) == 200) => holds(pxl.import_layer_name(raw(C), index(C)) == Ok((pxl.utf8_prefix(raw(C), 128), [LayerNameTruncated(index(C))]))))
        & (holds(pxl.has_u0001(raw(C))) => holds(pxl.import_layer_name(raw(C), index(C)) == Ok((pxl.replace_u0001(raw(C)), [LayerNameControlReplaced(index(C))]))))
        & (holds(\+ pxl.valid_utf8(raw(C))) => holds(pxl.import_layer_name(raw(C), index(C)) == Err("sprite.format_invalid_field")))).
evidence := sampled(gen.LayerNameCase, 1000).
```

#### AC-PXL-601.4 — The derived flag is not stored in the .pixel-editor file

- **Criterion:** For 200 generated sprites that hold one layer with `derived` true, the .pixel-editor encoding of that layer has the same bytes as the encoding of the same layer with `derived` false and `locked` true (Editable bit clear), and decoding it yields `derived` false and `locked` true. The Eidovra project encoding of `Layer` round trips `derived` true. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(200, sprites(layer_count(1), layer_flag(derived, true)))].
forward := [pxl.encode(S), pxl.encode(pxl.derived_as_locked(S))].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.encode(S) == pxl.encode(pxl.derived_as_locked(S)), derived(flags(pxl.sole_layer(pxl.decode(pxl.encode(S))))) == false,
           locked(flags(pxl.sole_layer(pxl.decode(pxl.encode(S))))) == true, derived(flags(pxl.sole_layer(S))) == true].
```

### REQ-PXL-602 — Cel decoding, linking and size checks

- **Statement:** Cels decode to pixel images, linked cels refer to their target cel as `CelContent::Linked`, and the decompressed size must match exactly.
- **Priority:** must

#### AC-PXL-602.1 — Pixel identity

- **Criterion:** For 1,000 generated sprites in each colour mode, the decoded pixel bytes of every cel equal the encoded bytes. Zero differing bytes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(colour_mode(Rgba()))), generated(1000, sprites(colour_mode(Grayscale()))), generated(1000, sprites(colour_mode(Indexed())))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.cel_pixel_bytes(pxl.decode(pxl.encode(S))) == pxl.cel_pixel_bytes(S)].
```

#### AC-PXL-602.2 — Size mismatch

- **Criterion:** A compressed cel whose stream decompresses to one byte more or less than `w * h * bpp` returns err:sprite.format_cel_size_mismatch, for 1,000 mutated files. Zero accepted.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(C, pxl_cel_size_case,
        holds(decompressed_len(C) == width(C) * height(C) * bytes_per_pixel(C) + 1 or decompressed_len(C) == width(C) * height(C) * bytes_per_pixel(C) - 1)
        => holds(pxl.import(bytes(C)) == Err("sprite.format_cel_size_mismatch"))).
evidence := sampled(gen.CelSizeCase, 1000).
```

#### AC-PXL-602.3 — Zlib bound

- **Criterion:** A compressed cel stream expanding to 1 GiB returns err:sprite.format_zlib after reading at most `w * h * bpp + 1` decompressed bytes, measured by a counting reader on 10 inputs. Zero exceed.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_zlib_expansion_case,
        holds(expanded_len(C) == 1073741824)
        => (holds(pxl.import(bytes(C)) == Err("sprite.format_zlib")) & holds(pxl.decompressed_bytes_read(bytes(C)) =< width(C) * height(C) * bytes_per_pixel(C) + 1))).
evidence := sampled(gen.ZlibExpansionCase, 10).
```

#### AC-PXL-602.4 — Linked cel round-trip

- **Criterion:** For 1,000 generated sprites with linked cels, encode then decode yields the same `CelContent::Linked` target for every linked cel, and the linked cel's pixels equal its target's pixels. Zero differences. A link whose target is missing, linked, or on another layer returns err:sprite.format_invalid_field in 1,000 of 1,000 mutated files.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(linked_cels())), generated(1000, mutated_files(link_target(missing)), mutated_files(link_target(linked)), mutated_files(link_target(other_layer)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.cel_contents(pxl.decode(pxl.encode(S))) == pxl.cel_contents(S), pxl.linked_pixels(pxl.decode(pxl.encode(S))) == pxl.link_target_pixels(pxl.decode(pxl.encode(S))),
           pxl.import(M) == Err("sprite.format_invalid_field")].
```

### REQ-PXL-603 — Palettes

- **Statement:** The new palette chunk governs palettes, the old palette chunks are used only when the new one is absent, and export writes one full palette chunk on frame 1.
- **Priority:** must

#### AC-PXL-603.1 — Old palette precedence

- **Criterion:** For 500 files containing both an old palette and a new palette chunk, the imported palette equals the new palette. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_old_and_new_palette_case,
        holds(palette(pxl.decode(bytes(C))) == new_palette(C))).
evidence := sampled(gen.OldAndNewPaletteCase, 500).
```

#### AC-PXL-603.2 — Old palette scaling

- **Criterion:** For each value v in 0..=63 of a 0x0011 chunk, the imported component equals `round_half_even(v * 255 / 63)` exactly. Zero differences over 64 values.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u8,
        holds(V =< 63)
        => holds(pxl.old_palette_0011_component(V) == math.round_half_even_div(V * 255, 63))).
evidence := exhaustive.
```

#### AC-PXL-603.3 — Palette round-trip

- **Criterion:** For 1,000 indexed sprites with random palettes of 1 to 256 entries, including names, the round-tripped palette equals the original. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(colour_mode(Indexed()), palette_entries(1, 256), palette_names(true)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [palette(pxl.decode(pxl.encode(S))) == palette(S)].
```

#### AC-PXL-603.4 — Old palette 0x0004 import

- **Criterion:** For 500 files with one 0x0004 chunk and no 0x2019 chunk, each imported component equals the stored byte, and the palette size equals the chunk's entry count (0 meaning 256). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_old_palette0004_case,
        holds(pxl.palette_components(palette(pxl.decode(bytes(C)))) == stored_bytes(C))
        & holds(palette.len(palette(pxl.decode(bytes(C)))) == (entry_count(C) == 0 -> 256 ; entry_count(C)))).
evidence := sampled(gen.OldPalette0004Case, 500).
```

### REQ-PXL-604 — Tags

- **Statement:** Tags map direction, repeat and colour as `pxl-chunks.md` §3 states, and export writes them on frame 1 in tag order.
- **Priority:** must

#### AC-PXL-604.1 — Tag round-trip

- **Criterion:** For 1,000 sprites with 0 to 32 tags, names, ranges, directions, colours and repeats in 0..=65535 round-trip exactly, where repeat 0 is unbounded and is written as 0. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(tag_count(0, 32), tag_repeat(0, 65535)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [tags(pxl.decode(pxl.encode(S))) == tags(S), pxl.tag_repeat_fields(pxl.encode(S)) == pxl.tag_repeats(S)].
```

#### AC-PXL-604.2 — Tag range rejection

- **Criterion:** For 1,000 mutated files whose tag range has `from > to`, `to` at or above the frame count, or a direction above 3, the import returns err:sprite.format_invalid_field. Zero accepted.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(C, pxl_tag_chunk_case,
        holds(tag_from(C) > tag_to(C) or tag_to(C) >= frame_count(C) or tag_direction(C) > 3)
        => holds(pxl.import(bytes(C)) == Err("sprite.format_invalid_field"))).
evidence := sampled(gen.TagChunkCase, 1000).
```

### REQ-PXL-605 — User data attachment and properties

- **Statement:** User data attaches to the object named by `pxl-chunks.md` §3.2, and round-trips its text, colour and the supported property types.
- **Priority:** must

#### AC-PXL-605.1 — Attachment rule

- **Criterion:** For 1,000 generated files whose user data chunks follow objects of each capable kind (sprite, frame, layer, cel, palette, slice, tileset, and tags in tag order), each attachment equals the object named by the rule of §3.2. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(pxl.user_data_attachments(pxl.decode(B)) == pxl.attachment_rule(B))).
evidence := sampled(gen.UserDataChunkFile, 1000).
```

#### AC-PXL-605.2 — Property round-trip

- **Criterion:** For 500 user data values with the property codes bool, int8 to uint64 (values at most `i64::MAX`), fixed, float, double and string, the round-tripped values are equal. The codes point, size, rect, vector, nested map and UUID are dropped with `UnsupportedPropertyType(code)` in 500 of 500 cases. Nesting depth 128 is accepted and depth 129 returns err:sprite.format_limit_exceeded.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, user_data_values(property_codes(bool, int8, int16, int32, int64, uint8, uint16, uint32, uint64_at_most_i64_max, fixed, float, double, string))),
          generated(500, user_data_values(property_codes(point, size, rect, vector, nested_map, uuid)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [properties(user_data(pxl.decode(pxl.encode(S)))) == properties(user_data(S)), pxl.unsupported_codes(warnings(pxl.import_report(pxl.encode(U)))) == pxl.dropped_property_codes(U),
           not_err(pxl.import(pxl.nested_map_file(128)), "sprite.format_limit_exceeded"), pxl.import(pxl.nested_map_file(129)) == Err("sprite.format_limit_exceeded")].
```

### REQ-PXL-606 — Slices

- **Statement:** Slices round-trip keys, bounds, nine-patch centre, pivot and colour.
- **Priority:** must

#### AC-PXL-606.1 — Slice round-trip

- **Criterion:** For 1,000 sprites with 0 to 64 slices of 0 to 32 keys, all fields round-trip. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(slice_count(0, 64), slice_key_count(0, 32)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [slices(pxl.decode(pxl.encode(S))) == slices(S)].
```

#### AC-PXL-606.2 — Hidden keys

- **Criterion:** For 500 sprites with keys of width 0 or height 0, each key decodes to `SliceBounds::Hidden` and re-encodes with width 0 and height 0 and origin (0, 0). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8), all(I, pxl_slice_key_ref,
        holds(array.any(pxl.zero_size_keys(B), Same(I)))
        => (holds(pxl.decoded_key_bounds(B, I) == Hidden()) & holds(pxl.reencoded_key_rect(B, I) == (0, 0, 0, 0))))).
evidence := sampled(gen.SpriteZeroSizeKeys, 500).
```

#### AC-PXL-606.3 — Slice colour location

- **Criterion:** For 500 slices with a colour set in the user data chunk that follows the slice chunk, the decoded `Slice.colour` equals that colour and `Slice.user_data.colour` is `None`; with no user data colour, `Slice.colour` is `(0, 0, 255, 255)`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_slice_colour_case,
        holds(colour(pxl.decoded_slice(bytes(C))) == colour_of_user_data(C))
        & holds(colour(user_data(pxl.decoded_slice(bytes(C)))) == None()))
    & all(B, array(u8),
        holds(colour(pxl.decoded_slice(B)) == (0, 0, 255, 255))).
evidence := [sampled(gen.SliceWithColourUserData, 500), universal].
```

### REQ-PXL-607 — Tilesets and tilemap cels

- **Statement:** Tilesets round-trip inline tiles, base index and external keys; tilemap cels decode their tile words with the masks of the chunk.
- **Priority:** must

#### AC-PXL-607.1 — Inline tileset round-trip

- **Criterion:** For 500 tilesets with 1 to 1,024 tiles of sizes 1x1 to 256x256, tile pixels round-trip byte-identically. Zero differing bytes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, tilesets(tile_count(1, 1024), tile_size(1, 256)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.tile_pixels(pxl.decode(pxl.encode(S))) == pxl.tile_pixels(S)].
```

#### AC-PXL-607.2 — Tilemap word decoding

- **Criterion:** For 100,000 random 32-bit tile words and the masks of the chunk, the decoded index and flags equal the masked values. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pxl_tile_word_case,
        holds(pxl.decoded_tile_index(C) == u32.and(word(C), index_mask(C)))
        & holds(pxl.decoded_tile_flags(C) == (u32.and(word(C), x_flip_mask(C)), u32.and(word(C), y_flip_mask(C)), u32.and(word(C), diagonal_mask(C))))).
evidence := sampled(gen.TileWordCase, 100000).
```

#### AC-PXL-607.3 — Tilemap cel round-trip

- **Criterion:** For 500 sprites with tilemap layers, decode(encode(s)) yields the same `Tilemap` cells, width and height for every tilemap cel. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprites(tilemap_layers()))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [tilemaps(pxl.decode(pxl.encode(S))) == tilemaps(S)].
```

#### AC-PXL-607.4 — Tileset tile 0 and external tilesets

- **Criterion:** For 200 tilesets whose stored tile 0 has pixels, the decoded tile 0 is empty and `TilesetTileZeroCleared` is recorded in 200 of 200 cases. For 200 external tilesets, the decoded tileset has no tiles, `eidovra.tileset.external` holds the entry id, and `ExternalUnresolved` is recorded. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_tileset_tile_zero_case,
        holds(pxl.tile_zero_pixels(pxl.decode(bytes(C))) == [] and array.any(warnings(pxl.import_report(bytes(C))), TilesetTileZeroCleared(id_of(C)))))
    & all(E, pxl_external_tileset_case,
        holds(pxl.tileset_tile_count(pxl.decode(bytes(E))) == 0
              and pxl.tileset_property(pxl.decode(bytes(E)), "eidovra.tileset.external") == Int(entry_id(E))
              and array.any(warnings(pxl.import_report(bytes(E))), ExternalUnresolved(entry_id(E))))).
evidence := [sampled(gen.TilesetTileZeroCase, 200), sampled(gen.ExternalTilesetCase, 200)].
```

### REQ-PXL-608 — Deprecated and unused chunks

- **Statement:** The deprecated mask chunk is converted with a warning and never written; the path chunk is skipped; external files are kept as references and never opened.
- **Priority:** must

#### AC-PXL-608.1 — Mask conversion

- **Criterion:** For 200 files with up to 16 mask chunks each, each mask becomes one saved selection of part B with the chunk's name and bitmap bit for bit, and a `MaskConverted` warning. Masks beyond 16 are not converted and are counted as skipped. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_mask_chunks_case,
        holds(pxl.saved_slots(pxl.decode(bytes(C))) == array.take(mask_slots(C), 16))
        & holds(pxl.mask_converted_names(warnings(pxl.import_report(bytes(C)))) == array.take(mask_names(C), 16))
        & holds(pxl.skipped_masks(pxl.import_report(bytes(C))) == (array.len(mask_slots(C)) =< 16 -> 0 ; array.len(mask_slots(C)) - 16))).
evidence := sampled(gen.MaskChunksCase, 200).
```

#### AC-PXL-608.2 — No filesystem access

- **Criterion:** Importing 200 files with external file chunks performs zero filesystem reads, checked by the core's no-I/O build (`contracts.md` §2 rule 5). Zero reads.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(pxl.filesystem_reads(pxl.import(B)) == 0)).
evidence := static("the core no-I/O build (contracts.md section 2 rule 5)").
```

#### AC-PXL-608.3 — External references round-trip

- **Criterion:** For 200 files with external file entries of kinds 0 to 3, the entries after decode and re-encode have the same ids, kinds and names, and `ExternalUnresolved` is recorded for each kind 0 and 1 entry. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(200, files(external_file_entries(kinds(0, 1, 2, 3))))].
forward := [pxl.decode(F)].
backward := [pxl.encode(pxl.decode(F))].
expect := [pxl.external_entries(pxl.encode(pxl.decode(F))) == pxl.external_entries(F), pxl.external_unresolved_ids(F) == pxl.entry_ids_of_kinds(F, [0, 1])].
```

### REQ-PXL-609 — Colour profile

- **Statement:** Colour profile chunks map to the reserved keys of `pxl-chunks.md` §3 and §3.3 and round-trip for none without gamma and for sRGB with and without gamma; a none profile that carries a gamma is lossy and warned (`NoneProfileGammaDropped`), and an ICC profile is exact, its bytes kept as the sprite key `eidovra.colour_profile.icc` (AC-PXL-609.2), by the mapping table of `formats/types.md` §5.
- **Priority:** must

#### AC-PXL-609.1 — Profile round-trip

- **Criterion:** For 200 sprites with profile kind none (no gamma) or sRGB (with and without fixed gamma), the kind and gamma round-trip exactly. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(200, sprites(colour_profile(None()), profile_gamma(absent))), generated(200, sprites(colour_profile(Srgb()), profile_gamma(absent))), generated(200, sprites(colour_profile(Srgb()), profile_gamma(fixed)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.colour_profile(pxl.decode(pxl.encode(S))) == pxl.colour_profile(S)].
```

#### AC-PXL-609.2 — ICC kept exactly

- **Criterion:** For 200 files with a valid ICC profile of 132 bytes to 64 KiB, decode records no warning, the sprite's `eidovra.colour_profile` is `icc`, the key `eidovra.colour_profile.icc` is a `Blob` equal to the chunk bytes, and re-encoding writes profile type 2 with the same bytes. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_icc_profile_case,
        holds(warnings(pxl.import_report(bytes(C))) == [])
        & holds(pxl.sprite_property(pxl.decode(bytes(C)), "eidovra.colour_profile") == Text("icc"))
        & holds(pxl.sprite_property(pxl.decode(bytes(C)), "eidovra.colour_profile.icc") == Blob(icc(C)))
        & holds(pxl.profile_type_field(pxl.encode(pxl.decode(bytes(C)))) == 2)
        & holds(pxl.profile_icc_bytes(pxl.encode(pxl.decode(bytes(C)))) == icc(C))).
evidence := sampled(gen.IccProfileCase, 200).
```

#### AC-PXL-609.3 — None profile with a gamma

- **Criterion:** For 200 generated files whose `0x2007` chunk has type 0 and flag 1 with a random 16.16 gamma, decode records `NoneProfileGammaDropped` in 200 of 200 cases, the sprite's `eidovra.colour_profile` is `none`, the key `eidovra.colour_profile.gamma` is absent, and re-encoding writes type 0 with flag 0 and no gamma field. Zero exceptions. Inputs are generated by the test; no stored vector is needed.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_none_profile_gamma_case,
        holds(array.any(warnings(pxl.import_report(bytes(C))), W => W == NoneProfileGammaDropped()))
        & holds(pxl.sprite_property(pxl.decode(bytes(C)), "eidovra.colour_profile") == Text("none"))
        & holds(pxl.sprite_has_property(pxl.decode(bytes(C)), "eidovra.colour_profile.gamma") == false)
        & holds(pxl.profile_type_field(pxl.encode(pxl.decode(bytes(C)))) == 0)
        & holds(pxl.profile_flag_field(pxl.encode(pxl.decode(bytes(C)))) == 0)
        & holds(pxl.profile_has_gamma_field(pxl.encode(pxl.decode(bytes(C)))) == false)).
evidence := sampled(gen.NoneProfileGammaCase, 200).
```

### REQ-PXL-610 — Deterministic export

- **Statement:** Encoding the same sprite with the same encoder version yields identical bytes on every platform.
- **Priority:** must

#### AC-PXL-610.1 — Byte identity

- **Criterion:** For 200 generated sprites, encoding on native x86-64 and on wasm32 yields identical SHA-256 hashes of the output. Zero mismatches.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, sprites())].
do := [pxl.encode_on(S, "native_x86_64"), pxl.encode_on(S, "wasm32")].
golden := hash_object(pxl.encode_on(S, "native_x86_64")).
tolerance := exact.
expect := [hash_object(pxl.encode_on(S, "wasm32")) == hash_object(pxl.encode_on(S, "native_x86_64"))].
```

### REQ-PXL-611 — Lossless round-trip for supported content

- **Statement:** For sprites whose content is supported content (`pxl-chunks.md` §3.4), a file read, encoded and read again yields an equal model, and the second encoding is byte-identical to the first. The guarantee is model-level for supported content and byte-level only from the second encoding on.
- **Priority:** must

#### AC-PXL-611.1 — Model equality

- **Criterion:** For 5,000 generated sprites using only supported content, decode(encode(decode(encode(s)))) equals decode(encode(s)) field by field, and the pixel bytes of every cel equal those of s. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(5000, sprites(supported_content_only()))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.decode(pxl.encode(pxl.decode(pxl.encode(S)))) == pxl.decode(pxl.encode(S)), pxl.cel_pixel_bytes(pxl.decode(pxl.encode(S))) == pxl.cel_pixel_bytes(S)].
```

#### AC-PXL-611.2 — Second encoding identity

- **Criterion:** For the same 5,000 sprites, encode(decode(encode(s))) is byte-identical to encode(s). Zero differing bytes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(5000, sprites(supported_content_only()))].
forward := [pxl.encode(S)].
backward := [pxl.encode(pxl.decode(pxl.encode(S)))].
expect := [pxl.encode(pxl.decode(pxl.encode(S))) == pxl.encode(S)].
```

### REQ-PXL-612 — Dropped data is reported and refused by default

- **Statement:** Saving a sprite document with Eidovra-only data to `.pixel-editor` fails unless `allow_drop` is set, and every dropped category is listed in the export report.
- **Priority:** must

#### AC-PXL-612.1 — Refusal without allow_drop

- **Criterion:** For 500 documents with each Eidovra-only category present, `qry:sprite.encode` with `allow_drop` false returns err:sprite.export_would_drop_data. Zero successful encodes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_eidovra_only_export_case,
        holds(qry:sprite.encode(sprite(C), pxl.options(false), state(C)) == Err("sprite.export_would_drop_data"))).
evidence := sampled(gen.EidovraOnlyExportCase, 500).
```

#### AC-PXL-612.2 — Report completeness

- **Criterion:** With `allow_drop` true, `ExportReport.dropped` equals the set of `DroppedOnExport` categories present in the document (set equality, no duplicates) for 500 documents. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_export_drop_case,
        holds(dropped(report(pxl.encode_result(sprite(C), pxl.options(true), state(C)))) == array.dedup(categories(C)))
        & holds(\+ array.has_repeat(dropped(report(pxl.encode_result(sprite(C), pxl.options(true), state(C))))))).
evidence := sampled(gen.ExportDropCase, 500).
```

### REQ-PXL-613 — Limits and errors

- **Statement:** Every limit of `pxl-chunks.md` §10 is enforced before the memory it protects is allocated, and every failure returns the code named in §4 without panicking.
- **Priority:** must

#### AC-PXL-613.1 — No panic on arbitrary input

- **Criterion:** 10 million fuzz inputs of random bytes and mutated valid files produce only Ok or CommandError, with zero panics and zero aborts.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(pxl.import(B) == Err(pxl.error_code(B)) or pxl.import_ok(B))
        & holds((\+ pxl.panics(pxl.import(B))))
        & holds((\+ pxl.aborts(pxl.import(B))))).
evidence := sampled(gen.FuzzInputBytes, 10000000).
```

#### AC-PXL-613.2 — Limit enforcement

- **Criterion:** Each of the twelve limits of `pxl-chunks.md` §10 is exceeded by one unit in a generated input and returns err:sprite.format_limit_exceeded. A total decoded-bytes case of 1 GiB plus one byte, built from many cels that each fit their own limit, is refused before the excess is allocated (the allocation counter stays within 1 GiB). Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, pxl_format_limit,
        holds(pxl.import(pxl.exceeded_by_one(L)) == Err("sprite.format_limit_exceeded")))
    & holds(pxl.import(pxl.decoded_bytes_over_by_one()) == Err("sprite.format_limit_exceeded")
            and pxl.allocated_bytes(pxl.decoded_bytes_over_by_one()) =< limit.pxl_decoded_bytes_max).
evidence := [exhaustive, concrete].
```

### REQ-PXL-614 — Frame durations

- **Statement:** Frame durations are stored in milliseconds as read and written, in the range `1..=65535` (`u32` in the model); a zero frame duration is stored as 1 ms with a `FrameDurationRaised` warning, whatever the header speed is (ruling R6.4, `pxl-chunks.md` §4.1 rule 11); export rejects values above 65,535.
- **Priority:** must

#### AC-PXL-614.1 — Duration round-trip

- **Criterion:** For 1,000 sprites with 1 to 1,024 frames of durations 1 to 65,535 ms, durations round-trip exactly. Zero differences. A file frame of duration 0 imports as 1 ms with one `FrameDurationRaised` warning, for header speed 0 and for header speed 7 (1,000 of 1,000 cases each).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(frame_count(1, 1024), frame_duration_ms(1, 65535))), generated(1000, files(frame_duration_ms(0), header_speed(0))), generated(1000, files(frame_duration_ms(0), header_speed(7)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.frame_durations(pxl.decode(pxl.encode(S))) == pxl.frame_durations(S),
           pxl.frame_durations(pxl.decode(F0)) == array.map(pxl.frame_durations(pxl.decode(F0)), D => 1),
           pxl.count_warning(F0, FrameDurationRaised) == array.len(pxl.frame_durations(pxl.decode(F0)))].
```

#### AC-PXL-614.2 — Duration range

- **Criterion:** A frame of 65,536 ms returns err:sprite.export_duration_range. Zero accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(pxl.encode_with_frame_ms(65536) == Err("sprite.export_duration_range")).
evidence := concrete.
```

#### AC-PXL-614.3 — Zero-duration rule

- **Criterion:** For 1,000 generated files with a frame duration of 0 and header speed S in 1..=65,535, every such frame decodes with duration 1 ms and one `FrameDurationRaised` warning, whatever S is; with frame duration D greater than 0, the frame decodes with D regardless of S, and no warning is raised. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_frame_duration_case,
        (holds(frame_duration(C) == 0) => (holds(pxl.frame_durations(pxl.decode(bytes(C))) == [1]) & holds(array.count(warnings(pxl.import_report(bytes(C))), W => W == FrameDurationRaised(0)) == 1)))
        & (holds(frame_duration(C) > 0) => (holds(pxl.frame_durations(pxl.decode(bytes(C))) == [frame_duration(C)])
                                              & holds(array.count(warnings(pxl.import_report(bytes(C))), W => W == FrameDurationRaised(0)) == 0)))).
evidence := sampled(gen.FrameDurationCase, 1000).
```

### REQ-PXL-615 — Version and trailing data

- **Statement:** The same-content claim is limited to the corpus versions named in the VER golden corpus manifest, which at this time is {v1.3.18} (AC-PXL-616.1; AC-PXL-615.4). The decoder has no release branch: a file of any release is decoded by the rules of this part and is accepted when its magic values and chunk structure pass `pxl-chunks.md` §4.1. Only a file of a manifest version carries the claim of REQ-PXL-616. Unknown chunks are skipped with a warning; a known chunk with unknown flag bits reads its defined fields and warns `UnknownFlagBits`, ignoring those bits (`pxl-chunks.md` §7); trailing bytes are ignored with a warning.
- **Priority:** must

#### AC-PXL-615.1 — Unknown chunks skipped

- **Criterion:** For 1,000 files into which one chunk of an unknown kind is inserted at a random position, the import result equals that of the file without it, with one `UnknownChunk` warning. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_unknown_chunk_case,
        holds(pxl.decode(bytes(C)) == pxl.decode(bytes_without_chunk(C)))
        & holds(array.count(warnings(pxl.import_report(bytes(C))), W => W == UnknownChunk(chunk_kind(C))) == 1)).
evidence := sampled(gen.UnknownChunkCase, 1000).
```

#### AC-PXL-615.2 — Trailing bytes

- **Criterion:** For 1,000 valid files with 1 to 4,096 appended bytes, the import equals the unmodified import and reports one `TrailingBytes`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_trailing_bytes_case,
        holds(pxl.decode(bytes(C)) == pxl.decode(base_bytes(C)))
        & holds(array.count(warnings(pxl.import_report(bytes(C))), W => W == TrailingBytes(array.len(bytes(C)) - array.len(base_bytes(C)))) == 1)).
evidence := sampled(gen.TrailingBytesCase, 1000).
```

#### AC-PXL-615.4 — Corpus versions named

- **Criterion:** The VER manifest names every pixel editor release whose files are in the corpus. The set of release versions in the manifest equals `{v1.3.18}` at the time of writing. The `.pixel-editor` header has no release field that the decoder reads, so decoding has no release branch: for 1,000 generated files of releases outside the manifest, the import of each file equals the import under the rules of this part, with zero differences, and each such import makes no same-content claim (REQ-PXL-615). Zero differences from the manifest.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(pxl.manifest_versions() == ["v1.3.18"])
    & all(C, pxl_other_release_case,
        holds(pxl.decode(bytes(C)) == pxl.decode_by_part_rules(bytes(C)))
        & holds(pxl.same_content_claim(bytes(C)) == false)).
evidence := [concrete, sampled(gen.OtherReleaseCase, 1000)].
```

#### AC-PXL-615.3 — Unknown flag bits

- **Criterion:** For 1,000 files with a layer flag bit above 64 set, the import equals the import without that bit and reports `UnknownFlagBits { chunk: 0x2004, bits }` in 1,000 of 1,000 cases. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_layer_flag_bit_case,
        holds(pxl.decode(bytes(C)) == pxl.decode(bytes_without_flag_bit(C)))
        & holds(array.any(warnings(pxl.import_report(bytes(C))), W => W == UnknownFlagBits(0x2004, flag_bits(C))))).
evidence := sampled(gen.LayerFlagBitCase, 1000).
```

### REQ-PXL-616 — Official-file conformance

- **Statement:** The decoder reads files written by pixel editor v1.3.18 with the same content as the file's own export, judged against an independent export made by pixel editor.
- **Priority:** must

#### AC-PXL-616.1 — Reference files

- **Criterion:** For the 50 reference `.pixel-editor` files of the verification corpus (VER), the decoded layer, cel, palette, tag and slice counts and pixel hashes equal the values recorded from pixel editor v1.3.18 in the corpus manifest. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [corpus("VER", reference_files(50))].
do := [pxl.decode(F)].
golden := pixel-editor_manifest_values("1.3.18").
tolerance := exact.
expect := [pxl.counts(pxl.decode(F)) == manifest_counts(F), pxl.pixel_hashes(pxl.decode(F)) == manifest_pixel_hashes(F)].
```

### REQ-PXL-617 — Cel extra and precise bounds

- **Statement:** Cel extra chunks (0x2006) with flag 1 set round-trip the four precise bounds as `eidovra.cel.precise_*`; chunks without flag 1 are ignored.
- **Priority:** must

#### AC-PXL-617.1 — Precise bounds round-trip

- **Criterion:** For 1,000 generated cels with precise bounds of values `k / 65536` for random integers k in a range of ±2^31, decode and encode reproduce the four values exactly. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, cels(precise_bounds(k_over_65536(-2147483648, 2147483648))))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.precise_bounds(pxl.decode(pxl.encode(S))) == pxl.precise_bounds(S)].
```

#### AC-PXL-617.2 — Flag clear is ignored

- **Criterion:** For 500 files with 0x2006 chunks whose flag 1 is clear, the decoded cels carry no `eidovra.cel.precise_*` keys and `ImportReport.chunks_skipped` counts the chunk. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_cel_extra_flag_clear_case,
        holds(pxl.precise_keys(pxl.decode(bytes(C))) == [])
        & holds(chunks_skipped(pxl.import_report(bytes(C))) >= array.len(extra_chunks(C)))).
evidence := sampled(gen.CelExtraFlagClearCase, 500).
```

### REQ-PXL-618 — Blend mode mapping

- **Statement:** Blend codes 0 to 18 map to the RAS blend variants of `pxl-chunks.md` §3.6, and every other code reads as `Normal` with `UnknownBlendMode`.
- **Priority:** must

#### AC-PXL-618.1 — Table and default

- **Criterion:** For each code 0..=65535 in a layer chunk, the decoded blend equals the §3.6 table for 0 to 18, and `Normal` with a warning `UnknownBlendMode(code)` otherwise. Export of the 19 variants writes the codes of §3.6. Zero differences over 65,536 codes and 19 variants.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, u16,
        (holds(C =< 18) => holds(pxl.decoded_blend(C) == pxl.blend_of_code(C)))
        & (holds(C > 18) => (holds(pxl.decoded_blend(C) == Normal()) & holds(array.any(pxl.layer_warnings(C), W => W == UnknownBlendMode(C))))))
    & all(V, blend_mode,
        holds(pxl.exported_blend_code(V) == pxl.code_of_blend(V))).
evidence := [exhaustive, exhaustive].
```

### REQ-PXL-619 — Reserved keys round-trip

- **Statement:** The reserved representation of `pxl-chunks.md` §3.3 for layer UUID, continuous (through the carrier of §3.3), colour profile and external references round-trips exactly, and unknown `eidovra.` keys are kept.
- **Priority:** must

#### AC-PXL-619.1 — Reserved keys

- **Criterion:** For 1,000 generated sprites whose layers carry UUIDs, the continuous flag, and whose sprite carries the none or sRGB profile and external entries, decode(encode(s)) equals s on every reserved key. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, sprites(layer_uuids(true), layer_continuous_flag(true), colour_profile_one_of(None(), Srgb()), external_entries(true)))].
forward := [pxl.encode(S)].
backward := [pxl.decode(pxl.encode(S))].
expect := [pxl.reserved_keys(pxl.decode(pxl.encode(S))) == pxl.reserved_keys(S)].
```

#### AC-PXL-619.2 — Unknown eidovra keys

- **Criterion:** For 500 files whose user data carries properties under `eidovra.` that are not in §3.3, each key is read as a user property and written back unchanged. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, files(user_data_properties(key_prefix("eidovra."), not_in_reserved_table())))].
forward := [pxl.decode(F)].
backward := [pxl.encode(pxl.decode(F))].
expect := [pxl.eidovra_user_properties(pxl.decode(F)) == pxl.eidovra_unreserved_properties(F), pxl.eidovra_unreserved_properties(pxl.encode(pxl.decode(F))) == pxl.eidovra_unreserved_properties(F)].
```

## 12. Testing

### TEST-PXL-600 — Verification of AC-PXL-600.1 and AC-PXL-600.2

- **Verifies:** AC-PXL-600.1, AC-PXL-600.2
- **Method:** fuzz harness on random and mutated inputs; round-trip on generated headers.

### TEST-PXL-601 — Verification of the layer criteria

- **Verifies:** AC-PXL-601.1, AC-PXL-601.2, AC-PXL-601.3, AC-PXL-601.4
- **Method:** property test generating nested trees; mutation fuzz on layer chunks; unit table of name cases.

### TEST-PXL-602 — Verification of the cel criteria

- **Verifies:** AC-PXL-602.1, AC-PXL-602.2, AC-PXL-602.3, AC-PXL-602.4
- **Method:** round-trip property test; mutation fuzz; counting-reader unit test; linked-cel mutation tests.

### TEST-PXL-603 — Verification of the palette criteria

- **Verifies:** AC-PXL-603.1, AC-PXL-603.2, AC-PXL-603.3, AC-PXL-603.4
- **Method:** unit tests; exhaustive loop over 64 values; round-trip property test.

### TEST-PXL-604 — Verification of the tag criteria

- **Verifies:** AC-PXL-604.1, AC-PXL-604.2
- **Method:** round-trip property test; mutation fuzz on tag chunks.

### TEST-PXL-605 — Verification of the user data criteria

- **Verifies:** AC-PXL-605.1, AC-PXL-605.2
- **Method:** unit tests on attachment; round-trip with the property-type matrix.

### TEST-PXL-606 — Verification of the slice criteria

- **Verifies:** AC-PXL-606.1, AC-PXL-606.2, AC-PXL-606.3
- **Method:** round-trip property test; unit tests on hidden keys and colour location.

### TEST-PXL-607 — Verification of the tileset criteria

- **Verifies:** AC-PXL-607.1, AC-PXL-607.2, AC-PXL-607.3, AC-PXL-607.4
- **Method:** round-trip byte comparison; exhaustive mask test; tilemap round-trip; unit tests on tile 0 and external tilesets.

### TEST-PXL-608 — Verification of the deprecated and unused chunk criteria

- **Verifies:** AC-PXL-608.1, AC-PXL-608.2, AC-PXL-608.3
- **Method:** unit test on converted masks; static check plus instrumented read count; external reference round-trip.

### TEST-PXL-609 — Verification of the colour profile criteria

- **Verifies:** AC-PXL-609.1, AC-PXL-609.2, AC-PXL-609.3
- **Method:** round-trip property test on the profile matrix; unit tests of the ICC drop and of the none-with-gamma drop.

### TEST-PXL-610 — Verification of AC-PXL-610.1

- **Verifies:** AC-PXL-610.1
- **Method:** golden hashes on native and wasm builds.

### TEST-PXL-611 — Verification of the lossless criteria

- **Verifies:** AC-PXL-611.1, AC-PXL-611.2
- **Method:** round-trip property test over 5,000 generated sprites.

### TEST-PXL-612 — Verification of the dropped-data criteria

- **Verifies:** AC-PXL-612.1, AC-PXL-612.2
- **Method:** unit tests over the category matrix.

### TEST-PXL-613 — Verification of the limit and error criteria

- **Verifies:** AC-PXL-613.1, AC-PXL-613.2
- **Method:** fuzz campaign (10 million inputs); unit test per limit with a counting allocator.

### TEST-PXL-614 — Verification of the duration criteria

- **Verifies:** AC-PXL-614.1, AC-PXL-614.2, AC-PXL-614.3
- **Method:** round-trip property test; boundary unit test; zero-duration unit test.

### TEST-PXL-615 — Verification of the version criteria

- **Verifies:** AC-PXL-615.1, AC-PXL-615.2, AC-PXL-615.3, AC-PXL-615.4
- **Method:** unit tests with inserted and appended bytes and with flag bits.

### TEST-PXL-616 — Verification of AC-PXL-616.1

- **Verifies:** AC-PXL-616.1
- **Method:** golden corpus of 50 files with hashes recorded from the reference product.

### TEST-PXL-617 — Verification of the cel extra criteria

- **Verifies:** AC-PXL-617.1, AC-PXL-617.2
- **Method:** round-trip property test over generated fixed values; unit test on flag handling.

### TEST-PXL-618 — Verification of AC-PXL-618.1

- **Verifies:** AC-PXL-618.1
- **Method:** exhaustive code loop over 0..=65535.

### TEST-PXL-619 — Verification of the reserved key criteria

- **Verifies:** AC-PXL-619.1, AC-PXL-619.2
- **Method:** round-trip property test over generated reserved keys; round-trip of unknown keys.

## Generated cases of the criteria

The values the generators of the criteria of this file produce. Each is a type of its own so that a statement quantifies one whole case and reads its parts by field name (`traceability/mechanical-forms.md` section 10.2).

### type:PxlCelExtraFlagClearCase

- **Owner:** PXL

```rust
/// A file whose cel-extra flag is clear, with the extra-cel chunks it carries (AC-PXL-617.2).
pub struct PxlCelExtraFlagClearCase { pub bytes: Vec<u8>, pub extra_chunks: Vec<Vec<u8>> }
```

### type:PxlCelSizeCase

- **Owner:** PXL

```rust
/// A compressed cel whose decompressed length differs from the size its header states (AC-PXL-602.2).
pub struct PxlCelSizeCase { pub bytes: Vec<u8>, pub decompressed_len: u64, pub width: u32, pub height: u32, pub bytes_per_pixel: u8 }
```

### type:PxlEidovraOnlyExportCase

- **Owner:** PXL

```rust
/// A sprite holding Eidovra-only data, and the state it is in (AC-PXL-612.1).
pub struct PxlEidovraOnlyExportCase { pub sprite: Id<Sprite>, pub state: AppState }
```

### type:PxlExportDropCase

- **Owner:** PXL

```rust
/// A sprite with data the file cannot hold, one entry per dropped category (AC-PXL-612.2).
pub struct PxlExportDropCase { pub sprite: Id<Sprite>, pub state: AppState, pub categories: Vec<DroppedOnExport> }
```

### type:PxlExternalTilesetCase

- **Owner:** PXL

```rust
/// A file whose tileset is an external reference (AC-PXL-607.4).
pub struct PxlExternalTilesetCase { pub bytes: Vec<u8>, pub entry_id: u32 }
```

### type:PxlFrameDurationCase

- **Owner:** PXL

```rust
/// A file whose first frame stores the duration given (AC-PXL-614.3).
pub struct PxlFrameDurationCase { pub bytes: Vec<u8>, pub frame_duration: u32 }
```

### type:PxlIccProfileCase

- **Owner:** PXL

```rust
/// A file carrying an ICC colour profile (AC-PXL-609.2).
pub struct PxlIccProfileCase { pub bytes: Vec<u8>, pub icc: Vec<u8> }   // the file and the profile bytes in its 0x2007 chunk
```

### type:PxlLayerChunkCase

- **Owner:** PXL

```rust
/// A layer chunk with a child level and the depth of the layers read so far (AC-PXL-601.2).
pub struct PxlLayerChunkCase { pub bytes: Vec<u8>, pub child_level: u16, pub stack_depth: u16 }
```

### type:PxlLayerFlagBitCase

- **Owner:** PXL

```rust
/// A layer chunk with flag bits set, and the same file without the unknown bit (AC-PXL-615.3).
pub struct PxlLayerFlagBitCase { pub bytes: Vec<u8>, pub bytes_without_flag_bit: Vec<u8>, pub flag_bits: u16 }
```

### type:PxlLayerNameCase

- **Owner:** PXL

```rust
/// The raw name bytes of a layer chunk and its 1-based file order (AC-PXL-601.3).
pub struct PxlLayerNameCase { pub raw: Vec<u8>, pub index: u32 }
```

### type:PxlMaskChunksCase

- **Owner:** PXL

```rust
/// A file with a list of saved-mask chunks (AC-PXL-608.1).
pub struct PxlMaskChunksCase { pub bytes: Vec<u8>, pub mask_names: Vec<String>, pub mask_slots: Vec<RasterMask> }
```

### type:PxlNoneProfileGammaCase

- **Owner:** PXL

```rust
/// A file whose colour profile is None and which carries a gamma (AC-PXL-609.3).
pub struct PxlNoneProfileGammaCase { pub bytes: Vec<u8> }
```

### type:PxlOldAndNewPaletteCase

- **Owner:** PXL

```rust
/// A file holding both an old palette chunk and a new one, with the palette expected (AC-PXL-603.1).
pub struct PxlOldAndNewPaletteCase { pub bytes: Vec<u8>, pub new_palette: Palette }
```

### type:PxlOldPalette0004Case

- **Owner:** PXL

```rust
/// A file with an old palette chunk 0x0004, its entry count and the colour bytes it stores (AC-PXL-603.4).
pub struct PxlOldPalette0004Case { pub bytes: Vec<u8>, pub entry_count: u32, pub stored_bytes: Vec<u8> }
```

### type:PxlOtherReleaseCase

- **Owner:** PXL

```rust
/// A file written by a release other than the manifest version (AC-PXL-615.4).
pub struct PxlOtherReleaseCase { pub bytes: Vec<u8> }
```

### type:PxlSliceColourCase

- **Owner:** PXL

```rust
/// A slice chunk followed by user data that carries a colour (AC-PXL-606.3).
pub struct PxlSliceColourCase { pub bytes: Vec<u8>, pub colour_of_user_data: PixelValue }
```

### type:PxlSliceKeyRef

- **Owner:** PXL

```rust
/// The position of one slice key in a file: slice index and key index (AC-PXL-606.2).
pub struct PxlSliceKeyRef { pub slice: u32, pub key: u32 }
```

### type:PxlTagChunkCase

- **Owner:** PXL

```rust
/// A tag chunk with its range and direction, in a file of frame_count frames (AC-PXL-604.2).
pub struct PxlTagChunkCase { pub bytes: Vec<u8>, pub frame_count: u16, pub tag_direction: u8, pub tag_from: u16, pub tag_to: u16 }
```

### type:PxlTileWordCase

- **Owner:** PXL

```rust
/// A tile word and the masks of the tilemap cel that splits it (AC-PXL-607.2).
pub struct PxlTileWordCase { pub word: u32, pub index_mask: u32, pub x_flip_mask: u32, pub y_flip_mask: u32, pub diagonal_mask: u32 }
```

### type:PxlTilesetTileZeroCase

- **Owner:** PXL

```rust
/// A file whose tileset stores pixels for tile 0, with the tileset id (AC-PXL-607.4).
pub struct PxlTilesetTileZeroCase { pub bytes: Vec<u8>, pub id_of: u32 }
```

### type:PxlTrailingBytesCase

- **Owner:** PXL

```rust
/// A file with bytes after its last frame, and the file without them (AC-PXL-615.2).
pub struct PxlTrailingBytesCase { pub bytes: Vec<u8>, pub base_bytes: Vec<u8> }
```

### type:PxlUnknownChunkCase

- **Owner:** PXL

```rust
/// A file with one chunk of a kind this part does not know, and the file without it (AC-PXL-615.1).
pub struct PxlUnknownChunkCase { pub bytes: Vec<u8>, pub bytes_without_chunk: Vec<u8>, pub chunk_kind: u16 }
```

### type:PxlZlibExpansionCase

- **Owner:** PXL

```rust
/// A compressed cel whose stream expands to expanded_len bytes (AC-PXL-602.3).
pub struct PxlZlibExpansionCase { pub bytes: Vec<u8>, pub expanded_len: u64, pub width: u32, pub height: u32, pub bytes_per_pixel: u8 }
```

### type:PxlFormatLimit

- **Owner:** PXL

```rust
/// The twelve limits of pxl-chunks.md section 10 (AC-PXL-613.2).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PxlFormatLimit { LimitInputBytes, LimitCanvasPixels, LimitCanvasSide, LimitCelPixels, LimitDecodedBytes, LimitFrames, LimitChunksPerFrame, LimitCelDecompressedBytes, LimitUserDataNesting, LimitPropertiesPerObject, LimitUserDataText, LimitEncoderOutput }
```
