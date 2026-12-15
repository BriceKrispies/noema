# Text tool and Insert Text

Owner: PXL (Part A). Identifiers: REQ-PXL-834 to REQ-PXL-838 and TEST-PXL-834 to TEST-PXL-838. Decisions: ADR-1181, ADR-1184.

pixel editor has a Text tool (key `T`, added in 1.3.11-beta1) and Edit > Insert Text. The documentation page (https://www.pixel-editor.org/docs/text-tool/, read 2026-12-12) lists the options of both: font (installed
fonts, or a font loaded from a file), size (some sizes scale to the pixel grid of the font), bold, italic, antialias, hinting and ligatures; for the tool also fill, stroke and stroke width (1.3.15), and the
colour is the foreground colour for the tool and a colour of its own for Insert Text. The release notes add that Insert Text places the text at the centre of the viewport (1.3.17.1). The pages say nothing
about an edit session, about how text is stored in a saved file, or about editing text after it is placed. Those points are Eidovra decisions below.

**Decisions of the owner, 2026-12-12, as recommended (ADR-1184).** Fonts: the four bundled fonts, plus fonts embedded in the project by an explicit import (section 7). Engine: a vendored pure-Rust fixed-point rasteriser written for the project, in the tree, with no third-party text dependency (section 4A). Source: the text is not kept; the command writes pixels only and stores no text record (section 4B).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.text_chars_min` | `1` | scalar values | `REQ-PXL-835` |
| `limit.text_chars_max` | `4096` | scalar values | `REQ-PXL-835` |
| `limit.text_size_min` | `1` | pixels | `REQ-PXL-834` |
| `limit.text_size_max` | `512` | pixels | `REQ-PXL-834` |
| `limit.text_stroke_min` | `1` | pixels | `REQ-PXL-834` |
| `limit.text_stroke_max` | `64` | pixels | `REQ-PXL-834` |
| `limit.text_area_max` | `4194304` | pixels | `REQ-PXL-835` |
| `limit.text_box_max` | `65536` | pixels | `REQ-PXL-835` |
| `limit.text_work_max` | `1073741824` | stroke sample tests (section 4A step 9) | `REQ-PXL-835` |
| `limit.font_embedded_max` | `4194304` | bytes of one embedded font file | `REQ-PXL-838` |
| `limit.fonts_per_project_max` | `16` | embedded fonts | `REQ-PXL-838` |
| `limit.font_glyphs_max` | `20000` | glyphs of one font (`maxp.numGlyphs`) | `REQ-PXL-838` |
| `limit.font_points_max` | `4000` | outline points of one glyph, composites expanded | `REQ-PXL-838` |
| `limit.font_composite_depth_max` | `4` | nesting of composite glyphs | `REQ-PXL-838` |
| `limit.font_lookups_max` | `256` | GSUB lookups read | `REQ-PXL-838` |
[checks: AC-PXL-835.7, AC-PXL-1500.1, AC-PXL-1500.2, AC-PXL-1500.3, AC-PXL-835.3]

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-834 | Text settings, ranges and defaults |
| Requirement | REQ-PXL-835 | `cmd:draw.text`: rendering rule, colours, antialias, placement, errors |
| Requirement | REQ-PXL-836 | The Text tool edit session and Insert Text |
| Requirement | REQ-PXL-838 | Font source: bundled fonts and fonts embedded in the project; unresolved fonts are refused |
| Command | cmd:draw.text | Render text into a cel |
| Query | qry:draw.text_preview | The pixel changes of a text command, without changing state |
| Command | cmd:text.font_import, cmd:text.font_remove | Embed a font in the project, remove an embedded font (section 7) |
| Query | qry:text.fonts | List the embedded fonts |
| Types | type:TextSettings, type:FontRef, type:EmbeddedFont, type:TextAnchor, type:TextDrawInput | Defined in section 2 and section 7 |
| Error | err:draw.text_empty, err:draw.text_too_long, err:draw.font_unavailable, err:text.font_invalid, err:text.font_too_large, err:text.font_limit, err:text.font_not_found | Defined in `errors.md` section 1.1 |

(REQ-PXL-837, the tool registry rows of the three tools added by ADR-1181, is defined in `navigation-picking.md` section 8.)

## 2. Data structures

### type:FontRef — Which font

- **Owner:** PXL

```rust
pub enum FontRef {
    Bundled(FontKey),             // one of the bundled fonts of frontend/design-system/tokens.md section 3.1; always available
    Embedded(ContentHash),        // a font stored in the project libraries (`Libraries.fonts`, section 7), by the BLAKE3-256 of its file bytes
    Bitmap(BitmapFontId),         // a bitmap font of `Project.bitmap_fonts` (`editor/non-destructive/pt-fonts.md` section 2); appended, variant index 2 (WG-6849 review)
}
```

There is no variant for a system font or for a font file read at draw time (decided by the owner 2026-12-12: output must not depend on the machine). The stored text of `Embedded` is the postcard encoding of DATA `serialization.md` section 2 with the variant index 1 (`Bundled` 0) and the 32 raw hash bytes.

A `Bundled` font resolves in every build, on every platform, to the same bytes (the manifest of `tokens.md` section 3.1 pins them). An `Embedded` font resolves to the bytes held in `Libraries.fonts` under that hash, on every platform. A font reference is data of the payload, so a stored command replays
with the font it named (ADR-0450). [checks: PC-C2-65, AC-PXL-1513.1, AC-PXL-1513.2, AC-PXL-1513.3]

### type:TextSettings — The options of the tool and of Insert Text

- **Owner:** PXL

The `text` field of `ToolSettings` (`colour.md` section 3). It is read only by the Text tool; Insert Text builds its own `TextSettings` from its dialog (section 6).

```rust
pub struct TextSettings {
    pub font: FontRef,          // default Bundled(InterRegular)
    pub size_px: u16,           // limit.text_size_min to limit.text_size_max; default 16
    pub bold: bool,             // default false
    pub italic: bool,           // default false
    pub antialias: bool,        // default true
    pub hinting: bool,          // default false: align glyph outlines to the pixel grid
    pub ligatures: bool,        // default true
    pub fill_on: bool,          // default true: the letters are solid
    pub stroke_on: bool,        // default false: the letters have an outline
    pub stroke_width: u8,       // limit.text_stroke_min to limit.text_stroke_max pixels; default 1
}
```

Validation (err:tool.setting_out_of_range from `cmd:tool.set_settings`, err:draw.invalid_settings from `cmd:draw.text`): `size_px` and `stroke_width` are inside their limits, and at least one of `fill_on` and
`stroke_on` is `true` (text with neither writes nothing, so it is not a valid setting). the pixel editor's "sizes marked with an asterisk scale to the pixel grid" is the hinting rule of section 4A step 4; this file does not mark sizes. [checks: PC-C2-66, AC-PXL-834.2, AC-PXL-835.8]

```noema text.settings
def text_settings.default :: text_settings.
text_settings.default := TextSettings(Bundled(InterRegular()), 16, false, false, true, false, true, true, false, 1).

def text.settings_invalid :: text_settings -> bool.
text.settings_invalid(S) :=
    size_px(S) < limit.text_size_min or size_px(S) > limit.text_size_max
    or stroke_width(S) < limit.text_stroke_min or stroke_width(S) > limit.text_stroke_max
    or ((\+ fill_on(S)) and (\+ stroke_on(S))).
```

### type:TextAnchor — Where the origin sits

- **Owner:** PXL

```rust
pub enum TextAnchor { TopLeft, Centre }
```

`TopLeft`: the origin is the top-left cell of the text image (the Text tool). `Centre`: the origin is the cell at the centre of the text image (Insert Text); section 4 step 6 gives the exact top-left cell.

### type:TextDrawInput — The payload

- **Owner:** PXL

```rust
pub struct TextDrawInput {
    pub target: DrawTarget,           // a cel or an override target, as StrokeInput.target
    pub text: String,                 // Unicode scalar values; U+000A separates lines; limit.text_chars_min to limit.text_chars_max
    pub settings: TextSettings,       // a snapshot, never read from the session
    pub fill_colour: PixelValue,      // in the sprite's mode (colour.md section 5); used when settings.fill_on
    pub stroke_colour: PixelValue,    // in the sprite's mode; used when settings.stroke_on
    pub origin: (i32, i32),           // a canvas cell, each coordinate in [-65536, 65536]
    pub anchor: TextAnchor,           // TopLeft: origin is the top-left cell of the text image; Centre: origin is its centre (section 4 step 6)
    pub box_width: Option<u32>,       // wrap width in pixels, 1 to limit.text_box_max; None wraps nothing
}
```

The boundary fills `settings` from `ToolSettings.text`, `fill_colour` from the foreground colour of the session, and `stroke_colour` from the foreground colour when `fill_on` is false and from the background
colour when both are on (Eidovra decision: the foreground is the colour the user sees as "the" colour; with both on, the outline needs a second colour and the background colour is the only other session
colour). Colours of other modes are converted at the boundary (ADR-0453). The core never reads the session. [checks: AC-PXL-1507.1, AC-PXL-1507.2, AC-PXL-1507.3, AC-PXL-1507.4, AC-PXL-1507.5, AC-PXL-1507.6]

## 3. Commands

### Where the command sits

`cmd:draw.text` is the variant `Text(TextDrawInput)` of `DrawCommand` (`fill-gradient-effects.md` section 1) and `qry:draw.text_preview` is the variant `TextPreview(TextDrawInput)` of `DrawQuery`
(`stroke-model.md` section 5).

### cmd:draw.text — Render text into a cel

- **Satisfies:** REQ-PXL-834, REQ-PXL-835, REQ-PXL-836, REQ-PXL-838
- **Gating:** REQ-PXL-040, REQ-PXL-043, REQ-PXL-049, REQ-PXL-051, REQ-PXL-834, REQ-PXL-835, REQ-PXL-836, REQ-PXL-838
- **Effects:** none
- **Limits:** limit.command_body_max, limit.text_chars_min, limit.text_chars_max, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max, limit.text_area_max
- **Payload:** `TextDrawInput` (type:TextDrawInput). The serialised body is limited to 4 MiB (`stroke-model.md` section 6).
- **Result:** `DrawReceipt` (`stroke-model.md` section 2).
- **Errors:** err:draw.payload_too_large, err:draw.text_empty, err:draw.text_too_long, err:draw.invalid_settings, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.target_not_found, err:draw.layer_locked, err:draw.layer_not_paintable, err:draw.font_unavailable, err:draw.work_limit_exceeded
- **Undo:** Undoable, one history entry for the whole text, with the cel growth of `stroke-model.md` section 4 step 9 in the same entry.
- **Surfaces:** Text tool commit (section 5) and Edit > Insert Text (section 6); MCP tool `draw.text`; CLI `eidovra draw text --input <file.json>`. The names follow the neighbours `draw.stroke`, `draw.fill`, `draw.gradient`.
[checks: PC-C2-67, PC-C2-68, PC-C2-70, PC-C2-71, PC-C2-72, PC-C2-73, PC-C2-74, AC-PXL-835.9, AC-PXL-835.10, AC-PXL-835.11, AC-PXL-835.12, AC-PXL-835.13]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.text_payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | `REQ-PXL-043` |
| 2 | `text.char_count(Payload) < limit.text_chars_min` | `err:draw.text_empty` | `REQ-PXL-835`, `AC-PXL-835.3` |
| 3 | `text.char_count(Payload) > limit.text_chars_max` | `err:draw.text_too_long` | `REQ-PXL-835`, `AC-PXL-835.3` |
| 4 | `text.payload_invalid(Payload, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max)` | `err:draw.invalid_settings` | `REQ-PXL-834`, `AC-PXL-835.3` |
| 5 | `target.is_cel(Target) and draw.text_colour_mismatch(State, Target, Payload)` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 6 | `target.is_cel(Target) and draw.text_palette_index_bad(State, Target, Payload)` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 7 | `target.is_cel(Target) and (\+ target.cel_target_exists(State, Target))` | `err:draw.target_not_found` | `REQ-PXL-040` |
| 8 | `target.is_cel(Target) and target.cel_layer_locked(State, Target)` | `err:draw.layer_locked` | `REQ-PXL-040` |
| 9 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | `REQ-PXL-040` |
| 10 | `text.font_missing(State, Payload)` | `err:draw.font_unavailable` | `REQ-PXL-838`, `AC-PXL-838.1` |
| 11 | `text.image_area(State, Payload) > limit.text_area_max` | `err:draw.work_limit_exceeded` | `REQ-PXL-835` |
| 12 | `true` | `ok(draw.text_applied_state(State, Payload), draw.text_receipt(State, Payload), [])` | `REQ-PXL-835`, `REQ-PXL-836` |

`text.char_count` is the number of Unicode scalar values of `text`. `text.payload_invalid(Payload, SizeMin, SizeMax, StrokeMin, StrokeMax, BoxMax)` holds when `size_px` or `stroke_width` is outside its limits, when neither `fill_on` nor `stroke_on` is set (the rule of type:TextSettings), when a coordinate of `origin` is outside
`[-65536, 65536]`, or when `box_width` is `Some(0)` or above `BoxMax`. The target rows are those of `cmd:draw.stroke` (`stroke-model.md` section 5, rows 6 to 10): the colour rows read `fill_colour`
when `fill_on` and `stroke_colour` when `stroke_on`. The font row follows the target rows so that a missing layer is reported before a missing font. `text.image_area` is the layout width times the layout
height of section 4 step 3, computed by the engine before any pixel is written. A text command that changes no pixel (all of it outside the canvas or the selection) still succeeds with the `Store` effect of
its history entry, as a stroke does (`stroke-model.md` section 8). [checks: PC-C2-75, AC-PXL-835.14, AC-PXL-835.15, AC-PXL-835.16, AC-PXL-835.17, AC-PXL-835.18, AC-PXL-835.19]

### qry:draw.text_preview — The pixel changes of a text command

- **Satisfies:** REQ-PXL-835, REQ-PXL-836
- **Gating:** REQ-PXL-042, REQ-PXL-043, REQ-PXL-835, REQ-PXL-836
- **Limits:** limit.command_body_max, limit.text_chars_min, limit.text_chars_max, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max, limit.text_area_max
- **Parameters:** `TextDrawInput`.
- **Result:** `DrawPreview` (`stroke-model.md` section 2): the same changes `cmd:draw.text` would make, capped at `limit.preview_changes_max`.
- **Errors:** err:draw.payload_too_large, err:draw.text_empty, err:draw.text_too_long, err:draw.invalid_settings, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.target_not_found, err:draw.layer_not_paintable, err:draw.font_unavailable, err:draw.work_limit_exceeded. These are the codes of `cmd:draw.text` except the locked-layer code, as `qry:draw.preview` returns those of `cmd:draw.stroke` except that one (`stroke-model.md` section 5). The result is capped at `limit.preview_changes_max` pixels (`stroke-model.md` section 6).
- **Surfaces:** the live preview of the edit session in the viewport; MCP tool `draw.text_preview`; CLI `eidovra draw text-preview --input <file.json>`.
[checks: PC-C2-76, PC-C2-77, PC-C2-78, PC-C2-79, PC-C2-80, AC-PXL-835.20, AC-PXL-835.21]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.text_payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | `REQ-PXL-043` |
| 2 | `text.char_count(Payload) < limit.text_chars_min` | `err:draw.text_empty` | `REQ-PXL-835` |
| 3 | `text.char_count(Payload) > limit.text_chars_max` | `err:draw.text_too_long` | `REQ-PXL-835` |
| 4 | `text.payload_invalid(Payload, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max)` | `err:draw.invalid_settings` | `REQ-PXL-834` |
| 5 | `target.is_cel(Target) and draw.text_colour_mismatch(State, Target, Payload)` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 6 | `target.is_cel(Target) and draw.text_palette_index_bad(State, Target, Payload)` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 7 | `target.is_cel(Target) and (\+ target.cel_target_exists(State, Target))` | `err:draw.target_not_found` | `REQ-PXL-040` |
| 8 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | `REQ-PXL-040` |
| 9 | `text.font_missing(State, Payload)` | `err:draw.font_unavailable` | `REQ-PXL-838` |
| 10 | `text.image_area(State, Payload) > limit.text_area_max` | `err:draw.work_limit_exceeded` | `REQ-PXL-835` |
| 11 | `true` | `ok(draw.text_preview_of(State, Payload))` | `REQ-PXL-042`, `REQ-PXL-835` |

## 4. Rendering rule

Text is rendered by a pure function of the payload and the font bytes: it reads no clock, no random source, no session and no system setting, and gives the same pixels on every platform (INV-PXL-001
extended to text). A text command runs the steps 1 (validate), 2 (resolve the target), 9 (clip) and 10 (commit) of `stroke-model.md` section 4, and replaces the steps 3 to 8 by these: [checks: PC-C2-81, AC-PXL-835.22]

1. **Face.** The face is the one face of the font file (each bundled font and each embedded font is one face). `bold` and `italic` are applied by the engine as synthetic styles when the file does not already have them (section 4A steps 5 and 6).
2. **Layout.** The text is split at U+000A into lines. With `box_width = Some(W)`, a line is broken at the last break opportunity that keeps it within `W` pixels (a line with no opportunity is broken between
   scalar values); with `None` no line is broken. The layout has a width, a height and the glyph positions, computed by section 4A steps 1 to 3 and 7. The `ligatures` switch enables or disables ligature substitution (step 3) and `hinting` is step 4.
3. **Image size.** The text image is the layout box grown on every side by `stroke_width` pixels when `stroke_on` (the band straddles the outline: half of it lies outside the letter) and by 0 otherwise. Its
   width `Wi` and height `Hi` satisfy `Wi * Hi <= limit.text_area_max` (row 11 of the decision table).
4. **Coverage.** The engine produces two images of `Wi * Hi` values in `0..=255`: the fill coverage (the letter interior, 0 when `fill_on` is false) and the stroke coverage (the band of width
   `stroke_width` centred on the glyph outline, 0 when `stroke_on` is false), by section 4A steps 8 and 9. The fill coverage of a pixel is the exact area share of the glyph that the pixel holds when `antialias` is true; the stroke
   coverage is the share of 256 sample points of the pixel inside the band.
5. **Aliased edge.** When `antialias` is false, every coverage `c` becomes `text.snap_coverage(c)`: 255 when `c >= 128`, otherwise 0 (Eidovra decision: the threshold of the alpha-threshold rule of
   `ink-modes.md` type:TextDrawInput). When the sprite is Indexed the same snapping is implied by the Indexed rules of the ink.
6. **Placement.** The top-left cell of the image is `origin` for `TopLeft`, and `text.top_left(Centre, origin, Wi, Hi)` for `Centre`: `(origin.x - Wi / 2, origin.y - Hi / 2)` with integer division of
   non-negative operands (so an odd size puts the extra pixel right and below the centre).
7. **Write.** For each pixel of the image in row-major order (row outer, column inner), first the fill pass then the stroke pass over the whole image (so the stroke is drawn over the fill): every pixel whose
   coverage is greater than 0 is one `ink_apply` (`ink-modes.md` section 2) with `ink = Simple`, `src` the pass colour and `a8` the coverage, then the clip of step 9. The ink is always `Simple`:
   `ToolSettings.ink` is ignored by Text, and so are the brush, the dynamics and the symmetry (the Text tool has no brush, no dynamics and does not mirror: Eidovra decision, because pixel editor documents none
   of them for text).
[checks: PC-C2-82, PC-C2-83, AC-PXL-1502.1, AC-PXL-1503.1, AC-PXL-1501.1, AC-PXL-1503.2, AC-PXL-1504.1, AC-PXL-1505.1, AC-PXL-1505.2]

## 4A. The text engine (decided by the owner 2026-12-12: vendored, pure Rust, fixed point)

The engine is the crate `eidovra-text`, written for the project and vendored in the tree: pure Rust, no `unsafe`, no floating point, no third-party dependency, no clock, no thread, no system call. Every quantity is an integer; `fx` is a signed 64-bit integer holding a value times 65536 (16.16). "Half up" is `div_floor(2 * n + d, 2 * d)` of `n / d`, with the floor division of integers (toward negative infinity). `isqrt` is the integer square root (the largest `r` with `r * r <= n`). The steps are the reference; an implementation may be faster only if its output bytes are identical. [checks: PC-C2-84, PC-C2-85, PC-C2-86, AC-PXL-1500.4]

1. **Font parse.** The file is a TrueType font with `glyf` outlines (an OpenType font with CFF outlines, a collection and a variable font are refused with `err:text.font_invalid`). Tables read: `head` (unitsPerEm `U`, 16 to 16384, `macStyle`, `indexToLocFormat`), `maxp`, `hhea` (ascender `A`, descender `D`, lineGap `G`), `hmtx`, `cmap` (formats 4 and 12; platform 0, or platform 3 encodings 1 and 10), `loca`, `glyf` (simple and composite glyphs; composite components use `ARGS_ARE_XY_VALUES` integer offsets; scaled and point-matching components are refused), `OS/2` (`usWeightClass`, `sxHeight`, `sCapHeight`; an absent `usWeightClass` is 400, an absent `sxHeight` is `U / 2` and an absent `sCapHeight` is `7 * U / 10`, both rounded down; ADR-1643 item 13), and `GSUB` (step 3). Every offset and length is checked against the file; a violation or a missing required table is `err:text.font_invalid`, and a `limit.font_*` exceeded is `err:text.font_limit`. The parse reads no other byte.
2. **Scale.** For a font size `S` pixels the scale of a coordinate `v` in font units is `fx(v) = div_floor(2 * v * S * 65536 + U, 2 * U)`; a glyph advance is scaled the same way. The font's y axis points up and the layout flips it: the baseline of line `n` (0 based) is at pixel row `n * L + asc`, with `asc = div_floor(2 * A * S + U, 2 * U)` and the line height `L = div_floor(2 * (A - D + G) * S + U, 2 * U)` (D is negative), both whole pixels.
3. **Shaping.** Each scalar value maps to a glyph through `cmap` (an unmapped value, and any control character other than U+000A, is glyph 0, `.notdef`). There is no kerning, no mark positioning and no script shaping. With `ligatures` true the glyph run of a line goes through the `liga` feature of the `GSUB` script `DFLT` or `latn` (default language system), lookups of type 4 (ligature substitution) and type 7 wrapping type 4, in lookup index order, each lookup left to right, the first listed ligature that matches winning, at most `limit.font_lookups_max` lookups; with `ligatures` false the run is unchanged. The pen advances by the scaled advance of each glyph in fx, so text sits at sub-pixel positions unless step 4 applies.
4. **Hinting.** Off by default (`hinting` is false). When on: the pen position of each glyph and each advance is rounded to whole pixels (half up), and every outline y coordinate is multiplied by `Ky = div_floor(round_half_up(Hc) * 65536, Hc)`, where `Hc = fx(sCapHeight)` (when `Hc` is 0 or less than 65536, `Ky = 65536`), so the cap height lands on a whole pixel. Nothing else is adjusted.
5. **Synthetic bold.** Applied when `bold` is true and `OS/2.usWeightClass < 700`. Every outline point moves to the left of its contour direction (away from the fill: TrueType fills to the right of the direction, for outer contours and counters alike) by `e = max(8192, div_floor(2 * S * 65536 + 48, 96))` fx (`S / 48` pixels, at least 1/8 pixel). With `u1` the unit vector of the edge into the point and `u2` that of the edge out of it (each `(dx * 65536 / len, dy * 65536 / len)` with `len = isqrt(dx * dx + dy * dy)`; an edge of length 0 uses the other edge's vector), the displacement is the left normal of `u1 + u2` (the left normal of `(x, y)` is `(-y, x)`) scaled to length `e` and divided by the cosine of the half-angle, that division limited to a factor of 2 (miter limit). Each glyph advance grows by `2 * e`, so stems thicken by `S / 24` pixels in total.
6. **Synthetic italic.** Applied when `italic` is true and `head.macStyle` bit 1 is clear: after bold, every point `(x, y)` (y up, in fx) becomes `(x + div_floor(2 * y * 3 + 16, 32), y)`, a shear of 3/16 (about 10.6 degrees) about the baseline. Advances do not change.
7. **Layout.** A line's width is the sum of its advances, rounded up to a whole pixel; trailing U+0020 do not count. Break opportunities for `box_width` are after U+0020 and after U+002D; a line with none is broken before the scalar value that would exceed `W`, and at least one scalar value stays on a line. The layout width is the greatest line width and the layout height is `lines * L`; lines are left aligned at x 0.
8. **Fill coverage.** Each contour is flattened to a closed polygon in fx: an on-curve point is a vertex; a quadratic segment `(p0, p1, p2)` (an implied on-curve point sits at the midpoint of two consecutive off-curve points, half up) becomes `n = 1 + min(15, isqrt(d >> 12))` pieces with `d = max(|x0 - 2 * x1 + x2|, |y0 - 2 * y1 + y2|)`, the vertex `i = 1..n` being `div_floor(2 * ((n - i)^2 * p0 + 2 * i * (n - i) * p1 + i^2 * p2) + n^2, 2 * n^2)` per axis. The polygons of all glyphs, translated to their pen positions, are rasterised by signed-area accumulation: each edge adds the exact signed area and cover it has in every pixel it crosses (the edge clipped at pixel boundaries, areas by the trapezoid rule, in i64 units of 1/65536 pixel); the accumulated value of a pixel is the running sum along its row, and the fill coverage is `min(255, div_floor(2 * |acc| * 255 + 65536, 131072))`. This is the non-zero rule for non-overlapping contours and clamps overlaps.
9. **Stroke coverage.** The stroke is the set of points within `W / 2` pixels (`W = stroke_width`) of any edge of the flattened polygons of step 8 (after steps 4 to 6); joins and caps are therefore round. For each pixel within `W / 2 + 1` pixels of an edge, the 256 sample points are the centres of the 16 by 16 sub-cells of the pixel, at fx offsets `(2 * i + 1) * 2048` from the pixel corner; a sample counts when its squared distance to the nearest edge (the exact point to segment distance, in i128 fx arithmetic) is at most `(W * 32768)^2`. The stroke coverage is `div_floor(2 * count * 255 + 256, 512)`. The number of sample-to-edge tests is computed before the work; above `limit.text_work_max` the command is refused with `err:draw.work_limit_exceeded`, as is a layout above `limit.text_area_max` pixels.
10. **Aliasing.** With `antialias` false each coverage goes through `text.snap_coverage` (step 5 of section 4); the engine itself always produces the anti-aliased values.
[checks: PC-C2-87, AC-PXL-1500.5, AC-PXL-1500.6, AC-PXL-1500.7, AC-PXL-1500.8, AC-PXL-1500.9, AC-PXL-1500.10, AC-PXL-1500.12, AC-PXL-1500.13, AC-PXL-1500.14, AC-PXL-1501.2, AC-PXL-1501.3, AC-PXL-1501.4, AC-PXL-1501.5, AC-PXL-1501.6, AC-PXL-1501.7, AC-PXL-1501.8, AC-PXL-834.3, AC-PXL-1501.9, AC-PXL-1501.10, AC-PXL-1502.2, AC-PXL-1502.3, AC-PXL-1502.4, AC-PXL-1502.5, AC-PXL-1502.6, AC-PXL-1502.7, AC-PXL-1503.3, AC-PXL-1503.4, AC-PXL-1503.5, AC-PXL-1504.2, AC-PXL-1504.3, AC-PXL-1504.4, AC-PXL-1504.5, AC-PXL-1504.6, AC-PXL-1504.7, AC-PXL-1504.8, AC-PXL-1504.9]

The pixels are a pure function of the payload and the font bytes (INV-PXL-001): there is no float, no hash order and no platform call. [checks: PC-C2-88, AC-PXL-1500.11]

## 4B. The text is not kept (decided by the owner 2026-12-12: pixels only)

The text that produced pixels is not stored. `cmd:draw.text` writes pixels into the cel and adds no record to the document, the cel, the sprite or the project: the saved form of a sprite after a text command is exactly the saved form of the same pixel change, and there is no re-edit gesture and no text layer (the pixel editor pages document none). The history keeps the command and its payload as it keeps every command (ADR-0450), which is a replay record and not a document field. A later change of the engine or a font therefore never changes the pixels of a saved sprite. No new saved bytes follow from this section. [checks: PC-C2-89, AC-PXL-1509.1, AC-PXL-1509.2, AC-PXL-1509.3, AC-PXL-836.3]

```noema text.rules
def text.snap_coverage :: u8 -> u8.
text.snap_coverage(C) := ( C >= 128 -> 255 ; 0 ).

