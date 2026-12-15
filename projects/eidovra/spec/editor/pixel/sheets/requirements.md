# Sprite sheet requirements and tests (PXL part D)

Owner: PXL (part D). Specification: `sheets/index.md`. Identifiers: REQ-PXL-650..674 and REQ-PXL-987 (WG-6836), AC-PXL-650.1 onward, TEST-PXL-650..674 and TEST-PXL-987.

## Requirements and acceptance criteria

### REQ-PXL-650 — Layout planning is pure and complete

- **Statement:** `qry:sheet.plan` returns a plan for every selected non-ignored frame, with the layout of `sheets/index.md` §2.3.
- **Priority:** must

#### AC-PXL-650.1 — Plan completeness

- **Criterion:** For 1,000 generated sprites with 1 to 256 frames and random options, `cells` has one entry per selected non-ignored frame, in cell order. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(1 =< array.len(frame_order(pxl.sheet_sprite(K))) and array.len(frame_order(pxl.sheet_sprite(K))) =< 256)
        => holds(array.map(cells(pxl.plan_of(K)), C => frame(C)) == sheet.cell_order(pxl.sheet_sprite(K), options(K)))).
evidence := sampled(gen.SpriteSheetPlan, 1000).
```

### REQ-PXL-651 — Layout formulas

- **Statement:** Horizontal, Vertical, Rows and Columns place cells at the positions and sizes of `sheets/index.md` §2.3.
- **Priority:** must

#### AC-PXL-651.1 — Position formulas

- **Criterion:** For 1,000 generated plans per layout, every cell position equals the formula of §2.3 computed independently with integer arithmetic, and the sheet size equals the formula. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, pxl.formula_layout, all(K, pxl_sheet_case,
        holds(layout_kind(options(K)) == L)
        => (holds(array.map(pxl.unique_cells(pxl.plan_of(K)), pxl.cell_origin)
                  == fst(sheet.layout_reference(options(K), array.map(pxl.unique_cells(pxl.plan_of(K)), pxl.cell_size))))
            & holds((width(pxl.plan_of(K)), height(pxl.plan_of(K))) == snd(sheet.layout_reference(options(K), array.map(pxl.unique_cells(pxl.plan_of(K)), pxl.cell_size))))))).
evidence := sampled_each(gen.SheetCaseOfLayout, 1000).
```

### REQ-PXL-652 — No overlap and containment

- **Statement:** Cells that take area do not overlap, and all lie inside the sheet (INV-PXL-600).
- **Priority:** must

#### AC-PXL-652.1 — Pairwise check

- **Criterion:** For 5,000 generated plans of all layouts, a pairwise check finds zero overlapping cells and zero cells outside the sheet.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(array.all(pxl.pairs(array.filter(cells(pxl.plan_of(K)), C => sheet.takes_area(C))), Q => sheet.rects_disjoint(fst(Q), snd(Q))))
        & holds(array.all(array.filter(cells(pxl.plan_of(K)), C => sheet.takes_area(C)), C => sheet.inside_bounds(pxl.plan_of(K), C)))).
evidence := sampled(gen.AllLayoutsPlan, 5000).
```

### REQ-PXL-653 — Packed layout

- **Statement:** Packed is the placement of EXP's `AtlasKind::Packed` (`export/atlas-sheet.md`), reached through `cmd:export.compile` with the mapping of `sheets/index.md` §2.4; the placement is integer and deterministic (ruling R6.1).
- **Priority:** must

#### AC-PXL-653.1 — Reference packing

- **Criterion:** For 1,000 generated cell sets, the packed positions of `qry:sheet.plan` equal the atlas placement that `cmd:export.compile` produces for the same `AtlasLayout` (`export/atlas-sheet.md`), and the planned output is identical across two runs. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(layout_kind(options(K)) == Packed())
        => (holds(array.map(pxl.unique_cells(pxl.plan_of(K)), C => cell(C))
                  == export.atlas_placement(sheet.atlas_layout(options(K), array.map(pxl.unique_cells(pxl.plan_of(K)), pxl.cell_size))))
            & holds(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K)) == qry:sheet.plan(sprite(K), options(K), base_name(K), pxl.rebuilt_state(state(K)))))).
evidence := sampled(gen.CellSet, 1000).
```

### REQ-PXL-654 — Constraints and precedence

- **Statement:** `max_width` and `max_height` apply as §2.3 states; explicit `columns` or `rows` win over constraints; ignored constraints produce a warning.
- **Priority:** must

#### AC-PXL-654.1 — Constraint table

- **Criterion:** For 500 generated option sets covering each layout and constraint combination, the resulting sheet, or the error code, equals the rule of §2.3. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(sheet.size_or_error(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K))) == sheet.constraint_outcome(options(K), pxl.sheet_sprite(K)))).
evidence := sampled(gen.SheetOptionSet, 500).
```

### REQ-PXL-655 — Transparent index padding and trim

- **Statement:** Padding takes the sprite's transparent value (the index `t` for Indexed); trim uses alpha for RGBA and Grayscale and index `t` for Indexed (`sheets/index.md` §2.6, §3.3).
- **Priority:** must

#### AC-PXL-655.1 — Padding value

- **Criterion:** For 500 generated Indexed sprites with `t` in 1..=255, every padding pixel of the sheet has index `t`, and no content pixel is altered. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case, all(T, u8,
        holds(1 =< T and T =< 255 and colour_mode(pxl.sheet_sprite(K)) == Indexed(PaletteIndex(T)))
        => (holds(array.all(sheet.padding_coords(pxl.plan_of(K)), Q => pixel_buffer.get(sheet.rendered(K), fst(Q), snd(Q)) == color_mode.empty_value(Indexed(PaletteIndex(T)))))
            & holds(array.all(sheet.content_coords(pxl.plan_of(K)), Q => pixel_buffer.get(sheet.rendered(K), fst(Q), snd(Q)) == sheet.source_pixel(pxl.sheet_sprite(K), options(K), pxl.plan_of(K), Q)))))).
evidence := sampled(gen.IndexedSpriteWithPadding, 500).
```

