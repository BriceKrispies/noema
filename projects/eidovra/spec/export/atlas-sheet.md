# Sprite atlases and sprite sheets: packing, padding, extrusion, metadata

Owner: EXP. Identifiers: REQ-EXP-020..024, INV-EXP-006, TEST-EXP-020..023.
Decisions: ADR-0752 (MaxRects with BSSF, no rotation; partly superseded by ADR-0761), ADR-0757 (sheet metadata key set, verified from the pixel editor writer by ADR-0773),
ADR-0760 (EXP owns every packed sheet; supersedes ADR-0495 for `Packed`), ADR-0761 (tie key, candidate window, work budget).
Consumes: ASE (sprite frames, layers, tags, slices, `AnimationDirection`, `sheets/` filename tokens), REN (render outputs for
binding inputs), RAS (`PixelBuffer`, `Rgba8`, `composite`), GEO (`Aabb2` bounds for trim).

Every packing decision is integer arithmetic. No floating point enters placement. EXP is the only owner of sprite-sheet
packing; ASE's `sheets/` keeps the editor dialog and filename tokens and builds `ExportTarget::Atlas` values (ADR-0760).

## 1. Types

### type:AtlasLayout

- **Owner:** EXP

```rust
pub struct AtlasLayout {
    pub kind: AtlasKind,
    pub max_side: u32,          // maximum texture width and height, 1..=8192; default 4096
    pub pot: bool,              // true: both sides are powers of two; default false
    pub padding: u32,           // transparent gutter between content rectangles, 0..=64; see defaults below
    pub extrusion: u32,         // duplicated edge pixels around each content rectangle, 0..=8
    pub trim: bool,             // remove fully transparent borders of each input (section 3)
    pub format: DataFormat,     // metadata layout of section 5
}

pub enum AtlasKind {
    /// Atlas: inputs packed by MaxRects into one texture; metadata lists every input.
    Atlas,
    /// Sprite sheet: frames arranged by a fixed arrangement, the pixel editor sheet types.
    Sheet { arrangement: SheetArrangement },
}

pub enum SheetArrangement {
    Packed,                     // MaxRects, section 2 (pixel editor `--sheet-pack`)
    Horizontal,                 // one row, frames left to right
    Vertical,                   // one column, frames top to bottom
    Matrix { columns: u32 },    // rows of `columns` frames, row-major; columns in 1..=4096
}

pub enum DataFormat { JsonHash, JsonArray }
```

Defaults: `Atlas` uses `padding = 1`, `extrusion = 1`. `Sheet` uses `padding = 0`, `extrusion = 0`, and
`Packed` arrangement is the only one that uses MaxRects.

Atlas inputs are the `AtlasInput` values of `compile-pipeline.md` section 2 (`AtlasInput::Sprite { sprite, frames, layers }` or
`AtlasInput::Binding { binding, channel }`). Each input yields one entry per frame, in the order of the
input list and then frame order. A `Binding` input must have `channel = DataChannel::Colour`; any other channel is
`err:export.atlas_option_invalid` (option `channel`), because depth, normal and index data are not packed into atlases
(ADR-0761). `Packed` sheets use the same ranges as `Atlas`: `padding` 0..=64 and `extrusion` 0..=8. This reconciles the Packed rules of
ADR-0495 (superseded for `Packed` by ADR-0760): its one-pixel extrude ring is `extrusion = 1` of section 3.2, which copies
clamp-to-edge pixels and is not a transparent ring, and its padding range 0..=1024 is replaced by 0..=64. A `Packed` sheet whose `padding` is above 64 or whose `extrusion` is
above 8 is `err:export.atlas_option_invalid` (option `padding` or `extrusion`), as for every atlas; section 1.1 maps the ASE sheet
options onto these fields.

The worked check of section 2.9 (placements `(0,0)`, `(4,0)`, `(4,2)`) is the single placement fixture that both this file and the
ASE sheet dialogs must reproduce (AC-EXP-020.2).

Entry names are unique within one atlas or sheet. Two entries with the same `name` are `err:export.name_collision`.

### type:Placement

- **Owner:** EXP