def text.top_left :: text_anchor -> (int, int) -> int -> int -> (int, int).
text.top_left(Anchor, Origin, W, H) :=
    case(Anchor, [ TopLeft() => Origin, Centre() => (fst(Origin) - W / 2, snd(Origin) - H / 2) ]).

def text.stroke_margin :: text_settings -> int.
text.stroke_margin(S) := ( stroke_on(S) -> stroke_width(S) ; 0 ).

def text.image_size :: int -> int -> text_settings -> (int, int).
text.image_size(LayoutW, LayoutH, S) := (LayoutW + 2 * text.stroke_margin(S), LayoutH + 2 * text.stroke_margin(S)).
```

## 5. The Text tool edit session

The session is UI state: the core never holds a half-typed text (ADR-0477 for the floating paste, ADR-1184). Only `cmd:draw.text` changes the document. The states and transitions, in the form of
`navigation-picking.md` section 4A: [checks: PC-C2-90, AC-PXL-1506.1, AC-PXL-1506.2]

| State | Event | Next state | Effect |
|---|---|---|---|
| Idle | press on the canvas | Dragging | `anchor_pt = cell(press)`; the box is the empty rectangle at the press |
| Dragging | move | Dragging | the box is the rectangle from `anchor_pt` to the pointer; its width is the candidate `box_width` |
| Dragging | release with a box narrower than 2 canvas pixels | Editing | `box_width = None` (a click) |
| Dragging | release with a box at least 2 canvas pixels wide | Editing | `box_width = Some(width)` |
| Editing | text input | Editing | the characters are inserted at the caret; the viewport shows `qry:draw.text_preview` |
| Editing | `Enter` | Editing | inserts U+000A |
| Editing | `Mod+Enter` | Idle | send `cmd:draw.text` with the whole text, `anchor = TopLeft`, `origin` the top-left of the box (a click: the press cell) |
| Editing | press outside the box on the canvas | Idle | send `cmd:draw.text`, then the press begins a new session at once (Dragging) |
| Editing | non-temporary tool switch request | Idle | send `cmd:draw.text` (the typed text is never lost by a tool change) |
| Editing | `Escape` | Idle | cancel; no command |
| Editing | temporary switch of `navigation-picking.md` section 5.2 (Alt, Space, Ctrl) | Editing | the session is suspended and resumes when the switch is released |
| Editing | the text is empty at a commit event | Idle | no command (an empty session is cancelled, not an error) |
[checks: text-tool-cancel#escape-commits-nothing, AC-PXL-1506.3, AC-PXL-1506.4, AC-PXL-1506.5, AC-PXL-1506.6, AC-PXL-1506.7, AC-PXL-1506.8, AC-PXL-1506.9]

While the state is Editing the resolver treats the session as a focused text field (`shortcuts/index.md` type:TextSettings): text keys win and no shortcut fires. The caret movement, selection and deletion
inside the text are those of the platform text-input widget (`frontend/components/controls.md`); the core does not model them. The ToolSettings of the tool can change during the session; the preview and
the commit use the values at the time of the event. An empty text ends the session without error, because the user did not ask for anything. [checks: PC-C2-91, AC-PXL-1506.10, AC-PXL-1506.11]

Eidovra decisions of this section, as the pages are silent: the session states, the drag that sets a wrapping width, `Mod+Enter` as the commit key (plain `Enter` is a new line, as in a text box), `Escape` as
cancel, and that a non-temporary tool switch commits.

## 6. Insert Text

Edit > Insert Text opens a dialog with the options that Insert Text shares with the tool (font, size, bold, italic, antialias, hinting, ligatures), a colour of its own and a text field, and no fill, stroke
or stroke width. Its command is `cmd:draw.text` with: [checks: AC-PXL-1508.1]

- `settings`: the dialog's values, `fill_on` true, `stroke_on` false, `stroke_width` 1;
- `fill_colour`: the dialog's colour in the sprite's mode; `stroke_colour`: the same value (unused);
- `anchor`: `Centre`, and `origin`: the cell at the centre of the viewport, the visible canvas rectangle's centre `cell(centre of the visible rectangle)` (release notes 1.3.17.1);
- `box_width`: `None`; `target`: the active cel of the active layer and frame, as every drawing command.
[checks: AC-PXL-1508.2, AC-PXL-1508.3, AC-PXL-1508.4, AC-PXL-1508.5]

The dialog's OK sends one `cmd:draw.text`; Cancel sends nothing. pixel editor pastes the text as a floating image that can still be moved; here the paste is atomic (ADR-0477), and the user moves the result with
`cmd:transform.move` of the selection that the text's bounds give: `cmd:draw.text` does not change the selection (Eidovra decision). [checks: AC-PXL-1508.6]

The dialog is the parameter form of the command (`ModalKind::ParameterForm { command: cmd:draw.text }`, `frontend/application-shell/types.md`, type:ModalState), restricted to the fields above that the dialog supplies; the shell
fills the other payload fields as this section states. The menu row is `ui:menu.edit.insert_text` (`frontend/application-shell/menus-file-edit-view-image-layer-select.md` section 2, no default chord: the pixel editor's
page names none). Its elements: [checks: PC-C2-93, PC-C2-94, PC-C2-95, AC-PXL-1508.7]

| ID | Control | Effect |
|---|---|---|
| `ui:modal.insert_text` | The modal; focus order: Text, Font, Size, Bold, Italic, Antialias, Hinting, Ligatures, Color, OK, Cancel | closing it with `Escape`, the close box or a click on the backdrop is the same as Cancel |
| `ui:modal.insert_text.ok` | Button `OK`, disabled while the text is empty | `cmd:ui.modal_close { outcome: Confirm }`, then one `cmd:draw.text` |
| `ui:modal.insert_text.cancel` | Button `Cancel` | `cmd:ui.modal_close { outcome: Cancel }`; no drawing command |
[checks: AC-PXL-1508.8, AC-PXL-1508.9]

**Text table: ui:modal.insert_text.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `true` | `"Insert Text"` | `-` | `REQ-PXL-836` |
| 2 | `true` | `"Font"` | `-` | `REQ-PXL-836` |
| 3 | `true` | `"Size"` | `-` | `REQ-PXL-836` |
| 4 | `true` | `"Bold"` | `-` | `REQ-PXL-836` |
| 5 | `true` | `"Italic"` | `-` | `REQ-PXL-836` |
| 6 | `true` | `"Antialias"` | `-` | `REQ-PXL-836` |
| 7 | `true` | `"Hinting"` | `-` | `REQ-PXL-836` |
| 8 | `true` | `"Ligatures"` | `-` | `REQ-PXL-836` |
| 9 | `true` | `"Color"` | `-` | `REQ-PXL-836` |
| 10 | `true` | `"Text"` | `-` | `REQ-PXL-836` |
| 11 | `true` | `"OK"` | `-` | `REQ-PXL-836` |
| 12 | `true` | `"Cancel"` | `-` | `REQ-PXL-836` |

The labels are those of the pixel editor's option names on the Text Tool page; the row numbers are the controls in the order of the focus list above, the title first.

## 7. Font source (REQ-PXL-838)

Decided by the owner 2026-12-12 as recommended: the bundled fonts plus fonts embedded in the project by an explicit import; no system font and no file read at draw time.

### type:EmbeddedFont — A font stored in the project

- **Owner:** PXL

```rust
pub struct EmbeddedFont {
    pub family: String,        // 1 to 64 Unicode scalar values: the `name` table family (id 1) of the file, else the text "Imported font"; display only
    pub bytes: Vec<u8>,        // the font file, 1 to limit.font_embedded_max bytes, parsed by section 4A step 1 at import
}
// Libraries (data-model/project-document.md) gains the last field:
//     pub fonts: OrdMap<ContentHash, EmbeddedFont>,   // PXL: the key is the BLAKE3-256 of `bytes`; at most limit.fonts_per_project_max entries
```

The saved form is a content-hash keyed entry: the key is the BLAKE3-256 of the file bytes and the value is the postcard encoding (DATA `serialization.md` section 2) of `EmbeddedFont` (a varint-length NFC string, then a varint-length byte string). Importing the same bytes twice is one entry. A load that finds an entry whose key is not the hash of its bytes, or bytes that fail the parse of section 4A step 1, rejects the project as corrupt. The field is project scope like every field of `Libraries` (`persistence/library-scope.md`), so both commands below are `ProjectEdit` commands (`persistence/history-undo.md` §2.1): any actor that holds their project-scope grant may issue them, and each is one project undo step. [checks: PC-C2-96, AC-PXL-1511.1, AC-PXL-1511.2, AC-PXL-1511.3, AC-PXL-1511.4, AC-PXL-1511.5, AC-PXL-1511.6, AC-PXL-1511.7]

### cmd:text.font_import — Embed a font in the project

- **Satisfies:** REQ-PXL-838
- **Gating:** REQ-PXL-040, REQ-PXL-043, REQ-PXL-838
- **Effects:** none
- **Limits:** limit.font_embedded_max, limit.fonts_per_project_max, limit.font_glyphs_max, limit.font_points_max, limit.font_composite_depth_max, limit.font_lookups_max
- **Payload:** `{ project: Id<Project>, bytes: Vec<u8> }`. The bytes reach the payload from the host font port (the file picker of the host with the extension `.ttf`; a drop of such a file is a pick); the core never reads a file by itself.
- **Result:** `{ hash: ContentHash }`, the value of `FontRef::Embedded` to use.
- **Errors:** err:text.font_too_large (empty, or more than `limit.font_embedded_max` bytes), err:text.font_invalid (the parse of section 4A step 1 fails), err:text.font_limit (a `limit.font_*` is exceeded, or the project holds `limit.fonts_per_project_max` fonts and this one is new), err:permission.denied
- **Undo:** Undoable, one history entry; undo removes the entry unless it was already present.
- **Surfaces:** the font field of the Text tool options and of ui:modal.insert_text ("Add font file"); MCP tool `text_font_import`; CLI `eidovra text font-import <file.ttf>`.
[checks: PC-C2-97, PC-C2-98, PC-C2-99, PC-C2-100, AC-PXL-1510.1, AC-PXL-1510.2, AC-PXL-1510.3, AC-PXL-1510.4, AC-PXL-1510.5, AC-PXL-1510.6, AC-PXL-1510.7, AC-PXL-1510.8, AC-PXL-1510.9, PC-C2-101, PC-C2-102, PC-C2-103, PC-C2-104, PC-C2-105, AC-PXL-1512.1, AC-PXL-1512.2, AC-PXL-1512.3, AC-PXL-1512.4, AC-PXL-1512.5, PC-C2-106, PC-C2-107, PC-C2-108, PC-C2-109, AC-PXL-1512.8, AC-PXL-1512.9]

| # | When | Outcome |
|---|---|---|
| 1 | `len(Bytes) == 0 or len(Bytes) > limit.font_embedded_max` | `err:text.font_too_large` |
| 2 | `text.font_parse_fails(Bytes)` | `err:text.font_invalid` |
| 3 | `text.font_over_limit(Bytes) or ((\+ text.font_present(State, Bytes)) and text.font_count(State) >= limit.fonts_per_project_max)` | `err:text.font_limit` |
| 4 | `true` | `ok(text.font_imported_state(State, Bytes), text.font_hash(Bytes), [])` |

### cmd:text.font_remove — Remove an embedded font

- **Satisfies:** REQ-PXL-838
- **Gating:** REQ-PXL-040, REQ-PXL-838
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, hash: ContentHash }`
- **Result:** `unit`
- **Errors:** err:text.font_not_found, err:permission.denied
- **Undo:** Undoable, one history entry.
- **Surfaces:** the font list of the tool options; MCP tool `text_font_remove`; CLI `eidovra text font-remove <hash>`.