#### AC-PXL-655.2 — Trim rule

- **Criterion:** For 1,000 generated frames in each mode, the trimmed rectangle equals the bounding box of visible pixels by the rule of §2.6, and a frame with no visible pixel gives `(0, 0, 1, 1)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Mo, color_mode, all(K, pxl_sheet_case,
        holds(colour_mode(pxl.sheet_sprite(K)) == Mo and trim(options(K)) == PerFrame())
        => holds(array.all(cells(pxl.plan_of(K)), C => trimmed_source(C)
                == case(sheet.visible_box(pxl.sheet_sprite(K), pxl.frame_id(K, frame(C))), [ Some(B) => B, None() => RasterRect(0, 0, 1, 1) ]))))).
evidence := sampled_each(gen.FrameTrimCaseOfMode, 1000).
```

### REQ-PXL-656 — Cell count and duplicates

- **Statement:** `SheetPlan.cells` includes duplicates; `unique_count` counts only cells that take area (INV-PXL-601).
- **Priority:** must

#### AC-PXL-656.1 — Duplicate accounting

- **Criterion:** For 500 generated sprites with `merge_duplicates` true, the number of entries with `duplicate_of` set plus `unique_count` equals `cells.len()`, and every duplicate has the pixels of its first occurrence. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(merge_duplicates(options(K)))
        => (holds(array.count(cells(pxl.plan_of(K)), C => duplicate_of(C) \== None()) + unique_count(pxl.plan_of(K)) == array.len(cells(pxl.plan_of(K))))
            & holds(array.all(array.filter(cells(pxl.plan_of(K)), C => duplicate_of(C) \== None()),
                      C => sheet.cell_pixels(K, C) == sheet.cell_pixels(K, array.at(cells(pxl.plan_of(K)), option.value(duplicate_of(C)))))))).
evidence := sampled(gen.MergeDuplicatesSprite, 500).
```

### REQ-PXL-657 — Duplicate detection

- **Statement:** Duplicates are equal by size and bytes; BLAKE3 is a filter and byte comparison is the evidence (`sheets/index.md` §2.7).
- **Priority:** must

#### AC-PXL-657.1 — Forced hash collision

- **Criterion:** For 500 pairs of cells with equal BLAKE3 values forced by test hook and different bytes, the cells are not merged. Zero merges.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_collision_case,
        holds(sheet.cell_hash(K, first(K)) == sheet.cell_hash(K, second(K)) and sheet.cell_pixels(K, first(K)) \== sheet.cell_pixels(K, second(K)))
        => holds(duplicate_of(array.at(cells(pxl.plan_of(K)), second(K))) == None())).
evidence := sampled(gen.ForcedHashCollisionPair, 500).
```

### REQ-PXL-658 — Extrude

- **Statement:** Extrude adds the one-pixel ring of `sheets/index.md` §2.5.
- **Priority:** must

#### AC-PXL-658.1 — Ring values

- **Criterion:** For 500 generated cells with extrude, each ring pixel equals the nearest content edge or corner pixel as §2.5 states. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, pxl_extrude_case,
        holds(extrude(options(K)))
        => holds(array.all(sheet.ring_coords(width(content(K)), height(content(K))),
                  Q => sheet.cell_pixel(K, fst(Q), snd(Q))
                       == pixel_buffer.get(content(K), pxl.clamp(fst(Q), 0, width(content(K)) - 1), pxl.clamp(snd(Q), 0, height(content(K)) - 1))))).