```rust
pub struct Placement {
    pub entry: u32,             // index into the entry list (input order, then frame order)
    pub x: u32,                 // top-left of the padded slot in the texture, pixels
    pub y: u32,
    pub w: u32,                 // slot size = content + 2 * extrusion, pixels
    pub h: u32,
    pub content_x: u32,         // top-left of the content rectangle (x + extrusion)
    pub content_y: u32,
    pub content_w: u32,         // trimmed content size, pixels; >= 1
    pub content_h: u32,
}
```

### type:AtlasEntry

- **Owner:** EXP

```rust
pub struct AtlasEntry {
    pub name: SmolStr,          // "<title> <frame>" for sprites (section 5.1); "<binding> <frame>" for bindings
    pub frame: u32,
    pub trimmed: bool,
    pub trim_offset: (u32, u32),   // offset of the content inside the untrimmed source frame, pixels
    pub source_size: (u32, u32),   // untrimmed source frame size, pixels
    pub duration_ms: u32,          // ASE frame duration; 0 for binding inputs
    pub rect: Placement,
}
```

### type:AtlasOutput

- **Owner:** EXP

```rust
pub struct AtlasOutput {
    pub width: u32,
    pub height: u32,
    pub texture: PngImage,     // RGBA8 PNG (raster-maps.md section 2); gutters are (0, 0, 0, 0)
    pub entries: Vec<AtlasEntry>,
    pub placements: Vec<Placement>,   // same order as entries
}
```

### 1.1 Request of a packed sprite sheet

A sprite sheet with `SheetArrangement::Packed` (ASE `editor/pixel-editor/sheets/index.md`, options of its section 2.1) reaches EXP as an
`AtlasLayout` with the following fields. ASE checks its own option ranges first; EXP checks the ranges of this table again.

| Sheet option (ASE) | `AtlasLayout` field | Rule |
|---|---|---|
| (arrangement `Packed`) | `kind = AtlasKind::Sheet { arrangement: SheetArrangement::Packed }` | The only packed placement (ADR-0760). |
| `shape_padding` | `padding` | Gutter between cells; `0..=64`, else `err:export.atlas_option_invalid` (option `padding`). |
| `extrude` | `extrusion` | `1` when true, `0` when false. |
| `trim` | `trim` | `true` when the trim option is not None (section 3.1). |
| data format option | `format` | `JsonHash` or `JsonArray` (section 5). |
| `max_width` | `max_side` | `max_side = max_width - 2 * border_padding`, the packer bound on both sides; `1..=8192`. |
| `max_height` | none | Not passed. The packer bounds height by `max_side` as for every atlas, so the sheet's height limit is `max_side`. |
| `border_padding` | none | Not an `AtlasLayout` field. The sheet builder adds it after packing: every cell rectangle is offset by `border_padding` and the sheet is the packed texture plus `border_padding` on each side. |
| `pot` | `pot` | `false`. |
| `merge_duplicates` | `inputs` | After trim, one input per unique cell; a duplicate is not packed and references its first cell (`duplicate_of`). |

Inputs are `AtlasInput::Sprite { sprite, frames, layers }` values in frame order (section 1, `AtlasInput`). A cell wider than
`max_side` is `err:sheet.cell_exceeds_width` as ASE reports it. The `border_padding` above 64 range check of ASE is the
`Packed` range of ASE only; `border_padding` has no EXP range because EXP does not pack it.

## 2. MaxRects packing

Reference: Jukka Jylänki, "A Thousand Ways to Pack the Bin: A Practical Approach to Two-Dimensional
Rectangle Bin Packing", 2010, MaxRects family (the paper's maximal-free-rectangles method). The heuristic
and tie rules below are fixed by this specification; the paper's other heuristics are not used.

### 2.1 Inputs

`rects: Vec<(u32, u32)>` — slot sizes `(w_i, h_i)` with `w_i, h_i >= 1`, including extrusion and padding
(the slot is the content plus `2 * extrusion` plus `padding` gutter on the right and bottom).
`bin_w, bin_h` — texture size.

### 2.2 Order

Sort slots by the key `(h desc, w desc, name asc)`, where `name` is the `AtlasEntry.name` of the slot compared as UTF-8 bytes.
Entry names are unique (section 1), so the order is total. The input index is never a sort key: the placement of a
slot depends only on its size and its name (ADR-0761).

### 2.3 Free-rectangle list

The free list is an ordered `Vec<Rect>` initialised to `[(0, 0, bin_w, bin_h)]`.