| # | When | Outcome |
|---|---|---|
| 1 | `\+ text.font_present_hash(State, Hash)` | `err:text.font_not_found` |
| 2 | `true` | `ok(text.font_removed_state(State, Hash), unit, [])` |

A removal is allowed while commands of the history name the font: a later `cmd:draw.text` that names it returns `err:draw.font_unavailable`, and undoing the removal restores the font. [checks: AC-PXL-1512.6, AC-PXL-1512.7]

### qry:text.fonts — List the embedded fonts

- **Satisfies:** REQ-PXL-838
- **Gating:** REQ-PXL-042, REQ-PXL-838
- **Parameters:** `{ project: Id<Project> }`
- **Result:** the entries in key order, each `{ hash, family, size }`
- **Errors:** none
- **Surfaces:** the font list of the tool options and ui:modal.insert_text; MCP tool `text_fonts`; CLI `eidovra text fonts`.

### Rules

1. A `Bundled` font is always available (`text.font_missing` is false for it). An `Embedded` font is available exactly when `Libraries.fonts` of the project holds its hash.
2. A reference that no longer resolves (an embedded font that was removed) is `err:draw.font_unavailable`, with no state change. The core never substitutes another font silently, because a substitute would change the pixels of a replayed command.
3. Font bytes enter the application only through `cmd:text.font_import`, from the host's font port; the core never reads a system font or a file on its own initiative, and a command payload cannot carry a path. The engine runs in the sandbox and parses an untrusted file under the limits at the head of this file.
4. The same payload and the same font bytes give the same pixels on every platform (INV-PXL-001 for text).
[checks: PC-C2-110, AC-PXL-1513.4, AC-PXL-1513.5, AC-PXL-1513.6, AC-PXL-1513.7, AC-PXL-1513.8, AC-PXL-1513.9, AC-PXL-838.1]

## 8. Acceptance criteria

### REQ-PXL-834 — Text settings, ranges and defaults

- **Statement:** `ToolSettings.text` holds the options of type:TextSettings; a value outside the ranges of type:TextSettings is refused with err:tool.setting_out_of_range; a new session holds the defaults of `colour.md` section 4.
- **Priority:** must

```noema fixture.text
def fixture.text_input :: fixture_sprite -> str -> text_settings -> (i32, i32) -> text_anchor -> option(u32) -> text_draw_input.
fixture.text_input(F, Text, Settings, Origin, Anchor, Box) :=
    TextDrawInput(fixture.target(F), Text, Settings, Rgba(Rgba8(0, 0, 0, 255)), Rgba(Rgba8(255, 0, 0, 255)), Origin, Anchor, Box).

def fixture.text_input_colours :: fixture_sprite -> str -> text_settings -> pixel_value -> pixel_value -> (i32, i32) -> text_anchor -> option(u32) -> text_draw_input.
fixture.text_input_colours(F, Text, Settings, Fill, Stroke, Origin, Anchor, Box) :=
    TextDrawInput(fixture.target(F), Text, Settings, Fill, Stroke, Origin, Anchor, Box).

def fixture.text_rgba :: fixture_sprite -> text_draw_input -> text_draw_input.
fixture.text_rgba(F, P) :=
    TextDrawInput(fixture.target(F), text(P), settings(P), Rgba(Rgba8(0, 0, 0, 255)), Rgba(Rgba8(255, 0, 0, 255)), origin(P), anchor(P), box_width(P)).

def fixture.text_of :: fixture_sprite -> text_draw_input -> text_draw_input.
fixture.text_of(F, P) :=
    TextDrawInput(fixture.target(F), text(P), settings(P), fill_colour(P), stroke_colour(P), origin(P), anchor(P), box_width(P)).

def fixture.text_antialias :: text_draw_input -> bool -> text_draw_input.
fixture.text_antialias(P, A) :=
    TextDrawInput(target(P), text(P),
        TextSettings(font(settings(P)), size_px(settings(P)), bold(settings(P)), italic(settings(P)), A, hinting(settings(P)), ligatures(settings(P)), fill_on(settings(P)), stroke_on(settings(P)), stroke_width(settings(P))),
        fill_colour(P), stroke_colour(P), origin(P), anchor(P), box_width(P)).

def fixture.text_tool_settings :: text_settings -> tool_settings.
fixture.text_tool_settings(S) :=
    ToolSettings(Text(), BrushChoice(BuiltIn(BuiltInBrush(Round(), 1, 0.0)), PaintBrush()), Simple(), false, [], 10, 0, true, Layer(), Linear(), 0.0,
        DynamicsSettings(Dynamic(None(), 0.0, 1.0, 1.0, 1.0), Dynamic(None(), 0.0, 1.0, 0.0, 0.0), Dynamic(None(), 0.0, 1.0, 1.0, 1.0), Dynamic(None(), 0.0, 1.0, 0.0, 1.0)),
        true, 0, S, Rgb(), AllLayers(), false, Four(), false, NoDither(), 255).

def fixture.sprite_with_layer :: sprite_size -> color_mode -> layer_kind -> layer_flags -> fixture_sprite.
fixture.sprite_with_layer(Size, Mode, Kind, Flags) :=
    F0 is fixture.sprite(Size, Mode),
    Above is fx.above(layer(F0)),
    S1 is fx.next(cmd:layer.create(document(F0), sprite(F0), Kind, LayerName("Target"), Above, Flags, 255, Normal(), fx.replica, state(F0))),
    L is fx.created_layer(cmd:layer.create.result(document(F0), sprite(F0), Kind, LayerName("Target"), Above, Flags, 255, Normal(), fx.replica, state(F0))),
    FixtureSprite(S1, document(F0), sprite(F0), frame(F0), L, [L]).

def fixture.sprite_removed_layer :: sprite_size -> color_mode -> fixture_sprite.
fixture.sprite_removed_layer(Size, Mode) :=
    F0 is fixture.sprite(Size, Mode),
    S1 is fx.next(cmd:layer.delete(document(F0), sprite(F0), layer(F0), state(F0))),
    FixtureSprite(S1, document(F0), sprite(F0), frame(F0), layer(F0), [layer(F0)]).
```

#### AC-PXL-834.1 — Ranges and defaults

- **Criterion:** For each of the four violations (size 0, size 513, stroke width 0, stroke width 65) and for fill and stroke both off, `cmd:tool.set_settings` of the Text tool returns err:tool.setting_out_of_range; the values size 1, size 512, stroke width 1, stroke width 64 and either of fill or stroke on are accepted; and the default `TextSettings` of a new session equals `text_settings.default`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, text_settings,
        holds(text.settings_invalid(S))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  cmd:tool.set_settings(project(F), fixture.text_tool_settings(S), state(F)) == Err("tool.setting_out_of_range"))))
    & all(S, text_settings,
        holds((\+ text.settings_invalid(S)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_settings(project(F), fixture.text_tool_settings(S), state(F))) == "")))
    & holds(text(fx.settings(fx.fresh, Text())) == text_settings.default).
evidence := [universal, universal, concrete].
```

#### AC-PXL-834.2 — Settings outside the ranges
- **Criterion:** `cmd:tool.set_settings` of the Text tool with `size_px` below limit.text_size_min (1) or above limit.text_size_max (512), or with `stroke_width` below limit.text_stroke_min (1) or above limit.text_stroke_max (64), returns err:tool.setting_out_of_range. Fails when such a setting is accepted or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, text_settings,
        holds(size_px(S) < limit.text_size_min or size_px(S) > limit.text_size_max
              or stroke_width(S) < limit.text_stroke_min or stroke_width(S) > limit.text_stroke_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  cmd:tool.set_settings(project(F), fixture.text_tool_settings(S), state(F)) == Err("tool.setting_out_of_range")))).
evidence := universal.
```

#### AC-PXL-834.3 — Hinting is off by default
- **Criterion:** The default `TextSettings` of a new session has `hinting` false, so a caller that does not ask for hinting gets hinting off. Fails when the default `TextSettings` has `hinting` true.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(hinting(text_settings.default) == false).
evidence := concrete.
```

### REQ-PXL-835 — Rendering rule

- **Statement:** `cmd:draw.text` writes the text image of section 4 at the placement of step 6, with the Simple ink, one application per covered pixel in the order of step 7; an aliased edge is the threshold of step 5; the refusals are the rows of its decision table.
- **Priority:** must

#### AC-PXL-835.1 — Golden rendering

- **Criterion:** For the text "Hello" and the text "Hi\nyo" (two lines) in the bundled `InterRegular` at sizes 8, 12 and 16, with antialias on and off, with fill only, stroke only (width 1) and both (width 2), on an RGBA sprite of 64 × 32 pixels, the written cels equal the golden images of TEST-PXL-835 with zero differing pixels. Each golden is the 8,192 bytes (64 * 32 * 4, row-major RGBA8) of the cel after the command; the pixel rule is the engine of section 4A with the ink and write order of section 4, and the golden is pinned by its BLAKE3-256 hash in `tests/golden/text/MANIFEST.toml` (section 9). Zero differing pixels means the bytes and the hash equal the manifest.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("RGBA sprite 64 x 32, one image layer, one frame, an empty transparent cel"), fixture("texts Hello and Hi newline yo; bold false, italic false, hinting false, ligatures true, box_width None"), fixture("font InterRegular bundled, anchor TopLeft, origin (2, 2)"), fixture("sizes 8, 12, 16"), fixture("antialias on and off"), fixture("fill only (fill colour 0 0 0 255); stroke only width 1 (stroke colour 255 0 0 255); fill and stroke width 2 (fill colour 0 0 0 255, stroke colour 255 255 255 255)")].
golden := "TEST-PXL-835".
tolerance := exact.
do := [call("cmd:draw.text", each_combination)].
expect := [cel_pixels == golden_pixels(combination), blake3(cel_bytes) == manifest_hash(combination), history_entries_added == 1].
```

#### AC-PXL-835.6 — The engine steps

- **Criterion:** The integer functions of section 4A equal an independent reference: the scale of step 2 (`fx(v)`, `asc`, `L`) for 200 generated `(v, S, U)`; the flattening count and vertices of step 8 for 200 generated quadratic segments; the fill coverage of an axis-aligned square at 64 generated sub-pixel offsets (the exact area share in 1/65536 pixel, then the clamp); the stroke coverage of a straight edge at 64 generated widths and offsets against an exact-geometry implementation in 128-bit integers; the synthetic bold displacement of step 5 for 100 generated corners (including the miter limit and a zero-length edge); the shear of step 6; the rounding of step 4; and the `liga` substitution of step 3 on the bundled `JetBrainsMonoRegular` for the strings of the golden table, with `ligatures` on and off. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_text_engine_case,
        holds(text.engine_step(step(K), input(K)) == text.engine_reference(step(K), input(K)))).
evidence := sampled(gen.TextEngineStep, 200).
```

#### AC-PXL-835.2 — Aliased edge and Indexed

- **Criterion:** For 1,000 random coverage values `c` in `0..=255`, `text.snap_coverage(c)` is 255 exactly when `c >= 128` and 0 otherwise; and for 1,000 random text commands with antialias off on an RGBA sprite, every written pixel has alpha 0 or 255 relative to a transparent cel. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, u8,
        holds(text.snap_coverage(C) == ( C >= 128 -> 255 ; 0 )))
    & all(K, (range(int, 1, 64), text_draw_input),
        holds((\+ antialias(settings(snd(K)))))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  R is cmd:draw.text(target(Q), Q, state(F)),
                  array.all(obs.layer_image(fx.after(R, state(F)), F, layer(F), fst(K), 32),
                            X => colour.alpha_of(X) == 0 or colour.alpha_of(X) == 255)))).
evidence := [exhaustive, sampled(1000)].
```

#### AC-PXL-835.3 — Refusals

- **Criterion:** Each of the rows 1 to 11 of the decision table of `cmd:draw.text` is reached by a payload that violates only that row (an empty text, a text of 4,097 scalar values, a size of 0, an origin of 65,537, a box width of 0, a missing layer, a locked layer, a group layer, an `Embedded` font hash that the project does not hold, a layout of more than 4,194,304 pixels), returns its code, and changes no state; the order of the rows is the order of the table. A stroke whose sample-test count of section 4A step 9 exceeds `limit.text_work_max` returns err:draw.work_limit_exceeded. Zero acceptances of a violating payload in a table of 25 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                    Q is fixture.text_input(F, text.repeat("a", 4194305), text_settings.default, (2, 2), TopLeft(), None()),
                    cmd:draw.text(target(Q), Q, state(F)) == Err("draw.payload_too_large")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "", text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.text_empty")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, text.repeat("a", 4097), text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.text_too_long")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hi", TextSettings(Bundled(InterRegular()), 0, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hi", text_settings.default, (65537, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hi", text_settings.default, (2, 2), TopLeft(), Some(0)),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Indexed(PaletteIndex(0))),
             Q is fixture.text_input(F, "Hi", text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.color_mode_mismatch")))
    & holds((F is fixture.sprite_removed_layer(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hi", text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.target_not_found")))
    & holds((F is fixture.sprite_with_layer(SpriteSize(32, 32), Rgba(), Image(), LayerFlags(true, true, false, false, false, false, false, false, false)),
             Q is fixture.text_input(F, "Hi", text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.layer_locked")))
    & holds((F is fixture.sprite_with_layer(SpriteSize(32, 32), Rgba(), Group(), LayerFlags(true, false, false, false, false, false, false, false, false)),
             Q is fixture.text_input(F, "Hi", text_settings.default, (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.layer_not_paintable")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Indexed(PaletteIndex(0))),
             Q is fixture.text_input_colours(F, "Hi", text_settings.default, Indexed(PaletteIndex(text.palette_size_of(F))), Indexed(PaletteIndex(0)), (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.palette_index_out_of_range")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hi", TextSettings(Embedded(text.font_hash([])), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.font_unavailable")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, text.repeat("W", 4096), TextSettings(Bundled(InterRegular()), 512, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.work_limit_exceeded")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, text.repeat("W", 4096), TextSettings(Bundled(InterRegular()), 512, false, false, true, false, true, true, true, 64), (2, 2), TopLeft(), None()),
             cmd:draw.text(target(Q), Q, state(F)) == Err("draw.work_limit_exceeded"))).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-PXL-835.4 — Preview and execution agree

- **Criterion:** For 1,000 random valid text payloads, `qry:draw.text_preview` returns the changes that `cmd:draw.text` makes (the same pixels, before and after), when they are at most `limit.preview_changes_max`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               draw.text_change_count(qry:draw.text_preview(target(Q), Q, state(F))) > limit.preview_changes_max
               or draw.text_preview_changes(qry:draw.text_preview(target(Q), Q, state(F)))
                  == draw.text_executed_changes(state(F), cmd:draw.text(target(Q), Q, state(F)))))).
evidence := sampled(1000).
```

#### AC-PXL-835.5 — Placement

- **Criterion:** For 10,000 random image sizes `(Wi, Hi)` of 1 to 4,096 and origins in `[-65536, 65536]²`, `TopLeft` places the image at the origin and `Centre` places its top-left cell at `(x - Wi / 2, y - Hi / 2)` with the truncating division of non-negative operands, so that for an even size the origin is the cell right of and below the centre line. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, (range(int, 1, 4096), range(int, 1, 4096)),
        all(X, one_of(int, [-65536, -1, 0, 1, 65536]), all(Y, one_of(int, [-65536, -1, 0, 1, 65536]),
        holds(text.top_left(TopLeft(), (X, Y), fst(S), snd(S)) == (X, Y))
        & holds(text.top_left(Centre(), (X, Y), fst(S), snd(S)) == (X - fst(S) / 2, Y - snd(S) / 2))))).
evidence := sampled(10000).
```

#### AC-PXL-835.7 — Box width above the box limit
- **Criterion:** A `cmd:draw.text` whose `box_width` is `Some(W)` with W above limit.text_box_max (65536 px) is refused with err:draw.invalid_settings, the code of row 4 of its decision table. The text has `limit.text_chars_min` to `limit.text_chars_max` characters: rows 2 and 3 of the decision table come first, and a command with several failing checks returns the code of the first (`errors.md`, REQ-PXL-1421; ADR-1645 P2). Fails when such a payload is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds(text.char_count(text(snd(K))) >= limit.text_chars_min and text.char_count(text(snd(K))) =< limit.text_chars_max
              and case(box_width(snd(K)), [ Some(W) => W > limit.text_box_max, None() => false ]))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))).
evidence := universal.
```

#### AC-PXL-835.8 — Neither fill nor stroke
- **Criterion:** A `cmd:draw.text` with `fill_on` and `stroke_on` both false is refused with err:draw.invalid_settings. The text has `limit.text_chars_min` to `limit.text_chars_max` characters: rows 2 and 3 of the decision table come first, and a command with several failing checks returns the code of the first (`errors.md`, REQ-PXL-1421; ADR-1645 P2). Fails when such a command is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds(text.char_count(text(snd(K))) >= limit.text_chars_min and text.char_count(text(snd(K))) =< limit.text_chars_max
              and (\+ fill_on(settings(snd(K)))) and (\+ stroke_on(settings(snd(K)))))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))).
evidence := universal.
```

#### AC-PXL-835.9 — Serialised body above 4 MiB
- **Criterion:** A serialised `cmd:draw.text` body larger than limit.command_body_max (4194304 bytes, 4 MiB) is refused with err:draw.payload_too_large. Fails when a body larger than 4194304 bytes is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds(draw.text_payload_bytes(snd(K)) > limit.command_body_max)
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.payload_too_large")))).
evidence := universal.
```

#### AC-PXL-835.10 — Invalid settings
- **Criterion:** A `cmd:draw.text` whose settings are invalid by text.settings_invalid of type:TextSettings is refused with err:draw.invalid_settings. The text has `limit.text_chars_min` to `limit.text_chars_max` characters: rows 2 and 3 of the decision table come first, and a command with several failing checks returns the code of the first (`errors.md`, REQ-PXL-1421; ADR-1645 P2). Fails when such a command is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds(text.char_count(text(snd(K))) >= limit.text_chars_min and text.char_count(text(snd(K))) =< limit.text_chars_max
              and text.settings_invalid(settings(snd(K))))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.invalid_settings")))).
evidence := universal.
```

#### AC-PXL-835.11 — Colour mode mismatch
- **Criterion:** A `cmd:draw.text` whose target is a cel and whose colour does not match the sprite's colour mode is refused with err:draw.color_mode_mismatch. Fails when such a command is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (color_mode, text_draw_input),
        holds((F is fixture.sprite(SpriteSize(32, 32), fst(K)),
               Q is fixture.text_of(F, snd(K)),
               target.is_cel(target(Q)) and draw.text_colour_mismatch(state(F), target(Q), Q)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), fst(K)),
                  Q is fixture.text_of(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.color_mode_mismatch")))).
evidence := universal.
```

#### AC-PXL-835.12 — Palette index outside the palette
- **Criterion:** A `cmd:draw.text` whose target is a cel and whose palette index is outside the palette is refused with err:draw.palette_index_out_of_range. Fails when such a command is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (color_mode, text_draw_input),
        holds((F is fixture.sprite(SpriteSize(32, 32), fst(K)),
               Q is fixture.text_of(F, snd(K)),
               target.is_cel(target(Q)) and draw.text_palette_index_bad(state(F), target(Q), Q)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), fst(K)),
                  Q is fixture.text_of(F, snd(K)),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.palette_index_out_of_range")))).
evidence := universal.
```

#### AC-PXL-835.13 — Target cel or layer missing
- **Criterion:** A `cmd:draw.text` whose target cel does not exist, or whose target layer does not exist, is refused with err:draw.target_not_found. Fails when such a command is accepted or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite_removed_layer(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               cmd:draw.text(target(Q), Q, state(F)) == Err("draw.target_not_found")))).
evidence := universal.
```

#### AC-PXL-835.14 — Origin outside the coordinate range
- **Criterion:** A `TextDrawInput` with a coordinate of `origin` outside [-65536, 65536] is an invalid payload by text.payload_invalid. Fails when such a payload is not reported by text.payload_invalid.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, text_draw_input,
        holds(fst(origin(P)) < -65536 or fst(origin(P)) > 65536 or snd(origin(P)) < -65536 or snd(origin(P)) > 65536)
        => holds(text.payload_invalid(P, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max))).
evidence := universal.
```

#### AC-PXL-835.15 — Box width zero or above the box limit
- **Criterion:** A `TextDrawInput` whose `box_width` is `Some(0)` or above limit.text_box_max is an invalid payload by text.payload_invalid. Fails when such a payload is not reported by text.payload_invalid.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, text_draw_input,
        holds(box_width(P) == Some(0) or text.box_width_above_max(P, limit.text_box_max))
        => holds(text.payload_invalid(P, limit.text_size_min, limit.text_size_max, limit.text_stroke_min, limit.text_stroke_max, limit.text_box_max))).