evidence := sampled(gen.ExtrudedCell, 500).
```

### REQ-PXL-659 — Padding

- **Statement:** Border, shape and inner padding add the sizes of §2.2 and §2.3.
- **Priority:** must

#### AC-PXL-659.1 — Padding sizes

- **Criterion:** For each padding value 0..=1024 in steps of 64 (17 values), with `border_padding`, `shape_padding` and `inner_padding` all set to that value, for each layout of `SheetLayout` (Horizontal, Vertical, Rows, Columns and Packed) and for 200 generated sprites per padding value, the sheet size and the cell rectangles equal the formulas (§2.2 and §2.3; for Packed the placement of `export/atlas-sheet.md`, which accepts padding up to `limit.sheet_padding_packed_max`, and a larger padding returns `err:sheet.padding_out_of_range`). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl.padding_step, all(K, pxl_sheet_case, all(L, pxl.sheet_layout_kind,
        (holds(L \== Packed())
         => (holds(array.map(pxl.unique_cells(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)))), pxl.cell_origin)
                   == fst(sheet.layout_reference(sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)),
                          array.map(pxl.unique_cells(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)))), pxl.cell_size))))
             & holds((width(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)))),
                      height(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)))))
                     == snd(sheet.layout_reference(sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)),
                          array.map(pxl.unique_cells(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), pxl.layout_value(L), padding(P)))), pxl.cell_size))))))
        & (holds(L == Packed() and padding(P) =< limit.sheet_padding_packed_max)
           => holds(array.map(pxl.unique_cells(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), Packed(), padding(P)))), C => cell(C))
                    == export.atlas_placement(sheet.atlas_layout(sheet_options.with_layout_padding(options(K), Packed(), padding(P)),
                          array.map(pxl.unique_cells(pxl.plan_of_options(K, sheet_options.with_layout_padding(options(K), Packed(), padding(P)))), pxl.cell_size)))))
        & (holds(L == Packed() and padding(P) > limit.sheet_padding_packed_max)
           => holds(qry:sheet.plan(sprite(K), sheet_options.with_layout_padding(options(K), Packed(), padding(P)), base_name(K), state(K)) == Err("sheet.padding_out_of_range")))))).
evidence := sampled_each(gen.SheetCaseOfPadding, 200).
```


### REQ-PXL-660 — Trim by grid

- **Statement:** `trim_by_grid` extends the box to the grid and clamps it to the frame (`sheets/index.md` §2.6).
- **Priority:** must

#### AC-PXL-660.1 — Grid extension and clamp

- **Criterion:** For 1,000 generated frames and grids, the trimmed box equals the grid-extended box clamped to the frame rectangle. Zero differences. A sprite without a grid returns err:sheet.grid_missing in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(trim_by_grid(options(K)))
        => holds(array.all(cells(pxl.plan_of(K)), C => trimmed_source(C)
                 == raster.clamp_rect(sheet.grid_extended(grid(pxl.sheet_sprite(K)), sheet.trim_box(pxl.sheet_sprite(K), options(K), pxl.frame_id(K, frame(C)))), source(C)))))
    & all(K, pxl_sheet_case,
        holds(trim_by_grid(options(K)) and sheet.trim_grid_missing(options(K), state(K), sprite(K)))
        => holds(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K)) == Err("sheet.grid_missing"))).
evidence := [sampled(gen.FrameGridCase, 1000), sampled(gen.SpriteWithoutGrid, 100)].
```

### REQ-PXL-661 — Ignore empty

- **Statement:** With `ignore_empty`, frames with no visible pixel are removed before layout; without it they remain as 1 by 1 transparent cells.
- **Priority:** must

#### AC-PXL-661.1 — Empty frames

- **Criterion:** For 500 generated sprites with empty frames, the cell count with `ignore_empty` equals the count of non-empty frames, and without it equals all frames. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(array.len(cells(pxl.plan_of_options(K, options.with_ignore_empty(options(K), true))))
              == array.count(frame_order(pxl.sheet_sprite(K)), F => \+ sheet.frame_is_empty(pxl.sheet_sprite(K), F)))
        & holds(array.len(cells(pxl.plan_of_options(K, options.with_ignore_empty(options(K), false)))) == array.len(frame_order(pxl.sheet_sprite(K))))).
evidence := sampled(gen.EmptyFramesSprite, 500).
```

### REQ-PXL-662 — Split

- **Statement:** Layers, Tags and Slices split produce one plan and one PNG per unit with the content of `sheets/index.md` §2.8.
- **Priority:** must

#### AC-PXL-662.1 — Split content

- **Criterion:** For 200 generated sprites, each split sheet contains exactly the frames and layers of its unit, and a Slices split crops to the union of the key bounds. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case, all(I, int,
        holds(0 =< I and I < array.len(sheet.split_units(pxl.sheet_sprite(K), options(K))))
        => (holds(sheet.output_frames(K, I) == sheet.unit_frames(array.at(sheet.split_units(pxl.sheet_sprite(K), options(K)), I)))
            & holds(sheet.output_layers(K, I) == sheet.unit_layers(array.at(sheet.split_units(pxl.sheet_sprite(K), options(K)), I)))
            & (holds(split(options(K)) == Slices())
               => holds(sheet.output_crop(K, I) == sheet.slice_key_union(array.at(sheet.split_units(pxl.sheet_sprite(K), options(K)), I))))))).
evidence := sampled(gen.SplitSprite, 200).
```

#### AC-PXL-662.2 — Split limits

- **Criterion:** 1,025 units return err:sheet.too_many_splits in 100 of 100 cases; two units with equal sanitised names return err:sheet.filename_conflict in 100 of 100 cases. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(sheet.split_count(state(K), sprite(K), options(K)) == 1025)
        => holds(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K)) == Err("sheet.too_many_splits")))
    & all(K, pxl_sheet_case,
        holds(array.has_repeat(array.map(sheet.split_units(pxl.sheet_sprite(K), options(K)), sheet.unit_stem)))
        => holds(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K)) == Err("sheet.filename_conflict"))).
evidence := [sampled(gen.SplitUnits1025, 100), sampled(gen.EqualSanitisedNames, 100)].
```

### REQ-PXL-663 — Import from PNG and data

- **Statement:** `cmd:sheet.import` creates one sprite with frames, durations, tags and slices from the image and the data (`sheets/index.md` §7).
- **Priority:** must