### 2.4 Placement rule (BSSF)

For each rect `r = (w, h)` in sorted order, scan the free list in list order and keep the candidate `F` with
`w <= F.w` and `h <= F.h` that minimises the key

```
short_leftover = min(F.w - w, F.h - h)
long_leftover  = max(F.w - w, F.h - h)
key = (short_leftover, long_leftover, F.y, F.x, list_index)   // lexicographic, all integers
```

The lowest key wins. If no free rectangle fits `r`, `r` does not fit this bin: the packing attempt fails.

The rect is placed at `(F.x, F.y)`, occupying `[F.x, F.x + w) x [F.y, F.y + h)`.

### 2.5 Split rule

Let `P` be the placed rectangle. For every free rectangle `G` in the list, in list order, that intersects `P`
with positive area, remove `G` and add up to four rectangles, in this order, each only if its area is positive:

1. `left`: `(G.x, G.y, P.x - G.x, G.h)` when `P.x > G.x`;
2. `right`: `(P.x + P.w, G.y, G.x + G.w - (P.x + P.w), G.h)` when `P.x + P.w < G.x + G.w`;
3. `top`: `(G.x, G.y, G.w, P.y - G.y)` when `P.y > G.y`;
4. `bottom`: `(G.x, P.y + P.h, G.w, G.y + G.h - (P.y + P.h))` when `P.y + P.h < G.y + G.h`.

Free rectangles that do not intersect `P` are kept unchanged. New rectangles are appended to the end of the
list in the order they were produced.

### 2.6 Prune rule

After the split, remove every free rectangle `A` that is contained in another free rectangle `B` (`B != A`
in list position). When two free rectangles are equal, the one with the lower list position is kept. The
pruned list keeps the relative order of the survivors.

### 2.7 Complexity and bounds

Each placement scans `O(n_free)` rectangles and each split adds at most four. The implementation enforces `n <= 4096`
inputs and `n_free <= 65536` (`err:export.resource_limit`, `limit = "free_rects"`). Every free-rectangle comparison of
section 2.4 counts one unit of work. The work counter is summed over all attempts of one atlas and is limited to
`PACK_WORK_BUDGET = 1,000,000,000` units (section 9). The counter is a pure function of the input, so an input either always
completes or always exhausts the budget at the same point. Exhaustion returns `err:export.resource_limit` with
`limit = "pack_work"` and `max = 1000000000`.

### 2.8 Size search

The texture size is the first pair `(W, H)` in the candidate order that packs every rectangle, within a fixed window:

1. Let `S` be the candidate side set: the powers of two `1, 2, 4, ..., max_side` when `pot`; otherwise every
   multiple of 4 from `4` to `max_side`.
2. Let `A` be the total slot area, `M = max(slot.w)` and `N = max(slot.h)`. Candidate pairs are `(W, H)` with
   `W, H` in `S`, `W >= M`, `H >= N`, `A <= W * H <= 16,777,216`. The upper bound is the image limit of
   `compile-pipeline.md` section 7 (`image_pixels`, 4,096 x 4,096 pixels): a texture of `8192 x 2048` pixels is admissible, one of
   `8192 x 4096` is not, so every packable texture is encodable as one PNG. They are ordered by `(W * H asc, max(W, H) asc, W asc)`.
3. Candidates are generated lazily, never materialised as a list. For each `W` in `S` a cursor holds the smallest admissible
   `H`. For fixed `W` the key `(W * H, max(W, H), W)` increases with `H`, so the cursors yield the global order when they
   are kept in a binary min-heap with one entry per `W`. Memory is `O(|S|)` (at most 2,048 entries for `max_side = 8192`
   and multiples of 4) and each candidate costs `O(log |S|)` to produce.
4. Attempt the first 4,096 candidates in that order (sections 2.2 to 2.6). The first candidate that packs is the result.
5. If none of the first 4,096 candidates packs, or no candidate satisfies step 2 (including the case `A > 16,777,216`), return
   `err:export.atlas_overflow` with `max_side` and `required_area = A`.
   This is the defined overflow rule: an input whose first packing candidate lies beyond the 4,096th is reported as
   overflow, even though it would pack at a larger size. The window bounds the work of every compile (ADR-0761).

If an input slot is larger than `max_side` in either dimension, the result is
`err:export.atlas_input_too_large` before any attempt.