evidence := universal.
```

#### AC-PXL-835.16 — Colour rows read the enabled colour
- **Criterion:** The colour rows of a text command read `fill_colour` when `fill_on` is true and `stroke_colour` when `stroke_on` is true. Fails when a row reads the other colour, or reads a colour while its switch is off.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, text_draw_input,
        (holds(fill_on(settings(P))) => holds(text.colour_row_read(P, "fill") == fill_colour(P)))
        & (holds(stroke_on(settings(P))) => holds(text.colour_row_read(P, "stroke") == stroke_colour(P)))).
evidence := universal.
```

#### AC-PXL-835.17 — Missing layer is reported before missing font
- **Criterion:** When the target layer is missing and the font is missing, `cmd:draw.text` reports err:draw.target_not_found and not err:draw.font_unavailable. Fails when such a command reports err:draw.font_unavailable or any code other than err:draw.target_not_found.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite_removed_layer(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_input(F, text(snd(K)), TextSettings(Embedded(text.font_hash([])), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
               target.is_cel(target(Q)) and text.font_missing(state(F), Q)))
        => holds((F is fixture.sprite_removed_layer(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_input(F, text(snd(K)), TextSettings(Embedded(text.font_hash([])), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
                  cmd:draw.text(target(Q), Q, state(F)) == Err("draw.target_not_found")))).
evidence := universal.
```

#### AC-PXL-835.18 — Image area is the layout product
- **Criterion:** `text.image_area` of a text command is the layout width times the layout height, computed before any pixel is written. Fails when the image area differs from the product of the layout width and the layout height.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.image_area(state(F), Q) == text.layout_width(state(F), Q) * text.layout_height(state(F), Q)))).
evidence := universal.
```

#### AC-PXL-835.19 — Text outside the canvas still succeeds
- **Criterion:** A text command that changes no pixel, because all of its text is outside the canvas or the selection, still succeeds with the `Store` effect of its history entry. Fails when such a command is refused, or its history entry has any effect other than `Store`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("RGBA sprite 64 x 32 with a selection rectangle at (0, 0) to (3, 3)"), fixture("text \"Hi\" with origin (40, 20), TopLeft, fill only")].
do := [cmd:draw.text(state, text_payload)].
expect := [result_is_ok == true, history_entry_effect == Store(), pixels_changed == 0].
```

#### AC-PXL-835.20 — Preview capped at the preview limit
- **Criterion:** When the changes of a text preview exceed limit.preview_changes_max (1000000 pixels), `qry:draw.text_preview` returns exactly limit.preview_changes_max pixel changes. Fails when the preview returns a different number of changes when the changes exceed the limit.
- **Verification:** property
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(1024, 1024), Rgba()),
       Q is fixture.text_input(F, text.repeat("W", 1000), TextSettings(Bundled(InterRegular()), 64, false, false, true, false, true, true, false, 1), (0, 0), TopLeft(), None()),
       text.preview_change_count(state(F), Q) =< limit.preview_changes_max
       or draw.preview_pixel_count(qry:draw.text_preview(target(Q), Q, state(F))) == limit.preview_changes_max)).
evidence := concrete.
```

#### AC-PXL-835.21 — Preview error codes match the command
- **Criterion:** When a text payload breaks a rule with a code other than the locked-layer code, `qry:draw.text_preview` returns the same error code as `cmd:draw.text`, and `qry:draw.text_preview` never returns err:draw.layer_locked. Fails when the preview and the command return different error codes for a payload that breaks such a rule, or the preview returns err:draw.layer_locked.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.violated_code_other_than_locked(state(F), Q)))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  draw.error_code_of(qry:draw.text_preview(target(Q), Q, state(F)))
                  == draw.error_code_of(cmd:draw.text(target(Q), Q, state(F))))))
    & all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               qry:draw.text_preview(target(Q), Q, state(F)) \== Err("draw.layer_locked")))).
evidence := [universal, universal].
```

#### AC-PXL-835.22 — Rendering is a pure function
- **Criterion:** Text is rendered by a pure function of the payload and the font bytes: two runs of the same payload and font bytes, under different clock, random source, session and system settings, give the same pixels and read none of those. Fails when the two runs give different pixels, or any run reads a clock, a random source, a session or a system setting.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("text payload P and the font bytes of the bundled InterRegular"), fixture("run 1 with clock A, random seed A, session A and system setting A"), fixture("run 2 with clock B, random seed B, session B and system setting B")].
do := [render(P, font, run_1), render(P, font, run_2)].
expect := [pixels_run_1 == pixels_run_2, clock_reads == 0, random_reads == 0, session_reads == 0, system_setting_reads == 0].
```

### REQ-PXL-836 — The Text tool edit session and Insert Text

- **Statement:** The Text tool sends one `cmd:draw.text` when a session is committed by the events of section 5 and none when it is cancelled or empty; Insert Text sends one command with the placement and the options of section 6.
- **Priority:** must

#### AC-PXL-836.1 — Session commit and cancel

- **Criterion:** In a session of the Text tool on a 64 × 32 sprite: a press, typing "Hi" and `Mod+Enter` sends exactly one `cmd:draw.text` whose text is "Hi", whose anchor is `TopLeft` and whose origin is the press cell, and one undo restores the cel; a press, typing "Hi" and `Escape` sends no command; a press and `Mod+Enter` with no text sends no command; a press, typing "Hi" and a switch to the Pencil sends one command; a press, typing "Hi", a held `Space` and its release leave the session open with the same text; a drag of 20 canvas pixels before typing sets `box_width` to `Some(20)`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, one image layer, one frame, Text tool selected, default text settings")].
do := [pointer_press(cell(10, 4)), pointer_release(cell(10, 4)), type("Hi"), key("Mod+Enter")].
expect := [commands_sent == ["cmd:draw.text"], text_of_last_command == "Hi", anchor_of_last_command == "TopLeft", origin_of_last_command == (10, 4), history_entries_added == 1, cel_after_undo == cel_before].
```

#### AC-PXL-836.2 — Insert Text

- **Criterion:** Edit > Insert Text with the text "Hi", the size 12 and the colour `(255, 0, 0, 255)` in a viewport whose visible canvas rectangle has its centre at cell `(20, 9)` (not the centre of the sprite canvas) sends one `cmd:draw.text` with `anchor` `Centre`, `origin` `(20, 9)`, `fill_on` true, `stroke_on` false, `fill_colour` `(255, 0, 0, 255)` and `box_width` `None`; the dialog's Cancel sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, viewport scrolled so that the visible canvas rectangle is centred on cell 20, 9"), fixture("ui:modal.insert_text open with text Hi, size 12, colour 255 0 0 255")].
do := [click("ui:modal.insert_text.ok")].
expect := [commands_sent == ["cmd:draw.text"], anchor_of_last_command == "Centre", origin_of_last_command == (20, 9), fill_on_of_last_command == true, stroke_on_of_last_command == false, box_width_of_last_command == "None"].
```

#### AC-PXL-836.3 — The text is not stored

- **Criterion:** For 200 generated text commands, the project after `cmd:draw.text` equals, by the store content hash of the project root without the history, the project after the same pixel changes (the receipt's pixels) are written directly; no object of the project holds the text, the font reference or the settings of the command. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               project.root_without_history(fx.after(cmd:draw.text(target(Q), Q, state(F)), state(F)))
               == project.root_without_history(draw.pixels_applied_state(state(F), target(Q), draw.text_receipt_pixels(state(F), Q)))))).
evidence := sampled(200).
```

#### AC-PXL-836.4 — Mod+Enter on a dragged box sends the box top-left as origin

- **Criterion:** In Editing on a box dragged from cell (10, 4) to cell (30, 4), typing "Hi" and `Mod+Enter` send one `cmd:draw.text` with anchor `TopLeft` and origin (10, 4), and the state becomes Idle. Fails when the number of `cmd:draw.text` commands is not one, the anchor is not `TopLeft`, the origin is not the top-left of the box, or the state is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active, state Idle")].
do := [pointer_press(cell(10, 4)), pointer_move(cell(30, 4)), pointer_release(cell(30, 4)), type("Hi"), key("Mod+Enter")].
expect := [draw_text_commands_sent == 1, anchor_of_last_command == "TopLeft", origin_of_last_command == (10, 4), state == "Idle"].
```

#### AC-PXL-836.5 — A tool switch commits the typed text

- **Criterion:** In Editing with the text "Hi", a non-temporary switch to the Pencil sends one `cmd:draw.text` and moves the state to Idle. Fails when the number of `cmd:draw.text` commands sent is not one, or the state after the switch is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool session in Editing with the text \"Hi\"")].
do := [tool_switch("Pencil")].
expect := [draw_text_commands_sent == 1, state == "Idle"].
```

#### AC-PXL-836.6 — An empty session sends no command at a commit event

- **Criterion:** In a text session with no text, `Mod+Enter` and a non-temporary tool switch each send no command and leave the state Idle, and a press outside the box, which commits the empty session and starts a new Dragging session, sends no command. Fails when any of these sends a command, or the state after its commit is other than Idle (after a press outside the box, Dragging).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active, state Idle")].
do := [pointer_press(cell(10, 4)), pointer_release(cell(10, 4)), key("Mod+Enter"), pointer_press(cell(10, 4)), pointer_release(cell(10, 4)), pointer_press(cell(60, 20)), pointer_release(cell(60, 20)), tool_switch("Pencil")].
expect := [commands_sent == [], state_after_mod_enter == "Idle", state_after_outside_press == "Dragging", state_after_tool_switch == "Idle"].
```

#### AC-PXL-836.7 — An empty text session ends without an error

- **Criterion:** A text session with empty text, ended by `Mod+Enter`, shows no error notice and leaves the state Idle. Fails when an error notice is shown, or the state after `Mod+Enter` is not Idle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active, state Idle")].
do := [pointer_press(cell(10, 4)), pointer_release(cell(10, 4)), key("Mod+Enter")].
expect := [error_notices == [], state == "Idle"].
```

### REQ-PXL-838 — Font source

- **Statement:** A bundled font always resolves; an embedded font resolves while the project holds its hash; a font is embedded only by `cmd:text.font_import` within the limits of section 7; a reference that does not resolve is err:draw.font_unavailable with no change; the core never substitutes a font.
- **Priority:** must

#### AC-PXL-838.1 — Unavailable font

- **Criterion:** For each of the four bundled fonts the command succeeds on a fixture sprite; for a `FontRef::Embedded` whose hash the project does not hold (never imported, or removed by `cmd:text.font_remove` before the call) the command returns err:draw.font_unavailable, changes no state and records no history entry; after `cmd:text.font_import` of the test font the same payload succeeds, and undoing the import makes it fail again. Zero differences in 100 trials per case.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, font_key,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               Q is fixture.text_input(F, "Hello", TextSettings(Bundled(K), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
               fx.refused(cmd:draw.text(target(Q), Q, state(F))) == "")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             Q is fixture.text_input(F, "Hello", TextSettings(Embedded(text.font_hash(text.test_font_bytes())), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
             fx.refused(cmd:draw.text(target(Q), Q, state(F))) == "draw.font_unavailable"))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             I is fx.next(cmd:text.font_import(text.test_font_bytes(), state(F))),
             Q is fixture.text_input(F, "Hello", TextSettings(Embedded(text.font_hash(text.test_font_bytes())), 16, false, false, true, false, true, true, false, 1), (2, 2), TopLeft(), None()),
             fx.refused(cmd:draw.text(target(Q), Q, I)) == "" and fx.refused(cmd:draw.text(target(Q), Q, history.undo_state(I))) == "draw.font_unavailable")).
evidence := [exhaustive, concrete, concrete].
```

#### AC-PXL-838.2 — Import, limits and saved form

- **Criterion:** `cmd:text.font_import` of the bytes of a valid TrueType font returns the BLAKE3-256 of the bytes and adds `Libraries.fonts[hash]`; importing the same bytes again adds nothing; a font whose largest glyph has exactly 4,000 points is imported; an empty payload and bytes of 4,194,305 are refused with err:text.font_too_large, a CFF font and a truncated file with err:text.font_invalid, a font with a glyph of 4,001 points and a 17th distinct font with err:text.font_limit, each changing no state; the project saved and loaded has the same `fonts` map byte for byte; a stored entry whose key is not the hash of its bytes is rejected on load; an agent envelope that holds the project-scope grant is accepted and one `cmd:history.undo` with a null document restores the previous `fonts` map. Zero differences in a table of 15 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl_font_import_case,
        holds(cmd:text.font_import(state(E), payload(E)) == expected(E))).
evidence := exhaustive.
```

### REQ-PXL-1500 — Font parse, engine crate and sandbox

- **Statement:** The font parse of an embedded font file refuses over-limit, non-conforming and malformed files as section 4A step 1 states; the engine crate is pure Rust; the engine runs in the sandbox, reads no file and no network, and takes font bytes only from the font port.
- **Priority:** must

#### AC-PXL-1500.1 — Font with too many glyphs
- **Criterion:** A font file with more than limit.font_glyphs_max (20000) glyphs is refused by the parse with err:text.font_limit. Fails when a font of more than 20000 glyphs is parsed or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_glyph_count(B) > limit.font_glyphs_max)
        => holds(text.font_parse(B) == Err("text.font_limit"))).
evidence := universal.
```

#### AC-PXL-1500.2 — Composite depth above the limit
- **Criterion:** A font whose composite glyphs nest deeper than limit.font_composite_depth_max (4) is refused by the parse with err:text.font_limit. Fails when such a font is parsed or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_composite_depth(B) > limit.font_composite_depth_max)
        => holds(text.font_parse(B) == Err("text.font_limit"))).
evidence := universal.
```

#### AC-PXL-1500.3 — GSUB lookups above the limit
- **Criterion:** A font whose GSUB processing would read more than limit.font_lookups_max (256) lookups is refused by the parse with err:text.font_limit. Fails when such a font is parsed or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_lookups_read(B) > limit.font_lookups_max)
        => holds(text.font_parse(B) == Err("text.font_limit"))).
evidence := universal.
```

#### AC-PXL-1500.4 — Engine crate is pure Rust
- **Criterion:** The crate `eidovra-text` has no `unsafe`, no floating point, no third-party dependency, no clock, no thread and no system call. Fails when the crate source or its manifest contains any of these.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(text.crate_unsafe_count == 0 and text.crate_float_count == 0 and text.crate_third_party_deps == 0
        and text.crate_clock_calls == 0 and text.crate_thread_spawns == 0 and text.crate_system_calls == 0).