#### AC-PXL-663.1 — Round trip of export

- **Criterion:** For 500 generated sprites, import(export(s)) has the same frame count, cell pixels, durations, tags (names, ranges, directions, repeats) and slices (keys, bounds, centres, pivots; the key layout of `export/atlas-sheet.md` §5.1 rule 7, AC-EXP-023.2). Zero differences for sprites without duplicates or trimming changes. For sprites with trimming, the cell pixels after untrimming equal the source frames.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, sprite(trimming(), duplicates(), slices()))].
forward := [cmd:sheet.export].
backward := [cmd:sheet.import].
expect := [imported_frame_count == source_frame_count, imported_cell_pixels == source_cell_pixels, imported_durations == source_durations, imported_tags == source_tags, imported_slices == source_slices, untrimmed_cell_pixels == source_frame_pixels, mismatches == 0].
```

#### AC-PXL-663.2 — Grid import

- **Criterion:** For 500 generated images with grid parameters, the frame count equals `columns × rows` from §7.3, and each frame equals its cell in row-major order. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_grid_import_case,
        holds(array.len(frame_order(pxl.imported_sprite(K))) == pxl.grid_columns(K) * pxl.grid_rows(K))
        & holds(array.all(pxl.cells(pxl.grid_columns(K), pxl.grid_rows(K)),
                  Q => pxl.frame_pixels(pxl.imported_sprite(K), snd(Q) * pxl.grid_columns(K) + fst(Q)) == pxl.grid_cell(K, fst(Q), snd(Q))))).
evidence := sampled(gen.GridImage, 500).
```

### REQ-PXL-664 — Data validation

- **Statement:** Import data that does not match the schema of `sheets/index.md` §7.2 is refused with err:sheet.import_data_mismatch before any document is created.
- **Priority:** must

#### AC-PXL-664.1 — Defect table

- **Criterion:** For 1,000 mutated data files covering each defect class of §7.2 (syntax, UTF-8, duplicate key, out-of-range number, missing key, type mismatch, bad direction, range outside frames, spriteSourceSize outside sourceSize, nesting above 64), each returns err:sheet.import_data_mismatch and no document is created. Zero accepted.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(K, pxl_mutated_import_case,
        holds(cmd:sheet.import(image(request(K)), data(request(K)), grid(request(K)), duration_ms(request(K)), project(request(K)), state(K)) == Err("sheet.import_data_mismatch"))).
evidence := sampled(gen.MutatedDataFile, 1000).
```

### REQ-PXL-665 — Rectangles inside the image

- **Statement:** Frame rectangles that lie outside the image are refused with err:sheet.import_rect_outside.
- **Priority:** must

#### AC-PXL-665.1 — Containment

- **Criterion:** For 1,000 generated data files with one rectangle shifted outside by 1 to 64 pixels, each returns err:sheet.import_rect_outside. Zero accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_rect_outside_case,
        holds(1 =< shift(K) and shift(K) =< 64)
        => holds(cmd:sheet.import(image(request(K)), data(request(K)), grid(request(K)), duration_ms(request(K)), project(request(K)), state(K)) == Err("sheet.import_rect_outside"))).
evidence := sampled(gen.DataFileRectOutside, 1000).
```

### REQ-PXL-666 — File name sanitisation

- **Statement:** Every output name follows the sanitisation of `sheets/index.md` §6.1; no name contains a path separator or a reserved device name.
- **Priority:** must

#### AC-PXL-666.1 — Sanitiser table

- **Criterion:** For 10,000 generated names built from tokens containing the characters `\ / : * ? " < > |`, control characters, trailing dots, device names (CON, COM1, LPT9 and case variants), and names over 120 bytes, every output name equals the §6.1 result, contains no separator, and is at most 120 bytes. Zero violations.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, str,
        holds(sheet.output_stem(N) == sheet.sanitise(N))
        & holds(\+ sheet.has_path_separator(sheet.output_stem(N)))
        & holds(str.byte_len(sheet.output_stem(N)) =< 120)).
evidence := sampled(gen.SanitiserName, 10000).
```

### REQ-PXL-667 — Export produces PNG and data

- **Statement:** `cmd:sheet.export` writes one PNG and, when requested, one JSON per sheet. Each sheet is an `ExportTarget::Atlas` compiled by `cmd:export.compile` and written by `cmd:export.write` (`export/compile-pipeline.md`); the command owns no job kind and no write path.
- **Priority:** must

#### AC-PXL-667.1 — Output presence and format

- **Criterion:** For 200 generated exports with data (hash and array forms), each output has a PNG and a data file with every key of the layout of `export/atlas-sheet.md` §5.1 present (hash form and array form). Zero missing keys. For each of the 200 exports, the export request hash of the compile is recorded and the bytes come from `Effect::WriteFiles` only; no `Effect::Store` is emitted by `cmd:sheet.export`. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_export_case,
        holds(array.all(sheet.export_outputs(K), O =>
                    (data(O) \== None() and json.has_all_keys(blob.bytes(state(K), unwrap(data(O))), export.sheet_json_keys(json_format(K)))))
              and array.all(sheet.export_effects(K), E => effect.kind(E) == "WriteFiles"))).
evidence := sampled(gen.SheetExportWithData, 200).
```


#### AC-PXL-667.2 — Platform identity