### 2.9 Worked check

Three slots `(4,4)`, `(4,2)`, `(2,2)` named `a`, `b`, `c` in a bin of `(8,4)`. Sorted order by `(h desc, w desc, name asc)` is
`(4,4)`, `(4,2)`, `(2,2)`. No two sizes tie, so the name key does not affect this case.

1. `(4,4)`: the only free rectangle is `(0,0,8,4)`. Placed at `(0,0)`. Split with `P = (0,0,4,4)`: `left` and `top`
   and `bottom` are empty, `right = (4,0,4,4)`. Free list: `[(4,0,4,4)]`.
2. `(4,2)`: fits `(4,0,4,4)`, short leftover 0, long leftover 2. Placed at `(4,0)`. Split with `P = (4,0,4,2)`:
   only `bottom = (4,2,4,2)` is non-empty. Free list: `[(4,2,4,2)]`.
3. `(2,2)`: fits `(4,2,4,2)`. Placed at `(4,2)`.

Final placements: `(0,0)`, `(4,0)`, `(4,2)`. Acceptance AC-EXP-020.2 uses this case as a fixture.

## 3. Trimming, padding and extrusion

### 3.1 Trim

When `trim` is true, the content rectangle of an input frame is the bounding box of its pixels with alpha greater
than 0, computed with integer comparisons. A frame with no such pixel has content of size `1 x 1` at `(0, 0)` with
transparent pixels (so every input keeps an entry). `trim_offset` is the content's top-left in the untrimmed frame.
When `trim` is false, the content is the whole frame, `trim_offset = (0, 0)`, `trimmed = false`.

### 3.2 Extrusion

Extrusion `e` makes the slot `content + 2e` in each dimension. The slot border of width `e` contains copies of the
nearest content pixel: each slot pixel `(X, Y)` with content origin `(cx, cy)` takes the content pixel at
`(clamp(X - cx, 0, cw - 1), clamp(Y - cy, 0, ch - 1))`. Corners therefore copy the corner pixel. This is clamp-to-edge
filtering baked into the texture, so nearest sampling at any edge never reads a neighbour.

### 3.3 Padding

Padding `p` is a transparent gutter of `p` pixels to the right and bottom of each slot. Gutters are
`(0, 0, 0, 0)` in the texture. Packing uses the footprint `(w + p, h + p)` of each slot, so the gutter occupies
free space and no other slot can overlap it. `Placement.w` and `Placement.h` are the slot size without the gutter.

## 4. Sheet arrangements

| Arrangement | Placement rule |
|---|---|
| `Packed` | Section 2 over the slots of the frames (content plus `2 * extrusion`, footprint plus `padding`), the size search of section 2.8. This is the only packed sheet placement. Editor sheet dialogs (`editor/pixel-editor/sheets/`) reference this section and must not define a placement; the shelf placement of ASE `sheets/index.md` section 2.4 is superseded by ADR-0760 (raised as a deficiency for ASE) |
| `Horizontal` | Frame `i` at `x = sum_{j<i}(w_j + padding)`, `y = 0`; sheet height is `max(h)` (plus `2 * extrusion`) |
| `Vertical` | Frame `i` at `y = sum_{j<i}(h_j + padding)`, `x = 0`; sheet width is `max(w)` |
| `Matrix { columns }` | Frame `i` at column `i mod columns` and row `i div columns`; cell width and height are the maxima over all frames; cells are aligned to the top-left of each cell |

Non-packed arrangements use the frame's untrimmed size unless `trim` is true. Their size is not searched; `pot` and
`max_side` apply as a check (`err:export.atlas_overflow`).

## 5. Metadata

### 5.1 Sprite sheet (pixel editor-compatible)

Decision (ADR-0757): the sprite sheet data file of a `Sheet` target follows the pixel editor JSON data layout for
both `JsonHash` and `JsonArray`, so existing pixel editor-consuming tools read it. The ERF manifest is the authoritative
engine metadata and is not replaced by this file.

Key-set status: verified against the writer of the pixel editor source (`src/app/doc_exporter.cpp`, function `createDataFile`,
read on 2026-12-07). Every key, its order and the condition under which it is written are stated below from that code, so ADR-0757
rests on a read format and not on a guess. The fixture set of AC-EXP-023.1 is the regression check of this layout against a
pinned pixel editor version; its digest in `conformance/manifest.json` gates the release of REQ-EXP-023, not the acceptance of
the layout.

