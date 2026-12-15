# Sprite sheets: export, data and import (PXL part D)

Owner: PXL (part D), namespace `sheet`. Identifiers: REQ-PXL-650..674, TEST-PXL-650..674 (`sheets/requirements.md`). Decisions: ADR-0495 (layout rules of the non-packed arrangements; its `Packed` rules are superseded by ADR-0760), ADR-0496 (JSON data import rules and the editor's filename and layout options). The metadata key set is ADR-0757 (EXP). Shared types: `formats/types.md` (`FrameSelection`, `LayerSelection`, `TrimMode`, `SplitMode`, `PxlFormatWarning`, `RasterRect` of RAS).

Official basis: the Sprite Sheet page (S-SHEET, https://www.pixel-editor.org/docs/sprite-sheet/) states that the export is File > Export Sprite Sheet, with all visible layers or one chosen layer, and frames selected by tags. Its import section mentions padding and sheet type. The CLI page (S-CLI, https://www.pixel-editor.org/docs/cli/) lists the options, the output formats `json-hash` (default) and `json-array`, the sheet types `horizontal`, `vertical`, `rows`, `columns` and `packed`, and the padding, trim, split and filename options. The dialog's detailed defaults are not on the page; every default in this file is an Eidovra decision and is listed in §2.4.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.sheet_padding_max` | `1024` | pixels | `REQ-PXL-659` |
| `limit.sheet_padding_packed_max` | `64` | pixels | `REQ-PXL-653` |
| `limit.sheet_side_max` | `16384` | pixels | `REQ-PXL-654` |
| `limit.sheet_area_max` | `268435456` | pixels | `REQ-PXL-674` |
| `limit.sheet_cells_max` | `65536` | cells | `REQ-PXL-674` |
| `limit.sheet_split_max` | `1024` | sheets | `REQ-PXL-662` |
| `limit.import_json_bytes_max` | `16777216` | bytes | `REQ-PXL-664` |
| `limit.import_json_depth_max` | `64` | levels | `REQ-PXL-664` |

## 1. Scope

- Export: a PNG sheet plus a JSON data file, from a sprite, through `cmd:sheet.export`.
- Planning: the layout of every cell without rendering, through `qry:sheet.plan`.
- Import: a PNG sheet and its data (or a grid description) into a new document, through `cmd:sheet.import`.
- Out of scope: the CLI syntax (`classic/part-d.md` §3), the sprite model (part C), and the file write
  (PER and PLAT effects).

## 2. Options and layout

### 2.1 Types

#### type:SheetLayout

- **Owner:** PXL

```rust
pub enum SheetLayout {
    Horizontal,                       // one row, cells left to right
    Vertical,                         // one column, cells top to bottom
    Rows { columns: Option<u32> },    // fill rows; columns default ceil(sqrt(N))
    Columns { rows: Option<u32> },    // fill columns; rows default ceil(sqrt(N))
    Packed,                           // EXP packing (export/atlas-sheet.md), §2.4
}
pub enum JsonFormat { Hash, Array }
```

#### type:SpriteSheetOptions

- **Owner:** PXL

```rust
pub struct SpriteSheetOptions {
    pub layout: SheetLayout,
    pub max_width: Option<u32>,        // 1..=16384
    pub max_height: Option<u32>,       // 1..=16384
    pub border_padding: u32,           // 0..=1024; outside the whole sheet
    pub shape_padding: u32,            // 0..=1024; between cells
    pub inner_padding: u32,            // 0..=1024; inside each cell, around the frame
    pub extrude: bool,                 // one-pixel edge ring, §2.5
    pub trim: TrimMode,                // formats/types.md §3
    pub trim_by_grid: bool,            // §2.6
    pub merge_duplicates: bool,
    pub ignore_empty: bool,
    pub power_of_two: bool,            // round the sheet width and height up to powers of two, §2.9 (ADR-1232). Default false.
    pub split: SplitMode,              // formats/types.md §3; §2.8
    pub frames: FrameSelection,        // formats/types.md §3
    pub layers: LayerSelection,        // formats/types.md §3; default Visible
    pub crop: Option<RasterRect>,      // applied before trimming; must lie within the canvas (§5)
    pub data: Option<JsonFormat>,      // None writes no JSON
    pub filename_pattern: SmolStr,     // frame entry names of the JSON (§4.4, §6); default "{title}" (formats/types.md §2)
}
```

#### type:SheetCell

- **Owner:** PXL

```rust
pub struct SheetCell {
    pub frame: u32,                    // index into the selected frames (cell index)
    pub source: RasterRect,            // rectangle of the frame in canvas coordinates, after crop
    pub trimmed_source: RasterRect,    // rectangle kept after trimming (== source when not trimmed)
    pub cell: RasterRect,              // rectangle of the cell in the sheet, including padding and extrude
    pub duplicate_of: Option<u32>,     // cell index of the first cell with identical pixels (merge)
}
```

#### type:SheetPlan

- **Owner:** PXL

```rust
pub struct SheetPlan {
    pub width: u32,
    pub height: u32,
    pub unique_count: u32,             // N: cells with duplicate_of == None
    pub cells: Vec<SheetCell>,         // one per selected frame that is not ignored, in cell order (duplicates included)
}
```

`SheetPlan.cells` lists every selected, non-ignored frame, including duplicates; a duplicate has
`duplicate_of` set and occupies no sheet area. `unique_count` is N, the number of cells that take
area in the layout. The JSON `frames` array lists every cell (§4.2), so duplicates appear there too.

#### type:SheetOutput

- **Owner:** PXL

```rust
pub struct SheetOutput {
    pub split: Option<SmolStr>,        // sanitised unit name when split (§2.8); None for a whole-sprite sheet
    pub png_name: SmolStr,             // file name of the PNG: base_name stem plus ".png" (§6.2)
    pub png: ContentHash,              // the PNG bytes as a blob
    pub data_name: Option<SmolStr>,    // file name of the JSON, when data is requested
    pub data: Option<ContentHash>,     // the JSON bytes as a blob
    pub report: ExportReport,          // formats/types.md §4
}
```

### 2.2 Cell size

For selected frame `i` with trimmed size `(tw, th)`:

```text
cell_w(i) = tw + 2 * inner_padding + 2 * e
cell_h(i) = th + 2 * inner_padding + 2 * e        // e = extrude ? 1 : 0
content origin in cell = (inner_padding + e, inner_padding + e)
```

An empty frame (no visible pixel) with `ignore_empty` false is kept as a 1 by 1 transparent cell
(decision). With `ignore_empty` true it is removed before layout.

### 2.3 Layouts

Let `N` be the number of unique cells (`unique_count`), `b = border_padding`, `s = shape_padding`,
`CW` and `CH` the maxima of `cell_w` and `cell_h` over the unique cells.

| Layout | Cell positions | Sheet size |
|---|---|---|
| Horizontal | `x_i = b + Σ_{j<i}(cell_w_j + s)`, `y_i = b` | `W = 2b + Σ cell_w + (N−1)s`, `H = 2b + CH` |
| Vertical | `x_i = b`, `y_i = b + Σ_{j<i}(cell_h_j + s)` | `W = 2b + CW`, `H = 2b + Σ cell_h + (N−1)s` |
| Rows, columns `c` | cell `k` at column `k mod c`, row `⌊k / c⌋`; `x = b + col(CW + s)`, `y = b + row(CH + s)` | `W = 2b + c·CW + (c−1)s`, `H = 2b + r·CH + (r−1)s`, `r = ⌈N / c⌉` |
| Columns, rows `r` | cell `k` at row `k mod r`, column `⌊k / r⌋` | symmetric to Rows |
| Packed | §2.4 (EXP's placement) | bounding box plus border |

Rows and Columns use one uniform cell size (`CW`, `CH`); Horizontal and Vertical use per-cell sizes.
Cell `k` of a layout is the `k`-th unique cell in cell order.

Counts: the default `c` and `r` are `⌈√N⌉`. An explicit `columns` or `rows` must be `1..=N`, else
`err:sheet.grid_out_of_range`.

Constraints and precedence:

- Rows: when `columns` is `None` and `max_width` is set, `c = ⌊(max_width − 2b + s) / (CW + s)⌋`, which
  must be at least 1, else `err:sheet.constraint_too_small`. When `columns` is set, it wins: `max_width`
  is then checked against the resulting width, and a sheet wider than `max_width` is
  `err:sheet.too_large`.
- Columns: the same rule with `rows` and `max_height`.
- Horizontal and Vertical ignore `max_width` and `max_height`, with warning `SheetConstraintIgnored`.
- Packed uses `max_width` as the atlas width bound; `max_height` is ignored with `SheetConstraintIgnored`.

### 2.4 Packed layout (EXP) and defaults

`Packed` is `AtlasKind::Packed` of `export/atlas-sheet.md`. The placement algorithm (MaxRects with BSSF,
`export/atlas-sheet.md` §2, ADR-0760 and ADR-0761), its ordering, its determinism, its size search and its
integer arithmetic are EXP's, because EXP is the sole packer of every packed sheet (ruling R6.1, ADR-0760). This
part defines no placement and no tie order for `Packed`; the shelf construction of ADR-0495 is superseded for
`Packed` and is not used here. This section keeps only the mapping from the options of §2.1 to the atlas request:

- `SheetLayout::Packed` builds an `AtlasLayout` with `kind = Packed`.
- `border_padding` is the atlas padding of the whole sheet; `shape_padding` is the padding between cells;
  `extrude` gives an extrude of 1 when true and 0 when false.
- `max_width` is the atlas width bound. `max_height` is ignored with `SheetConstraintIgnored`.
- The ranges that EXP states for `Packed` apply: padding `0..=64` and extrude `0..=8`. A `border_padding` or
  `shape_padding` above 64 with `Packed` is `err:sheet.padding_out_of_range`.
- A cell wider than `max_width` minus twice the border padding is `err:sheet.cell_exceeds_width`, as EXP's
  packer reports it.

Defaults for options the user does not set: all padding 0, extrude false, trim None, merge false,
ignore empty false, split None, frames All, layers Visible, data None.

### 2.5 Extrude

When `extrude` is true, each cell gains a one-pixel ring around the trimmed content and the inner
padding. A ring pixel takes the value of the nearest content edge pixel, and a corner ring pixel copies
the nearest content corner (ADR-0495). The ring is part of `cell_w` and `cell_h` and is not transparent.

### 2.6 Trim and trim by grid

- `PerFrame`: each frame's rectangle is the bounding box of its visible pixels: alpha above 0 for RGBA
  and Grayscale, index not equal to the sprite's transparent index `t` for Indexed (REQ-PXL-655). A
  frame with no visible pixel has the rectangle `(0, 0, 1, 1)`.
- `WholeSprite`: every frame uses the union of the per-frame boxes. A frame whose content is smaller
  than the union is padded with transparent pixels inside its cell.
- `trim_by_grid`: the box is extended outward to the grid cell boundaries of `Sprite.grid` (part C), then
  clamped to the frame's canvas rectangle (`source`). Clamping means the extended box never leaves the
  frame. Without a grid it is `err:sheet.grid_missing`.
- The JSON `trimmed` flag is true when the trimmed rectangle is not the full frame.

### 2.7 Merge and ignore-empty

- `ignore_empty`: frames with no visible pixel (§2.6) are removed before layout.
- `merge_duplicates`: after trim, two cells are duplicates when their sizes and pixel bytes are equal.
  The equality is checked by BLAKE3 over the bytes and then by byte comparison; the hash is never the
  sole evidence. The first occurrence (lowest cell index) keeps the area; later duplicates set
  `duplicate_of`.

### 2.8 Split

`Layers`, `Tags` and `Slices` produce one sheet per unit:

| Split | Unit | Frames of the sheet | Crop |
|---|---|---|---|
| `Layers` | each layer of the layer selection | the selected frames, with that layer only | none |
| `Tags` | each tag | the frames of the tag, in range order | none |
| `Slices` | each slice | the frames where the slice has a key with `Rect` bounds, in frame order | the union of those keys' bounds |
| `Grid` | each cell of the sprite's grid (`structure/grid-guides.md`) | the selected frames | the cell rectangle; `err:sprite.export_grid_missing` without a grid |

Each split sheet is a separate `SheetPlan` and a separate PNG. The split name replaces `{layer}`,
`{tag}`, `{slice}` or `{cell}` in `base_name`, or is appended as §6.2 states. A split name is sanitised by §6.1. Two units whose sanitised names
are equal are `err:sheet.filename_conflict`. More than 1,024 split sheets in one export is
`err:sheet.too_many_splits`.

For `Slices`, a key with `SliceBounds::Hidden` contributes no frame. A slice with no visible key is
`err:sheet.no_frames`.

### 2.9 Power-of-two sheet size

With `power_of_two` true, the width `W` and the height `H` of the sheet that §2.3 (and, for Rows and Columns, the constraints of §2.3) produce, border padding included, are each replaced by the least power of two that is at least as large (`np2(n)` is `2^ceil(log2(n))`, with `np2(1) = 1`). The cells keep the positions of §2.3 and the added area is transparent (the transparent index for an Indexed sheet). The rounded size is the size of `SheetPlan`, of the PNG, and of `meta.size` in the JSON data. pixel editor does the same on the size of the laid-out sheet (its exporter's `DocExporter` rounds the candidate size up with `nextPowerOf2`; verified in its source on 2026-12-12; the dialog check box and the CLI parameter `--power-of-two-size` are named in release notes 1.3.18-beta2 and 1.3.18).

- A fixed `max_width` or `max_height` constrains the layout before the rounding (as in pixel editor); the rounded size may exceed it. 16,384 is a power of two, so rounding never turns a layout within the 16,384 limit into one beyond it, and a laid-out side above 16,384 is `err:sheet.too_large` as before.
- `Packed`: the option sets `pot` of the atlas request (`export/atlas-sheet.md`), and EXP's size search returns power-of-two sides itself. The method differs from the rounding of the other layouts (the search can choose a smaller or equal power-of-two pair than the rounded bounding box) and is an Eidovra decision recorded in ADR-1232.
- Split sheets (§2.8) are each rounded on their own.
- With `power_of_two` false, nothing changes.

## 3. Export

### type:SheetCommand — Payload enum of the `sheet` namespace

- **Owner:** PXL

One variant per `cmd:sheet.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SheetCommand {
    Export(SheetExportRequest),
    Import(SheetImportRequest),
}
```

### cmd:sheet.export — Export a sprite sheet as PNG and JSON

- **Satisfies:** REQ-PXL-667, REQ-PXL-668, REQ-PXL-669, REQ-PXL-670, REQ-PXL-671, REQ-PXL-672
- **Gating:** REQ-PXL-667, REQ-PXL-668, REQ-PXL-669, REQ-PXL-670, REQ-PXL-671, REQ-PXL-672
- **Effects:** eff:WriteFiles
- **Limits:** limit.sheet_padding_max, limit.sheet_padding_packed_max, limit.sheet_side_max, limit.sheet_area_max, limit.sheet_cells_max, limit.sheet_split_max
- **Payload:** `SheetExportRequest` (below). `base_name` is the
  file stem pattern of the sheet's PNG and JSON (§6.2); the UI passes `{ title }` by default. `source` is `Frames` unless the request is a tileset export (§3.4).
- **Result:** `SheetExportResult { outputs: Vec<SheetOutput> }`, one per sheet (one unless split). `SheetOutput` is defined in §2.1.
- **Build:** the command builds one `ExportTarget::Atlas` (`export/atlas-sheet.md`, `export/compile-pipeline.md`) per sheet from the options and the selected layers and frames, and calls `cmd:export.compile`, which owns the render job, the request hash and the content hash. Writing the PNG and the JSON is `cmd:export.write`, which emits `Effect::WriteFiles(FileWriteRequest)` after the export capability check (ruling R6.1, ADR-0484, ruling R2.6). This part owns no job kind and no write path for sheets.
- **Result:** the `SheetOutput` values of `SheetExportResult` name the written files and the content hashes returned by `cmd:export.write`.
- **Errors:** err:sprite.not_found, err:sheet.no_frames, err:sheet.no_tilesets, err:sheet.tileset_option_unsupported, err:sheet.constraint_too_small, err:sheet.cell_exceeds_width, err:sheet.padding_out_of_range, err:sheet.too_large, err:sheet.grid_out_of_range, err:sheet.crop_outside_canvas, err:sheet.grid_missing, err:sprite.export_grid_missing, err:sheet.too_many_splits, err:sheet.filename_conflict. Every `err:sheet.*` code of section 5 that a sprite export can produce, and `err:sprite.not_found`, the code the other sprite commands use for an unknown sprite; `err:sprite.export_grid_missing` is the grid split code of section 2.8.
- **Undo:** none. The sprite is not changed. Last-used options are stored in session state (ARCH), not in the document.
- **Surfaces:** `ui:menu.file.export_sheet`, MCP tool `sheet.export`, CLI `--sheet`, `--data` and the related options (`classic/part-d.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-667` |
| 2 | `Source == Frames() and sheet.no_frames(State, Sprite, Options)` | `err:sheet.no_frames` | `REQ-PXL-661` |
| 3 | `Source == Tilesets() and \+ sheet.has_visible_tileset(State, Sprite)` | `err:sheet.no_tilesets` | `REQ-PXL-667` |
| 4 | `Source == Tilesets() and sheet.tileset_option_set(Options)` | `err:sheet.tileset_option_unsupported` | `REQ-PXL-667` |
| 5 | `sheet.constraint_too_small(Options, Sprite)` | `err:sheet.constraint_too_small` | `REQ-PXL-654` |
| 6 | `sheet.cell_wider_than_bound(Options, Sprite)` | `err:sheet.cell_exceeds_width` | `REQ-PXL-653` |
| 7 | `sheet.padding_out_of_range(Options, limit.sheet_padding_max, limit.sheet_padding_packed_max)` | `err:sheet.padding_out_of_range` | `REQ-PXL-659`, `REQ-PXL-653` |
| 8 | `sheet.too_large(Options, Sprite, limit.sheet_side_max, limit.sheet_area_max, limit.sheet_cells_max)` | `err:sheet.too_large` | `REQ-PXL-654`, `REQ-PXL-674` |
| 9 | `sheet.grid_count_out_of_range(Options, Sprite)` | `err:sheet.grid_out_of_range` | `REQ-PXL-654` |
| 10 | `sheet.crop_outside_canvas(Options, Sprite)` | `err:sheet.crop_outside_canvas` | `REQ-PXL-674` |
| 11 | `sheet.trim_grid_missing(Options, State, Sprite)` | `err:sheet.grid_missing` | `REQ-PXL-660` |
| 12 | `sheet.split_grid_missing(Options, State, Sprite)` | `err:sprite.export_grid_missing` | `REQ-PXL-662` |
| 13 | `sheet.split_count(State, Sprite, Options) > limit.sheet_split_max` | `err:sheet.too_many_splits` | `REQ-PXL-662` |
| 14 | `sheet.names_conflict(State, Sprite, Options, BaseName)` | `err:sheet.filename_conflict` | `REQ-PXL-672` |
| 15 | `true` | `ok(State, sheet.export_result(State, Sprite, Options, BaseName, Source), [WriteFiles(sheet.write_request(State, Sprite, Options, BaseName, Source))])` | `REQ-PXL-667`, `REQ-PXL-668` |

The rows follow the `Errors` line; the document is not an argument of this command, so no document row appears. `Source` is the `SheetSource` of the request, and the tileset rows apply only to a tileset export (section 3.4). `sheet.export_result` is the `SheetExportResult` of the Result line and `sheet.write_request` the `FileWriteRequest` of the write (`cmd:export.write`, eff:WriteFiles); the state is unchanged (`REQ-PXL-668`, `INV-PXL-602`). The layout predicates of rows 5 to 10 are the constraint and error rules of sections 2.3 to 2.6 and section 5; `sheet.split_count` is the number of units of section 2.8.

#### type:SheetExportRequest

- **Owner:** PXL

```rust
pub struct SheetExportRequest {
    pub sprite: Id<Sprite>,
    pub options: SpriteSheetOptions,
    pub base_name: SmolStr,
    pub source: SheetSource,           // default Frames
}
pub enum SheetSource { Frames, Tilesets }
```

### type:SheetQuery — Payload enum of the `sheet` namespace

- **Owner:** PXL

One variant per `qry:sheet.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SheetQuery {
    Plan { sprite: Id<Sprite>, options: SpriteSheetOptions, base_name: SmolStr },
}
```

### qry:sheet.plan — Plan the layout of a sprite sheet

- **Satisfies:** REQ-PXL-650, REQ-PXL-651, REQ-PXL-652, REQ-PXL-653, REQ-PXL-656, REQ-PXL-662
- **Gating:** REQ-PXL-650, REQ-PXL-651, REQ-PXL-652, REQ-PXL-653, REQ-PXL-654, REQ-PXL-656, REQ-PXL-659, REQ-PXL-661, REQ-PXL-662, REQ-PXL-667, REQ-PXL-674
- **Limits:** limit.sheet_padding_max, limit.sheet_padding_packed_max, limit.sheet_side_max, limit.sheet_area_max, limit.sheet_cells_max, limit.sheet_split_max
- **Parameters:** `{ sprite: Id<Sprite>, options: SpriteSheetOptions, base_name: SmolStr }`. `base_name` is the file stem pattern of `cmd:sheet.export`; the plan reads it only to refuse a filename conflict (OQ-6707-1).
- **Result:** `Vec<SheetPlan>`: one plan for the whole sprite, or one per split unit.
- **Errors:** err:sprite.not_found, err:sheet.no_frames, err:sheet.constraint_too_small, err:sheet.cell_exceeds_width, err:sheet.padding_out_of_range, err:sheet.too_large, err:sheet.grid_out_of_range, err:sheet.crop_outside_canvas, err:sheet.grid_missing, err:sprite.export_grid_missing, err:sheet.too_many_splits, err:sheet.filename_conflict. Every `err:sheet.*` code of section 5 that a sprite export can produce, and `err:sprite.not_found`, the code the other sprite commands use for an unknown sprite; `err:sprite.export_grid_missing` is the grid split code of section 2.8. The plan has no tileset source, so the two tileset codes of the export are not among its codes.
- Pure. It builds the same `AtlasLayout` as `cmd:sheet.export`, so the planned coordinates equal the exported ones. Used by the UI preview and by agents to read coordinates without exporting.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-650` |
| 2 | `\+ sheet.has_frames(State, Sprite, Options)` | `err:sheet.no_frames` | `REQ-PXL-661` |
| 3 | `sheet.constraint_too_small(Options, Sprite)` | `err:sheet.constraint_too_small` | `REQ-PXL-654` |
| 4 | `sheet.cell_wider_than_bound(Options, Sprite)` | `err:sheet.cell_exceeds_width` | `REQ-PXL-653` |
| 5 | `sheet.padding_out_of_range(Options, limit.sheet_padding_max, limit.sheet_padding_packed_max)` | `err:sheet.padding_out_of_range` | `REQ-PXL-659`, `REQ-PXL-653` |
| 6 | `sheet.too_large(Options, Sprite, limit.sheet_side_max, limit.sheet_area_max, limit.sheet_cells_max)` | `err:sheet.too_large` | `REQ-PXL-654`, `REQ-PXL-674` |
| 7 | `sheet.grid_count_out_of_range(Options, Sprite)` | `err:sheet.grid_out_of_range` | `REQ-PXL-654` |
| 8 | `sheet.crop_outside_canvas(Options, Sprite)` | `err:sheet.crop_outside_canvas` | `REQ-PXL-674` |
| 9 | `sheet.trim_grid_missing(Options, State, Sprite)` | `err:sheet.grid_missing` | `REQ-PXL-660` |
| 10 | `sheet.split_grid_missing(Options, State, Sprite)` | `err:sprite.export_grid_missing` | `REQ-PXL-662` |
| 11 | `sheet.split_count(State, Sprite, Options) > limit.sheet_split_max` | `err:sheet.too_many_splits` | `REQ-PXL-662` |
| 12 | `sheet.names_conflict(State, Sprite, Options, BaseName)` | `err:sheet.filename_conflict` | `REQ-PXL-672`, `OQ-6707-1` |
| 13 | `true` | `ok(sheet.plans(State, Sprite, Options))` | `REQ-PXL-650`, `REQ-PXL-651`, `REQ-PXL-652`, `REQ-PXL-653`, `REQ-PXL-656`, `REQ-PXL-662` |

The rows are those of `cmd:sheet.export` in the same order: a plan builds the same `AtlasLayout`, so the coordinates it reports equal the exported ones. `sheet.plans` is the `Vec<SheetPlan>` of the Result line, one plan per split unit.

### 3.4 Tileset export (`--export-tileset`)

`cmd:sheet.export` with `source: Tilesets` exports the tilesets that the visible tilemap layers of the sprite use, as PNG images only (REQ-PXL-667, AC-PXL-667.4).

- **Units.** One sheet per tileset, for each tileset used by at least one visible tilemap layer, in the order of first use when the layer tree is walked bottom to top and depth first (`structure/layers.md` §3). A tileset used by several layers gives one sheet. A tilemap layer inside a hidden group is not visible. No such tileset is `err:sheet.no_tilesets`.
- **Cells.** The cells are the tiles `tiles[0]..tiles[n-1]` of the tileset (`tilemaps/tilesets.md` §2) in index order, tile 0 (the empty tile) included. Each cell is `tile_width x tile_height` and holds the tile's pixels as stored, with no compositing and no trimming. `SheetCell.frame` is `base_index + tile index` (`tilemaps/tilesets.md` §2.1), so `base_index` is the number shown for tile 0; `source` and `trimmed_source` are the tile rectangle `(0, 0, tile_width, tile_height)`, and no cell has `duplicate_of`.
- **Layout and image.** `layout`, `max_width`, `max_height`, the three paddings and `extrude` apply exactly as in §2.3 to §2.5, and the image mode is the sprite's (§3.3). Each tileset is one `ExportTarget::Atlas` compiled and written as in §3.
- **Names.** The PNG of a unit is `<stem>.png` with the stem of §6.2 whose `base_name` has the tileset name appended after one space when it contains no `{tileset}` token (the rule of §6.2 for split sheets, with the tileset name as the unit name); `{tileset}` is the sanitised tileset name. Two equal names are `err:sheet.filename_conflict`.
- **Refused options.** `trim`, `trim_by_grid`, `merge_duplicates`, `ignore_empty`, `split`, `frames`, `layers`, `crop` and `data` must have their default value (`TrimMode::None`, false, false, false, `SplitMode::None`, `FrameSelection::All`, `LayerSelection::Visible`, `None`, `None`); any other value is `err:sheet.tileset_option_unsupported` and nothing is written.
- **Plan.** `qry:sheet.plan` has no tileset form; the plan of a tileset sheet is the plan that `cmd:sheet.export` builds for it, read from `SheetOutput` after export.

### 3.3 Rendering

The cells are rendered by the EXP compile of the atlas target. Each cell's pixels are the composite (RAS) of the
selected layers at the selected frame, cropped to `trimmed_source` and placed in the cell. Every operation after
the quantisation boundary is integer arithmetic (ADR-0016). Pixels outside the trimmed rectangle are never copied.

Padding pixels (border, shape, inner and extrude ring where not content) are the sprite's transparent
value: alpha 0 for RGBA, value 0 with alpha 0 for Grayscale, and the index `t` (the sprite's transparent
index, `raster/colour-modes.md` §3) for Indexed. The transparent index is a property of the sprite, so
a sprite with `t` not equal to 0 has transparent padding at index `t`, and its index-0 colour is
opaque.

The sheet image mode equals the sprite mode, so an Indexed sprite produces an Indexed PNG (the encoder of
`export/raster-maps.md` §2; the transparency contract of `png-gif.md` §3.2) and an RGBA sprite produces an RGBA PNG.

## 4. JSON data

### 4.1 Layout owner

The sprite sheet data file is owned by `export/atlas-sheet.md` §5.1 (ADR-0757): its key set, key order,
value rules, the `JsonHash` and `JsonArray` layouts and the byte rules (UTF-8, `\n`, integers) are EXP's and
are not restated here. ADR-0757 owns the key set; ADR-0496 owns only the PXL import rules of §7.2 and the
PXL mapping of §4.2. The export of this part builds the data file by that layout. Frame keys follow the
filename pattern of §6 (default `{title}`, which the missing-token rule of `formats/types.md` §2 extends to `{title} {frame}`; `export/atlas-sheet.md` §5.1 rule 1).

### 4.2 Mapping from the plan to the layout

| Layout key (`export/atlas-sheet.md` §5.1) | Source in this part |
|---|---|
| `frames.<key>.frame` (`JsonHash`), `frames[].frame` (`JsonArray`) | the cell rectangle `SheetCell.cell`: position and size in the sheet, including padding and extrude |
| `rotated` | always `false`; Eidovra never rotates cells (decision) |
| `trimmed` | true when `SheetCell.trimmed_source` differs from `SheetCell.source` |
| `spriteSourceSize` | `trimmed_source`'s position inside `source`, with its size |
| `sourceSize` | `source`'s size: the full frame size after crop, not the trimmed size |
| `duration` | the frame duration in milliseconds from the frame model (`formats/pxl-chunks.md` §4.1 rule 11): `1..=65,535`, so a zero is never written |
| `meta.app`, `meta.version`, `meta.image`, `meta.format`, `meta.size`, `meta.scale` | the values EXP §5.1 states (rule 2): `meta.format` is `RGBA8888` for an RGBA sprite and `I8` for a Grayscale or Indexed sprite; `meta.scale` is `"1"` because sheets have no scale option (`formats/types.md` §2.1) |
| `meta.frameTags[]` | one entry per tag with a selected cell, in tag order; `from` and `to` are cell indices (§4.2.1); `repeat` written only when the tag's `repeat` is above 0, as a quoted decimal string (`"repeat": "2"`), `export/atlas-sheet.md` §5.1 rule 4 |
| `meta.slices[]` | one entry per slice; `color` from `Slice.colour`; `keys[]` with `frame` (the cell index of the key's frame, or the frame index when there is no selection) and `bounds` |
| `meta.slices[].keys[].center` and `pivot` | the nine-patch centre and the pivot of the key, copied unchanged in slice-local sprite pixels. `center` (`x`, `y`, `w`, `h`) is written only when the key has a non-empty centre, then `pivot` (`x`, `y`) only when the key has a pivot, after `frame` and `bounds`, as `export/atlas-sheet.md` §5.1 rule 7 states (AC-EXP-023.2); a key with neither has neither key |

#### 4.2.1 Tag ranges

`from` and `to` are always cell indices of the output (never frame indices of the sprite). For a tag, let S be
the set of its selected cells, in cell order. A tag with S empty is omitted. Otherwise `from` is the lowest and
`to` the highest cell index of S. Then:

- For a contiguous selection (the cells of S are consecutive cells), `from..=to` is exactly S. This is the case
  that the pixel editor's tag model describes.
- For a partly selected tag whose selected cells are consecutive, the range covers the selected cells only; the
  frames of the tag outside the selection are not in the output and are not counted.
- For a non-contiguous selection (`FrameSelection::Selected`, `formats/types.md` §3), the range `from..=to` contains
  every cell of S and may also contain unselected cells. The entry is still one range, because the tag model has no
  other form; this is the only case where the range contains unselected cells, and the AC of REQ-PXL-671 names it. Slices keep the frames of the sprite, mapped to cell indices
when the key's frame is selected, and their keys are omitted otherwise.

### 4.3 Array form

`frames` is an array of objects, each with the fields of the hash entry plus `filename`, in cell order.
`filename` is the key the hash form would use.

### 4.4 Filename of entries

Each entry's `filename` is the frame filename pattern of §6 applied to the frame. The default is
`{title}` (`formats/types.md` §2); the pattern has no `{frame}` token, so the missing token is appended after one space and
the default entry name is `{title} {frame}`. The `{frame}` number uses the numbering rule of `png-gif.md` §6.4: without a width in the
token, the width is the digit count of the largest frame number in the export, at least 1, so 0 to 9 gives one
digit and 10 to 99 gives two. `{frame3}` gives width 3 (§6). Entries with identical names are `err:sheet.filename_conflict`.

## 5. Constraints and errors

| Constraint | Value |
|---|---|
| Padding (border, shape, inner) | 0..=1024 |
| Constraint width and height | 1..=16384 |
| Sheet width and height | 1..=16384 each (the rounding of §2.9 never exceeds it) |
| Sheet area | 268,435,456 px (2^28) |
| Cells per sheet | 65,536 |
| Extrude | 1 px per side (fixed) |
| Split sheets per export | 1,024 |
| Crop | within the canvas (zero-area crop is refused) |

| Code | When |
|---|---|
| `err:sheet.no_frames` | no frame is left after selection, `ignore_empty` or hidden slice keys |
| `err:sheet.no_tilesets` | a tileset export (§3.4) finds no tileset used by a visible tilemap layer |
| `err:sheet.tileset_option_unsupported` | a tileset export has a trim, merge, ignore-empty, split, frame, layer, crop or data option that is not its default (§3.4) |
| `err:sheet.constraint_too_small` | the constraint leaves no room for one cell (Rows, Columns) |
| `err:sheet.cell_exceeds_width` | Packed: one cell is wider than `max_width − 2·border` (EXP packer, §2.4) |
| `err:sheet.padding_out_of_range` | a padding field outside 0..=1024 |
| `err:sheet.too_large` | the sheet exceeds 16384 in a side, 2^28 px in area, or 65,536 cells; or a sheet with explicit columns is wider than `max_width` |
| `err:sheet.grid_out_of_range` | explicit `columns` or `rows` outside `1..=N` |
| `err:sheet.crop_outside_canvas` | the crop rectangle is not wholly inside the canvas, or has zero area |
| `err:sheet.grid_missing` | `trim_by_grid` on a sprite with no grid |
| `err:sheet.too_many_splits` | more than 1,024 split sheets |
| `err:sheet.filename_conflict` | two outputs or entries share a name |
| `err:sheet.import_data_mismatch` | import data is not valid for the sheet (§7.2), including every JSON syntax, encoding, duplicate-key and overflow defect |
| `err:sheet.import_rect_outside` | a frame rectangle lies outside the sheet image |
| `err:sheet.import_grid_invalid` | grid cell size, margin or spacing invalid for the image |

## 6. Filename tokens

Tokens used by `filename_pattern` (sheets, split names and sequences in `png-gif.md` §6.4):

| Token | Value |
|---|---|
| `{fullname}` | file name with extension, for example `hero.pixel-editor` (`{path}` excluded) |
| `{name}` | file name without extension, for example `hero` |
| `{title}` | the document title: `{name}` for a saved sprite, `Untitled` otherwise (decision) |
| `{path}` | the last component of the directory of the file, sanitised by §6.1; empty when unsaved |
| `{extension}` | extension without the dot |
| `{layer}` | layer name of a layer split (sanitised) |
| `{tag}` | outermost tag name of the frame, empty when none |
| `{innertag}` | innermost tag name of the frame |
| `{outertag}` | outermost tag name of the frame |
| `{slice}` | slice name of a slice split (sanitised); empty when not a slice split |
| `{tileset}` | tileset name of a tileset export (§3.4), sanitised; empty otherwise |
| `{cell}` | column and row of a grid split unit, zero-based, written `column-row` (for example `2-1`); empty when not a grid split |
| `{frame}` | cell or frame number, zero-based; width is the digit count of the largest frame number in the export, at least 1, unless `{frameN}` states a width (`png-gif.md` §6.4 is the same rule) |
| `{tagframe}` | index of the frame inside its tag |
| `{duration}` | frame duration in milliseconds |

A frame token may carry digits (`{frame3}`), which set the width explicitly: the number is zero-padded
to at least that width, and grows when needed. An unknown token is kept literally in the name, and the
export report lists `UnknownToken(text)` (ADR-0496). No file name changes silently.

### 6.2 Sheet file names

The PNG and the JSON of a sheet share one stem, the sheet's file name without extension. The stem is the
payload `base_name` of `cmd:sheet.export` (§3), expanded by the tokens of this section that are not frame
tokens (`{title}`, `{name}`, `{fullname}`, `{path}`, `{extension}`, and the split token of §2.8 when `split` is not
None), then sanitised by §6.1. The UI passes `{title}` unless the user changes it. Any other token is kept
literally and reported as `UnknownToken`.

- A split sheet whose `base_name` contains none of its split tokens (`{layer}`, `{tag}`, `{slice}`, `{cell}`) gets the
  unit's name appended after one space, before sanitising (the rule of `formats/types.md` §2).
- The PNG is `<stem>.png`. The JSON, when `data` is requested, is `<stem>.json`.
- A stem that is empty after sanitising is `_` (§6.1 step 5).
- Two outputs of one export with equal names are `err:sheet.filename_conflict`.
- `filename_pattern` does not name sheet files. It names the frame entries of the JSON (§4.4) and the sequences of
  `formats/png-gif.md` §6.4.

### 6.1 Sanitisation

One algorithm applies to every token value, to split names and to the composed file name:

1. Replace each character of `\ / : * ? " < > |` and each control character (U+0000..U+001F, U+007F) with `_`.
2. Remove trailing spaces and dots.
3. If the part before the first dot, compared case-insensitively, is `CON`, `PRN`, `AUX`, `NUL`,
   `COM1`..`COM9` or `LPT1`..`LPT9`, append `_` to that part.
4. Truncate to 120 bytes on a character boundary.
5. If the result is empty, use `_`.

`{path}` and `{fullname}` values are single components, so they never introduce a separator. The
composed file name is the result of step 1 to 4 applied to each token value and then to the whole
name, so a token cannot produce a path separator or a device name (REQ-PXL-666).

## 7. Import

### cmd:sheet.import — Create a document from a sheet image and data

- **Satisfies:** REQ-PXL-663, REQ-PXL-664, REQ-PXL-665, REQ-PXL-673
- **Gating:** REQ-PXL-663, REQ-PXL-664, REQ-PXL-665, REQ-PXL-673, REQ-PXL-674
- **Effects:** none
- **Limits:** limit.frame_duration_max, limit.import_json_bytes_max, limit.import_json_depth_max, limit.sheet_side_max, limit.sheet_padding_max
- **Payload:** `SheetImportRequest` (below). `image` is a PNG blob. `data` is JSON in hash or array form. `grid` is used when `data` is absent; with neither, the command is `err:sheet.import_grid_invalid`. `duration_ms` is the duration of each frame when no data gives one, in `1..=65,535` ms (default 100, decision; a value of 0 or above 65,535 is `err:sheet.import_data_mismatch`). `project` is the owner of the new document (`pxl-chunks.md` §8.5).
- **Result:** `SheetImportResult { document: Id<Document>, report: ImportReport }`. The document has one sprite.
- **Errors:** err:project.not_found, err:document.limit_exceeded, err:sprite.format_png_invalid, err:sheet.import_data_mismatch, err:sheet.import_grid_invalid, err:sheet.import_rect_outside
- **Undo:** Undoable as one entry: removes the created document.
- **Surfaces:** `ui:menu.file.import_sprite` (via the form, panel or submenu it opens) (the import dialog's Sheet mode), MCP tool `sheet.import`, CLI `eidovra sheet import`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PXL-673` |
| 2 | `document.limit_exceeded(State, Project)` | `err:document.limit_exceeded` | `REQ-PXL-673` |
| 3 | `sheet.png_invalid(Image)` | `err:sprite.format_png_invalid` | `REQ-PXL-663`, `AC-PXL-663.1` |
| 4 | `DurationMs < 1 or DurationMs > limit.frame_duration_max` | `err:sheet.import_data_mismatch` | `REQ-PXL-664` |
| 5 | `Data == None() and Grid == None()` | `err:sheet.import_grid_invalid` | `REQ-PXL-663` |
| 6 | `sheet.data_defect(Data, limit.import_json_bytes_max, limit.import_json_depth_max)` | `err:sheet.import_data_mismatch` | `REQ-PXL-664` |
| 7 | `sheet.rect_outside_image(Data, Image)` | `err:sheet.import_rect_outside` | `REQ-PXL-665` |
| 8 | `Data == None() and sheet.grid_invalid(Grid, Image, limit.sheet_side_max, limit.sheet_padding_max)` | `err:sheet.import_grid_invalid` | `REQ-PXL-663`, `AC-PXL-663.2` |
| 9 | `true` | `ok(sheet.imported_state(State, Project, Image, Data, Grid, DurationMs), sheet.import_result(State, Project, Image, Data, Grid, DurationMs), [])` | `REQ-PXL-673` |

`Image` is the PNG blob, `Data` the JSON blob (`None()` when absent), `Grid` the `GridImport` and `DurationMs` the `duration_ms` of the payload. Row 2 is the document limit of the project (`MAX_DOCUMENTS_PER_PROJECT`, owned by the document model). Row 6 holds every JSON defect of section 7.2, including the duration above `limit.frame_duration_max` in a data entry; the duration of row 4 is the payload's own. Rows 5 and 8 both return `err:sheet.import_grid_invalid`: the first is the case with neither data nor grid (section 7), the second is a grid whose cell, margin or spacing is invalid for the image (section 7.3). The command creates a document, which is not an undoable change of the sprite, so it emits no effect (`Undo: none`).

#### type:SheetImportRequest

- **Owner:** PXL

```rust
pub struct SheetImportRequest {
    pub image: ContentHash,           // PNG blob
    pub data: Option<ContentHash>,    // JSON blob, hash or array form
    pub grid: Option<GridImport>,     // used when data is None
    pub duration_ms: u32,             // 1..=65,535
    pub project: Id<Project>,
}
```

#### type:GridImport

- **Owner:** PXL

```rust
pub struct GridImport {
    pub cell_width: u32,      // 1..=16384
    pub cell_height: u32,     // 1..=16384
    pub margin: u32,          // 0..=1024, outside the grid
    pub spacing: u32,         // 0..=1024, between cells
    pub columns: Option<u32>, // None fills the image width
    pub rows: Option<u32>,    // None fills the image height
}
```

### 7.2 Data rules

- The hash form is read as an ordered map: entry order is the file's key order. Frame order is the
  trailing number of each key when every key ends in a number (sorted by that number); otherwise file
  order is used (ADR-0496). The array form is read in array order.
- Each `frame` rectangle lies inside the image, else `err:sheet.import_rect_outside`.
- `spriteSourceSize` and `sourceSize` place the cell content inside a frame of `sourceSize`,
  transparent around it. A missing `spriteSourceSize` means the frame is untrimmed. A `spriteSourceSize`
  that extends outside `sourceSize` is `err:sheet.import_data_mismatch`.
- `duration` is read as `u32` milliseconds. A value of `1..=65,535` is stored unchanged. A value of 0 is stored
  as 1 ms and adds `FrameDurationRaised(frame)` to the report (ruling R6.4, `formats/types.md` §6, `formats/pxl-chunks.md`
  §4.1 rule 11); a value above 65,535 is `err:sheet.import_data_mismatch`. A missing duration takes `duration_ms`.
- `frameTags` create tags in array order. `from` and `to` are frame indices of the imported frames;
  `direction` values outside the four of §4.2 are `err:sheet.import_data_mismatch`. A range outside the
  frame count is the same error. `repeat` absent means 0 (unbounded); a present `repeat` is read as the quoted decimal string that §4.2 writes (`export/atlas-sheet.md` §5.1 rule 4), and a bare JSON integer of the same value is accepted too (other tools write it); a value outside `1..=65,535` or any other type is `err:sheet.import_data_mismatch`; the tag colour is not in the
  schema and takes the default `(0, 0, 255, 255)`.
- `slices` are imported with bounds per key, `center` as the nine-patch centre and `pivot` as the pivot, both optional per key as `export/atlas-sheet.md` §5.1 rule 7 writes them (a missing `center` is no nine-patch, a missing `pivot` is no pivot);
  the slice colour comes from `color`.
- JSON input is limited to 16 MiB, and nesting deeper than 64 levels is `err:sheet.import_data_mismatch`.
- Every JSON defect is `err:sheet.import_data_mismatch`: invalid syntax, invalid UTF-8, duplicate keys
  in one object, a number outside the integer range of its field, a missing required key, or a type
  mismatch. No document is created for any of them.

### 7.3 Grid rules

A grid of `columns × rows` cells of `cell_width × cell_height`, with margin and spacing, is the frame
set in row-major order. `columns` default to `⌊(W − 2·margin + spacing) / (cell_width + spacing)⌋`, and
`rows` likewise from the height. A grid with no cell is `err:sheet.import_grid_invalid`. Every grid frame
has duration `duration_ms`, no tags, no slices, and sourceSize equal to the cell.

### 7.4 Result layout

The sprite has one layer named `Layer 1` (decision), one cel per frame on that layer, the frame durations
of the data, and the image mode of the PNG: an Indexed PNG gives an Indexed sprite with its palette and
transparent index as `png-gif.md` §2.2 gives; RGBA and Grayscale PNG give those modes.

## 8. Requirements, acceptance criteria and tests

REQ-PXL-650..674 with their acceptance criteria and TEST-PXL-650..674 are in `sheets/requirements.md`.

## 10. Invariants

### INV-PXL-600 — Cells do not overlap and stay inside the sheet

- **Statement:** No two cells of one plan that take area overlap, and every such cell lies inside the sheet bounds.
- **Verification:** property (REQ-PXL-652, AC-PXL-652.1)

```formal
statement := all(P, sheet_plan,
        all(I, u64, all(J, u64,
            holds(I < J and J < array.len(cells(P)) and sheet.takes_area(array.at(cells(P), I)) and sheet.takes_area(array.at(cells(P), J)))
            => holds(sheet.rects_disjoint(array.at(cells(P), I), array.at(cells(P), J)))))
        & all(I, u64,
            holds(I < array.len(cells(P)) and sheet.takes_area(array.at(cells(P), I)))
            => holds(sheet.inside_bounds(P, array.at(cells(P), I))))).
evidence := universal.
```

### INV-PXL-601 — Cell count and unique cells

- **Statement:** `SheetPlan.cells` has one entry per selected non-ignored frame; the entries with `duplicate_of` `None` are exactly `unique_count` in number, and only they take area in the layout.
- **Verification:** unit (REQ-PXL-656, REQ-PXL-657)

```formal
statement := all(P, sheet_plan,
        holds(array.len(cells(P)) == sheet.selected_frame_count(P))
        & holds(array.len(array.filter(sheet.is_unique_cell, cells(P))) == unique_count(P))
        & all(I, u64,
            holds(I < array.len(cells(P)))
            => holds(sheet.takes_area(array.at(cells(P), I)) == sheet.is_unique_cell(array.at(cells(P), I))))).
evidence := universal.
```

### INV-PXL-602 — Export leaves the document unchanged

- **Statement:** A sheet export never changes the document content or history (REQ-PXL-668).
- **Verification:** property (AC-PXL-668.1)

```formal
statement := all(K, pxl_sheet_export_case,
        holds(document.content_hash(cmd.after(state(K), command(K)), document(K)) == document.content_hash(state(K), document(K)))
        & holds(history.undo_len(cmd.after(state(K), command(K)), document(K)) == history.undo_len(state(K), document(K)))).
evidence := universal.
```

## 11. Resource constraints, platform and security

Limits are in §5 and §7.2. Sheet rendering is the compile of the atlas target by `cmd:export.compile`, whose
render runs as a job of the export pipeline, so the UI stays responsive on native and on wasm32 (Web Workers,
ADR-0005). The file write is `cmd:export.write` (`export/compile-pipeline.md`); this part has no job kind and no
write path of its own. Output is identical on both platforms (REQ-PXL-667). Import
never reads a file: the image and JSON are blobs placed by a boundary, and the JSON parser is pure.
Filenames in the output follow the sanitisation of §6.1.

## 12. Interaction behaviour

The Export Sprite Sheet dialog shows the layout of §2 as a live preview from `qry:sheet.plan` and lists the
frames and layers selected. Tags select frames as on the official page. The Import dialog's Sheet mode
shows the image, the data file and the grid fields of §7.3.

## 13. References

- S-SHEET: pixel editor sprite sheet page, https://www.pixel-editor.org/docs/sprite-sheet/ (fetched 2026-12-07; export location, layers, tag selection, import mention)
- S-CLI: pixel editor command-line options, https://www.pixel-editor.org/docs/cli/ (fetched 2026-12-07; sheet types, JSON formats, padding and split flags, filename tokens)
- Packing: EXP's placement (`export/atlas-sheet.md`, ADR-0484). The shelf construction is withdrawn from this part.
- BLAKE3 for duplicate hashing (ADR-0006)
