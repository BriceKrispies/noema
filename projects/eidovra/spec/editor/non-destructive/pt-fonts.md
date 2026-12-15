# Pixel tools: bitmap fonts, glyph spacing, metrics and atlas export

Owner: EDIT. Identifiers: REQ-EDIT-170 to REQ-EDIT-175, TEST-EDIT-170 to TEST-EDIT-175, INV-EDIT-170 and INV-EDIT-171. Decision: ADR-1366. Command namespace `font` (request to ARCH for `contracts.md` §9.1; the namespace `text` of ASE holds the embedded outline fonts and is unchanged). This is the owner brief section 8 items "bitmap font creation and editing", "glyph spacing and font metrics" and "bitmap font atlas export". A bitmap font is project data; the Text tool, text layers (`fx-vector.md`) and the exporter use it through the one rendering function of §3.

Reference behaviour (own terms): BMFont and Glyph Designer for the descriptor, Pro Motion NG's font editor, pixel editor-style sprite sheets for drawing glyphs with the ordinary tools.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.font_bitmap_per_project_max` | `64` | bitmap fonts | `REQ-EDIT-170` |
| `limit.font_bitmap_glyphs_max` | `16384` | glyphs of one font | `REQ-EDIT-171` |
| `limit.font_bitmap_glyph_side_max` | `128` | pixels per glyph axis | `REQ-EDIT-171` |
| `limit.font_bitmap_line_height_max` | `256` | pixels | `REQ-EDIT-172` |
| `limit.font_bitmap_kerning_max` | `65536` | pairs | `REQ-EDIT-172` |
| `limit.font_bitmap_name_max` | `64` | bytes | `REQ-EDIT-170` |
| `limit.font_bitmap_scale_max` | `16` | integer text scale | `REQ-EDIT-173` |
| `limit.font_atlas_side_max` | `4096` | pixels per atlas page axis | `REQ-EDIT-174` |
| `limit.font_atlas_pages_max` | `16` | pages | `REQ-EDIT-174` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-170 | The bitmap font asset and its library |
| Requirement | REQ-EDIT-171 | Glyph creation and editing, including from sprite regions and sheets |
| Requirement | REQ-EDIT-172 | Font metrics, glyph spacing and kerning |
| Requirement | REQ-EDIT-173 | Text layout and rendering with a bitmap font |
| Requirement | REQ-EDIT-174 | Atlas and descriptor export |
| Requirement | REQ-EDIT-175 | Creating a bitmap font from an outline font |
| Invariant | INV-EDIT-170 | A glyph's image fits its declared size and the limits |
| Invariant | INV-EDIT-171 | Layout and atlas are pure functions of the font |
| Command | `cmd:font.create`, `cmd:font.delete`, `cmd:font.set_metrics`, `cmd:font.glyph_set`, `cmd:font.glyph_paint`, `cmd:font.glyph_remove`, `cmd:font.glyph_from_region`, `cmd:font.import_sheet`, `cmd:font.from_outline`, `cmd:font.kerning_set` | §5 |
| Query | `qry:font.list`, `qry:font.get`, `qry:font.measure`, `qry:font.render`, `qry:font.atlas` | §6 |

## 2. Data structures

### type:BitmapFont

- **Owner:** EDIT

```rust
pub struct BitmapFont {
    pub id: BitmapFontId,                 // per-project counter in Project.bitmap_fonts; never reused
    pub name: BitmapFontName,             // 1..=limit.font_bitmap_name_max bytes, no control characters, unique in the project
    pub kind: GlyphKind,                  // Mono | Colour; fixed at creation
    pub metrics: FontMetrics,
    pub glyphs: OrdMap<u32, Glyph>,       // key: Unicode scalar value (not a surrogate); at most limit.font_bitmap_glyphs_max
    pub kerning: OrdMap<(u32, u32), i16>, // (left, right) -> extra advance in pixels, -64..=64; at most limit.font_bitmap_kerning_max
    pub fallback: Option<u32>,            // the glyph drawn for a scalar value that has none; must be a key of `glyphs`
}
pub struct BitmapFontId(pub u32);
pub struct BitmapFontName(pub SmolStr);
```

### type:FontMetrics

- **Owner:** EDIT