`JsonHash` layout:

```json
{
  "frames": {
    "<title> <frame>": {
      "frame": { "x": 0, "y": 0, "w": 16, "h": 16 },
      "rotated": false,
      "trimmed": false,
      "spriteSourceSize": { "x": 0, "y": 0, "w": 16, "h": 16 },
      "sourceSize": { "w": 16, "h": 16 },
      "duration": 100
    }
  },
  "meta": {
    "app": "eidovra",
    "version": "1.0",
    "image": "<sheet file name>",
    "format": "RGBA8888",
    "size": { "w": 64, "h": 16 },
    "scale": "1",
    "frameTags": [ { "name": "walk", "from": 0, "to": 3, "direction": "forward", "repeat": "2" } ],
    "slices": [ { "name": "hit", "color": "#ff0000ff", "keys": [ { "frame": 0, "bounds": { "x": 0, "y": 0, "w": 4, "h": 4 },
      "center": { "x": 1, "y": 1, "w": 2, "h": 2 }, "pivot": { "x": 2, "y": 2 } } ] } ]
  }
}
```

Rules:

1. The frame key is `"<title> <frame>"`, where `<title>` is the sprite name and `<frame>` the 0-based frame index,
   unless the profile's filename token format changes it (ASE's `filename_pattern` tokens, `sheets/` owned by ASE).
2. `format` is `RGBA8888` for RGBA sprites and `I8` for Grayscale and Indexed sprites, as the pixel editor writer does (it writes
   `RGBA8888` for an RGB texture and `I8` otherwise). The sheet of an Indexed sprite stores indices, and the palette is
   exported beside it (raster-maps.md section 9).
3. `frame` is the placed rectangle of the content; `spriteSourceSize` is the content's position in the untrimmed frame;
   `sourceSize` is the untrimmed size. `rotated` is always `false` (no rotation in v1).
4. `frameTags` lists the ASE tags whose frames the sheet contains. Each entry has exactly the keys `name`, `from`, `to`,
   `direction` and, only when the tag's `repeat` is above 0, `repeat`, written as a quoted decimal string (`"repeat": "2"`),
   as pixel editor writes it. `direction` is one of `forward`, `reverse`, `pingpong`, `pingpong_reverse` (the four ASE directions,
   ADR-0496 and ADR-0463). A tag with repeat 0 has no `repeat` key. No other tag key is written.
5. `JsonArray` puts the same objects in `frames` as an array, each with an added `"filename"` string.
6. Key order inside every object is the order shown above; numbers are integers; the file is UTF-8 with `\n` line
   endings and no trailing spaces, so the bytes are deterministic.

7. Slice keys. Each entry of `slices[k].keys` has `frame` and `bounds` (`x`, `y`, `w`, `h`) always, then `center` (`x`, `y`,
   `w`, `h`) only when the key has a non-empty nine-patch centre, then `pivot` (`x`, `y`) only when the key has a pivot, in
   that order (the order of the pixel editor writer). A key without centre or pivot has neither key, so the output of a sprite
   without them is unchanged. `center` and `pivot` are the ASE slice-key values in slice-local sprite pixels, copied unchanged,
   so the import of a generated sheet returns them (`editor/pixel-editor/sheets/index.md` section 4.2, REQ-ASE-663.1, REQ-ASE-670).

The key set above is taken from the writer of the pixel editor source (`createDataFile` of `src/app/doc_exporter.cpp`): per-frame
keys `filename` (hash key or array attribute), `frame`, `rotated`, `trimmed`, `spriteSourceSize`, `sourceSize`, `duration`;
meta keys `app`, `version`, `image` (when a texture file name exists), `format`, `size`, `scale`, then `frameTags`, `layers`
and `slices` when requested. Eidovra writes `frameTags` and `slices` and no `layers` list in v1.

### 5.2 Atlas metadata

`Atlas` targets write `{t}.json` with `schema = "eidovra.export.atlas/1"`, `width`, `height`, `format`
(`"RGBA8888"`), and `entries`: each entry `{ name, frame, trimmed, trim_offset: [x, y], source_size: [w, h],
duration_ms, rect: { x, y, w, h }, content: { x, y, w, h } }`. Entries appear in input order. The ERF
manifest refers to these entries by index (`runtime-format.md` section 6).