- **Criterion:** For 100 generated exports, the PNG and JSON bytes from native and wasm32 builds are identical by SHA-256. Zero mismatches.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(100, sheet_exports())].
do := [cmd:sheet.export, cmd:sheet.export].
golden := sha256(native_build_png_bytes, native_build_json_bytes).
tolerance := exact.
expect := [sha256(wasm32_build_png_bytes, wasm32_build_json_bytes) == golden, mismatches == 0].
```

#### AC-PXL-667.3 — Sheet file names

- **Criterion:** For a document titled `traditional_pixel_art`, default options, `base_name` `{title}`, one horizontal sheet with data (hash form), the outputs are `traditional_pixel_art.png` and `traditional_pixel_art.json`. For a `Tags` split with tags `A` and `B`, the same base name gives `traditional_pixel_art A.png` and `traditional_pixel_art B.png`. For an unsaved document with `base_name` `{title}`, the stem is `Untitled`. Zero differences in 3 of 3 cases (`sheets/index.md` §6.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sheet.export_names("traditional_pixel_art", "{title}", Horizontal(), Hash()) == ["traditional_pixel_art.png", "traditional_pixel_art.json"])
    & holds(sheet.export_names_split_tags("traditional_pixel_art", "{title}", ["A", "B"]) == ["traditional_pixel_art A.png", "traditional_pixel_art B.png"])
    & holds(sheet.unsaved_stem("{title}") == "Untitled").
evidence := [concrete, concrete, concrete].
```

#### AC-PXL-667.4 — Tileset export

- **Criterion:** For a sprite with two visible tilemap layers using tileset `A` (4 tiles of 8 x 8, `base_index` 10) and one using tileset `B` (hidden layer excluded), `source: Tilesets` with `Horizontal` layout writes `<base> A.png` of 32 x 8 and `<base> B.png`, the cells hold `tiles[0]..tiles[3]` in order, and `SheetCell.frame` equals 10, 11, 12, 13. A sprite with no visible tilemap layer returns `err:sheet.no_tilesets`; a request with `trim` other than `None` returns `err:sheet.tileset_option_unsupported`; both leave no file. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sheet.tileset_export_names(pxl.tileset_fixture(), "<base>") == ["<base> A.png", "<base> B.png"])
    & holds(sheet.tileset_png_size(pxl.tileset_fixture(), "A") == (32, 8))
    & holds(sheet.tileset_cell_tiles(pxl.tileset_fixture(), "A") == [0, 1, 2, 3])
    & holds(sheet.tileset_cell_frames(pxl.tileset_fixture(), "A") == [10, 11, 12, 13])
    & holds(sheet.tileset_export_result(pxl.no_visible_tilemap_fixture()) == Err("sheet.no_tilesets"))
    & holds(sheet.tileset_export_result(pxl.tileset_fixture_with_trim()) == Err("sheet.tileset_option_unsupported"))
    & holds(sheet.tileset_files_written(pxl.no_visible_tilemap_fixture()) == 0 and sheet.tileset_files_written(pxl.tileset_fixture_with_trim()) == 0).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

### REQ-PXL-668 — Export leaves the document unchanged

- **Statement:** A sheet export does not change the document's content or history (INV-PXL-602).
- **Priority:** must

#### AC-PXL-668.1 — No document change

- **Criterion:** For 200 sprites, the document's content hash and undo stack length are equal before and after `cmd:sheet.export`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_export_case,
        holds(document.content_hash(cmd.after(state(K), command(K)), document(K)) == document.content_hash(state(K), document(K)))
        & holds(history.undo_len(cmd.after(state(K), command(K)), document(K)) == history.undo_len(state(K), document(K)))).
evidence := sampled(gen.SpriteExport, 200).
```

### REQ-PXL-669 — JSON field rules

- **Statement:** The JSON fields are the layout of `export/atlas-sheet.md` §5.1 (ADR-0757), filled from the plan as `sheets/index.md` §4.2 maps them, including `rotated` false, `sourceSize` of the untrimmed frame, tag `repeat` written only when above 0 as a quoted decimal string, `meta.format` `RGBA8888` or `I8` (§5.1 rules 2 and 4), and slice keys with the optional `center` and `pivot` of §5.1 rule 7 (AC-EXP-023.2).
- **Priority:** must

#### AC-PXL-669.1 — Field table

- **Criterion:** For 500 generated sprites, each field of the JSON equals the §4.2 mapping computed from the plan, and the key order and bytes equal the layout of `export/atlas-sheet.md` §5.1. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(sheet.json_fields(K) == sheet.field_mapping(pxl.plan_of(K)))
        & holds(sheet.json_bytes(K) == export.atlas_json_bytes(sheet.atlas_layout(options(K), array.map(pxl.unique_cells(pxl.plan_of(K)), pxl.cell_size))))).
evidence := sampled(gen.SpriteJson, 500).
```

### REQ-PXL-670 — Tag and slice entries

- **Statement:** Tag entries use cell indices for `from` and `to`; slice entries carry colour, keys, centre and pivot as §4.2 states, with the key layout of `export/atlas-sheet.md` §5.1 rule 7 (centre only for a non-empty nine-patch, pivot only when present; AC-EXP-023.2).
- **Priority:** must

#### AC-PXL-670.1 — Index mapping