```rust
pub struct FontMetrics {
    pub line_height: u16,        // pixels from one baseline to the next, 1..=limit.font_bitmap_line_height_max
    pub ascent: u16,             // pixels from the baseline up to the line top, 0..=line_height
    pub descent: u16,            // pixels from the baseline down to the line bottom; ascent + descent <= line_height * 2
    pub x_height: u16,           // informational guide line, 0..=ascent
    pub cap_height: u16,         // informational guide line, 0..=ascent
    pub space_advance: u16,      // advance of U+0020 when the font has no glyph for it, 0..=255
    pub tracking: i16,           // extra advance added after every glyph, -16..=16
}
```

### type:Glyph

- **Owner:** EDIT

```rust
pub struct Glyph {
    pub image: GlyphImage,
    pub bearing_x: i16,          // pixels from the pen position to the left edge of the image, -128..=128
    pub bearing_y: i16,          // pixels from the baseline up to the top edge of the image (positive is above), -128..=128
    pub advance: u16,            // pixels the pen moves after the glyph, 0..=255
}
pub enum GlyphImage {
    Mono { width: u8, height: u8, rows: Vec<u8> },   // width, height 0..=limit.font_bitmap_glyph_side_max; rows packed row-major, each row ceil(width / 8) bytes, most significant bit first; unused bits 0
    Colour { pixels: PixelBuffer },                  // Rgba mode, origin (0, 0), width and height 1..=limit.font_bitmap_glyph_side_max
}
pub enum GlyphKind { Mono, Colour }
```

A `Mono` glyph with `width` or `height` 0 is an empty glyph (a space or a spacing mark): it has no image and keeps its `advance`. The glyph's image of a `Mono` font has the value 1 for ink and 0 for background.

The library is `Project.bitmap_fonts: OrdMap<BitmapFontId, BitmapFont>` (request to DATA, row 9). `FontRef::Bitmap(BitmapFontId)` is the new variant of ASE's `FontRef` (request to ASE, row 14) so that `TextSettings.font`, `cmd:draw.text` and text layers can name a bitmap font.

## 3. Layout and rendering

