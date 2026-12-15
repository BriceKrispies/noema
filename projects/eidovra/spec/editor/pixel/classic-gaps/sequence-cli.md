# Parity gaps: numbered image series, CLI crop and slice

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-817 to REQ-PXL-820 and TEST-PXL-817 to TEST-PXL-820. Decisions: ADR-1154.
Commands are in the `sprite` namespace (contracts §9.1). File bytes reach the core only as staged blobs (`ContentHash`) placed by a boundary, as for `cmd:sprite.import`
(`formats/pxl-chunks.md` §8).

Sources, fetched 2026-12-07: the pixel editor Open page (https://www.pixel-editor.org/docs/open/) says that a numbered series (frame0.png, frame1.png and onward) loads as one animation: choose File > Open,
select frame0.png, and answer Yes to the dialog that appears. The page gives no naming rule and does not describe the dialog text. The pixel editor CLI page (https://www.pixel-editor.org/docs/cli/)
documents `--crop x,y,width,height`, `--slice <name>` ("crops the sprite to the area of the named slice", v1.2-beta8) and `--oneframe` ("loads only the first frame of an animation or image
sequence", v1.2-beta4). The numbering rule below is an Eidovra decision, chosen to match the sequence naming of export (`formats/png-gif.md` §6.4).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-817 | Numbering rule of an image series |
| Requirement | REQ-PXL-818 | Load a series as one sprite |
| Requirement | REQ-PXL-819 | Confirmation step and batch behaviour |
| Requirement | REQ-PXL-820 | CLI `--crop` and `--slice` |
| Command | cmd:sprite.import_sequence | Create a document from a numbered series |
| Query | qry:sprite.sequence | Find the series that starts at a file |
| Type | type:SequenceFile | One staged file of a series |
| Type | type:SequencePlan | The series found by `qry:sprite.sequence` |

## 2. The numbering rule (REQ-PXL-817)

Given the name of the file the user picked, `name`, and the listing of names in the same directory:

1. The extension is the text after the last `.` of `name`. It must be `png` in lower case or upper case, otherwise there is no series.
2. The stem is the name without the extension. Its **number run** is the longest run of ASCII digits that ends the stem. A stem with no such run has no series. The run has `w` digits and the value `N` (at most 9 digits).
3. The **prefix** is the stem before the run. The series is zero-padded when the run has a leading `0` and `w >= 2`, and plain otherwise.
4. The candidate name for number `n` is `prefix` + `text(n)` + `.` + the extension as written in `name`, where `text(n)` is the decimal of `n` left-padded with `0` to width `w` when the series is zero-padded (a longer number is not truncated), and the plain decimal of `n` otherwise. Comparison with the listing is exact (case-sensitive).
5. The series is the candidates for `n = N, N + 1, N + 2, ...` in this order, up to the first `n` whose candidate is not in the listing. **No gap is bridged**: files after a missing number are not part of the series. Files with a number below `N` are not part of the series either, so the picked file is the first frame.
6. A series has at least 2 files. With fewer, `qry:sprite.sequence` returns an empty list and the picked file is opened by `cmd:sprite.import`.
7. Order is ascending by `n`, which is also the frame order. The series stops at 65,535 files (the frame limit of the model); a longer run is cut there and the result records `truncated`.

| Picked file | Listing contains | Series |
|---|---|---|
| `frame0.png` | `frame0.png` to `frame3.png` | `frame0.png`, `frame1.png`, `frame2.png`, `frame3.png` |
| `frame01.png` | `frame01.png`, `frame02.png`, `frame04.png` | `frame01.png`, `frame02.png` (gap at 03) |
| `walk9.png` | `walk9.png`, `walk10.png`, `walk11.png` | `walk9.png`, `walk10.png`, `walk11.png` (plain series) |
| `frame3.png` | `frame0.png` to `frame5.png` | `frame3.png`, `frame4.png`, `frame5.png` |
| `idle.png` | `idle.png` | none (no number run) |

**Decision predicates of §2 and §3.** `sequence.has_separator(Name)` holds when `Name` contains `/` or `\`. `sequence.plan(Name, Listing)` is the series of the numbering rule of §2 (the `names` of `SequencePlan`, empty when there is no series). `sequence.query_refused(Files)` holds when the name of `Files[0]` is refused by the query of §2. `sequence.names_differ(Files)` holds when the names of `Files` are not `sequence.plan(name of Files[0], names of Files)`; a payload of one file has an empty plan and therefore differs. `sequence.first_mismatch(Files)` holds when a file after the first differs in width, height, colour mode or palette (the detail of the error is the index and the reason, §3). `sequence.file_undecodable(Files)` and `sequence.source_missing(Files)` are the decoder and staging conditions of the rows 4 and 5 of §3. `sequence.document_limit_reached(State)` is the document limit of the persistence owner. `sequence.authored_pixels(Files)` is the authored pixel total of the sprite that the files would make (`structure/sprite.md` REQ-PXL-499).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.sequence_listing_max` | `100000` | names | `REQ-PXL-817` |
| `limit.sequence_frames_max` | `65535` | files | `REQ-PXL-817`, `REQ-PXL-818` |

### qry:sprite.sequence — Find the series that starts at a file

- **Satisfies:** REQ-PXL-817
- **Gating:** REQ-PXL-817
- **Limits:** limit.sequence_listing_max
- **Parameters:** `{ name: SmolStr, listing: Vec<SmolStr> }` (at most 100,000 names; file names only, no separators).
- **Result:** `SequencePlan` (`type:SequencePlan`); `names` is empty when there is no series.
- **Errors:** err:sprite.sequence_invalid_name

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.byte_len(Name) < 1 or sequence.has_separator(Name) or array.len(Listing) > limit.sequence_listing_max` | `err:sprite.sequence_invalid_name` | `REQ-PXL-817` |
| 2 | `true` | `ok(sequence.plan(Name, Listing))` | `REQ-PXL-817` |

The query is pure. The listing is returned by the boundary together with the pick result (PLAT `FileRef`); this file adds no effect.

## 3. Loading the series (REQ-PXL-818)

#### type:SequencePlan

- **Owner:** PXL

```rust
pub struct SequencePlan { pub names: Vec<SmolStr>, pub truncated: bool }   // `names` is empty when there is no series
```

#### type:SequenceFile

- **Owner:** PXL

```rust
pub struct SequenceFile { pub name: SmolStr, pub source: ContentHash }   // a staged PNG blob
```

### cmd:sprite.import_sequence — Create a document from a numbered series

- **Satisfies:** REQ-PXL-818, REQ-PXL-819
- **Gating:** REQ-PXL-817, REQ-PXL-818, REQ-PXL-819
- **Effects:** none
- **Limits:** limit.sequence_frames_max, limit.authored_pixels_max
- **Payload:** `SpriteImportSequence { project: Id<Project>, files: Vec<SequenceFile> }`, 2 to 65,535 files whose names are, in order, exactly the result of `qry:sprite.sequence` for `files[0].name` against the names of `files`.
- **Result:** `SpriteImportResult { document: Id<Document>, report: ImportReport }` (`formats/types.md`).
- **Errors:** err:sprite.sequence_invalid_name, err:sprite.sequence_not_consecutive, err:sprite.sequence_mismatch, err:sprite.format_png_invalid, err:sprite.import_source_missing, err:project.not_found, err:document.limit_exceeded (PER), err:frame.limit_exceeded, err:sprite.pixel_budget_exceeded
- **Undo:** none: the command creates a document, as `cmd:sprite.import` does; closing it is a PER operation.
- **Surfaces:** UI: File > Open of the first file followed by the confirmation of REQ-PXL-819; MCP tool `sprite_import_sequence`; CLI `eidovra --batch <first file>` (§4).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `sequence.query_refused(Files)` | `err:sprite.sequence_invalid_name` | `REQ-PXL-817` |
| 2 | `sequence.names_differ(Files)` | `err:sprite.sequence_not_consecutive` | `REQ-PXL-818` |
| 3 | `sequence.first_mismatch(Files)` | `err:sprite.sequence_mismatch` | `REQ-PXL-818` |
| 4 | `sequence.file_undecodable(Files)` | `err:sprite.format_png_invalid` | `REQ-PXL-818` |
| 5 | `sequence.source_missing(Files)` | `err:sprite.import_source_missing` | `REQ-PXL-818` |
| 6 | `(\+ map.has(projects(session(State)), Project))` | `err:project.not_found` | `REQ-PXL-818` |
| 7 | `sequence.document_limit_reached(State)` | `err:document.limit_exceeded` | `REQ-PXL-818` |
| 8 | `array.len(Files) > limit.sequence_frames_max` | `err:frame.limit_exceeded` | `REQ-PXL-817`, `REQ-PXL-818` |
| 9 | `sequence.authored_pixels(Files) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 10 | `true` | `ok(sequence.imported_state(State, Project, Files), sequence.import_result(State, Project, Files), [])` | `REQ-PXL-818`, `REQ-PXL-819` |

**Semantics.** Each file is decoded by the PNG import of `formats/png-gif.md` §2. The sprite takes the size, colour mode, pixel ratio and (Indexed) palette from the first file. Each
later file must have the same width, height, colour mode and (Indexed) palette; the first file that differs returns `err:sprite.sequence_mismatch` with detail `index` and
`reason` (`Size`, `Mode` or `Palette`), and no document is created. The sprite has one image layer "Layer 1" and one frame per file in series order, each of 100 ms (the
duration of `cmd:sprite.create`), with a cel at (0, 0) holding that file's pixels. The sprite is named from the prefix of the picked file with trailing `_`, `-` and space removed
(the stem when that is empty). `err:sprite.sequence_not_consecutive` is returned when the names do not equal the rule of §2.

Rows 4 and 5 of the table of §3 read the files in order. Row 4 holds for a file that the PNG import of `formats/png-gif.md` §2 refuses (its codes are `err:sprite.format_png_invalid`, §2.4 there). Row 5 holds for a file whose staged blob is absent from the store (`err:sprite.import_source_missing`, as row 1 of `cmd:sprite.import` in `formats/pxl-chunks.md` §4.1). The command creates the document, and the transition appends its one history entry, as `cmd:sprite.import` does (ADR-1171, decision D1); a refusal creates none.

## 4. Confirmation and batch behaviour (REQ-PXL-819)

- **Interactive.** After a pick of a PNG file the UI calls `qry:sprite.sequence`. When `names` has at least 2 entries, the UI shows a confirmation modal that states the number of files and the
  first and last name, with Yes and No. Yes issues `cmd:sprite.import_sequence`; No issues `cmd:sprite.import` for the picked file alone. Closing the modal is No. The modal is `ui:modal.sequence_confirm`.
- **Programmatic (MCP, SDK).** There is no confirmation: the caller chooses between `cmd:sprite.import` and `cmd:sprite.import_sequence`.
- **Batch.** `eidovra --batch <file>` loads the series as one sprite when `qry:sprite.sequence` returns at least 2 names, and loads only the picked file (a single frame) when `--oneframe`
  is given before the file. A file that is not a series is imported as before.

## 5. CLI crop and slice (REQ-PXL-820)

`--crop x,y,w,h` sets `ExportOptions.crop` (`formats/types.md` §2) and `--slice <name>` sets it from the slice named. For `--slice`, the crop is the rectangle of the first key (lowest frame
position) of the slice that has a `Rect` bounds; a slice with only Hidden keys, or a rectangle not wholly inside the canvas, returns `err:sheet.crop_outside_canvas`; an unknown name is a usage
error (exit 2, `classic/part-d.md` §3.4). Giving both options is a usage error (exit 2). The crop applies before trimming, as `sheets/index.md` §2.6 states.

## 6. Requirements

### REQ-PXL-817 — Numbering rule of an image series

- **Statement:** `qry:sprite.sequence` returns the series of §2: the picked file and the consecutive numbers after it present in the listing, ascending, with no gap bridged and a zero-padded or plain format following the picked name.
- **Priority:** must

#### AC-PXL-817.1 — Rule table

- **Criterion:** The five rows of the §2 table return the stated series, and for 1,000 generated listings (random subsets of numbered names with random gaps, widths 1 to 6, padded and plain) the result equals the reference implementation of §2 rules 1 to 7. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(qry:sprite.sequence("frame0.png", ["frame0.png", "frame1.png", "frame2.png", "frame3.png"])
                   == Ok(SequencePlan(["frame0.png", "frame1.png", "frame2.png", "frame3.png"], false))
                   and qry:sprite.sequence("frame01.png", ["frame01.png", "frame02.png", "frame04.png"])
                       == Ok(SequencePlan(["frame01.png", "frame02.png"], false))
                   and qry:sprite.sequence("walk9.png", ["walk9.png", "walk10.png", "walk11.png"])
                       == Ok(SequencePlan(["walk9.png", "walk10.png", "walk11.png"], false))
                   and qry:sprite.sequence("frame3.png", ["frame0.png", "frame1.png", "frame2.png", "frame3.png", "frame4.png", "frame5.png"])
                       == Ok(SequencePlan(["frame3.png", "frame4.png", "frame5.png"], false))
                   and qry:sprite.sequence("idle.png", ["idle.png"]) == Ok(SequencePlan([], false)))
    & all(L, pxl_sequence_listing_case,
        holds(qry:sprite.sequence(name(L), listing(L)) == Ok(sequence.plan(name(L), listing(L))))).
evidence := [concrete, sampled(gen.SequenceListing, 1000)].
```

#### AC-PXL-817.2 — Invalid names

- **Criterion:** A name containing `/` or `\`, an empty name, or a listing of more than 100,000 names returns `err:sprite.sequence_invalid_name` in 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, pxl_sequence_listing_case,
        (holds(sequence.has_separator(name(L)) or str.byte_len(name(L)) == 0 or array.len(listing(L)) > limit.sequence_listing_max))
        => holds(qry:sprite.sequence(name(L), listing(L)) == Err("sprite.sequence_invalid_name"))).
evidence := sampled(gen.InvalidSequenceName, 100).
```

### REQ-PXL-818 — Load a series as one sprite

- **Statement:** `cmd:sprite.import_sequence` creates one sprite with one frame per file in series order, refuses a series whose files differ in size, mode or palette, and creates no document on any error.
- **Priority:** must

#### AC-PXL-818.1 — Frame count and order

- **Criterion:** For 200 generated series of 2 to 60 PNG files of random size (1 to 64 per side) and mode, the sprite has exactly as many frames as files, frame `k` holds the pixels of file `k` with the §2.1 expansion of `png-gif.md`, every frame lasts 100 ms, and the document set grows by 1. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        all(Sp, sprite,
            holds(Sp == sequence.imported_sprite(state(K), project(command(K)), files(command(K))))
            => (holds(array.len(frame_order(Sp)) == array.len(files(command(K))))
                & holds(array.all(array.range(0, array.len(files(command(K)))),
                        J => image.cel_image(pxl.cel_at(Sp, array.at(root_layers(Sp), 0), array.at(frame_order(Sp), J)))
                             == png.expansion(array.at(files(command(K)), J))
                             and duration(map.get(frames(Sp), array.at(frame_order(Sp), J))) == 100))
                & holds(map.size(documents(session(cmd.after(state(K), command(K))))) == map.size(documents(session(state(K)))) + 1)))).
evidence := sampled(gen.PngSeries, 200).
```

#### AC-PXL-818.2 — Mismatch

- **Criterion:** For 100 series in which file `k` (random, from 1) has a different size, mode or palette, the command returns `err:sprite.sequence_mismatch` with `index = k` and the matching `reason`, and the state hash is unchanged. For names that break §2, it returns `err:sprite.sequence_not_consecutive`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_series_mismatch_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.sequence_mismatch")
              and sequence.mismatch_at(files(command(K))) == (index_k(K), reason(K))
              and cmd.after(state(K), command(K)) == state(K)))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.sequence_not_consecutive"))).
evidence := [sampled(gen.SeriesWithMismatch, 100), universal].
```

### REQ-PXL-819 — Confirmation step and batch behaviour

- **Statement:** The interactive open of a series asks for confirmation before loading it, programmatic callers choose explicitly, and the batch CLI loads a series unless `--oneframe` is given.
- **Priority:** must

#### AC-PXL-819.1 — Confirmation

- **Criterion:** In 100 interaction runs, a pick of a series member shows the modal with the correct count, Yes yields one document with the series frame count, No and closing yield one document with 1 frame, and a pick of a non-series file shows no modal. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, interaction_runs(series_member_pick, non_series_file_pick)), modal("ui:modal.sequence_confirm")].
do := [pick_file(series_member), click("ui:modal.sequence_confirm.yes"), pick_file(series_member), click("ui:modal.sequence_confirm.no"), pick_file(series_member), close("ui:modal.sequence_confirm"), pick_file(non_series_file)].
expect := [modal_file_count == series_file_count, documents_after_yes == documents_before + 1, frames_after_yes == series_file_count, documents_after_no == documents_before + 1, frames_after_no == 1, documents_after_close == documents_before + 1, frames_after_close == 1, modals_shown_for_non_series == 0].
```

#### AC-PXL-819.2 — Batch

- **Criterion:** For 100 batch runs on a series, `--batch <first>` yields a sprite with the series frame count and `--batch --oneframe <first>` yields 1 frame, in 100 of 100 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, pxl_batch_series_case,
        holds(array.len(frame_order(cli.batch_sprite(["--batch", first_file(B)], directory(B)))) == array.len(series(B))
              and array.len(frame_order(cli.batch_sprite(["--batch", "--oneframe", first_file(B)], directory(B)))) == 1)).
evidence := sampled(gen.BatchSeries, 100).
```