- **Criterion:** For 500 generated sprites with partly selected tags, `from` and `to` equal the lowest and highest selected cell index of each tag, and tags with no selected cell are absent. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case, all(T, id(tag),
        holds(array.any(map.values(tags(pxl.sheet_sprite(K))), X => id(X) == T))
        => (holds(array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) == 0)
            => holds(sheet.tag_entry(K, T) == None()))
           & (holds(array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) > 0)
              => holds(sheet.tag_entry(K, T) == Some((array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), 0),
                                                       array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) - 1))))))).
evidence := sampled(gen.PartlySelectedTagsSprite, 500).
```

#### AC-PXL-670.2 — Slice key layout

- **Criterion:** For 300 generated sprites with slices whose keys have a nine-patch centre, a pivot, both or neither, the written `keys` objects contain `frame` and `bounds`, then `center` only for a non-empty centre, then `pivot` only when present, in that order, with the values of the PXL key unchanged, and the import of the sheet returns the same `bounds`, `center` and `pivot`. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(300, sprite(slices(keys(nine_patch_centre(), pivot()))))].
forward := [cmd:sheet.export].
backward := [cmd:sheet.import].
expect := [key_field_order == ["frame", "bounds", "center", "pivot"], written_keys_equal_source_keys, imported_bounds == source_bounds, imported_center == source_center, imported_pivot == source_pivot, mismatches == 0].
```

### REQ-PXL-671 — Partly selected tags

- **Statement:** `from` and `to` of each tag are cell indices of the output, as `sheets/index.md` §4.2.1 states: for a contiguous selection the range is the selected cells exactly; for a non-contiguous selection the range covers every selected cell of the tag; a tag with no selected cell is omitted.
- **Priority:** must

#### AC-PXL-671.1 — Clamp

- **Criterion:** For 500 generated selections over tagged sprites: (a) for every selection whose cells of a tag are consecutive, the emitted `from..=to` equals exactly the set of selected cells of that tag; (b) for every non-contiguous selection, `from..=to` contains every selected cell of the tag, `from` and `to` are the lowest and highest selected cell indices, and the entry contains no cell index outside `from..=to`; (c) a tag with no selected cell is absent from `meta.frameTags`. Zero differences in all three.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case, all(T, id(tag),
        holds(array.any(map.values(tags(pxl.sheet_sprite(K))), X => id(X) == T))
        => ((holds(array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) == 0) => holds(sheet.tag_entry(K, T) == None()))
            & (holds(array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) > 0)
               => (holds(sheet.tag_entry(K, T) == Some((array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), 0), array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) - 1))))
                   & holds(array.all(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), X => fst(option.value(sheet.tag_entry(K, T))) =< X and X =< snd(option.value(sheet.tag_entry(K, T)))))
                   & holds(array.all(sheet.tag_entry_cells(K, T), X => array.any(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), Y => Y == X))))))
        & (holds(array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) > 0 and sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T) == pxl.range(array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), 0), array.at(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T), array.len(sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T)) - 1)))
           => holds(sheet.tag_entry_cells(K, T) == sheet.tag_cell_indices(pxl.sheet_sprite(K), options(K), T))))).
evidence := sampled(gen.TaggedSelection, 500).
```

### REQ-PXL-672 — Frame filenames

- **Statement:** Entry filenames use the pattern rules of `sheets/index.md` §4.4 and §6; identical names are refused.
- **Priority:** must

#### AC-PXL-672.1 — Width rule

- **Criterion:** For frame counts 1 to 1,000, the `{frame}` width equals the digit count of the largest frame number (at least 1), and `{frame3}` gives width 3. Zero differences. Two identical names return err:sheet.filename_conflict in 100 of 100 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, int,
        holds(1 =< N and N =< 1000)
        => (holds(sheet.frame_token_width("{frame}", N) == str.byte_len(int.to_text(N - 1)))
            & holds(sheet.frame_token_width("{frame3}", N) == 3)))
    & all(K, pxl_sheet_case,
        holds(array.has_repeat(sheet.entry_names(K)))
        => holds(qry:sheet.plan(sprite(K), options(K), base_name(K), state(K)) == Err("sheet.filename_conflict"))).
evidence := [exhaustive, sampled(gen.IdenticalNamesCase, 100)].
```

### REQ-PXL-673 — Import document ownership

- **Statement:** The imported document is owned by the project named in the request, and a missing project returns err:project.not_found.
- **Priority:** must

#### AC-PXL-673.1 — Ownership

- **Criterion:** For 200 imports, the new document's project equals the request project. For 100 requests with an unknown project, the result is err:project.not_found. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_import_case,
        holds(project_of(pxl.created_document(K)) == project(request(K))))
    & all(K, pxl_sheet_import_case,
        holds(\+ project.exists(state(K), project(request(K))))
        => holds(cmd:sheet.import(image(request(K)), data(request(K)), grid(request(K)), duration_ms(request(K)), project(request(K)), state(K)) == Err("project.not_found"))).