evidence := static("source and manifest scan of the crate eidovra-text").
```

#### AC-PXL-1500.5 — CFF outlines refused
- **Criterion:** Importing an OpenType font file with CFF outlines returns err:text.font_invalid and changes no state. Fails when the CFF font is accepted, or refused with another code, or changes the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts"), fixture("OpenType font file with CFF outlines")].
do := [cmd:text.font_import(project, cff_font_bytes)].
expect := [cmd:text.font_import(project, cff_font_bytes) == Err("text.font_invalid"), libraries_fonts_after == libraries_fonts_before].
```

#### AC-PXL-1500.6 — Collections and variable fonts refused
- **Criterion:** A font file that is a collection or a variable font is refused by the parse with err:text.font_invalid. Fails when such a file is parsed or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.is_collection(B) or text.is_variable(B))
        => holds(text.font_parse(B) == Err("text.font_invalid"))).
evidence := universal.
```

#### AC-PXL-1500.7 — Units per em range
- **Criterion:** A font whose head unitsPerEm U is accepted by the parse only when 16 <= U <= 16384. Fails when a value of U outside 16 to 16384 is accepted, or a value inside the range is refused by the unitsPerEm rule.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(U, u16, holds(text.units_per_em_accepted(U)) => holds(16 =< U and U =< 16384)).
evidence := exhaustive.
```

#### AC-PXL-1500.8 — cmap subtables read
- **Criterion:** Only the cmap subtables of format 4 or 12, on platform 0, or on platform 3 with encoding 1 or 10, are read by the parse. Fails when a subtable of any other format, platform or encoding is read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, (one_of(int, [0, 4, 6, 12]), range(int, 0, 3)),
        all(E, range(int, 0, 10),
        holds(text.cmap_subtable_read(fst(S), snd(S), E))
        => holds((fst(S) == 4 or fst(S) == 12)
              and (snd(S) == 0 or (snd(S) == 3 and (E == 1 or E == 10)))))).
evidence := universal.
```

#### AC-PXL-1500.9 — Composite components with XY offsets
- **Criterion:** A composite glyph whose components use ARGS_ARE_XY_VALUES integer offsets has its components accepted by the parse. Fails when such a component is refused.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_has_xy_integer_components(B))
        => holds(text.component_accepted(B))).
evidence := universal.
```

#### AC-PXL-1500.10 — Scaled and point-matching components refused
- **Criterion:** A composite glyph with a scaled or a point-matching component is refused by the parse with err:text.font_invalid. Fails when such a component is accepted, or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_has_scaled_or_point_matching_component(B))
        => holds(text.component_parse(B) == Err("text.font_invalid"))).
evidence := universal.
```

#### AC-PXL-1500.11 — OS/2 defaults for absent values
- **Criterion:** When the OS/2 table is absent or lacks a value, an absent `usWeightClass` is 400 (the OpenType default for Regular), an absent `sxHeight` is `U / 2` and an absent `sCapHeight` is `7 * U / 10`, both rounded down (ADR-1643 item 13). Fails when an absent value is taken as a different default than these.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_font_os2_absent_case,
        holds(text.os2_weight_class(F) == 400 and text.os2_x_height(F) == int.div_floor(units_per_em(F), 2)
              and text.os2_cap_height(F) == int.div_floor(7 * units_per_em(F), 10))).
evidence := sampled(gen.FontOs2Absent, 1000).
```

#### AC-PXL-1500.12 — Offset or required table out of range
- **Criterion:** A font file whose offset or length is out of range, or which lacks a required table, is refused by the parse with err:text.font_invalid. Fails when such a file is parsed, or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.offset_or_length_out_of_range(B) or text.required_table_missing(B))
        => holds(text.font_parse(B) == Err("text.font_invalid"))).
evidence := universal.
```

#### AC-PXL-1500.13 — Font limit exceeded in the parse
- **Criterion:** A font file that exceeds any limit.font_* is refused by the parse with err:text.font_limit. Fails when such a file is parsed, or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(text.font_over_limit(B))
        => holds(text.font_parse(B) == Err("text.font_limit"))).
evidence := universal.
```

#### AC-PXL-1500.14 — Parse reads only the named tables
- **Criterion:** The parse of a font file reads no byte other than the tables it names in section 4A step 1. Fails when the instrumented reader records a byte read outside the ranges of the named tables.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("each bundled font file"), fixture("a test font with every table named in section 4A step 1")].
do := [parse_each_font(read_log_on)].
expect := [bytes_read_outside_named_tables == 0].
```

#### AC-PXL-1500.15 — Engine runs in the sandbox
- **Criterion:** The text engine runs inside the sandbox of the host, reads no file and no network, and receives font bytes only through the font port. Fails when a probe records a file read, a network connection, or font bytes from any source other than the font port.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("text engine hosted in the sandbox of security/ with file and network probes")].
do := [text.font_parse(F), render_text(P)].
expect := [engine_runs_in_sandbox == true, file_reads == 0, network_connections == 0, font_bytes_source == "font_port"].
```

#### AC-PXL-1500.16 — Memory and work bounded by the limits
- **Criterion:** Parsing the font of `WL-TEXT-MAX` (a font file at the limits of file size and glyph count) and running `cmd:draw.text` on it raises the process working set (`performance/memory.md` §1 sample points) by at most 128 MiB (134 217 728 bytes) on `HW-A`, `HW-B` and `HW-C-GPU`, measured as the maximum over the sample points of the run minus the working set before the parse; n = 10 runs, worst run counts. The bound is sized from the limits: one 4 MiB font file, at most 20 000 glyphs, a layout of at most `limit.text_area_max` (4 194 304) pixels at 4 bytes per pixel (16 MiB) and its coverage and stroke buffers (ADR-1643 item 14). The work part is the refusal of AC-PXL-1504.7. Fails when any run exceeds the bound.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-TEXT-MAX".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 134217728), perf.bound_at("HW-B", 100, 134217728), perf.bound_at("HW-C-GPU", 100, 134217728)].
runs := 10.
expect := [font_bytes == 4194304, font_glyphs == 20000, layout_area_at_most_limit_text_area_max == true, working_set_delta_is_the_maximum_over_sample_points == true].
```

#### AC-PXL-1500.17 — Offsets are range checked
- **Criterion:** A TrueType font whose table offset points past the end of the file is refused by the parse with err:text.font_invalid. Fails when the parse reads past the end of the file, accepts the font, or refuses it with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("TrueType font file whose table offset points past the end of the file")].
do := [text.font_parse(F)].
expect := [text.font_parse(F) == Err("text.font_invalid"), bytes_read_past_end_of_file == 0].
```

### REQ-PXL-1501 — Scale, shaping and hinting

- **Statement:** The engine scales font units, places baselines, shapes glyphs and applies hinting exactly as section 4A steps 2 to 4 and the switches of type:TextSettings state.
- **Priority:** must

#### AC-PXL-1501.1 — Ligature and hinting switches
- **Criterion:** The `ligatures` switch enables or disables ligature substitution, and the `hinting` switch enables or disables hinting, as the switches say. Fails when ligature substitution or hinting is applied while its switch is off, or skipped while it is on.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.ligature_substitution_applied(state(F), Q) == ligatures(settings(Q))
               and text.hinting_applied(state(F), Q) == hinting(settings(Q))))).
evidence := universal.
```

#### AC-PXL-1501.2 — Scale of a font coordinate
- **Criterion:** For a font size S pixels the scale of a coordinate v in font units is fx(v) = div_floor(2 * v * S * 65536 + U, 2 * U). Fails when the engine's scaled value differs from that formula for some v, S and U.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, (range(int, -32768, 32767), range(int, 1, 512)),
        all(U, range(int, 16, 16384),
        holds(text.scale_fx(fst(V), snd(V), U) == div_floor(2 * fst(V) * snd(V) * 65536 + U, 2 * U)))).
evidence := universal.
```

#### AC-PXL-1501.3 — Baseline row of a line
- **Criterion:** The baseline of line n (0 based) is at pixel row n * L + asc. Fails when a line's baseline row differs from n * L + asc.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds(text.baseline_row(fst(L), snd(L), B) == text.line_index(fst(L), snd(L), B) * text.line_height(snd(L)) + text.ascent(snd(L))))).
evidence := universal.
```

#### AC-PXL-1501.4 — Unmapped values and controls are glyph 0
- **Criterion:** An unmapped scalar value, and any control character other than U+000A, maps to glyph 0 (.notdef). Fails when such a scalar value maps to a glyph other than 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, (range(int, 0, 1114111), text_settings),
        holds((\+ text.cmap_maps(fst(G))) or (text.is_control(fst(G)) and fst(G) \== 10))
        => holds(text.glyph_of(fst(G), snd(G)) == 0)).
evidence := universal.
```

#### AC-PXL-1501.5 — No kerning, mark positioning or script shaping
- **Criterion:** The layout applies no kerning, no mark positioning and no script shaping to any line. Fails when any line has kerning, mark positioning or script shaping applied.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds(text.kerning_applied(fst(L), snd(L), B) == false
              and text.mark_positioning_applied(fst(L), snd(L), B) == false
              and text.script_shaping_applied(fst(L), snd(L), B) == false))).
evidence := universal.
```

#### AC-PXL-1501.6 — Liga substitution order and bound
- **Criterion:** With ligatures true, the glyph run of a line goes through the liga feature of the GSUB script DFLT or latn, with lookups in index order, the first listed matching ligature winning, and at most limit.font_lookups_max lookups. Fails when the substitution differs from the reference, uses another script, or reads more than limit.font_lookups_max lookups.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds(ligatures(snd(L)))
        => holds(((text.liga_script(fst(L), snd(L), B) == "DFLT") or (text.liga_script(fst(L), snd(L), B) == "latn"))
              and text.liga_result(fst(L), snd(L), B) == text.liga_reference(fst(L), snd(L), B)
              and text.lookups_read(fst(L), snd(L), B) =< limit.font_lookups_max))).
evidence := universal.
```

#### AC-PXL-1501.7 — Ligatures off leaves the run unchanged
- **Criterion:** With ligatures false, the glyph run of a line is unchanged. Fails when a line with ligatures false has a glyph run different from its unshaped run.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds((\+ ligatures(snd(L))))
        => holds(text.shaped_run(fst(L), snd(L), B) == text.glyph_run(fst(L), snd(L), B)))).
evidence := universal.
```

#### AC-PXL-1501.8 — Unhinted pen advances sub-pixel
- **Criterion:** With hinting false, the pen advances by the scaled advance of each glyph in fx, so text sits at sub-pixel positions. Fails when the pen advance of a glyph is rounded to whole pixels while hinting is off.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds((\+ hinting(snd(L))))
        => holds(text.pen_advance_fx(fst(L), snd(L), B) == text.scaled_advance_fx(fst(L), snd(L), B)))).
evidence := universal.
```

#### AC-PXL-1501.9 — Hinted pen positions and advances are whole pixels
- **Criterion:** With hinting true, the pen position of each glyph and each advance is rounded to whole pixels, half up. Fails when a hinted pen position or advance is not the half-up rounding of its fx value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, (range(int, 0, 1114111), text_settings),
        holds(hinting(snd(G)))
        => holds(text.pen_px(G) == div_floor(2 * text.pen_fx(G) + 65536, 131072)
              and text.advance_px(G) == div_floor(2 * text.advance_fx(G) + 65536, 131072))).
evidence := universal.
```

#### AC-PXL-1501.10 — Hinted outline scale puts the cap height on a pixel
- **Criterion:** With hinting true, every outline y coordinate is multiplied by Ky = div_floor(round_half_up(Hc) * 65536, Hc), where Hc = fx(sCapHeight), and Ky is 65536 when Hc is 0 or less than 65536. Fails when an outline y coordinate is scaled by a Ky other than the stated one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, (range(int, 0, 1114111), text_settings),
        holds(hinting(snd(G)))
        => holds(text.outline_y_scale(G) == ((text.cap_height_fx(G) =< 0 or text.cap_height_fx(G) < 65536)
              -> 65536
              ; div_floor(text.round_half_up(text.cap_height_fx(G)) * 65536, text.cap_height_fx(G))))).
evidence := universal.
```

### REQ-PXL-1502 — Synthetic bold and italic

- **Statement:** Synthetic bold and italic are applied under the conditions of section 4A steps 5 and 6, and change the outlines and advances exactly as those steps state.
- **Priority:** must

#### AC-PXL-1502.1 — Synthetic styles where the file lacks them
- **Criterion:** bold and italic are applied by the engine as synthetic styles when the file does not already have them. Fails when bold is not applied to a file with usWeightClass below 700 while bold is set, or italic is not applied to a file with macStyle bit 1 clear while italic is set.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               bold(settings(Q)) and text.us_weight_class(state(F), Q) < 700))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  text.synthetic_bold_applied(state(F), Q))))
    & all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               italic(settings(Q)) and text.mac_style_bit1_clear(state(F), Q)))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  text.synthetic_italic_applied(state(F), Q)))).
evidence := [universal, universal].
```

#### AC-PXL-1502.2 — Synthetic bold condition
- **Criterion:** Synthetic bold is applied when bold is true and OS/2.usWeightClass is below 700. Fails when bold is applied without both conditions, or is not applied when both hold.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.synthetic_bold_applied(state(F), Q) == (bold(settings(Q)) and text.us_weight_class(state(F), Q) < 700)))).
evidence := universal.
```

#### AC-PXL-1502.3 — Bold displacement
- **Criterion:** Every outline point of a synthetically bold glyph moves to the left of its contour direction by e = max(8192, div_floor(2 * S * 65536 + 48, 96)) fx. Fails when an outline point moves by another distance or in another direction.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (range(int, -65536, 65536), range(int, -65536, 65536)),
        all(Z, one_of(int, [1, 7, 512]),
        holds(text.bold_point(P, Z) == text.offset_left(P, text.contour_direction_at(P), max(8192, div_floor(2 * Z * 65536 + 48, 96)))))).
evidence := universal.
```

#### AC-PXL-1502.4 — Bold advance growth
- **Criterion:** When synthetic bold is applied, each glyph advance grows by 2 * e, where e = max(8192, div_floor(2 * S * 65536 + 48, 96)). Fails when a glyph advance grows by another amount while synthetic bold is applied.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, (range(int, 0, 1114111), text_settings),
        holds(text.synthetic_bold_applied_glyph(G))
        => holds(text.bold_advance_fx(G) == text.advance_fx(G) + 2 * max(8192, div_floor(2 * snd(G) * 65536 + 48, 96)))).
evidence := universal.
```

#### AC-PXL-1502.5 — Synthetic italic condition
- **Criterion:** Synthetic italic is applied when italic is true and head.macStyle bit 1 is clear. Fails when italic is applied without both conditions, or is not applied when both hold.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.synthetic_italic_applied(state(F), Q) == (italic(settings(Q)) and text.mac_style_bit1_clear(state(F), Q))))).
evidence := universal.
```

#### AC-PXL-1502.6 — Italic shear
- **Criterion:** Every point (x, y) of a synthetically italic glyph becomes (x + div_floor(2 * y * 3 + 16, 32), y), with y up and in fx. Fails when a point is sheared by another amount or moves in y.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (range(int, -65536, 65536), range(int, -65536, 65536)),
        holds(text.italic_point(P) == (fst(P) + div_floor(2 * snd(P) * 3 + 16, 32), snd(P)))).
evidence := universal.
```

#### AC-PXL-1502.7 — Italic leaves advances unchanged
- **Criterion:** Synthetic italic does not change any glyph advance. Fails when a glyph advance differs between the italic and the upright glyph.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, (range(int, 0, 1114111), text_settings),
        holds(text.italic_advance_fx(G) == text.advance_fx(G))).
evidence := universal.
```

### REQ-PXL-1503 — Layout: wrapping, widths and image size

- **Statement:** Lines wrap, measure and place as section 4 steps 2 and 3 and section 4A step 7 state, and the image size is the layout box grown by the stroke width.
- **Priority:** must

#### AC-PXL-1503.1 — Wrap at the last break opportunity
- **Criterion:** With box_width Some(W), a line wider than W breaks at the last break opportunity that keeps it within W; a line with no such opportunity breaks between scalar values; with box_width None no line breaks. Fails when a wrapped line breaks elsewhere than the rule gives, or a None-width line breaks.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7), Some(64)]),
        holds(text.line_wider_than_box(fst(L), snd(L), B) and text.has_break_within_box(fst(L), snd(L), B))
        => holds(text.break_point(fst(L), snd(L), B) == text.last_break_within_box(fst(L), snd(L), B))))
    & all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7), Some(64)]),
        holds(text.line_wider_than_box(fst(L), snd(L), B) and (\+ text.has_break_within_box(fst(L), snd(L), B)))
        => holds(text.break_point(fst(L), snd(L), B) == text.last_scalar_within_box(fst(L), snd(L), B))))
    & all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7), Some(64)]),
        holds(B == None())
        => holds(text.break_count(fst(L), snd(L), B) == 0))).
evidence := [universal, universal, universal].
```

#### AC-PXL-1503.2 — Image grown by the stroke width
- **Criterion:** The text image is the layout box grown on every side by stroke_width pixels when stroke_on is true, and by 0 otherwise. Fails when the image size differs from the layout box grown by the rule of text.image_size.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.engine_image_size(state(F), Q)
               == text.image_size(text.layout_width(state(F), Q), text.layout_height(state(F), Q), settings(Q))))).
evidence := universal.
```

#### AC-PXL-1503.3 — Line width rounds up with trailing spaces excluded
- **Criterion:** A line's width is the sum of its advances, rounded up to a whole pixel, with trailing U+0020 not counted. Fails when a line's width differs from the rounded-up sum of its advances without trailing U+0020.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7)]),
        holds(text.line_width_px(fst(L), snd(L), B)
              == div_floor(text.advance_sum_fx_without_trailing_space(fst(L), snd(L), B) + 65535, 65536)))).
evidence := universal.
```

#### AC-PXL-1503.4 — Break opportunities after space and hyphen
- **Criterion:** Break opportunities for box_width are after U+0020 and after U+002D; a line with none is broken before the scalar value that would exceed W, and at least one scalar value stays on the line. Fails when the break opportunities are not exactly the positions after U+0020 and U+002D, or a line with none breaks elsewhere or leaves no scalar value on the line.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7), Some(64)]),
        holds(text.break_opportunities(fst(L), snd(L), B) == text.positions_after_scalars(fst(L), [32, 45]))))
    & all(L, (str, text_settings),
        all(B, one_of(option(u32), [None(), Some(7), Some(64)]),
        holds(text.break_opportunities_within_box(fst(L), snd(L), B) == [])
        => holds(text.break_point(fst(L), snd(L), B) == text.first_scalar_exceeding_box(fst(L), snd(L), B)
                 and text.break_point(fst(L), snd(L), B) >= 1))).
evidence := [universal, universal].
```

#### AC-PXL-1503.5 — Layout width, height and alignment
- **Criterion:** The layout width is the greatest line width, the layout height is lines * L, and lines are left aligned at x 0. Fails when the layout width is not the greatest line width, the height is not lines * L, or a line starts at x other than 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.layout_width(state(F), Q) == text.max_line_width(state(F), Q)
               and text.layout_height(state(F), Q) == text.line_count(state(F), Q) * text.line_height(state(F), Q)
               and text.line_origin_x(state(F), Q) == 0))).
evidence := universal.
```