### REQ-PXL-820 — CLI crop and slice

- **Statement:** `--crop` and `--slice` set the export crop as §5 states, and an invalid rectangle, hidden slice or unknown name is refused before any file is written.
- **Priority:** must

#### AC-PXL-820.1 — Crop rectangle

- **Criterion:** For 300 generated sprites with slices, `--slice <name>` yields output equal to `--crop` with the rectangle of the slice's first Rect key, `--crop` outside the canvas returns `err:sheet.crop_outside_canvas`, a hidden-only slice returns the same code, an unknown name exits 2, and both options together exit 2. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_cli_sprite_case,
        holds(array.all(map.values(slices(sprite(K))),
                Sl => ( option.is_some(slice.first_rect(Sl)) and raster.inside(option.value(slice.first_rect(Sl)), size(sprite(K)))
                        -> cli.export(["--slice", name(Sl)], sprite(K))
                           == cli.export(["--crop", cli.crop_arg(option.value(slice.first_rect(Sl)))], sprite(K))
                        ; true )))
        & ((holds((\+ raster.inside(crop(K), size(sprite(K))))))
           => holds(cli.export(["--crop", cli.crop_arg(crop(K))], sprite(K)) == Err("sheet.crop_outside_canvas")))
        & holds(array.all(map.values(slices(sprite(K))),
                Sl => ( slice.only_hidden(Sl) -> cli.export(["--slice", name(Sl)], sprite(K)) == Err("sheet.crop_outside_canvas") ; true )))
        & ((holds((\+ array.any(map.values(slices(sprite(K))), Sl => name(Sl) == unknown_name(K)))))
           => holds(cli.exit_code(["--slice", unknown_name(K)], sprite(K)) == 2))
        & holds(cli.exit_code(["--crop", cli.crop_arg(crop(K)), "--slice", unknown_name(K)], sprite(K)) == 2)).