## 6. Requirements

### REQ-EXP-020 — MaxRects placement is exact

- **Statement:** Packing follows section 2 exactly: the same inputs give the same placements in every run and on every
  platform, and the placement equals the reference trace for the fixtures.
- **Priority:** must

#### AC-EXP-020.1 — Determinism under input permutation

- **Criterion:** For 1,000 random sets of 1 to 256 slots with unique names, every random permutation of the input list yields
  the same placement for each slot (keyed by its entry name) in 100% of permutations, and two runs are bit-identical.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, export.atlas_slot_set_and_permutation,
        holds(export.placements_by_name(export.permute_slots(slots(C), permutation(C))) == export.placements_by_name(slots(C)))
        & holds(export.placements_by_name(slots(C)) == export.placements_by_name_second_run(slots(C)))
        & holds(export.pack_bytes(slots(C)) == export.pack_bytes_second_run(slots(C)))).
evidence := sampled(gen.AtlasSlotSetAndPermutation(1, 256), 1000).
```

#### AC-EXP-020.2 — Fixture trace

- **Criterion:** For the 200 fixture bins of the atlas corpus (`verification` fixtures, listed by digest in the conformance
  manifest), every placement equals the recorded trace of section 2 in 100% of entries; the worked check of section 2.9
  yields `(0,0)`, `(4,0)`, `(4,2)`.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture_bins(200, corpus("atlas"), source("verification fixtures listed by digest in the conformance manifest"))].
reference := recorded_trace("section 2").
expect := [every_placement_equals_recorded_trace == true, worked_check_section_2_9 == [pair(0, 0), pair(4, 0), pair(4, 2)]].
```

#### AC-EXP-020.3 — No overlap and containment

- **Criterion:** For 1,000 random packings, no two placed slots overlap and every slot lies inside the texture, in 100% of cases
  (INV-EXP-006).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, export.random_packing,
        all(I, u32, all(J, u32,
            holds(I < export.slot_count(P) and J < export.slot_count(P) and I \== J)
            => holds(export.rect_overlap_area(export.slot_rect(P, I), export.slot_rect(P, J)) == 0)))
        & all(I, u32, holds(I < export.slot_count(P))
            => holds(export.rect_inside(export.slot_rect(P, I), export.texture_rect(P))))).
evidence := sampled(gen.RandomPacking, 1000).
```

### REQ-EXP-021 — Padding and extrusion are exact

- **Statement:** Gutters are transparent, extrusion copies clamp-to-edge pixels, and slot sizes follow section 3.
- **Priority:** must

#### AC-EXP-021.1 — Extrusion equality

- **Criterion:** For 300 generated frames with extrusion 0..=8, every slot border pixel equals the clamp-to-edge rule of
  section 3.2 in 100% of pixels; gutter pixels are `(0,0,0,0)` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, export.frame,
        holds(array.all(export.border_pixels(F), B => export.border_pixel_value(F, B) == export.clamp_to_edge_value(F, B)))
        & holds(array.all(export.gutter_pixels(F), G => export.gutter_value(F, G) == rgba(0, 0, 0, 0)))).
evidence := sampled(gen.Frame(0, 8), 300).
```

### REQ-EXP-022 — Size search and power-of-two sizes

- **Statement:** The texture size is the first candidate of section 2.8, and `pot` textures have power-of-two sides.
- **Priority:** must

#### AC-EXP-022.1 — Minimal size

- **Criterion:** For 500 random input sets, the chosen `(W, H)` is the first candidate of section 2.8 step 4 that packs, in 100%
  of cases, and `W` and `H` are powers of two whenever `pot` is set, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, export.atlas_input_set,
        holds(export.chosen_size(I) == export.first_packing_candidate(I))
        & (holds(export.pot_set(I)) => holds(export.is_power_of_two(export.chosen_w(I)) and export.is_power_of_two(export.chosen_h(I))))).
evidence := sampled(gen.AtlasInputSet, 500).
```

#### AC-EXP-022.2 — Overflow error

- **Criterion:** For 50 input sets whose area exceeds `max_side^2`, packing returns `err:export.atlas_overflow` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, export.atlas_input_set,
        holds(export.slot_area_sum(I) > export.atlas_max_side() * export.atlas_max_side())
        => holds(export.packing_result(I) == Err("export.atlas_overflow"))).
evidence := sampled(gen.AtlasInputSetOverMaxArea, 50).
```