### REQ-PXL-1504 — Coverage, stroke, aliasing and limits

- **Statement:** Fill and stroke coverage, the aliased edge and the work limits are computed as section 4 steps 4 and 5 and section 4A steps 8 to 10 state.
- **Priority:** must

#### AC-PXL-1504.1 — Indexed sprite snaps the aliased edge
- **Criterion:** With antialias false on an Indexed sprite, every written coverage is 0 or 255 through the Indexed rules of the ink. Fails when a written coverage on an Indexed sprite is neither 0 nor 255 with antialias false.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Indexed sprite, one image layer, antialias false, a text with a pixel of raw coverage 128")].
do := [cmd:draw.text(state, payload)].
expect := [written_coverages_subset_of_0_and_255 == true, indexed_ink_snap_applied == true].
```

#### AC-PXL-1504.2 — Quadratic segment piece count and vertices
- **Criterion:** A quadratic segment is cut into n = 1 + min(15, isqrt(d >> 12)) pieces, with d the larger of the absolute second differences of x and y, and vertex i = 1..n given by the stated formula. Fails when the piece count or a vertex differs from the stated formula.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, array(range(int, -65536, 65536), 6, 6),
        holds(text.flatten_pieces(Q) == 1 + min(15, isqrt(div_floor(text.quad_second_difference(Q), 4096)))))
    & all(Q, array(range(int, -65536, 65536), 6, 6), all(I, range(int, 1, 16),
        holds(I =< text.flatten_pieces(Q))
        => holds(text.flatten_vertex(Q, I) == (
              div_floor(2 * ((text.flatten_pieces(Q) - I) * (text.flatten_pieces(Q) - I) * array.at(Q, 0)
                  + 2 * I * (text.flatten_pieces(Q) - I) * array.at(Q, 2)
                  + I * I * array.at(Q, 4)) + text.flatten_pieces(Q) * text.flatten_pieces(Q),
                  2 * text.flatten_pieces(Q) * text.flatten_pieces(Q)),
              div_floor(2 * ((text.flatten_pieces(Q) - I) * (text.flatten_pieces(Q) - I) * array.at(Q, 1)
                  + 2 * I * (text.flatten_pieces(Q) - I) * array.at(Q, 3)
                  + I * I * array.at(Q, 5)) + text.flatten_pieces(Q) * text.flatten_pieces(Q),
                  2 * text.flatten_pieces(Q) * text.flatten_pieces(Q)))))).
evidence := [universal, universal].
```

#### AC-PXL-1504.3 — Fill coverage from the accumulated area
- **Criterion:** The fill coverage of a pixel is min(255, div_floor(2 * |acc| * 255 + 65536, 131072)) for its accumulated signed area acc in 1/65536 pixel units. Fails when the fill coverage differs from the clamped formula for some accumulated area.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, i64,
        holds(text.fill_coverage_of_area(A) == min(255, div_floor(2 * abs(A) * 255 + 65536, 131072)))).
evidence := universal.
```

#### AC-PXL-1504.4 — Overlapping contours use the non-zero rule
- **Criterion:** Where contours overlap, the fill coverage is the clamped non-zero value min(255, div_floor(2 * |acc| * 255 + 65536, 131072)) of the summed signed area. Fails when an overlap is not clamped by that formula of the summed signed area.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, array(i64, 1, 8),
        holds(text.fill_coverage_overlap(P) == min(255, div_floor(2 * abs(text.signed_area_sum(P)) * 255 + 65536, 131072)))).
evidence := universal.
```

#### AC-PXL-1504.5 — Stroke is the set of points within W/2 of an edge
- **Criterion:** The stroke is the set of points within W / 2 pixels of any edge of the flattened polygons, so joins and caps are round. Fails when a point within W / 2 of an edge is outside the stroke, or a point farther than W / 2 is inside it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(X, (range(int, 0, 2097152), range(int, 1, 64)),
        holds(text.in_stroke(fst(X), snd(X)) == (fst(X) =< snd(X) * 32768))).
evidence := universal.
```

#### AC-PXL-1504.6 — Stroke coverage from the sample count
- **Criterion:** A sample counts when its squared distance to the nearest edge is at most (W * 32768)^2, and the stroke coverage is div_floor(2 * count * 255 + 256, 512) of the 256 samples of the pixel. Fails when the stroke coverage differs from the stated division of the sample count, or a sample is counted against another squared bound.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, range(int, 0, 256),
        holds(text.stroke_coverage_of_count(N) == div_floor(2 * N * 255 + 256, 512)))
    & all(X, (range(int, 0, 4294967295), range(int, 1, 64)),
        holds(text.sample_counts(fst(X), snd(X)) == (fst(X) =< (snd(X) * 32768) * (snd(X) * 32768)))).
evidence := [universal, universal].
```

#### AC-PXL-1504.7 — Work and area limits refuse before writing
- **Criterion:** A stroke whose sample-test count exceeds limit.text_work_max, or a layout above limit.text_area_max pixels, is refused with err:draw.work_limit_exceeded before any pixel is written. Fails when such a command is accepted, refused with another code, or changes a pixel of the cel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("text whose sample-test count exceeds limit.text_work_max (1073741824)"), fixture("text whose layout exceeds limit.text_area_max (4194304 pixels)")].
do := [cmd:draw.text(state, payload_w1), cmd:draw.text(state, payload_w2)].
expect := [result_work == Err("draw.work_limit_exceeded"), result_area == Err("draw.work_limit_exceeded"), cel_after == cel_before].
```

#### AC-PXL-1504.8 — Aliased coverage goes through the snap
- **Criterion:** With antialias false, every written coverage is text.snap_coverage of the raw coverage of its pixel. Fails when a written coverage with antialias false is not the snap of its raw coverage.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((\+ antialias(settings(snd(K)))))
        => holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
                  Q is fixture.text_rgba(F, snd(K)),
                  text.written_coverages(state(F), Q) == array.map(text.snap_coverage, text.raw_coverages(state(F), Q))))).
evidence := universal.
```

#### AC-PXL-1504.9 — Engine output does not depend on the antialias switch
- **Criterion:** The engine itself always produces the anti-aliased coverage values, whatever the antialias switch. Fails when the engine's coverage with antialias false differs from its coverage with antialias true.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, (range(int, 1, 64), text_draw_input),
        holds((F is fixture.sprite(SpriteSize(fst(K), 32), Rgba()),
               Q is fixture.text_rgba(F, snd(K)),
               text.engine_coverage(state(F), fixture.text_antialias(Q, false))
               == text.engine_coverage(state(F), fixture.text_antialias(Q, true))))).
evidence := universal.
```

### REQ-PXL-1505 — Write order and the Simple ink

- **Statement:** The write pass visits the pixels in the order of section 4 step 7 with the Simple ink, and ToolSettings ink, brush, dynamics and symmetry do not apply to Text.
- **Priority:** must

#### AC-PXL-1505.1 — Write order: row-major, fill pass then stroke pass
- **Criterion:** For the fill pass over the whole image and then the stroke pass, the pixels are visited in row-major order (row outer, column inner), and each pixel of coverage greater than 0 receives one ink_apply with the pass colour and the coverage. Fails when the writes are not in that order, or a pixel of coverage above 0 receives other than one ink_apply per pass.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_text_case,
        holds(array.strictly_increasing(array.map(text.write_calls(state(K), payload(K)),
                  C => ( text.write_pass(C) == Fill() -> 0 ; 1 ) * (fst(text.engine_image_size(state(K), payload(K))) * snd(text.engine_image_size(state(K), payload(K))))
                     + text.write_row(C) * fst(text.engine_image_size(state(K), payload(K))) + text.write_col(C)))
              and array.len(text.write_calls(state(K), payload(K)))
                  == text.pixels_with_coverage(state(K), payload(K), Fill()) + text.pixels_with_coverage(state(K), payload(K), Stroke())
              and array.all(text.write_calls(state(K), payload(K)), C =>
                  text.write_colour(C) == text.pass_colour(state(K), payload(K), text.write_pass(C))
                  and text.write_alpha(C) == text.pass_coverage_at(state(K), payload(K), text.write_pass(C), text.write_row(C), text.write_col(C))))).
evidence := universal.
```

#### AC-PXL-1505.2 — Ink is always Simple and tool ink settings are ignored
- **Criterion:** A text command writes with the Simple ink; ToolSettings.ink, the brush, the dynamics and the symmetry are ignored by Text. Fails when any write uses an ink other than Simple, or the brush, dynamics or symmetry changes a written pixel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ToolSettings with ink Shade, a 5 px round brush, dynamics on and horizontal symmetry"), fixture("Text session with the text \"A\" committed")].
do := [commit_text_session(session)].
expect := [ink_of_every_write == Simple(), brush_applied == false, dynamics_applied == false, symmetry_mirrored == false].
```

### REQ-PXL-1506 — Text tool edit session

- **Statement:** The Text tool edit session moves between the states and events of section 5, the core holds no half-typed text, and only cmd:draw.text changes the document.
- **Priority:** must

#### AC-PXL-1506.1 — The core holds no half-typed text
- **Criterion:** While a text session is open, the core never holds a half-typed text. Fails when the core's state holds any of the typed text of an open session.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Text tool session open with the typed text \"Hel\"")].
do := [type("lo")].
expect := [core_holds_session_text == false, document_changed_while_editing == false].
```

#### AC-PXL-1506.2 — Only cmd:draw.text changes the document
- **Criterion:** While a text session is open, only cmd:draw.text changes the document. Fails when any command other than cmd:draw.text changes the document during the session, or a session change changes it without a command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Text tool session open on a 64 x 32 sprite")].
do := [type("Hi"), key("Mod+Enter")].
expect := [commands_changing_document == ["cmd:draw.text"], other_document_changes == 0].
```

#### AC-PXL-1506.3 — Press on the canvas starts a drag
- **Criterion:** From Idle, a press on the canvas with the text tool active moves to Dragging with anchor_pt at the press cell, and the box is the empty rectangle at the press. Fails when the state after the press is not Dragging, the anchor differs from the press cell, or the box is not empty at the press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active, state Idle")].
do := [pointer_press(cell(10, 4))].
expect := [state == "Dragging", anchor_pt == (10, 4), box == empty_rectangle(10, 4)].
```

#### AC-PXL-1506.4 — Move sets the candidate width
- **Criterion:** In Dragging, a pointer move makes the box the rectangle from anchor_pt to the pointer, and its width is the candidate box_width. Fails when the box is not the rectangle from the anchor to the pointer, or the candidate width is not the distance from the anchor.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Dragging with anchor_pt (10, 4)")].
do := [pointer_press(cell(10, 4)), pointer_move(cell(30, 4))].
expect := [box == rectangle((10, 4), (30, 4)), candidate_box_width == 20].
```

#### AC-PXL-1506.5 — Release narrower than 2 pixels is a click
- **Criterion:** Releasing a drag whose box is narrower than 2 canvas pixels moves to Editing with box_width None. Fails when the state after the release is not Editing, or box_width is not None.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active")].
do := [pointer_press(cell(10, 4)), pointer_move(cell(11, 4)), pointer_release(cell(11, 4))].
expect := [state == "Editing", box_width == None()].
```

#### AC-PXL-1506.6 — Typed characters go to the caret and the preview
- **Criterion:** In Editing, text input inserts the characters at the caret, and the viewport shows qry:draw.text_preview. Fails when the typed characters are not at the caret, or the viewport does not show the text preview.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with an empty text")].
do := [type("Hi")].
expect := [text == "Hi", preview_source == "qry:draw.text_preview"].
```

#### AC-PXL-1506.7 — Enter inserts a line feed
- **Criterion:** In Editing, the Enter key inserts U+000A and keeps the session in Editing. Fails when Enter inserts another character, or leaves Editing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with the text \"A\"")].
do := [key("Enter")].
expect := [text == "A\u000A", state == "Editing"].
```

#### AC-PXL-1506.8 — Press outside the box commits and starts a new session
- **Criterion:** In Editing, a press on the canvas outside the box sends cmd:draw.text, then the press begins a new session at once in Dragging. Fails when no cmd:draw.text is sent, or the new session does not start in Dragging at the press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with the text \"Hi\" in the box at (10, 4)")].
do := [pointer_press(cell(60, 20))].
expect := [commands_sent == ["cmd:draw.text"], state == "Dragging", anchor_pt == (60, 20)].
```

#### AC-PXL-1506.9 — Temporary switch suspends the session
- **Criterion:** In Editing, holding a temporary switch (Alt, Space or Ctrl) suspends the session, and it resumes in Editing when the switch is released. Fails when the session ends, sends a command, or loses its text while the switch is held or after its release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with the text \"Hi\"")].
do := [hold("Alt"), release("Alt")].
expect := [state == "Editing", text == "Hi", commands_sent == []].
```

#### AC-PXL-1506.10 — Text keys win in Editing
- **Criterion:** While the state is Editing, text keys win and no shortcut fires. Fails when a shortcut such as Mod+N fires while the session is Editing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with the text \"Hi\"")].
do := [key("Mod+N")].
expect := [new_document_opened == false, shortcut_fired == none].
```

#### AC-PXL-1506.11 — Preview and commit use the settings at the event
- **Criterion:** The ToolSettings of the tool can change during a session, and the preview and the commit use the values at the time of their events. Fails when the preview after a typed character uses a size set later, or the commit uses a size other than the one current at the commit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("state Editing with the text \"A\", ToolSettings.text size_px 16")].
do := [type("B"), cmd:tool.set_settings(size_px_setting(24)), type("C"), key("Mod+Enter")].
expect := [preview_size_after_B == 16, preview_size_after_C == 24, committed_size == 24].
```

#### AC-PXL-1506.12 — Release of a box two or more pixels wide keeps the width

- **Criterion:** Releasing a drag whose box is at least 2 canvas pixels wide moves the state to Editing with `box_width` `Some(20)` for a box from x 10 to x 30. Fails when the state after the release is not Editing, or `box_width` is not `Some(20)`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, Text tool active, state Idle")].
do := [pointer_press(cell(10, 4)), pointer_move(cell(30, 4)), pointer_release(cell(30, 4))].
expect := [state == "Editing", box_width == Some(20)].
```

### REQ-PXL-1507 — Text tool command boundary

- **Statement:** The boundary builds the settings and colours of cmd:draw.text from the tool settings and the session as section 2 states, and the engine core never reads the session.
- **Priority:** must

#### AC-PXL-1507.1 — Settings come from ToolSettings.text
- **Criterion:** When a text session is committed, the boundary fills `settings` of the payload from ToolSettings.text. Fails when the payload's settings differ from ToolSettings.text at the commit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ToolSettings.text with size_px 20 and bold true, text session open")].
do := [type("Hi"), key("Mod+Enter")].
expect := [settings_of_last_command == tool_settings_text].
```

#### AC-PXL-1507.2 — Fill colour is the foreground colour
- **Criterion:** When a text session is committed, `fill_colour` is the foreground colour of the session. Fails when fill_colour of the payload is not the session foreground colour.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("session foreground (255, 0, 0, 255), fill_on true")].
do := [type("Hi"), key("Mod+Enter")].
expect := [fill_colour_of_last_command == (255, 0, 0, 255)].
```

#### AC-PXL-1507.3 — Stroke colour is the foreground when fill is off
- **Criterion:** When a text session is committed with fill_on false, `stroke_colour` is the foreground colour. Fails when stroke_colour is not the foreground colour while fill_on is false.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("session foreground (0, 255, 0, 255), fill_on false, stroke_on true")].
do := [type("Hi"), key("Mod+Enter")].
expect := [stroke_colour_of_last_command == (0, 255, 0, 255)].
```

#### AC-PXL-1507.4 — Stroke colour is the background when both are on
- **Criterion:** When a text session is committed with fill_on and stroke_on both true, `stroke_colour` is the background colour. Fails when stroke_colour is not the background colour while both switches are on.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("session foreground (255, 0, 0, 255), background (0, 0, 255, 255), fill_on and stroke_on true")].
do := [type("Hi"), key("Mod+Enter")].
expect := [stroke_colour_of_last_command == (0, 0, 255, 255)].
```

#### AC-PXL-1507.5 — Other colour modes converted at the boundary
- **Criterion:** A colour of another colour mode is converted at the boundary, before a payload is built (ADR-0453). Fails when the payload carries a colour in another mode than the sprite's, or the core converts it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Indexed sprite and an RGBA session foreground colour (255, 0, 0, 255)")].
do := [boundary_build_payload(session)].
expect := [payload_colour_mode == sprite_mode, payload_fill_colour == ras.convert(session_foreground, sprite_mode), core_converted_colour == false].
```

#### AC-PXL-1507.6 — The core never reads the session
- **Criterion:** The engine core does not read the session for any command. Fails when any path in the engine core reads the session.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(core.session_read_count == 0).
evidence := static("dependency and call scan of the engine core crate").
```

### REQ-PXL-1508 — Insert Text dialog, menu and command

- **Statement:** Edit > Insert Text opens the dialog of section 6, sends one cmd:draw.text with the dialog settings, colours and active cel, leaves the selection unchanged, and Cancel sends no drawing command.
- **Priority:** must

#### AC-PXL-1508.1 — Insert Text dialog controls
- **Criterion:** Edit > Insert Text opens a dialog offering font, size, bold, italic, antialias, hinting, ligatures, a colour and a text field, and no fill, stroke or stroke width. Fails when a listed control is missing, or a fill, stroke or stroke width control is present.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, no dialog open")].
do := [click("ui:menu.edit.insert_text")].
expect := [dialog_controls == ["Font", "Size", "Bold", "Italic", "Antialias", "Hinting", "Ligatures", "Color", "Text"], fill_control_present == false, stroke_control_present == false, stroke_width_control_present == false].
```

#### AC-PXL-1508.2 — Insert Text settings from the dialog
- **Criterion:** Insert Text confirmed sends settings equal to the dialog values, with fill_on true, stroke_on false and stroke_width 1. Fails when a dialog value is not carried into the settings, or fill_on, stroke_on or stroke_width differs from true, false and 1.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open: font InterRegular, size 12, bold true, italic false, antialias true, hinting false, ligatures true, colour (255, 0, 0, 255), text \"Hi\"")].
do := [click("ui:modal.insert_text.ok")].
expect := [settings_font == "InterRegular", settings_size_px == 12, settings_bold == true, settings_italic == false, settings_antialias == true, settings_hinting == false, settings_ligatures == true, fill_on_of_last_command == true, stroke_on_of_last_command == false, stroke_width_of_last_command == 1].
```

#### AC-PXL-1508.3 — Insert Text stroke width is 1
- **Criterion:** The settings Insert Text sends have stroke_width 1, for every dialog value. Fails when any dialog value gives a settings stroke_width other than 1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, text_settings,
        holds(stroke_width(text.insert_text_settings(S)) == 1)).
evidence := universal.
```