evidence := [sampled(gen.ImportRequest, 200), sampled(gen.UnknownProjectRequest, 100)].
```

### REQ-PXL-674 — Limits and errors

- **Statement:** Every constraint of `sheets/index.md` §5 is enforced with the code named there, before the memory it protects is allocated.
- **Priority:** must

#### AC-PXL-674.1 — Boundary table

- **Criterion:** Each numeric limit of §5 is exceeded by one unit and returns its code; each is met exactly and succeeds. Zero exceptions across the table.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl.sheet_limit,
        holds(sheet.plan_at(R, pxl.limit_value(R) + 1) == Err(pxl.limit_code(R)))
        & holds(cmd.is_ok(sheet.plan_at_cmd(R, pxl.limit_value(R))))).
evidence := exhaustive.
```

### REQ-PXL-987 — Power-of-two sheet size

- **Statement:** With `power_of_two`, the sheet width and height are the least powers of two at least as large as the laid-out size, and cells keep their positions.
- **Priority:** must

#### AC-PXL-987.1 — Rounded size

- **Criterion:** For 1,000 generated sprites and options of the layouts Horizontal, Vertical, Rows and Columns, the plan with `power_of_two` true has width `np2(W)` and height `np2(H)` where `W` and `H` are the sizes of the plan with it false, every cell has the same position, and both sides are powers of two. Every rounded side is at most 16,384. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(sheet.layout_is_not_packed(options(K)))
        => (holds(width(pxl.plan_pot(K)) == sheet.next_power_of_two(width(pxl.plan_plain(K))))
            & holds(height(pxl.plan_pot(K)) == sheet.next_power_of_two(height(pxl.plan_plain(K))))
            & holds(array.map(cells(pxl.plan_pot(K)), C => position(C)) == array.map(cells(pxl.plan_plain(K)), C => position(C)))
            & holds(width(pxl.plan_pot(K)) =< 16384 and height(pxl.plan_pot(K)) =< 16384))).
evidence := sampled(gen.SpriteSheetPlan, 1000).
```

#### AC-PXL-987.2 — Packed

- **Criterion:** For 500 generated sprites with `Packed` and `power_of_two` true, the atlas request has `pot` true and the plan sides are powers of two; with it false `pot` is false. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sheet_case,
        holds(sheet.layout_is_packed(options(K)))
        => (holds(atlas.pot(sheet.atlas_request(K)) == power_of_two(options(K)))
            & (holds(power_of_two(options(K))) => holds(sheet.sides_are_powers_of_two(pxl.plan_of(K)))))).
evidence := sampled(gen.SpriteSheetPlan, 500).
```

## Tests

### TEST-PXL-987 — Verification of the power-of-two criteria

- **Verifies:** AC-PXL-987.1, AC-PXL-987.2
- **Method:** property test against the `np2` formula; atlas request unit test.

### TEST-PXL-650 — Verification of AC-PXL-650.1
- **Verifies:** AC-PXL-650.1
- **Method:** property test over generated sprites and options.

### TEST-PXL-651 — Verification of AC-PXL-651.1
- **Verifies:** AC-PXL-651.1
- **Method:** property test against an independent formula implementation.

### TEST-PXL-652 — Verification of AC-PXL-652.1
- **Verifies:** AC-PXL-652.1, INV-PXL-600
- **Method:** pairwise overlap check over generated plans.

### TEST-PXL-653 — Verification of AC-PXL-653.1
- **Verifies:** AC-PXL-653.1
- **Method:** reference implementation comparison; repeated runs.

### TEST-PXL-654 — Verification of AC-PXL-654.1
- **Verifies:** AC-PXL-654.1
- **Method:** unit table over layout and constraint combinations.

### TEST-PXL-655 — Verification of the transparent value criteria
- **Verifies:** AC-PXL-655.1, AC-PXL-655.2
- **Method:** property tests on padding and trim.

### TEST-PXL-656 — Verification of AC-PXL-656.1
- **Verifies:** AC-PXL-656.1, INV-PXL-601
- **Method:** property test on duplicate accounting.

### TEST-PXL-657 — Verification of AC-PXL-657.1
- **Verifies:** AC-PXL-657.1
- **Method:** unit test with a collision hook.

### TEST-PXL-658 — Verification of AC-PXL-658.1
- **Verifies:** AC-PXL-658.1
- **Method:** exhaustive ring comparison.

### TEST-PXL-659 — Verification of AC-PXL-659.1
- **Verifies:** AC-PXL-659.1
- **Method:** property test over padding values.

### TEST-PXL-660 — Verification of AC-PXL-660.1
- **Verifies:** AC-PXL-660.1
- **Method:** property test on grid clamp; unit test without grid.

### TEST-PXL-661 — Verification of AC-PXL-661.1
- **Verifies:** AC-PXL-661.1
- **Method:** unit test on empty frames.

### TEST-PXL-662 — Verification of the split criteria
- **Verifies:** AC-PXL-662.1, AC-PXL-662.2
- **Method:** property test on split content; unit tests on limits.

### TEST-PXL-663 — Verification of the import criteria
- **Verifies:** AC-PXL-663.1, AC-PXL-663.2
- **Method:** export-import round-trip; grid property test.

### TEST-PXL-664 — Verification of AC-PXL-664.1
- **Verifies:** AC-PXL-664.1
- **Method:** fuzz over the defect classes.

### TEST-PXL-665 — Verification of AC-PXL-665.1
- **Verifies:** AC-PXL-665.1
- **Method:** unit test with shifted rectangles.

### TEST-PXL-666 — Verification of AC-PXL-666.1
- **Verifies:** AC-PXL-666.1
- **Method:** exhaustive token-generator test.