1. **The pen.** Text is laid out by the pure function `font.layout(font, text, scale, tracking_extra, box_width)`. `scale` is an integer in `1..=limit.font_bitmap_scale_max` (nearest-neighbour; there is no other scaling). The pen starts at `(0, ascent * scale)` of line 0 (the baseline). For each scalar value `c` in order: U+000A starts a new line (the baseline moves down by `line_height * scale`, the pen x returns to 0); otherwise the glyph is `glyphs[c]` or, when absent, `glyphs[fallback]` or, when there is no fallback, an empty glyph of advance `space_advance` for U+0020 and `advance 0` for every other value. The glyph's image is placed with its left edge at `pen_x + bearing_x * scale` and its top edge at `baseline - bearing_y * scale`. Then the pen moves by `(advance + metrics.tracking + tracking_extra) * scale` plus `kerning[(c, next)] * scale` when the next scalar value `next` exists and the pair has an entry.
2. **Wrapping.** With `box_width = Some(W)` (pixels, already scaled), a line is broken after the last U+0020 or U+002D that keeps the pen's right edge at or inside `W`; with no such opportunity it is broken before the scalar value whose placed right edge would pass `W`, and at least one scalar value stays on a line; trailing U+0020 do not count toward the line's width.
3. **Extent.** `LayoutExtent { width, height, lines }` where `width` is the greatest line extent in pixels (from the line's leftmost placed pixel edge or pen start, whichever is lower, to the rightmost placed edge or pen end, whichever is higher) and `height = lines * line_height * scale`.
4. **Rendering.** `font.render` writes each glyph's ink pixels at their placed positions, scaled; for a `Mono` font in the colour `fill` of the caller (`ColourRef` converted to the target mode), for a `Colour` font the glyph's own pixels; later glyphs overwrite earlier ones where they overlap (source-over for Rgba with the glyph alpha; indexed: later wins). The output buffer's origin is the top-left of the extent.
5. **Pure (INV-EDIT-171).** Layout and rendering use only integers and read no clock, system font or setting.
6. **Where it is used.** `cmd:draw.text` and text layers with `FontRef::Bitmap` call `font.layout` and `font.render` in place of the outline engine (`size_px` is then the integer `scale`, `bold`, `italic`, `hinting`, `ligatures`, `antialias` and the stroke options are ignored; `stroke_on` draws the 1-pixel outline of `ink` in the stroke colour with the live outline of `fx-model.md`): request to ASE, row 14.

## 4. Rules of editing

1. **Glyphs.** `cmd:font.glyph_set` replaces or creates a glyph and its metrics. `cmd:font.glyph_paint` changes pixels of a `Mono` glyph by a patch of `(x, y, ink)` triples inside an enlarged canvas: the glyph image may grow (the patch's bounding box united with the current image, left and top growth adjusting `bearing_x` and `bearing_y` so the existing ink does not move) and is trimmed back to its ink bounds when `trim: true`, keeping the same placement.
2. **From sprites.** `cmd:font.glyph_from_region` reads a rectangle of a cel (Rgba, Grayscale, Indexed) and makes a glyph: for a `Mono` font a pixel is ink when its alpha is at least 128 (Indexed: its index is not the transparent index; Grayscale: luma below 128 on an opaque pixel); the image is trimmed to the ink bounds; `bearing_x`, `bearing_y` and `advance` are taken from the `baseline` and `origin_x` the caller gives (default: baseline at the region bottom minus `descent`, advance = trimmed width + 1). For a `Colour` font the Rgba pixels are kept.
3. **Sheets.** `cmd:font.import_sheet` reads a grid of `cell_w` by `cell_h` cells from a cel, assigns scalar values from `first` upwards in row-major order (skipping empty cells when `skip_empty`), and makes each non-empty cell a glyph as in rule 2 with the same baseline row in every cell. It creates the font when `font` is `None`.
4. **From an outline font.** `cmd:font.from_outline` rasterises the scalar values of a charset with the text engine of `editor/pixel-editor/tools/text-tool.md` §4A at the given pixel size with `antialias: false` (coverage snapped at 128), `hinting` as asked, and fills the glyphs and metrics (ascent, descent, line height from the font's scaled metrics; advance from the scaled advance rounded up; kerning is not imported because the engine has none).
5. **Kerning and metrics.** `cmd:font.kerning_set` sets or removes (value 0) one pair; `cmd:font.set_metrics` changes any of the metrics, the fallback, the name and the tracking; metrics never change glyph images or placement offsets of glyphs.
6. **Spacing.** A glyph's `advance` is the glyph spacing; the editor shows the pen, the bearing guides and the neighbouring glyph so the user can set `bearing_x` and `advance` by eye; automatic spacing is not applied.

## 5. Commands

All commands carry `project: Id<Project>`; an unknown project is `err:project.not_found`, an unknown font `err:font.not_found`.

### cmd:font.create — Create a bitmap font

- **Satisfies:** REQ-EDIT-170
- **Payload:** `FontCreate { project: Id<Project>, name: BitmapFontName, kind: GlyphKind, metrics: FontMetrics, from: Option<BitmapFontId> }`; `from: Some` copies that font (new id, new name).
- **Result:** `FontReceipt { font: BitmapFontId }`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.invalid_name, err:font.name_taken, err:font.limit, err:font.invalid_metrics
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_library` "New font"; MCP `font_create`; CLI `eidovra font create`.

### cmd:font.delete — Delete a bitmap font

- **Satisfies:** REQ-EDIT-170
- **Payload:** `FontDelete { project: Id<Project>, font: BitmapFontId, replace_with: Option<FontRef> }`
- **Result:** `FontReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.in_use
- **Undo:** One entry; rewritten references are rewritten back.
- **Surfaces:** `ui:panel.font_library` "Delete"; MCP `font_delete`; CLI `eidovra font delete`.

### cmd:font.set_metrics — Change metrics, name and fallback

- **Satisfies:** REQ-EDIT-172
- **Payload:** `FontSetMetrics { project: Id<Project>, font: BitmapFontId, name: Option<BitmapFontName>, metrics: Option<FontMetrics>, fallback: Option<Option<u32>> }`
- **Result:** `FontReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.invalid_name, err:font.name_taken, err:font.invalid_metrics, err:font.glyph_not_found
- **Undo:** One entry (field drags coalesce).
- **Surfaces:** `ui:panel.font_metrics`; MCP `font_set_metrics`; CLI `eidovra font metrics`.

### cmd:font.glyph_set — Create or replace a glyph

- **Satisfies:** REQ-EDIT-171
- **Payload:** `FontGlyphSet { project: Id<Project>, font: BitmapFontId, scalar: u32, glyph: Glyph }`
- **Result:** `GlyphReceipt { scalar: u32, created: bool }`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.invalid_scalar, err:font.invalid_glyph, err:font.glyph_limit, err:font.kind_mismatch
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_glyph_editor` commit; MCP `font_glyph_set`; CLI `eidovra font glyph-set`.

### cmd:font.glyph_paint — Paint pixels of a glyph

- **Satisfies:** REQ-EDIT-171
- **Payload:** `FontGlyphPaint { project: Id<Project>, font: BitmapFontId, scalar: u32, pixels: Vec<(i32, i32, bool)>, trim: bool }`; the coordinates are in glyph image space (the origin is the image's top-left, negative values grow it left and up).
- **Result:** `GlyphReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.glyph_not_found, err:font.invalid_glyph, err:font.kind_mismatch
- **Undo:** One entry per stroke.
- **Surfaces:** the pixel grid of `ui:panel.font_glyph_editor`; MCP `font_glyph_paint`; CLI `eidovra font glyph-paint`.

### cmd:font.glyph_remove — Remove a glyph

- **Satisfies:** REQ-EDIT-171
- **Payload:** `FontGlyphRemove { project: Id<Project>, font: BitmapFontId, scalar: u32 }`
- **Result:** `GlyphReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.glyph_not_found, err:font.fallback_in_use
- **Undo:** One entry; kerning pairs that name the glyph are removed with it and restored by undo.
- **Surfaces:** `ui:panel.font_glyph_editor` Delete, context menu "Remove glyph"; MCP `font_glyph_remove`; CLI `eidovra font glyph-remove`.

### cmd:font.glyph_from_region — Make a glyph from sprite pixels

- **Satisfies:** REQ-EDIT-171
- **Payload:** `FontGlyphFromRegion { project: Id<Project>, font: BitmapFontId, scalar: u32, document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, rect: RasterRect, baseline_row: Option<i32>, origin_x: Option<i32>, advance: Option<u16> }`
- **Result:** `GlyphReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:font.invalid_scalar, err:font.invalid_glyph, err:font.glyph_limit, err:font.empty_region
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_glyph_editor` "From selection"; MCP `font_glyph_from_region`; CLI `eidovra font glyph-from-region`.

### cmd:font.import_sheet — Import a glyph sheet

- **Satisfies:** REQ-EDIT-171
- **Payload:** `FontImportSheet { project: Id<Project>, font: Option<BitmapFontId>, name: BitmapFontName, document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, cell_w: u8, cell_h: u8, first: u32, baseline_row: u8, skip_empty: bool, kind: GlyphKind }`
- **Result:** `FontReceipt` and the number of glyphs made.
- **Errors:** err:project.not_found, err:font.not_found, err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:font.invalid_name, err:font.name_taken, err:font.limit, err:font.glyph_limit, err:font.invalid_scalar, err:font.invalid_sheet
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_library` "Import sheet"; MCP `font_import_sheet`; CLI `eidovra font import-sheet`.

### cmd:font.from_outline — Make a bitmap font from an outline font

- **Satisfies:** REQ-EDIT-175
- **Payload:** `FontFromOutline { project: Id<Project>, name: BitmapFontName, outline: FontRef, size_px: u16, hinting: bool, charset: Vec<(u32, u32)> }`; `charset` is a list of inclusive scalar ranges.
- **Result:** `FontReceipt`.
- **Errors:** err:project.not_found, err:font.invalid_name, err:font.name_taken, err:font.limit, err:font.glyph_limit, err:font.invalid_scalar, err:text.font_invalid, err:text.font_not_found
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_library` "From outline font"; MCP `font_from_outline`; CLI `eidovra font from-outline`.

### cmd:font.kerning_set — Set a kerning pair

- **Satisfies:** REQ-EDIT-172
- **Payload:** `FontKerningSet { project: Id<Project>, font: BitmapFontId, left: u32, right: u32, value: i16 }`
- **Result:** `FontReceipt`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.glyph_not_found, err:font.kerning_limit, err:font.invalid_metrics
- **Undo:** One entry.
- **Surfaces:** `ui:panel.font_kerning` table; MCP `font_kerning_set`; CLI `eidovra font kerning`.

## 6. Queries

### qry:font.list — List bitmap fonts

- **Satisfies:** REQ-EDIT-170
- **Parameters:** `{ project: Id<Project> }`
- **Result:** `Vec<FontSummary { id, name, kind, glyphs: u32, line_height: u16, uses: u32 }>` ordered by name then id.
- **Errors:** err:project.not_found

### qry:font.get — Read a font

- **Satisfies:** REQ-EDIT-170
- **Parameters:** `{ project: Id<Project>, font: BitmapFontId, scalars: Option<Vec<(u32, u32)>> }`; `scalars` limits which glyphs are returned (inclusive ranges).
- **Result:** `BitmapFont`.
- **Errors:** err:project.not_found, err:font.not_found

### qry:font.measure — Layout extent

- **Satisfies:** REQ-EDIT-173
- **Parameters:** `{ project: Id<Project>, font: BitmapFontId, text: String, scale: u8, tracking_extra: i16, box_width: Option<u32> }`
- **Result:** `LayoutExtent` and the placed glyphs `Vec<PlacedGlyph { scalar, x, y, line }>`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.invalid_scale, err:font.text_too_long

### qry:font.render — Render text

- **Satisfies:** REQ-EDIT-173
- **Parameters:** the parameters of `qry:font.measure` and `fill: ColourRef`, `mode: ColorMode`, `palette: Option<Palette>`.
- **Result:** `PixelBuffer` and the `LayoutExtent`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.invalid_scale, err:font.text_too_long, err:fx.colour_mode_mismatch

### qry:font.atlas — Build the atlas and descriptor

- **Satisfies:** REQ-EDIT-174
- **Parameters:** `{ project: Id<Project>, font: BitmapFontId, format: AtlasDescriptor, scalars: Option<Vec<(u32, u32)>>, page_side: u16, padding: u8, spacing: u8, power_of_two: bool, scale: u8 }`; `AtlasDescriptor` is `BmFontText`, `BmFontXml` or `Json`.
- **Result:** `FontAtlas { pages: Vec<Vec<u8>> (PNG bytes), descriptor: Vec<u8>, page_names: Vec<SmolStr>, glyphs_packed: u32 }`.
- **Errors:** err:project.not_found, err:font.not_found, err:font.atlas_too_large, err:font.glyph_not_found, err:font.invalid_scale

## 7. Atlas rules

1. **Selection.** The packed glyphs are the font's glyphs (or the `scalars` subset) in ascending scalar order, plus none for the fallback (it is a normal glyph); an empty glyph is described (it has an `advance`) but occupies no atlas area.
2. **Scaling.** With `scale > 1` every glyph image, bearing, advance, kerning value and metric is multiplied by `scale` (nearest neighbour for the image), so the atlas is the font as it would be drawn at that integer scale.
3. **Packing (deterministic).** Glyph rectangles are `width + padding * 2` by `height + padding * 2` (padding on all sides, `spacing` extra between neighbours); they are sorted by height descending, then width descending, then scalar ascending, and placed by shelves: left to right on the current shelf of the page, starting a new shelf below the tallest of the current shelf when the next rectangle does not fit the page width, starting a new page when it does not fit the page height. `page_side` is the maximum side (a multiple of 1, at most `limit.font_atlas_side_max`); the page's final size is the smallest width and height that hold the content, rounded up to powers of two when `power_of_two`. A glyph larger than the page, or more than `limit.font_atlas_pages_max` pages, is `err:font.atlas_too_large`.
4. **Page image.** A `Mono` font's page is Rgba with white (255, 255, 255) ink pixels with alpha 255 and fully transparent elsewhere; a `Colour` font's page holds the glyphs' own Rgba pixels. Pages are encoded as PNG by the encoder of `editor/pixel-editor/formats/png-gif.md` (deterministic), named `<font name>_<page index>.png` with the characters outside `[A-Za-z0-9_-]` of the name replaced by `_`.
5. **BMFont text descriptor.** The descriptor is the BMFont text format, lines in this order: `info face="<name>" size=<line_height * scale> bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=1 padding=<padding>,<padding>,<padding>,<padding> spacing=<spacing>,<spacing> outline=0`; `common lineHeight=<line_height * scale> base=<ascent * scale> scaleW=<page width> scaleH=<page height> pages=<n> packed=0 alphaChnl=0 redChnl=<4 for Mono, 0 for Colour> greenChnl=<4 for Mono, 0 for Colour> blueChnl=<4 for Mono, 0 for Colour> (channel code 0 is glyph data, 4 is the constant one)`; one `page id=<i> file="<page name>"` per page; `chars count=<n>`; one `char id=<scalar> x=<x> y=<y> width=<w> height=<h> xoffset=<bearing_x * scale> yoffset=<(ascent - bearing_y) * scale - h> xadvance=<(advance + tracking) * scale> page=<i> chnl=15` per glyph in ascending scalar order, where `x, y` are the glyph image's top-left in its page excluding padding; `kernings count=<n>`; one `kerning first=<left> second=<right> amount=<value * scale>` per pair in ascending `(left, right)` order. Lines end with LF; numbers are decimal. `BmFontXml` is the same data in the BMFont XML form with the same attribute names. `Json` is the same data as one JSON object with keys `info`, `common`, `pages`, `chars`, `kernings` (arrays of objects with the attribute names above), keys in this order and no whitespace beyond single spaces after `:` and `,`.
6. **Pure (INV-EDIT-171).** The same font and options give the same bytes, byte for byte, on every platform.

## 8. Requirements

### REQ-EDIT-170 — The bitmap font asset and library
- **Statement:** Bitmap fonts are project data created, copied and deleted by commands; names are unique; a font in use cannot be deleted without a replacement; every command is one history entry.
- **Priority:** must

#### AC-EDIT-170.1 — Library rules
- **Criterion:** For 300 random command sequences on the library, names stay unique, the 65th font is `err:font.limit`, deleting a font referenced by 1 to 5 text settings or text layers without `replace_with` is `err:font.in_use` with the reference count, with `replace_with` every reference is rewritten and one undo restores every reference and the font; `from` copies every glyph and metric and gets a new id.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.font_library_sequence,
        holds(font.names_unique(S)) & holds(font.limit_code(S) == Err("font.limit")) & holds(font.delete_in_use_code(S) == Err("font.in_use"))
        & holds(font.delete_replace_rewrites(S)) & holds(font.undo_restores(S)) & holds(font.copy_equal(S))).
evidence := sampled(gen.FontLibrarySequence, 300).
```

### REQ-EDIT-171 — Glyph creation and editing
- **Statement:** Glyphs are created from explicit images, painted pixel by pixel, imported from sprite regions and sheets per §4; a glyph's image, bearings and advance stay inside the limits; painting does not move existing ink; removing a glyph removes its kerning pairs and is refused while it is the fallback.
- **Priority:** must

#### AC-EDIT-171.1 — Painting keeps ink in place
- **Criterion:** For 500 random glyphs and patches (including negative coordinates), after `cmd:font.glyph_paint` the absolute canvas position of every previously inked pixel (`bearing` plus image offset) is unchanged, the new ink is at the patch positions, `trim: true` leaves the smallest image holding the ink with the same placement, and a patch beyond 128 pixels is `err:font.invalid_glyph` with no change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.font_paint_case,
        holds(font.ink_positions_after(C) == font.reference_ink_positions(C)) & holds(font.trim_is_minimal(C)) & holds(font.oversize_code(C) == Err("font.invalid_glyph"))).
evidence := sampled(gen.FontPaintCase, 500).
```

#### AC-EDIT-171.2 — Region and sheet import
- **Criterion:** For 300 random cels in each colour mode, `cmd:font.glyph_from_region` makes ink exactly where the rule of §4 rule 2 says and trims to the ink bounds; `cmd:font.import_sheet` of a `cell_w` by `cell_h` grid assigns consecutive scalar values from `first` in row-major order, skips empty cells only when asked, and gives every glyph the same baseline.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.font_import_case,
        holds(font.region_glyph(C) == font.reference_region_glyph(C)) & holds(font.sheet_glyphs(C) == font.reference_sheet_glyphs(C))).
evidence := sampled(gen.FontImportCase, 300).
```

#### AC-EDIT-171.3 — Removal rules
- **Criterion:** Removing a glyph removes every kerning pair that names it and one undo restores glyph and pairs; removing the fallback glyph is `err:font.fallback_in_use`; the 16,385th glyph is `err:font.glyph_limit`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(font.remove_drops_pairs()) & holds(font.undo_restores_pairs()) & holds(font.remove_fallback_code() == Err("font.fallback_in_use")) & holds(font.glyph_limit_code() == Err("font.glyph_limit")).
evidence := [concrete, concrete, concrete, concrete].
```

### REQ-EDIT-172 — Metrics, spacing and kerning
- **Statement:** Metrics, per-glyph bearings and advances, tracking and kerning follow §2 and §3; every value is range-checked; metrics changes never move glyph images.
- **Priority:** must

#### AC-EDIT-172.1 — Ranges and independence
- **Criterion:** For 500 random metric and kerning edits, a value outside its range is `err:font.invalid_metrics` and changes nothing; an accepted `cmd:font.set_metrics` leaves every glyph value bit-identical; `value: 0` removes a kerning pair; the 65,537th pair is `err:font.kerning_limit`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.font_metrics_case,
        holds(font.metrics_result(C) == font.reference_metrics_result(C)) & holds(font.glyphs_unchanged(C))).
evidence := sampled(gen.FontMetricsCase, 500).
```

### REQ-EDIT-173 — Layout and rendering
- **Statement:** Layout follows §3: pen advance with bearings, tracking and kerning, line breaks, wrapping, fallback, integer scale; rendering paints scaled ink; `qry:font.measure` and `qry:font.render` agree.
- **Priority:** must

#### AC-EDIT-173.1 — Layout equals the reference
- **Criterion:** For 1,000 random fonts, texts (with U+000A, spaces and hyphens), scales 1 to 16, tracking and box widths, the placed glyphs, the extent and the rendered pixels equal an independent reference of §3 rules 1 to 4, the render's size equals the extent, and the same input twice gives equal output.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.font_layout_case,
        holds(font.placed(C) == font.reference_placed(C)) & holds(font.extent(C) == font.reference_extent(C)) & holds(font.rendered_hash(C) == font.reference_rendered_hash(C))).
evidence := sampled(gen.FontLayoutCase, 1000).
```

#### AC-EDIT-173.2 — Concrete layout
- **Criterion:** In a font with line height 8, ascent 6 and glyphs `A` (advance 5, image 4 by 6, bearings 0 and 6) and `V` (advance 5), tracking 1 and a kerning pair `(A, V)` of -2, the text "AV" at scale 1 places `A` at x 0 and `V` at x 4 (pen 0 + (5 + 1) - 2) and has extent width 9; at scale 2 the same text has extent width 18 and height 16.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(font.fixture_av_placed_x() == [0, 4]) & holds(font.fixture_av_width(1) == 9) & holds(font.fixture_av_width(2) == 18) & holds(font.fixture_av_height(2) == 16).
evidence := [concrete, concrete, concrete, concrete].
```

### REQ-EDIT-174 — Atlas and descriptor export
- **Statement:** `qry:font.atlas` follows §7: deterministic packing, the descriptor formats, scaling, page naming; the atlas is lossless for the glyph images and the descriptor lists every glyph, metric and kerning pair.
- **Priority:** must

#### AC-EDIT-174.1 — Atlas round trip
- **Criterion:** For 300 random fonts and options, unpacking each glyph from the pages at the descriptor's positions gives the glyph image scaled by `scale` exactly; the descriptor parsed back gives the font's metrics, bearings, advances and kerning times `scale`; packed rectangles do not overlap and lie inside their pages; the same call twice gives equal bytes; a glyph larger than the page is `err:font.atlas_too_large`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(300, "random bitmap fonts and atlas options"), "scales 1 to 4, paddings 0 to 4, power_of_two on and off"].
forward := qry:font.atlas(font, options).
backward := unpack_atlas(pages, descriptor).
expect := [glyph_images_equal_scaled == true, descriptor_values_equal_scaled == true, rectangles_disjoint_inside_pages == true, bytes_equal_on_repeat == true].
```

#### AC-EDIT-174.2 — BMFont text format
- **Criterion:** The descriptor of a fixture font with 3 glyphs and 1 kerning pair equals the expected file byte for byte (line order, attribute order, LF line ends), and parses with the reference BMFont text reader into the same values; the XML and JSON forms hold the same data.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := ["the fixture font with glyphs A, V and space and the kerning pair (A, V)", "options scale 1, padding 1, spacing 1, page 64"].
reference := bmfont_text_reader("1.1 text format").
expect := [descriptor_bytes_equal_expected == true, reader_values_equal_font == true, xml_values_equal_text_values == true, json_values_equal_text_values == true].
```

### REQ-EDIT-175 — Bitmap font from an outline font
- **Statement:** `cmd:font.from_outline` rasterises the charset with the text engine without antialiasing and builds a bitmap font whose glyph images equal what `cmd:draw.text` writes for each scalar value at that size and `antialias: false`.
- **Priority:** should

#### AC-EDIT-175.1 — Equals the Text tool
- **Criterion:** For 100 random bundled fonts, sizes 8 to 32 and charsets of printable ASCII, each glyph's ink pixels equal the pixels of `cmd:draw.text` of that single scalar value with `antialias: false` into an empty cel, at the position given by the glyph's bearings; the advance equals the scaled advance rounded up.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.font_outline_case,
        holds(font.glyph_ink(C) == font.draw_text_ink(C)) & holds(font.glyph_advance(C) == font.outline_advance(C))).
evidence := sampled(gen.FontOutlineCase, 100).
```

### INV-EDIT-170 — A glyph's image fits its declared size and the limits
- **Statement:** In every stored font each `Mono` glyph has `rows.len() == height * ceil(width / 8)` with unused bits zero, and every glyph, bearing and advance is inside its range.
- **Verification:** property

### INV-EDIT-171 — Layout and atlas are pure functions of the font
- **Statement:** `font.layout`, `font.render` and `qry:font.atlas` depend only on their arguments and the font.
- **Verification:** property

## Tests

### TEST-EDIT-170 — Library
- **Verifies:** AC-EDIT-170.1, INV-EDIT-170
- **Method:** property tests.

### TEST-EDIT-171 — Glyph editing
- **Verifies:** AC-EDIT-171.1, AC-EDIT-171.2, AC-EDIT-171.3
- **Method:** property and unit tests.

### TEST-EDIT-172 — Metrics
- **Verifies:** AC-EDIT-172.1
- **Method:** property test.

### TEST-EDIT-173 — Layout
- **Verifies:** AC-EDIT-173.1, AC-EDIT-173.2, INV-EDIT-171
- **Method:** property tests against an independent layout reference and a unit test of the fixture.

### TEST-EDIT-174 — Atlas
- **Verifies:** AC-EDIT-174.1, AC-EDIT-174.2
- **Method:** round-trip test and a conformance test against a BMFont reader.

### TEST-EDIT-175 — From outline
- **Verifies:** AC-EDIT-175.1
- **Method:** property test.

## Terms

- **Bitmap font** (`term:bitmap-font`): A project asset of glyph images with metrics, spacing and kerning, drawn at integer scales.
- **Glyph spacing** (`term:glyph-spacing`): The per-glyph bearings and advance, with the font's tracking and kerning pairs, that place glyphs on a line.

## Generated cases of the criteria

### type:EditFontLibrarySequence

- **Owner:** EDIT

```rust
pub struct EditFontLibrarySequence { pub project: Id<Project>, pub commands: Vec<FontCommand> }
```

### type:EditFontPaintCase

- **Owner:** EDIT

```rust
pub struct EditFontPaintCase { pub font: BitmapFont, pub scalar: u32, pub pixels: Vec<(i32, i32, bool)>, pub trim: bool }
```

### type:EditFontImportCase

- **Owner:** EDIT

```rust
pub struct EditFontImportCase { pub image: PixelBuffer, pub palette: Option<Palette>, pub rect: RasterRect, pub cell_w: u8, pub cell_h: u8, pub first: u32, pub skip_empty: bool }
```

### type:EditFontMetricsCase

- **Owner:** EDIT

```rust
pub struct EditFontMetricsCase { pub font: BitmapFont, pub metrics: FontMetrics, pub kerning: Vec<((u32, u32), i16)> }
```

### type:EditFontLayoutCase

- **Owner:** EDIT

```rust
pub struct EditFontLayoutCase { pub font: BitmapFont, pub text: String, pub scale: u8, pub tracking_extra: i16, pub box_width: Option<u32> }
```

### type:EditFontOutlineCase

- **Owner:** EDIT

```rust
pub struct EditFontOutlineCase { pub outline: FontRef, pub size_px: u16, pub scalar: u32 }
```