#### AC-EXP-022.3 — Candidate window

- **Criterion:** For 200 input sets whose first packing candidate has index 1 to 4,096 in the section 2.8 order, the result is that
  candidate in 100% of cases. For 200 input sets whose first packing candidate has index greater than 4,096 (constructed so that
  no candidate within the window packs), the result is `err:export.atlas_overflow` with `required_area` equal to the slot area
  in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, export.atlas_input_set,
        holds(export.first_candidate_index(I) >= 1 and export.first_candidate_index(I) =< 4096)
        => holds(export.packing_result(I) == export.candidate_at_index(I, export.first_candidate_index(I))))
    & all(I, export.atlas_input_set,
        holds(export.first_candidate_index(I) > 4096)
        => holds(export.packing_result(I) == Err("export.atlas_overflow") and export.required_area(I) == export.slot_area(I))).
evidence := [sampled(gen.AtlasInputSetFirstCandidateInWindow, 200), sampled(gen.AtlasInputSetFirstCandidateBeyondWindow, 200)].
```

#### AC-EXP-022.4 — Work budget

- **Criterion:** For 100 inputs of 4,096 slots with `max_side` 8,192 and a mix of packable and unpackable sizes, the compile
  either returns a result, `err:export.atlas_overflow`, `err:export.atlas_input_too_large` or `err:export.resource_limit` with `limit = "pack_work"`, never `limit = "image_pixels"` for the packed texture, and the counted work at return is at most
  `PACK_WORK_BUDGET` in 100% of cases. Two runs report the same work count in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, export.atlas_input_set,
        holds(export.packing_succeeds(I)
              or export.packing_result(I) == Err("export.atlas_overflow")
              or export.packing_result(I) == Err("export.atlas_input_too_large")
              or (export.packing_result(I) == Err("export.resource_limit") and export.resource_limit_name(I) == "pack_work"))
        & (holds(export.packing_result(I) == Err("export.resource_limit")) => holds(export.resource_limit_name(I) \== "image_pixels"))
        & holds(export.pack_work(I, 1) =< limit.exp_pack_work_budget)
        & holds(export.pack_work(I, 1) == export.pack_work(I, 2))).
evidence := sampled(gen.AtlasWorkInput(4096, 8192), 100).
```

### REQ-EXP-023 — Sprite sheet metadata follows the pixel editor key set

- **Statement:** `JsonHash` and `JsonArray` sheet files contain exactly the keys and orders of section 5.1.
- **Priority:** must

#### AC-EXP-023.1 — pixel editor fixture conformance

- **Criterion:** For 20 sprites exported by pixel editor (version pinned in the fixture manifest) and the same sprites exported by
  Eidovra with arrangements Horizontal, Vertical, Matrix and Packed, the key sets and key order of `frames` entries and
  `meta` match in 100% of files, and every frame rectangle matches the placed content rectangle.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [sprites(20, exported_by("pixel editor pinned in the fixture manifest")), arrangements([Horizontal(), Vertical(), Matrix(), Packed()])].
reference := pixel-editor("pinned version").
expect := [frames_and_meta_key_sets_equal_in_order == true, every_frame_rectangle_equals_placed_content_rectangle == true].
```

#### AC-EXP-023.2 — Slice centre and pivot round trip

- **Criterion:** For 200 generated sprites with slices whose keys have a centre, a pivot, both or neither, the sheet data
  written by Eidovra holds `center` exactly when the key has a non-empty centre and `pivot` exactly when it has a pivot, in the
  key order of section 5.1 rule 7, and importing that sheet through ASE returns the same `bounds`, `center` and `pivot` of every
  key in 100% of keys. A tag with `repeat` above 0 is written with a quoted decimal string in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_sprites(200, slices(centre_pivot_both_or_neither)), tags_with_repeat_above_0].
forward := [eidovra_sheet_write].
backward := [pixel-editor_import_through_ase].
expect := [center_written_exactly_when_non_empty_centre == true, pivot_written_exactly_when_pivot == true, key_order_section_5_1_rule_7 == true, imported_bounds_centre_pivot_equal == true, repeat_written_as_quoted_decimal_string == true].
```