#### AC-PXL-1508.4 — Insert Text colour
- **Criterion:** Insert Text confirmed sends fill_colour equal to the dialog colour in the sprite's mode, and stroke_colour equal to it. Fails when fill_colour differs from the dialog colour, or stroke_colour differs from fill_colour.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite, ui:modal.insert_text open with colour (255, 0, 0, 255)")].
do := [click("ui:modal.insert_text.ok")].
expect := [fill_colour_of_last_command == (255, 0, 0, 255), stroke_colour_of_last_command == fill_colour_of_last_command].
```

#### AC-PXL-1508.5 — Insert Text targets the active cel
- **Criterion:** The target of the Insert Text command is the active cel of the active layer and frame. Fails when the target is any cel other than the active cel of the active layer and frame.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("active layer L2 at frame 3, ui:modal.insert_text open")].
do := [click("ui:modal.insert_text.ok")].
expect := [target_of_last_command == active_cel()].
```

#### AC-PXL-1508.6 — cmd:draw.text leaves the selection unchanged
- **Criterion:** cmd:draw.text does not change the selection. Fails when the selection after cmd:draw.text differs from the selection before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("RGBA sprite 64 x 32 with a selection rectangle (2, 2) to (20, 10)")].
do := [cmd:draw.text(state, text_payload)].
expect := [selection_after == selection_before].
```

#### AC-PXL-1508.7 — Edit menu row without a chord
- **Criterion:** The Edit menu has the row ui:menu.edit.insert_text with no default chord. Fails when the Edit menu has no row with that id, or the row has a default chord.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(menu.row_in_edit_menu("ui:menu.edit.insert_text") and menu.row_chord("ui:menu.edit.insert_text") == None()).
evidence := concrete.
```

#### AC-PXL-1508.8 — OK closes the dialog and draws once
- **Criterion:** Clicking OK with non-empty text sends cmd:ui.modal_close with outcome Confirm, then one cmd:draw.text. Fails when the commands sent differ in content or order from cmd:ui.modal_close Confirm followed by one cmd:draw.text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open with the text \"Hi\"")].
do := [click("ui:modal.insert_text.ok")].
expect := [commands_sent == ["cmd:ui.modal_close", "cmd:draw.text"], modal_close_outcome == "Confirm"].
```

#### AC-PXL-1508.9 — Cancel sends no drawing command
- **Criterion:** Clicking Cancel sends cmd:ui.modal_close with outcome Cancel and no drawing command. Fails when Cancel sends a drawing command, or closes with another outcome.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open with the text \"Hi\"")].
do := [click("ui:modal.insert_text.cancel")].
expect := [commands_sent == ["cmd:ui.modal_close"], modal_close_outcome == "Cancel", drawing_commands_sent == 0].
```

#### AC-PXL-1508.10 — Focus order of the Insert Text dialog

- **Criterion:** With `ui:modal.insert_text` open, the focused control after the opening and after each of ten Tab presses follows the order Text, Font, Size, Bold, Italic, Antialias, Hinting, Ligatures, Color, OK, Cancel. Fails when the sequence of focused controls differs from that order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open")].
do := [key_repeat("Tab", 10)].
expect := [focus_sequence == ["Text", "Font", "Size", "Bold", "Italic", "Antialias", "Hinting", "Ligatures", "Color", "OK", "Cancel"]].
```

#### AC-PXL-1508.11 — Escape closes the Insert Text dialog as Cancel

- **Criterion:** With `ui:modal.insert_text` open with the text "Hi", the `Escape` key closes it with outcome Cancel and sends no drawing command. Fails when the modal stays open, closes with another outcome, or any drawing command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open with the text \"Hi\"")].
do := [key("Escape")].
expect := [modal_open == false, commands_sent == ["cmd:ui.modal_close"], modal_close_outcome == "Cancel", drawing_commands_sent == 0].
```

#### AC-PXL-1508.12 — Close box and backdrop close the dialog as Cancel

- **Criterion:** Closing `ui:modal.insert_text` with its close box, or with a click on its backdrop, closes it with outcome Cancel and sends no drawing command. Fails when either gesture closes the modal with another outcome or sends a drawing command.
- **Verification:** ui-interaction
- **Class:** exact
- **Test:** ? The close box and the backdrop of `ui:modal.insert_text` have no widget id in section 6 of text-tool.md or in the shell and modal specifications, and the only modal ids named are `ui:modal.insert_text.ok` and `ui:modal.insert_text.cancel`. Which widget ids name the close box and the backdrop, or should they be given ids?

#### AC-PXL-1508.13 — OK is disabled while the text is empty

- **Criterion:** With `ui:modal.insert_text` open and its text empty, the control `ui:modal.insert_text.ok` is disabled. Fails when `ui:modal.insert_text.ok` is enabled while the text is empty.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("ui:modal.insert_text open with the text empty")].
do := [observe("ui:modal.insert_text.ok")].
expect := [ok_enabled == false].
```

### REQ-PXL-1509 — No text record is kept

- **Statement:** A text command keeps no text record: the history keeps the command and its payload, there is no re-edit gesture or text layer, and a later engine or font change never changes saved pixels (section 4B).
- **Priority:** must

#### AC-PXL-1509.1 — No re-edit gesture and no text layer
- **Criterion:** The user working on a sprite with text has no re-edit gesture and no text layer. Fails when the sprite gains a text layer after a text command, or a re-edit gesture is offered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite 64 x 32 with one image layer")].
do := [cmd:draw.text(state, text_payload)].
expect := [text_layer_count == 0, reedit_gesture_available == false].
```

#### AC-PXL-1509.2 — History keeps the payload as a replay record
- **Criterion:** The history keeps the text command and its payload as a replay record, not a document field. Fails when the history entry is not the command and its payload, or a document field records the text.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite 64 x 32 with one image layer")].
do := [cmd:draw.text(state, text_payload)].
expect := [history_record == text_payload, document_text_field_added == false].
```

#### AC-PXL-1509.3 — A later engine or font change leaves saved pixels
- **Criterion:** A later change of the engine or of a font never changes the pixels of a saved sprite. Fails when the pixels of a saved sprite differ after the engine or a font changes.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("sprite saved after a text command, engine version 1, bundled font InterRegular")].
do := [engine_set_version(2), font_replace_bytes(F), load_sprite(saved)].
expect := [loaded_pixels == saved_pixels].
```

### REQ-PXL-1510 — Font import command

- **Statement:** cmd:text.font_import embeds a font within the limits and refusals of section 7, changes no document or selection, and is reachable from each surface section 7 names.
- **Priority:** must

#### AC-PXL-1510.1 — Font import has no effect on the document or selection
- **Criterion:** cmd:text.font_import emits no effect (its effect list is empty) and has no effect on the sprite, the document or the selection. Fails when a successful or refused import emits an effect, or changes the document or the selection.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               R is cmd:text.font_import(B, state(F)),
               array.len(fx.effects(R)) == 0
               and text.document_of(fx.after(R, state(F))) == text.document_of(state(F))
               and text.selection_of(fx.after(R, state(F))) == text.selection_of(state(F))))).
evidence := universal.
```

#### AC-PXL-1510.2 — Bytes come from the host port
- **Criterion:** The bytes of a font reach the payload from the host font port, a dropped .ttf file being a pick, and the core never reads a file by itself. Fails when the payload bytes do not come from the picked or dropped file, or the core reads a file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("host font port with the file font.ttf"), fixture("font2.ttf dropped on the window")].
do := [host_pick("font.ttf"), host_drop("font2.ttf")].
expect := [payload_bytes_1 == bytes_of("font.ttf"), payload_bytes_2 == bytes_of("font2.ttf"), core_file_reads == 0].
```

#### AC-PXL-1510.3 — Import result is the BLAKE3 hash of the bytes
- **Criterion:** When cmd:text.font_import succeeds, its result is Ok with the BLAKE3-256 hash of the bytes, the value to use as FontRef::Embedded. Fails when a successful import returns a hash other than the BLAKE3-256 of the bytes, or a result other than Ok of it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), text.font_import_accepted(state(F), B)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  cmd:text.font_import.result(B, state(F)) == Ok(text.font_hash(B))))).
evidence := universal.
```

#### AC-PXL-1510.4 — Empty or oversized font refused as too large
- **Criterion:** cmd:text.font_import of empty bytes, or of more than limit.font_embedded_max (4194304) bytes, is refused with err:text.font_too_large and changes no state. Fails when such bytes are accepted, refused with another code, or change the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts"), fixture("0 bytes"), fixture("4194305 bytes")].
do := [cmd:text.font_import(project, empty_bytes), cmd:text.font_import(project, oversize_bytes)].
expect := [result_empty == Err("text.font_too_large"), result_oversize == Err("text.font_too_large"), libraries_fonts_after == libraries_fonts_before].
```

#### AC-PXL-1510.5 — Truncated font refused as invalid
- **Criterion:** cmd:text.font_import of a truncated font file is refused with err:text.font_invalid and changes no state. Fails when the truncated file is accepted, refused with another code, or changes the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts"), fixture("a truncated TrueType file")].
do := [cmd:text.font_import(project, truncated_bytes)].
expect := [result == Err("text.font_invalid"), libraries_fonts_after == libraries_fonts_before].
```

#### AC-PXL-1510.6 — Font limit or 17th font refused
- **Criterion:** cmd:text.font_import is refused with err:text.font_limit when a limit.font_* is exceeded, or when the project already holds limit.fonts_per_project_max (16) fonts and the font is new. Fails when an over-limit font or a 17th new font is accepted, or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project holding 16 embedded fonts"), fixture("a 17th new valid font"), fixture("a font with a glyph of 4001 outline points")].
do := [cmd:text.font_import(project, font_17), cmd:text.font_import(project, over_limit_bytes)].
expect := [result_17th == Err("text.font_limit"), result_over_limit == Err("text.font_limit")].
```

#### AC-PXL-1510.7 — Import needs the project-scope grant
- **Criterion:** cmd:text.font_import issued by an actor without the project-scope grant is refused with err:permission.denied. Fails when the command is accepted for an actor without the grant, or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor without the project-scope grant"), fixture("project with an empty Libraries.fonts")].
do := [cmd:text.font_import(project, bytes, actor)].
expect := [result == Err("permission.denied"), libraries_fonts_after == libraries_fonts_before].
```

#### AC-PXL-1510.8 — Import is one undoable history entry
- **Criterion:** When cmd:text.font_import succeeds for an entry not present before, it records one history entry, and undo removes the entry; when the entry was already present, undo leaves it in the project. Fails when the import records other than one history entry, or undo leaves the new entry in the project, or undo of a repeated import removes the entry that was present before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts"), fixture("project whose Libraries.fonts already holds new_bytes")].
do := [cmd:text.font_import(project, new_bytes), cmd:history.undo, cmd:text.font_import(project_holding_font, new_bytes), cmd:history.undo].
expect := [history_entries_added == 1, libraries_fonts_after_undo == libraries_fonts_before, libraries_fonts_after_repeat_undo == libraries_fonts_before_repeat].
```

#### AC-PXL-1510.9 — Import reachable from every listed surface
- **Criterion:** The font import is reachable from the font field of the Text tool options and of ui:modal.insert_text as Add font file, from the MCP tool text_font_import, and from the CLI eidovra text font-import <file.ttf>. Fails when any of the four surfaces does not send cmd:text.font_import.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Text tool options open"), fixture("ui:modal.insert_text open")].
do := [click("Add font file", "tool options"), click("Add font file", "ui:modal.insert_text"), mcp("text_font_import", "file.ttf"), cli("text font-import", "file.ttf")].
expect := [surfaces_sending_import == ["tool options", "ui:modal.insert_text", "MCP text_font_import", "CLI text font-import"]].
```

### REQ-PXL-1511 — Saved form, classification and undo of embedded fonts

- **Statement:** An embedded font is saved under the BLAKE3-256 of its bytes and checked on load, its commands are ProjectEdit commands gated by the project-scope grant, and each is one project undo step (section 7).
- **Priority:** must

#### AC-PXL-1511.1 — Saved entry keyed by the BLAKE3 of the bytes
- **Criterion:** A project with an embedded font saves the Libraries.fonts entry keyed by the BLAKE3-256 of the file bytes, with the postcard encoding of EmbeddedFont as its value. Fails when the key is not the BLAKE3-256 of the file bytes, or the value is not the postcard encoding of EmbeddedFont.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with the embedded font F, family and bytes of F")].
do := [save_project(project)].
expect := [entry_key == blake3_256(bytes_of(F)), entry_value == postcard(EmbeddedFont(family_of(F), bytes_of(F)))].
```

#### AC-PXL-1511.2 — Same bytes imported twice are one entry
- **Criterion:** Importing the same font bytes twice leaves one entry in Libraries.fonts. Fails when the second import adds a second entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts")].
do := [cmd:text.font_import(F), cmd:text.font_import(F)].
expect := [fonts_entries == 1].
```

#### AC-PXL-1511.3 — Entry whose key is not the hash is rejected
- **Criterion:** A load that finds a Libraries.fonts entry whose key is not the BLAKE3-256 of its bytes rejects the project as corrupt. Fails when such a project loads, or is refused with another code than err:store.corrupt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved project whose Libraries.fonts entry key is not the hash of its bytes")].
do := [load_project(saved)].
expect := [load_result == Err("store.corrupt")].
```

#### AC-PXL-1511.4 — Entry whose bytes fail the parse is rejected
- **Criterion:** A load that finds a Libraries.fonts entry whose bytes fail the parse of section 4A step 1 rejects the project as corrupt. Fails when such a project loads, or is refused with another code than err:store.corrupt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved project whose Libraries.fonts entry bytes fail the section 4A step 1 parse, with the key equal to their hash")].
do := [load_project(saved)].
expect := [load_result == Err("store.corrupt")].
```

#### AC-PXL-1511.5 — Both font commands are ProjectEdit
- **Criterion:** Both cmd:text.font_import and cmd:text.font_remove are ProjectEdit commands. Fails when either command is classified as other than ProjectEdit.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(command_class(cmd:text.font_import) == ProjectEdit() and command_class(cmd:text.font_remove) == ProjectEdit()).
evidence := concrete.
```

#### AC-PXL-1511.6 — Any actor with the project grant may import
- **Criterion:** An actor that holds its project-scope grant may issue cmd:text.font_import, and the command is accepted. Fails when the command is refused for an actor that holds the project-scope grant.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor holding the project-scope grant"), fixture("project with an empty Libraries.fonts")].
do := [cmd:text.font_import(project, bytes, actor)].
expect := [result == Ok(text.font_hash(bytes_of(F)))].
```

#### AC-PXL-1511.7 — Each font command is one project undo step
- **Criterion:** Each of cmd:text.font_import and cmd:text.font_remove is one project undo step. Fails when the import and the removal together record other than two project undo steps.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an empty Libraries.fonts")].
do := [cmd:text.font_import(project, F), cmd:text.font_remove(project, hash_of(F))].
expect := [project_undo_steps_added == 2].
```

### REQ-PXL-1512 — Font removal and font list

- **Statement:** cmd:text.font_remove and qry:text.fonts behave as section 7 states: removal is refused for an absent hash, undoable, allowed while history names the font, and the list is in key order.
- **Priority:** must

#### AC-PXL-1512.1 — Font removal has no effect on the document or selection
- **Criterion:** cmd:text.font_remove has no effect on the sprite, the document or the selection. Fails when a successful or refused removal changes the document or the selection.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, content_hash,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               R is cmd:text.font_remove(H, state(F)),
               text.document_of(fx.after(R, state(F))) == text.document_of(state(F))
               and text.selection_of(fx.after(R, state(F))) == text.selection_of(state(F))))).
evidence := universal.
```

#### AC-PXL-1512.2 — Removing an absent hash is not found
- **Criterion:** cmd:text.font_remove naming a hash the project does not hold is refused with err:text.font_not_found and changes no state. Fails when the removal of an absent hash succeeds, is refused with another code, or changes the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project that does not hold the hash H")].
do := [cmd:text.font_remove(H)].
expect := [result == Err("text.font_not_found"), libraries_fonts_after == libraries_fonts_before].
```

#### AC-PXL-1512.3 — Removal needs the project-scope grant
- **Criterion:** cmd:text.font_remove issued by an actor without the project-scope grant is refused with err:permission.denied. Fails when the removal is accepted for an actor without the grant, or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor without the project-scope grant"), fixture("project holding the font H")].
do := [cmd:text.font_remove(project, H, actor)].
expect := [result == Err("permission.denied"), font_present(H) == true].
```

#### AC-PXL-1512.4 — Removal is one undoable history entry
- **Criterion:** A successful cmd:text.font_remove records one undoable history entry. Fails when the removal records other than one history entry, or undo does not restore the font.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project holding the font H")].
do := [cmd:text.font_remove(H), cmd:history.undo].
expect := [history_entries_added == 1, font_present_after_undo == true].
```

#### AC-PXL-1512.5 — Removal reachable from the font list and the surfaces
- **Criterion:** The font removal is reachable from the font list of the tool options, as MCP tool text_font_remove and as CLI eidovra text font-remove <hash>. Fails when any of the three surfaces does not send cmd:text.font_remove.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Text tool options with the font list open")].
do := [click("Remove font", "font list"), mcp("text_font_remove", H), cli("text font-remove", H)].
expect := [surfaces_sending_remove == ["font list", "MCP text_font_remove", "CLI text font-remove"]].
```

#### AC-PXL-1512.6 — Removal allowed while history names the font
- **Criterion:** A removal of a font is allowed while commands of the history name the font. Fails when the removal is refused while a history command names the font.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("history holding a cmd:draw.text that names the font H"), fixture("project holding the font H")].
do := [cmd:text.font_remove(H)].
expect := [result == Ok(unit()), font_present(H) == false].
```

#### AC-PXL-1512.7 — Undoing the removal restores the font
- **Criterion:** Undoing a removal of a font restores the font. Fails when the font is absent after the undo of its removal.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project holding the font H")].
do := [cmd:text.font_remove(H), cmd:history.undo].
expect := [font_present(H) == true].
```

#### AC-PXL-1512.8 — Font list in key order with hash, family and size
- **Criterion:** qry:text.fonts returns the embedded fonts in key order, each as { hash, family, size }. Fails when the entries are not in key order, or an entry lacks one of hash, family and size.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, text_font_list_case,
        holds(qry:text.fonts(state(S), project(S)) == Ok(text.font_list_in_key_order(state(S), project(S))))).
evidence := universal.
```