evidence := sampled(gen.SpriteWithSlices, 300).
```

## 7. Tests

### TEST-PXL-817 — Verification of the numbering rule

- **Verifies:** AC-PXL-817.1, AC-PXL-817.2
- **Method:** table unit test of §2 and a property test against a reference implementation of the seven rules.

### TEST-PXL-818 — Verification of the series import

- **Verifies:** AC-PXL-818.1, AC-PXL-818.2
- **Method:** property test with generated PNG series; unit tests of the three mismatch reasons and the consecutiveness check.

### TEST-PXL-819 — Verification of the confirmation and batch behaviour

- **Verifies:** AC-PXL-819.1, AC-PXL-819.2
- **Method:** interaction test of the modal; unit test of the batch argument forms.

### TEST-PXL-820 — Verification of crop and slice options

- **Verifies:** AC-PXL-820.1
- **Method:** unit test comparing outputs and exit codes across the option forms.

## 8. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.sequence_invalid_name` | The name has a path separator or is empty, or the listing exceeds 100,000 names. | `qry:sprite.sequence`, `cmd:sprite.import_sequence` |
| `err:sprite.sequence_not_consecutive` | The names of the files are not the series of §2 for the first name. | `cmd:sprite.import_sequence` |
| `err:sprite.sequence_mismatch` | A file after the first differs in width, height, colour mode or palette. Detail: `index`, `reason`. | `cmd:sprite.import_sequence` |

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlSeriesMismatchCase

- **Owner:** PXL

```rust
/// A file series with one broken member, with the index and the reason of the first mismatch (AC-PXL-818.2).
pub struct PxlSeriesMismatchCase {
    pub command: Command,
    pub index_k: u32,
    pub reason: String,
    pub state: AppState,
}
```

### type:PxlBatchSeriesCase

- **Owner:** PXL

```rust
/// A directory holding a numbered series of files, and the first file named on the command line (AC-PXL-819.1).
pub struct PxlBatchSeriesCase {
    pub directory: String,
    pub first_file: String,
    pub series: Vec<String>,
}
```

### type:PxlCliSpriteCase

- **Owner:** PXL

```rust
/// A sprite with slices and a crop rectangle given to the command line (AC-PXL-820.1).
pub struct PxlCliSpriteCase {
    pub crop: RasterRect,
    pub sprite: Sprite,
}
```

### type:PxlSequenceListingCase

- **Owner:** PXL

```rust
/// A directory listing and a file name to complete into a series (AC-PXL-817.2).
pub struct PxlSequenceListingCase {
    pub listing: Vec<String>,
    pub name: String,
}
```