### REQ-EXP-024 — Atlas metadata references every entry

- **Statement:** Each atlas entry records its content rectangle and trim offset, and each rectangle equals the placement.
- **Priority:** must

#### AC-EXP-024.1 — Rectangle equality

- **Criterion:** For 300 atlases, every `rect` and `content` in `{t}.json` equals the `Placement` of the same entry in 100%
  of entries.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_atlases(300)].
forward := [write_t_json].
backward := [read_rect_and_content].
expect := [every_rect_and_content_equals_placement == true].
```

## 7. Invariants

### INV-EXP-006 — Slots are disjoint and inside the texture

- **Statement:** In every `AtlasOutput`, the slot rectangles `[x, x + w) x [y, y + h)` are pairwise disjoint, lie inside
  `[0, width) x [0, height)`, and each content rectangle lies inside its slot.
- **Verification:** property

```formal
statement := all(O, export.atlas_output,
        all(I, u32, all(J, u32,
            holds(I < export.slot_count(O) and J < export.slot_count(O) and I \== J)
            => holds(export.rect_overlap_area(export.slot_rect(O, I), export.slot_rect(O, J)) == 0)))
        & all(I, u32, holds(I < export.slot_count(O))
            => holds(export.rect_inside(export.slot_rect(O, I), export.texture_rect(O))
                     and export.rect_inside(export.content_rect(O, I), export.slot_rect(O, I))))).
evidence := universal.
```

## 8. Testing requirements

### TEST-EXP-020 — Packing suite

- **Verifies:** AC-EXP-020.1, AC-EXP-020.2, AC-EXP-020.3, AC-EXP-022.1, AC-EXP-022.2, AC-EXP-022.3, AC-EXP-022.4, INV-EXP-006
- **Method:** property tests with permutations, the conformance fixture corpus, and the overflow cases.

### TEST-EXP-021 — Padding and extrusion suite

- **Verifies:** AC-EXP-021.1, AC-EXP-024.1
- **Method:** exhaustive pixel comparison of generated atlases against the clamp-to-edge reference.

### TEST-EXP-022 — pixel editor sheet conformance

- **Verifies:** AC-EXP-023.1, AC-EXP-023.2
- **Method:** compare against the captured pixel editor fixture outputs; the fixture generator runs in the coordinator's stack
  verification, not in the implementation agent's checks.

### TEST-EXP-023 — Arrangements

- **Verifies:** AC-EXP-024.1
- **Method:** exhaustive arrangement cases over 1 to 64 frames with trimmed and untrimmed inputs.

## 9. Resource limits

| Limit | Value |
|---|---|
| Inputs per atlas | 4,096 entries |
| `max_side` | 8,192 (default 4,096) |
| Padding | 0..=64 |
| Extrusion | 0..=8 |
| Packing attempts (candidate window) | 4,096 |
| Free rectangles | 65,536 |
| Packing work per atlas (`PACK_WORK_BUDGET`) | 1,000,000,000 free-rectangle comparisons |
| Pixels of one packed texture (`W * H`) | 16,777,216; a larger packing is `err:export.atlas_overflow` (section 2.8 step 2), never an encode-time `image_pixels` error |
| Candidate heap entries | at most 2,048 (one per side of `S` with `max_side` 8,192 and multiples of 4) |
| Columns of a matrix sheet | 1..=4,096 |

## 10. Platform and security notes

- Placement is integer-only, so atlases are identical on all platforms.
- Texture sides above 4,096 may exceed some engines' limits; the engine declares its maximum (`engine-interop.md`
  section 12). The compiler does not reduce quality to meet a device limit.
- Input frames are supplied by value; the packer never reads files.

## 11. Acceptance criteria summary

All ACs of this file are exact. The conformance fixtures are referenced by digest in the conformance manifest of
`reference-consumer.md`.

## 12. References

- Jukka Jylänki, "A Thousand Ways to Pack the Bin: A Practical Approach to Two-Dimensional Rectangle Bin Packing", 2010.
- pixel editor CLI documentation, sprite sheet data options: https://www.pixel-editor.org/docs/cli/
- pixel editor sprite sheet documentation: https://www.pixel-editor.org/docs/sprite-sheet/
- camera.md §3 and raster-maps.md §5 (export scaling), compile-pipeline.md (inputs and paths).