#### AC-PXL-1512.9 — Font list shown on the surfaces
- **Criterion:** The font list is shown in the tool options and in ui:modal.insert_text, and is reachable as MCP tool text_fonts and CLI eidovra text fonts. Fails when the list is not shown on either panel, or a surface does not reach it, or a surface shows or returns a list that lacks a font of the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project holding the font H")].
do := [open("font list", "tool options"), open("ui:modal.insert_text"), mcp("text_fonts"), cli("text fonts")].
expect := [list_shown_in == ["tool options", "ui:modal.insert_text"], mcp_tool == "text_fonts", cli_command == "eidovra text fonts", list_holds_font_H_on_every_surface == true].
```

### REQ-PXL-1513 — Font references

- **Statement:** Font references resolve as section 7 rules 1 to 4 state: a bundled font always, an embedded font while the project holds its hash, never a silent substitution, and identical pixels for the same payload and font bytes.
- **Priority:** must

#### AC-PXL-1513.1 — Bundled fonts resolve to the pinned bytes
- **Criterion:** Each bundled font resolves, in every build, to the bytes whose SHA-256 is the manifest value of tokens.md section 3.1. Fails when a bundled font resolves to bytes whose SHA-256 differs from its manifest value.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, font_key, holds(sha256(text.bundled_bytes(K)) == text.manifest_sha256(K))).
evidence := exhaustive.
```

#### AC-PXL-1513.2 — Embedded font resolves to its held bytes
- **Criterion:** An `Embedded` font resolves to the bytes held in `Libraries.fonts` under its hash, on every platform. Fails when the resolved bytes differ from the bytes held under the hash, or the resolution differs between platforms.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project whose Libraries.fonts holds an entry H with bytes B")].
do := [cmd:draw.text(state, payload_naming(Embedded(H)))].
expect := [resolved_font_bytes == B, resolved_font_bytes_on_each_platform_equal == true].
```

#### AC-PXL-1513.3 — Replay uses the font it named
- **Criterion:** A stored text command replays with the font it named, as ADR-0450 records it. Fails when the replay uses a font other than the one the stored command names.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("stored cmd:draw.text naming Embedded(H), recorded in history"), fixture("font H held in Libraries.fonts")].
do := [replay(stored_command)].
expect := [replay_font == Embedded(H)].
```

#### AC-PXL-1513.4 — Embedded font available exactly when held
- **Criterion:** An `Embedded` font is available exactly when `Libraries.fonts` of the project holds its hash. Fails when a draw with the font succeeds without the hash held, or fails with err:draw.font_unavailable while the hash is held.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project holding the hash H"), fixture("project not holding the hash H")].
do := [cmd:draw.text(held_state, payload_naming(Embedded(H))), cmd:draw.text(absent_state, payload_naming(Embedded(H)))].
expect := [result_when_held \== Err("draw.font_unavailable"), result_when_absent == Err("draw.font_unavailable")].
```

#### AC-PXL-1513.5 — Removed font refused with no change
- **Criterion:** A reference to an embedded font that was removed is refused with err:draw.font_unavailable, with no state change. Fails when the command succeeds, changes state, or is refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("embedded font H removed by cmd:text.font_remove")].
do := [cmd:draw.text(state, payload_naming(Embedded(H)))].
expect := [result == Err("draw.font_unavailable"), state_after == state_before].
```

#### AC-PXL-1513.6 — No silent font substitution
- **Criterion:** The core never substitutes another font for an unresolved reference. Fails when a different font is used for a draw whose reference does not resolve.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("embedded font H removed by cmd:text.font_remove")].
do := [cmd:draw.text(state, payload_naming(Embedded(H)))].
expect := [result == Err("draw.font_unavailable"), substituted_font_used == false].
```

#### AC-PXL-1513.7 — Font bytes enter only through the import command
- **Criterion:** Font bytes enter the application only through cmd:text.font_import from the host font port, and the core reads no system font and no file on its own initiative. Fails when font bytes enter by any other command, or the core reads a system font or a file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("application with the host font port and the engine core")].
do := [cmd:draw.text(state, payload_system_font("Arial")), cmd:draw.text(state, payload_file_path("font.ttf")), cmd:text.font_import(project, port_bytes)].
expect := [bytes_entered_only_via == "cmd:text.font_import", system_font_reads == 0, core_file_reads == 0].
```

#### AC-PXL-1513.8 — Command payloads carry no path
- **Criterion:** No command payload can carry a file path. Fails when any command payload type has a field that holds a file path.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, command_payload, holds(\+ payload_carries_path(P))).
evidence := static("type definitions of every command payload struct in the command registry").
```

#### AC-PXL-1513.9 — Same payload and font bytes give the same pixels
- **Criterion:** The same payload and the same font bytes give the same pixels on every platform (INV-PXL-001 for text). Fails when two platforms render the same payload and font bytes to different pixels.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("payload P and the bundled font InterRegular"), fixture("the same payload rendered on each supported platform")].
expect := [pixels_on_platform_A == pixels_on_platform_B].
```

## 9. Testing requirements

### TEST-PXL-834 — Verification of AC-PXL-834.1

- **Verifies:** AC-PXL-834.1, AC-PXL-834.2, AC-PXL-834.3
- **Method:** unit table over the five violations and the accepted bounds; default equality.

### TEST-PXL-835 — Verification of AC-PXL-835.1, AC-PXL-835.2, AC-PXL-835.3, AC-PXL-835.4, AC-PXL-835.5

- **Verifies:** AC-PXL-835.1, AC-PXL-835.2, AC-PXL-835.3, AC-PXL-835.4, AC-PXL-835.5, AC-PXL-835.6, AC-PXL-835.7, AC-PXL-835.8, AC-PXL-835.9, AC-PXL-835.10, AC-PXL-835.11, AC-PXL-835.12, AC-PXL-835.13, AC-PXL-835.14, AC-PXL-835.15, AC-PXL-835.16, AC-PXL-835.17, AC-PXL-835.18, AC-PXL-835.19, AC-PXL-835.20, AC-PXL-835.21, AC-PXL-835.22
- **Method:** golden images of the 36 combinations of AC-PXL-835.1, checked against `tests/golden/text/MANIFEST.toml` (below); exhaustive check of the snap; unit table of the refusals; property tests of preview, placement and the engine steps.

**The goldens (AC-PXL-835.1).** `tests/golden/text/` holds one file per combination, `<text>-<size>-<aa>-<style>.rgba` (text `hello` or `hiyo`; size `8`, `12`, `16`; aa `aa` or `noaa`; style `fill`, `stroke1`, `both2`), 8,192 bytes each, and `MANIFEST.toml` with one `[[golden]]` entry per file (36) holding `name`, `text`, `size`, `antialias`, `style`, `font` (`InterRegular`), `font_sha256` (the manifest SHA-256 of `Inter-Regular.ttf`, `frontend/design-system/tokens.md` section 3.1), `engine` (the version string of `eidovra-text`) and `blake3` (64 lowercase hexadecimal characters, the BLAKE3-256 of the 8,192 bytes). The golden bytes cannot be produced without running the engine, so they are generated once by the tool `eidovra-text-golden --write`, which runs the engine of section 4A on the fixtures of AC-PXL-835.1, and a human reviews the 36 images before the manifest is committed. A later change of the manifest is a recorded decision (an ADR naming the reason). The check every golden must pass: (1) the file's BLAKE3-256 equals the manifest value and the manifest's `font_sha256` equals the vendored font's; (2) the command run through the product boundary on the fixture gives a cel equal to the golden file byte for byte; (3) an independent second implementation, the reference definitions of section 4A (`text.engine_reference`), gives the same bytes for the 36 combinations, so a defect that engine and golden share cannot pass alone. The pixel rule of a golden pixel is the ink rule of section 4 step 7 on a transparent cel: alpha is the coverage, the colour is the pass colour, and the stroke pass is written over the fill pass.

### TEST-PXL-836 — Verification of AC-PXL-836.1, AC-PXL-836.2

- **Verifies:** AC-PXL-836.1, AC-PXL-836.2, AC-PXL-836.3, AC-PXL-836.4, AC-PXL-836.5, AC-PXL-836.6, AC-PXL-836.7
- **Method:** UI interaction scripts through the boundary, counting the commands sent.

### TEST-PXL-838 — Verification of AC-PXL-838.1

- **Verifies:** AC-PXL-838.1, AC-PXL-838.2
- **Method:** unit tests with a test font that is imported, removed and over each limit.

### TEST-PXL-1500 — Verification of AC-PXL-1500.1, AC-PXL-1500.2, AC-PXL-1500.3, AC-PXL-1500.4, AC-PXL-1500.5, AC-PXL-1500.6, AC-PXL-1500.7, AC-PXL-1500.8, AC-PXL-1500.9, AC-PXL-1500.10, AC-PXL-1500.11, AC-PXL-1500.12, AC-PXL-1500.13, AC-PXL-1500.14, AC-PXL-1500.15, AC-PXL-1500.16, AC-PXL-1500.17

- **Verifies:** AC-PXL-1500.1, AC-PXL-1500.2, AC-PXL-1500.3, AC-PXL-1500.4, AC-PXL-1500.5, AC-PXL-1500.6, AC-PXL-1500.7, AC-PXL-1500.8, AC-PXL-1500.9, AC-PXL-1500.10, AC-PXL-1500.11, AC-PXL-1500.12, AC-PXL-1500.13, AC-PXL-1500.14, AC-PXL-1500.15, AC-PXL-1500.16, AC-PXL-1500.17
- **Method:** unit; static-analysis; integration; property; exhaustive; perf-regression.

### TEST-PXL-1501 — Verification of AC-PXL-1501.1, AC-PXL-1501.2, AC-PXL-1501.3, AC-PXL-1501.4, AC-PXL-1501.5, AC-PXL-1501.6, AC-PXL-1501.7, AC-PXL-1501.8, AC-PXL-1501.9, AC-PXL-1501.10

- **Verifies:** AC-PXL-1501.1, AC-PXL-1501.2, AC-PXL-1501.3, AC-PXL-1501.4, AC-PXL-1501.5, AC-PXL-1501.6, AC-PXL-1501.7, AC-PXL-1501.8, AC-PXL-1501.9, AC-PXL-1501.10
- **Method:** property.

### TEST-PXL-1502 — Verification of AC-PXL-1502.1, AC-PXL-1502.2, AC-PXL-1502.3, AC-PXL-1502.4, AC-PXL-1502.5, AC-PXL-1502.6, AC-PXL-1502.7

- **Verifies:** AC-PXL-1502.1, AC-PXL-1502.2, AC-PXL-1502.3, AC-PXL-1502.4, AC-PXL-1502.5, AC-PXL-1502.6, AC-PXL-1502.7
- **Method:** property.

### TEST-PXL-1503 — Verification of AC-PXL-1503.1, AC-PXL-1503.2, AC-PXL-1503.3, AC-PXL-1503.4, AC-PXL-1503.5

- **Verifies:** AC-PXL-1503.1, AC-PXL-1503.2, AC-PXL-1503.3, AC-PXL-1503.4, AC-PXL-1503.5
- **Method:** property.

### TEST-PXL-1504 — Verification of AC-PXL-1504.1, AC-PXL-1504.2, AC-PXL-1504.3, AC-PXL-1504.4, AC-PXL-1504.5, AC-PXL-1504.6, AC-PXL-1504.7, AC-PXL-1504.8, AC-PXL-1504.9

- **Verifies:** AC-PXL-1504.1, AC-PXL-1504.2, AC-PXL-1504.3, AC-PXL-1504.4, AC-PXL-1504.5, AC-PXL-1504.6, AC-PXL-1504.7, AC-PXL-1504.8, AC-PXL-1504.9
- **Method:** integration; property.

### TEST-PXL-1505 — Verification of AC-PXL-1505.1, AC-PXL-1505.2

- **Verifies:** AC-PXL-1505.1, AC-PXL-1505.2
- **Method:** property; integration.

### TEST-PXL-1506 — Verification of AC-PXL-1506.1, AC-PXL-1506.2, AC-PXL-1506.3, AC-PXL-1506.4, AC-PXL-1506.5, AC-PXL-1506.6, AC-PXL-1506.7, AC-PXL-1506.8, AC-PXL-1506.9, AC-PXL-1506.10, AC-PXL-1506.11

- **Verifies:** AC-PXL-1506.1, AC-PXL-1506.2, AC-PXL-1506.3, AC-PXL-1506.4, AC-PXL-1506.5, AC-PXL-1506.6, AC-PXL-1506.7, AC-PXL-1506.8, AC-PXL-1506.9, AC-PXL-1506.10, AC-PXL-1506.11, AC-PXL-1506.12
- **Method:** integration; ui-interaction.

### TEST-PXL-1507 — Verification of AC-PXL-1507.1, AC-PXL-1507.2, AC-PXL-1507.3, AC-PXL-1507.4, AC-PXL-1507.5, AC-PXL-1507.6

- **Verifies:** AC-PXL-1507.1, AC-PXL-1507.2, AC-PXL-1507.3, AC-PXL-1507.4, AC-PXL-1507.5, AC-PXL-1507.6
- **Method:** ui-interaction; integration; static-analysis.

### TEST-PXL-1508 — Verification of AC-PXL-1508.1, AC-PXL-1508.2, AC-PXL-1508.3, AC-PXL-1508.4, AC-PXL-1508.5, AC-PXL-1508.6, AC-PXL-1508.7, AC-PXL-1508.8, AC-PXL-1508.9

- **Verifies:** AC-PXL-1508.1, AC-PXL-1508.2, AC-PXL-1508.3, AC-PXL-1508.4, AC-PXL-1508.5, AC-PXL-1508.6, AC-PXL-1508.7, AC-PXL-1508.8, AC-PXL-1508.9, AC-PXL-1508.10, AC-PXL-1508.11, AC-PXL-1508.12, AC-PXL-1508.13
- **Method:** ui-interaction; property; integration; unit.

### TEST-PXL-1509 — Verification of AC-PXL-1509.1, AC-PXL-1509.2, AC-PXL-1509.3

- **Verifies:** AC-PXL-1509.1, AC-PXL-1509.2, AC-PXL-1509.3
- **Method:** integration; replay.

### TEST-PXL-1510 — Verification of AC-PXL-1510.1, AC-PXL-1510.2, AC-PXL-1510.3, AC-PXL-1510.4, AC-PXL-1510.5, AC-PXL-1510.6, AC-PXL-1510.7, AC-PXL-1510.8, AC-PXL-1510.9

- **Verifies:** AC-PXL-1510.1, AC-PXL-1510.2, AC-PXL-1510.3, AC-PXL-1510.4, AC-PXL-1510.5, AC-PXL-1510.6, AC-PXL-1510.7, AC-PXL-1510.8, AC-PXL-1510.9
- **Method:** property; integration.

### TEST-PXL-1511 — Verification of AC-PXL-1511.1, AC-PXL-1511.2, AC-PXL-1511.3, AC-PXL-1511.4, AC-PXL-1511.5, AC-PXL-1511.6, AC-PXL-1511.7

- **Verifies:** AC-PXL-1511.1, AC-PXL-1511.2, AC-PXL-1511.3, AC-PXL-1511.4, AC-PXL-1511.5, AC-PXL-1511.6, AC-PXL-1511.7
- **Method:** integration; unit.

### TEST-PXL-1512 — Verification of AC-PXL-1512.1, AC-PXL-1512.2, AC-PXL-1512.3, AC-PXL-1512.4, AC-PXL-1512.5, AC-PXL-1512.6, AC-PXL-1512.7, AC-PXL-1512.8, AC-PXL-1512.9

- **Verifies:** AC-PXL-1512.1, AC-PXL-1512.2, AC-PXL-1512.3, AC-PXL-1512.4, AC-PXL-1512.5, AC-PXL-1512.6, AC-PXL-1512.7, AC-PXL-1512.8, AC-PXL-1512.9
- **Method:** property; integration.

### TEST-PXL-1513 — Verification of AC-PXL-1513.1, AC-PXL-1513.2, AC-PXL-1513.3, AC-PXL-1513.4, AC-PXL-1513.5, AC-PXL-1513.6, AC-PXL-1513.7, AC-PXL-1513.8, AC-PXL-1513.9

- **Verifies:** AC-PXL-1513.1, AC-PXL-1513.2, AC-PXL-1513.3, AC-PXL-1513.4, AC-PXL-1513.5, AC-PXL-1513.6, AC-PXL-1513.7, AC-PXL-1513.8, AC-PXL-1513.9
- **Method:** exhaustive; integration; replay; static-analysis.

## 10. Security

The text and the font bytes are data; the engine runs inside the sandbox of the host (`security/`), reads no file and no network, and the font port is the only way font bytes arrive (section 7 rule 3). A font file
is untrusted input: the limits at the head of this file (file size, glyph count, outline points, composite depth, lookup count, and `limit.text_work_max` for the work of a command) bound the memory and the work of the engine, the peak memory being bounded by AC-PXL-1500.16, and every offset is range checked (section 4A step 1). [checks: PC-C2-111, AC-PXL-1500.15, AC-PXL-1500.16, AC-PXL-1500.17]

## 11. References

- https://www.pixel-editor.org/docs/text-tool/ (options), https://www.pixel-editor.org/docs/context-bar/ (the Text tool shows the context bar), https://www.pixel-editor.org/release-notes/ (1.3.11-beta1, 1.3.14, 1.3.15, 1.3.17.1).
- `stroke-model.md` (pipeline, DrawReceipt, DrawPreview), `ink-modes.md` section 2 (`ink_apply`), `colour.md` (ToolSettings), `frontend/design-system/tokens.md` section 3.1 (bundled fonts), ADR-0450, ADR-0477, ADR-1184.

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model.

### type:PxlTextCase

- **Owner:** PXL

A state and a text payload.

```rust
pub struct PxlTextCase {
    pub state: AppState,
    pub payload: TextDrawInput,
}
```

### type:PxlTextEngineCase

- **Owner:** PXL

One engine step of section 4A with its input.

```rust
pub struct PxlTextEngineCase {
    pub step: u8,           // 2 scale, 3 shaping, 4 hinting, 5 bold, 6 italic, 8 fill, 9 stroke
    pub input: Vec<i64>,
}
```

### type:PxlFontImportCase

- **Owner:** PXL

A state, the import payload and the expected result.

```rust
pub struct PxlFontImportCase {
    pub state: AppState,
    pub payload: (Id<Project>, Vec<u8>),
    pub expected: Result<ContentHash, String>,
}
```

### type:PxlTextSettingsCase

- **Owner:** PXL

A state, a project and the settings of the Text tool that `cmd:tool.set_settings` receives.

```rust
pub struct PxlTextSettingsCase {
    pub state: AppState,
    pub project: Id<Project>,
    pub settings: ToolSettings,
}
```

### type:PxlTextViolationCase

- **Owner:** PXL

A state, a payload that violates exactly one row of the decision table, and the code of that row.

```rust
pub struct PxlTextViolationCase {
    pub state: AppState,
    pub payload: TextDrawInput,
    pub code: String,
}
```

### type:PxlTextPlacementCase

- **Owner:** PXL

An image size and an origin.

```rust
pub struct PxlTextPlacementCase {
    pub origin: (i32, i32),
    pub width: i32,
    pub height: i32,
}
```