### TEST-PXL-667 — Verification of the export output criteria
- **Verifies:** AC-PXL-667.1, AC-PXL-667.2, AC-PXL-667.3, AC-PXL-667.4
- **Method:** unit test on fields; golden hashes on both platforms.

### TEST-PXL-668 — Verification of AC-PXL-668.1
- **Verifies:** AC-PXL-668.1, INV-PXL-602
- **Method:** property test on document hash and undo length.

### TEST-PXL-669 — Verification of AC-PXL-669.1
- **Verifies:** AC-PXL-669.1
- **Method:** property test on the field table.

### TEST-PXL-670 — Verification of AC-PXL-670.1 and AC-PXL-670.2
- **Verifies:** AC-PXL-670.1, AC-PXL-670.2
- **Method:** property test on index mapping; slice-key generation with all four centre and pivot combinations, byte comparison with the §5.1 rule 7 layout, and import round trip.

### TEST-PXL-671 — Verification of AC-PXL-671.1
- **Verifies:** AC-PXL-671.1
- **Method:** property test on partial selections.

### TEST-PXL-672 — Verification of AC-PXL-672.1
- **Verifies:** AC-PXL-672.1
- **Method:** unit tests on width and conflict rules.

### TEST-PXL-673 — Verification of AC-PXL-673.1
- **Verifies:** AC-PXL-673.1
- **Method:** unit tests on ownership and unknown project.

### TEST-PXL-674 — Verification of AC-PXL-674.1
- **Verifies:** AC-PXL-674.1
- **Method:** boundary unit table over §5.

## Generated cases of the criteria

The `formal` blocks of the criteria of this file quantify over generated cases. Each case below is the record that its generator produces; its fields are read by the accessors of the blocks (`state(K)`, `document(K)`, `sprite(K)`).

The projections that the blocks of this file read from a sheet case are these definitions.

```noema pxl.sheet_case
def pxl.sheet_sprite :: pxl_sheet_case -> sprite.
pxl.sheet_sprite(K) := option.value(sprite.find(state(K), sprite(K))).

def pxl.plan_of_options :: pxl_sheet_case -> sprite_sheet_options -> sheet_plan.
pxl.plan_of_options(K, O) :=
    case(qry:sheet.plan(sprite(K), O, base_name(K), state(K)), [ Ok(Plans) => array.at(Plans, 0), Err(_) => unreachable("pxl.plan_of_options.refused") ]).

def pxl.plan_of :: pxl_sheet_case -> sheet_plan.
pxl.plan_of(K) := pxl.plan_of_options(K, options(K)).

def pxl.unique_cells :: sheet_plan -> array(sheet_cell).
pxl.unique_cells(P) := array.filter(cells(P), C => duplicate_of(C) == None()).

def pxl.cell_origin :: sheet_cell -> (int, int).
pxl.cell_origin(C) := (x(cell(C)), y(cell(C))).

def pxl.cell_size :: sheet_cell -> (int, int).
pxl.cell_size(C) := (w(cell(C)), h(cell(C))).
```

### type:PxlSheetCase

- **Owner:** PXL

```rust
/// A state, a sprite, the options of the sheet and the base name of its files.
pub struct PxlSheetCase {
    pub state: AppState,   // the state the command is applied to
    pub sprite: Id<Sprite>,
    pub options: SpriteSheetOptions,
    pub base_name: String,
}
```

### type:PxlCollisionCase

- **Owner:** PXL

```rust
/// A sheet case and two cells whose hashes are forced equal.
pub struct PxlCollisionCase {
    pub state: AppState,   // the state the command is applied to
    pub sprite: Id<Sprite>,
    pub options: SpriteSheetOptions,
    pub base_name: String,
    pub first: u32,   // the index of a cell
    pub second: u32,   // the index of another cell
}
```

### type:PxlExtrudeCase

- **Owner:** PXL

```rust
/// The options of a sheet and the pixels of one cell.
pub struct PxlExtrudeCase {
    pub options: SpriteSheetOptions,
    pub content: PixelBuffer,
}
```

### type:PxlGridImportCase

- **Owner:** PXL

```rust
/// A state and the request of a grid import.
pub struct PxlGridImportCase {
    pub state: AppState,   // the state the command is applied to
    pub request: SheetImportRequest,
}
```

### type:PxlMutatedImportCase

- **Owner:** PXL

```rust
/// A state and an import request whose data file was mutated.
pub struct PxlMutatedImportCase {
    pub state: AppState,   // the state the command is applied to
    pub request: SheetImportRequest,
}
```

### type:PxlRectOutsideCase

- **Owner:** PXL

```rust
/// A state, an import request and the shift in pixels that puts a rectangle outside the image.
pub struct PxlRectOutsideCase {
    pub state: AppState,   // the state the command is applied to
    pub request: SheetImportRequest,
    pub shift: u32,
}
```

### type:PxlSheetImportCase

- **Owner:** PXL

```rust
/// A state and the request of an import.
pub struct PxlSheetImportCase {
    pub state: AppState,   // the state the command is applied to
    pub request: SheetImportRequest,
}
```

### type:PxlSheetExportCase

- **Owner:** PXL

```rust
/// A state, the document, the export command and the JSON format.
pub struct PxlSheetExportCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub command: Command,
    pub json_format: JsonFormat,
}
```
