# Parity gaps: Convolution Matrix with user matrices, adjustments and filters on Indexed sprites, quantisation of a palette range

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-907 to REQ-PXL-911 and TEST-PXL-906 to TEST-PXL-908. Decisions: ADR-1209 (supersedes ADR-0468 for the matrix list), ADR-1210 (supersedes ADR-0478 for `useRange`), ADR-1211 (supersedes ADR-0467).
The commands are in the `image` namespace (contracts §9.1), owned by PXL. The adjustments, filters and the quantisation are in `color-image/adjustments.md`, `color-image/filters.md` and `color-image/convert-replace.md`; this file adds to them and does not restate them.

Sources, fetched 2026-12-12. https://www.pixel-editor.org/docs/fx/ lists the Convolution Matrix effect (F9) as a list of convolution-matrix filters and gives no way to load matrices; https://www.pixel-editor.org/api/command/ConvolutionMatrix has the parameters `ui`, `channels`, `tiledMode` and
`fromResource` (the name of a predefined matrix) and says that customised matrices are expected in future versions. The pixel editor source (`src/app/commands/filters/cmd_convolution_matrix.cpp`) shows a stock of named matrices that the dialog lists, a Reload button that reads the stock again, and a saved "Selected" name;
the stock file `data/convmatr.def` (read 2026-12-12) defines one matrix per entry in a text line form `name width height centre-x centre-y { weights } divisor bias target`, where the divisor and the bias may be `auto` and the target is a subset of `rgba`. pixel editor therefore does load matrices from a text resource; the form is the one §2.3 parses.
https://www.pixel-editor.org/api/command/ColorQuantization has `ui`, `withAlpha`, `maxColors`, `useRange` ("replace current range", default false) and `algorithm`. The pixel editor source of the colour-quantisation command (`cmd_color_quantization.cpp`) shows that with `useRange` the quantised
colours are written into the selected palette entries of a copy of the current palette, and without it a new palette is created. The pixel editor source of the filters (`src/filters/*.cpp`, `filter_manager_impl.cpp`, read 2026-12-12) shows how filters treat Indexed sprites (§3).
The pages https://www.pixel-editor.org/docs/adjustments/ and https://www.pixel-editor.org/docs/fx/ do not say which filters accept Indexed sprites. Where a rule below goes beyond what the source shows it is marked as an Eidovra decision.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-907 | Convolution with a matrix of the user's own |
| Requirement | REQ-PXL-908 | Reading matrix definitions from text |
| Requirement | REQ-PXL-909 | Quantisation that replaces a range of palette entries |
| Requirement | REQ-PXL-910 | Adjustments on an Indexed sprite without a selection change the palette |
| Requirement | REQ-PXL-911 | Adjustments and filters on Indexed pixels, with the index channel |
| Command | cmd:image.convolution_matrix | Convolution with a user matrix |
| Query | qry:image.parse_convolution_matrices | Parse matrix definitions from text |
| Command | cmd:prefs.convolution_matrix_save | Save a matrix in the per-user library |
| Command | cmd:prefs.convolution_matrix_delete | Delete a matrix of the per-user library |
| Query | qry:prefs.convolution_matrices | List the per-user matrix library |
| Type | type:ConvolutionMatrix | A user convolution matrix |
| Type | type:MatrixDivisor | Auto or a fixed divisor |
| Type | type:MatrixBias | Auto or a fixed bias |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.convolution_side_max` | `17` | cells per side of a matrix (the largest matrix of the pixel editor's stock) | `REQ-PXL-907` |
| `limit.convolution_value_max` | `65535` | absolute value of a weight, a divisor or a bias | `REQ-PXL-907` |
| `limit.convolution_text_bytes_max` | `262144` | bytes of matrix definition text | `REQ-PXL-908` |
| `limit.convolution_library_max` | `64` | matrices in the per-user matrix library | `REQ-PXL-908` |

## 2. Convolution with a user matrix

### 2.1 Types

### type:ConvolutionMatrix

- **Owner:** PXL

```rust
pub struct ConvolutionMatrix {
    pub name: String,            // 1 to 64 bytes, no control character (U+0000..U+001F, U+007F); a label, not an identifier
    pub width: u8,               // 1..=17
    pub height: u8,              // 1..=17
    pub centre_x: u8,            // 0..width
    pub centre_y: u8,            // 0..height
    pub weights: Vec<i32>,       // width * height values, row-major, each in -65535..=65535
    pub divisor: MatrixDivisor,
    pub bias: MatrixBias,
    pub target: ChannelSet,      // the channels the matrix suggests; the command's `channels` decides
}
```

### type:MatrixDivisor

- **Owner:** PXL

```rust
pub enum MatrixDivisor { Auto, Value(i32) }   // Value is non-zero, |v| <= 65535
```

### type:MatrixBias

- **Owner:** PXL

```rust
pub enum MatrixBias { Auto, Value(i32) }      // |v| <= 65535
```

### 2.2 Algorithm

A matrix `k` with `width` columns, `height` rows and centre `(cx, cy)` is applied by the rule of `color-image/filters.md` §4.2 with these generalisations. For each selected channel `c`, over the working region, and for the output pixel `(x, y)`:

```
s    = Σ over i in 0..height, j in 0..width of  k[i][j] · v_c(x + j − cx, y + i − cy)
sum  = Σ k[i][j]
d    = Value(n) → n ;  Auto → (sum if sum ≠ 0 else 1)
b    = Value(n) → n ;  Auto → (128 if sum == 0 else 0)
out  = clamp_0_255( round_half_even(s / d) + b )          (colour channels)
out  = clamp_0_255( round_half_even(s / d) )              (alpha: no bias)
```

`round_half_even(s / d)` is the exact rational `s / d` rounded to the nearest integer with ties to the even integer, for either sign of `d`. A position outside the stored bounds of the cel reads 0 in every channel. The working region is the stored bounds `B` of the cel extended by the reach of the matrix:
`width − 1 − cx` on the left, `cx` on the right, `height − 1 − cy` above and `cy` below (for a 3 by 3 matrix with its centre in the middle that is 1 on every side, the growth of `filters.md` §4.2); the stored bounds of the cel become that region. The zeroing rule of `filters.md` §4.2 and the mask clip apply unchanged.
The rules of `Auto` follow the pixel editor's `auto` (the sum of the weights as the divisor) with Eidovra's guard against a zero sum: a divisor of 0 is never used, and a zero-sum matrix gets the bias 128, as the Emboss preset does, so that its result stays visible (Eidovra decision, the pixel editor pages being silent on the zero case).
The five presets of `filters.md` §4.1 are the matrices of width 3, height 3, centre `(1, 1)`, `Value(d)` and `Value(offset)` of their table, so `cmd:image.convolution` with a preset and `cmd:image.convolution_matrix` with that matrix give the same result (AC-PXL-907.2). The transparent-neighbour renormalisation of the pixel editor's filter
(a neighbour of alpha 0 does not count in the divisor) is not applied: Eidovra reads outside and transparent pixels as 0 and applies the zeroing rule, as for the presets (ADR-0468 item 1 stands).

**Limits.** `width` and `height` are in `1..=17` (`limit.convolution_side_max`), the centre is inside the matrix, `weights` has `width · height` entries, and every weight, divisor and bias has an absolute value of at most `limit.convolution_value_max`; a violation is `err:image.invalid_matrix`.
The sum `s` is at most `289 · 65535 · 255` in absolute value and fits `i64`.

### 2.3 Where user matrices come from (the per-user matrix library)

A matrix reaches the payload of `cmd:image.convolution_matrix` from the five presets, from the text the user loads through `qry:image.parse_convolution_matrices` (§2.4, so a `convmatr.def` file of an pixel editor user can be used), from the matrix the user types, or from the per-user matrix library below. The owner decided on 2026-12-12 (as recommended) that the named matrices the user keeps persist in a per-user library and that no folder is scanned: the library is
data of the user, not of a project, and no file outside the sandbox is read except through the file pick of Load Matrices.

**Stored shape.** The library is the user preference `filters.user_convolution_matrices` (`classic/part-d-preferences.md` §1.15): an ordered list of at most `limit.convolution_library_max` (64) `ConvolutionMatrix` values, saved in the UI preferences file (`contracts.md` §9.2) in the stored encoding of that file with the fields of the type in declaration order (`name` UTF-8 text, `width`, `height`, `centre_x`, `centre_y` as integers, `weights` as an integer list, `divisor` and `bias` as `auto` or the integer, `target` as the letters of §2.4 in the order `r`, `g`, `b`, `a`; the `index` flag is not stored and is false on load). Names are unique in the library (byte equality); the order is the order of first save. The library never reaches a project store, a command envelope of a document or an export. It is reset to empty by `cmd:prefs.reset` with scope All.

**Commands.** They are preference commands: no document, no history entry, no undo (`Undo: none`), and the write of the file is coalesced as for `cmd:prefs.set`.

- `cmd:prefs.convolution_matrix_save` `{ matrix: ConvolutionMatrix }` appends the matrix, or replaces the entry of the same name in place. Errors: `err:image.invalid_matrix` (the checks of §2.2 and the name rule), `err:image.matrix_library_full` (a new name while the library holds 64 entries).
- `cmd:prefs.convolution_matrix_delete` `{ name: String }` removes the entry of that name; `err:image.matrix_not_found` when none has it.
- `qry:prefs.convolution_matrices` returns the list in stored order.

The dialog lists the five presets first, then the library in stored order, then the matrices parsed from loaded text for the session; its Save action sends the save command for the matrix on display, and its Delete action the delete command. The save, the list and the delete are reachable by MCP (`prefs_convolution_matrix_save`, `prefs_convolution_matrix_delete`, `prefs_convolution_matrices`) and by CLI (`eidovra prefs matrix-save`, `eidovra prefs matrix-delete`, `eidovra prefs matrices`) under the grants of `prefs` commands (an agent session needs the explicit user grant that every `prefs` write needs). AC-PXL-908.3 covers them.

### 2.4 The definition text

`qry:image.parse_convolution_matrices` reads text of the form that the pixel editor's stock uses. Lines starting with `#` (after optional spaces) are comments; the rest is a sequence of entries, each `name width height centre_x centre_y { w0 w1 ... } divisor bias target`, separated by any white space including line breaks. `name` is a token without white space
(it may hold parentheses and punctuation); `width`, `height`, `centre_x`, `centre_y` and the weights are decimal integers (a leading sign allowed); `divisor` is a non-zero integer or `auto`; `bias` is an integer (a leading `+` allowed) or `auto`; `target` is a non-empty string of the letters `r`, `g`, `b`, `a` in any order, each at most once,
and sets the matrix's `target` (the letter `a` selects alpha; for Grayscale `r`, `g` and `b` select the value channel; `index` is not a letter of the text and stays false). The entries are returned in text order, and a repeated name is returned twice. The limits of §2.2 apply to every entry.

## 3. Adjustments and filters on Indexed sprites (supersedes ADR-0467)

pixel editor applies its colour adjustments and filters to Indexed sprites (the source of each filter has an indexed path). Eidovra does the same, with these rules. In them, `colour(p)` is `indexed_to_rgba` of the pixel `p` (`raster/colour-modes.md` §8.3), the transparent index having alpha 0, and
`to_index(c, p)` is the result of RAS's Rgba to Indexed rule (`colour-modes.md` §8.7: alpha below 128 gives the transparent index; else an exact RGBA match, lowest index; else the nearest entry by §8.5) with one addition of Eidovra's: when `c` equals `colour(p)` exactly, the result is `p` itself, so a neutral setting is the identity even when
the palette holds duplicate colours.

### 3.1 The palette form (REQ-PXL-910)

For brightness and contrast, hue and saturation, and colour curves, on an Indexed sprite that has **no pixel selection** (`mask` is `None`), the command changes the palette and no pixel. This is the pixel editor's rule: its hue and saturation and its brightness and contrast filters leave the pixels alone when no selection is active, because the change has been
made to the palette; the colour-curve source shows a pixel path only, and Eidovra gives it the same rule as the other two (a reversible decision, `ledger-WG-6836.md`).

- The entries changed are `entries` when it is `Some` (strictly increasing indices, each below the palette length, else `err:image.index_out_of_range`; an empty or non-increasing list is `err:image.invalid_parameter`), otherwise every entry of the palette.
- Each changed entry becomes the result of the command's per-pixel rule (`adjustments.md` §4 to §6) applied to the entry's RGBA colour with the selected channels. The palette length and every index of every cel are unchanged. The change is RAS `palette.edit` of each entry (`raster/palette.md` §6.5), which never moves an index.
- `scope` is not read: no cel is written, so the lock, paintable and derived checks of the decision table do not apply (`image.indexed_palette_mode`). The receipt is a `ScopeReceipt` with `changed_pixels` 0 and `skipped_cels` 0. The change is one history entry that restores the palette on undo.
- With `entries` the palette form is the way to adjust a range of the palette, as the colour bar's selection does in pixel editor.

`cmd:image.invert`, convolution, despeckle, outline and replace colour have no palette form (the pixel editor's invert and median filters read the palette and write pixels only).

### 3.2 The pixel form (REQ-PXL-911)

When the sprite is Indexed and (the command has no palette form, or `mask` is `Some`), the command rewrites pixels of the scope inside the mask:

- Each pixel `p` of the scope is read as `colour(p)`, the command's per-pixel rule (adjustment) or neighbourhood rule (convolution, despeckle) is applied to the selected channels of the colours, and the result `c` is written as `to_index(c, p)`. Unselected channels keep their value in `c`.
- For a neighbourhood rule a position outside the stored bounds of the cel reads 0 in every channel (`filters.md` §4.2 and §5.2); the growth of the cel by a convolution and the zeroing rule are as for RGBA.
- The sprite's palette and mode are unchanged. Every index written is a palette index (INV-PXL-207).

### 3.3 The index channel

`ChannelSet.index` (`adjustments.md` §2) selects the raw palette index as a single channel: the rule is applied to the index as a number in `0..=255`, and the result is clamped to `0..=palette_length − 1` and written as the index (the transparent index is a valid result like any other). When `index` is set, `r`, `g`, `b` and `a` of the set are ignored for that command. This is
the pixel editor's index-channel target of its filters (a median of indices, a curve on indices, an inversion of indices). On a sprite that is not Indexed `index` has no effect.
For invert the index form is `255 − i` clamped to the palette length; for a curve it is the lookup table at `i`; for a convolution it is the weighted sum of the neighbouring indices, with the position outside reading 0; for despeckle it is the median of the indices of the window, with the position outside reading 0.

## 4. Quantisation of a palette range (supersedes the whole-palette-only rule of ADR-0478)

`cmd:image.quantize` gains the payload field `replace: Option<Vec<u8>>`, the pixel editor's `useRange` (`convert-replace.md` §4.4). With `replace` `None` nothing changes. With `Some(entries)`:

1. The input is the composite of the sprite as in §4.2 and §4.3 there. The number of colours produced is `k = min(max_colors, entries.len())`; the method (Octree, Rgb5a3 or Default) and its palette order are those of `convert-replace.md` §4.2 and §4.3 with `max_colors = k`, except that no entry is reserved for transparency: pixels of alpha below 128
   are left out of the octree, so `with_alpha` true with `max_colors` 1 is allowed in this form.
2. The produced colours are written, in palette order, to `entries[0], entries[1], ...`. An entry of `entries` beyond the `k` produced colours keeps its colour. Entries not in `entries` are unchanged. This is the pixel editor's replacement of the selected indices of a copy of the current palette by the quantised colours.
3. The palette length, the colour mode and every pixel are unchanged. No conversion or remapping happens (`options` is not read): for an Indexed sprite the appearance changes with the palette, as in pixel editor.
4. The change is one history entry that restores the palette on undo. Errors: an empty or non-increasing list is `err:image.invalid_parameter`; an entry not below the palette length is `err:image.index_out_of_range`; the derived-layer check does not apply (no cel is written).

## 5. Requirements and criteria

### REQ-PXL-907 — Convolution with a matrix of the user's own

- **Statement:** `cmd:image.convolution_matrix` applies a user matrix by the rule of §2.2 to the selected channels of the scope, with the growth, zeroing and mask rules of `filters.md` §4.2; a preset and its matrix give the same result; invalid matrices are refused without any change.
- **Priority:** must

#### cmd:image.convolution_matrix — Convolution with a user matrix

- **Satisfies:** REQ-PXL-907, REQ-PXL-911, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-907, REQ-PXL-911
- **Effects:** none
- **Limits:** limit.convolution_side_max, limit.convolution_value_max, limit.image_work_per_cel_max
- **Payload:** `ConvolveMatrix { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, matrix: ConvolutionMatrix, channels: ChannelSet }`.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer, err:image.invalid_matrix, err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > FX > Convolution Matrix (F9 in the pixel editor documentation), the dialog's matrix editor and the Load Matrices action (the UI rows are requested from the UI owner); MCP tool `image_convolution_matrix`; CLI `eidovra image convolve-matrix`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-907` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-907` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-907` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-907` |
| 5 | `image.matrix_side(Matrix) < 1 or image.matrix_side(Matrix) > limit.convolution_side_max or image.matrix_value_max(Matrix) > limit.convolution_value_max or image.matrix_malformed(Matrix)` | `err:image.invalid_matrix` | `REQ-PXL-907` |
| 6 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-907` |
| 7 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 8 | `true` | `ok(image.convolution_matrix_state(State, Document, Sprite, Scope, Matrix, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-907`, `REQ-PXL-257` |

`image.matrix_side(Matrix)` is the smaller of the two sides after the check that both are at least 1 (0 when one is 0) and `image.matrix_value_max(Matrix)` the largest absolute value of a weight, a fixed divisor or a fixed bias; `image.matrix_malformed(Matrix)` holds when `width` or `height` is above `limit.convolution_side_max`, `centre_x` or `centre_y` is outside the matrix, `weights` does not hold `width * height` entries, a fixed divisor is 0, or the name is not 1 to 64 bytes
without control characters. The scope-level predicates are those of `adjustments.md` §8.

#### AC-PXL-907.1 — The kernel equals the reference

- **Criterion:** For 500 generated matrices (sides 1 to 17, any centre, weights, `Auto` and fixed divisors and biases) and generated RGBA and Grayscale cels, drawn from a fixed seed recorded in the test, the output equals the reference of §2.2 in exact integer arithmetic (sum, rounding division to even, bias on colour channels only, clamp, growth by the reach, zeroing rule), with zero differing values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
              == array.map(image.scope_images(state(K), command(K)),
                           I => image.convolution_matrix_rule(I, matrix(command(K)), channels(command(K)))))).
evidence := sampled(gen.ConvolutionMatrixCase, 500, "seed").
```

#### AC-PXL-907.2 — A preset equals its matrix

- **Criterion:** For each of the five presets and 100 generated cels each, `cmd:image.convolution` with the preset and `cmd:image.convolution_matrix` with the matrix of width 3, height 3, centre (1, 1), the preset's kernel, `Value(divisor)` and `Value(offset)` give equal sprites. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, convolution_preset, all(K, pxl_command_case,
        holds(image.preset_matrix(P) \== None())
        => holds(cmd.after(state(K), cmd:image.convolution(document(K), sprite(K), scope(K), P, channels(K)))
                 == cmd.after(state(K), cmd:image.convolution_matrix(document(K), sprite(K), scope(K), image.preset_matrix(P), channels(K)))))).
evidence := sampled_each(gen.ConvolutionCase, 100).
```

#### AC-PXL-907.3 — Auto divisor and bias

- **Criterion:** For 200 generated matrices with `Auto` divisor and bias, the divisor used is the sum of the weights when it is not 0 and 1 otherwise, and the bias used is 128 when the sum is 0 and 0 otherwise; a fixed divisor 0 and any value above 65535 in absolute value return `err:image.invalid_matrix` with the state unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, convolution_matrix,
        holds(divisor(M) == Auto())
        => holds(image.effective_divisor(M) == (image.weight_sum(M) \== 0 -> image.weight_sum(M) ; 1)
                 and image.effective_bias(M) == (image.weight_sum(M) == 0 -> 128 ; 0)))
    & all(K, pxl_command_case,
        holds(image.matrix_malformed(matrix(command(K))))
        => holds(cmd.apply(state(K), command(K)) == Err("image.invalid_matrix") and cmd.after(state(K), command(K)) == state(K))).
evidence := [sampled(gen.AutoMatrix, 200), sampled(gen.InvalidMatrix, 200)].
```

### REQ-PXL-908 — Reading matrix definitions from text

- **Statement:** `qry:image.parse_convolution_matrices` returns the matrices of a definition text in the form of §2.4, in text order, with every limit of §2.2 enforced, and refuses malformed text with the line number and no partial result.
- **Priority:** must

#### qry:image.parse_convolution_matrices — Parse matrix definitions from text

- **Satisfies:** REQ-PXL-908
- **Gating:** REQ-PXL-908
- **Limits:** limit.convolution_text_bytes_max, limit.convolution_side_max, limit.convolution_value_max
- **Parameters:** `ParseMatrices { text: String }`. The query envelope carries the actor (ARCH R2.2).
- **Result:** `Vec<ConvolutionMatrix>`.
- **Errors:** err:image.matrix_syntax, err:image.invalid_matrix, err:image.matrix_text_too_large
- **Surfaces:** the dialog's Load Matrices action (the file read is the boundary's, through the platform file effect; the core receives text, never a path); MCP tool `image_parse_convolution_matrices`; CLI `eidovra image parse-matrices`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.byte_len(Text) > limit.convolution_text_bytes_max` | `err:image.matrix_text_too_large` | `REQ-PXL-908` |
| 2 | `image.matrix_text_malformed(Text)` | `err:image.matrix_syntax` | `REQ-PXL-908` |
| 3 | `image.matrix_text_has_invalid(Text) or image.matrix_text_side_max(Text) > limit.convolution_side_max or image.matrix_text_value_max(Text) > limit.convolution_value_max` | `err:image.invalid_matrix` | `REQ-PXL-908` |
| 4 | `true` | `ok(image.parsed_matrices(Text))` | `REQ-PXL-908` |

`image.matrix_text_malformed(Text)` holds when an entry lacks a field, has a non-integer where an integer is required, has a data section whose number of weights is not `width * height`, has an unclosed `{`, a divisor 0, or a `target` that is empty, repeats a letter or holds a letter outside `rgba`. `image.matrix_text_has_invalid(Text)` holds when a parsed entry
has a centre outside its matrix or a name of the wrong length; `image.matrix_text_side_max(Text)` and `image.matrix_text_value_max(Text)` are the largest side and the largest absolute value among the parsed entries. The error `details` carry the 1-based line of the first fault.

#### AC-PXL-908.1 — Parse equals the grammar

- **Criterion:** For 300 generated texts that hold 1 to 20 entries (comments, line breaks inside the data section, `auto` and fixed divisors and biases, targets such as `rgb` and `a`), the query returns the entries in text order with every field as written; a text made of the stock lines `blur-3x3`, `sharpen-3x3` and `edges-find` quoted in §2.4's form returns three matrices whose weights and divisors equal the digits of the lines. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, matrix_text_case,
        holds(qry:image.parse_convolution_matrices(text(T)) == Ok(expected_matrices(T)))).
evidence := sampled(gen.MatrixTextCase, 300).
```

#### AC-PXL-908.2 — Refusals

- **Criterion:** A table of one row per fault (an unclosed brace, 8 weights for a 3 by 3 matrix, divisor 0, target `x`, repeated target letter, width 18, centre equal to the width, a weight of 65536, a name of 65 bytes, text of 262,145 bytes) returns the stated code with the line number of the fault and no partial list. 100 of 100 runs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, image.matrix_text_fault_row,
        holds(qry:image.parse_convolution_matrices(text(R)) == Err(code(R)))).
evidence := exhaustive.
```

#### cmd:prefs.convolution_matrix_save — Save a matrix in the per-user library

- **Satisfies:** REQ-PXL-908
- **Gating:** REQ-PXL-908
- **Effects:** none
- **Limits:** limit.convolution_library_max, limit.convolution_side_max, limit.convolution_value_max
- **Payload:** `ConvolutionMatrixSave { matrix: ConvolutionMatrix }`.
- **Result:** the library holds the matrix (appended, or replacing the entry of the same name in place); no document receipt.
- **Errors:** err:image.invalid_matrix, err:image.matrix_library_full
- **Undo:** none
- **Surfaces:** the Save action of the Convolution Matrix dialog; MCP tool `prefs_convolution_matrix_save`; CLI `eidovra prefs matrix-save`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.matrix_side(Matrix) < 1 or image.matrix_side(Matrix) > limit.convolution_side_max or image.matrix_value_max(Matrix) > limit.convolution_value_max or image.matrix_malformed(Matrix)` | `err:image.invalid_matrix` | `REQ-PXL-908` |
| 2 | `image.library_lacks(State, name(Matrix)) and array.len(image.user_matrices(State)) >= limit.convolution_library_max` | `err:image.matrix_library_full` | `REQ-PXL-908` |
| 3 | `true` | `ok(image.user_matrix_saved(State, Matrix), none(), [])` | `REQ-PXL-908` |

#### cmd:prefs.convolution_matrix_delete — Delete a matrix of the per-user library

- **Satisfies:** REQ-PXL-908
- **Gating:** REQ-PXL-908
- **Effects:** none
- **Limits:** none
- **Payload:** `ConvolutionMatrixDelete { name: String }`.
- **Result:** the library without the entry; no document receipt.
- **Errors:** err:image.matrix_not_found
- **Undo:** none
- **Surfaces:** the Delete action of the Convolution Matrix dialog; MCP tool `prefs_convolution_matrix_delete`; CLI `eidovra prefs matrix-delete`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.library_lacks(State, Name)` | `err:image.matrix_not_found` | `REQ-PXL-908` |
| 2 | `true` | `ok(image.user_matrix_deleted(State, Name), none(), [])` | `REQ-PXL-908` |

#### qry:prefs.convolution_matrices — List the per-user matrix library

- **Satisfies:** REQ-PXL-908
- **Gating:** REQ-PXL-908
- **Limits:** limit.convolution_library_max
- **Parameters:** none. The query envelope carries the actor (ARCH R2.2).
- **Result:** `Vec<ConvolutionMatrix>` in stored order.
- **Errors:** none
- **Surfaces:** the list of the Convolution Matrix dialog; MCP tool `prefs_convolution_matrices`; CLI `eidovra prefs matrices`.

`image.user_matrices(State)` is the stored list, `image.library_lacks(State, Name)` holds when no entry has the name `Name`, `image.user_matrix_saved` and `image.user_matrix_deleted` are the list with the entry appended or replaced in place and with the entry removed.

#### AC-PXL-908.3 — The per-user library

- **Criterion:** Saving 64 distinct valid matrices leaves 64 entries in save order; saving a 65th name returns `err:image.matrix_library_full` with the list unchanged; saving a matrix under an existing name replaces that entry in place without changing the count or the order; deleting a name removes exactly that entry and deleting an absent name returns `err:image.matrix_not_found`; an invalid matrix returns `err:image.invalid_matrix` and changes nothing; after a restart (the preferences file written and read back) `qry:prefs.convolution_matrices` returns the same list, every field equal; none of the three calls changes a document or a history. 100 of 100 runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, matrix_library_case,
        holds(qry:prefs.convolution_matrices(prefs.reload(prefs.after(K))) == Ok(image.expected_library(K)))
        & holds(history(app.after(K)) == history(app.before(K)))).
evidence := sampled(gen.MatrixLibraryCase, 100, "seed").
```

### REQ-PXL-909 — Quantisation that replaces a range of palette entries

- **Statement:** `cmd:image.quantize` with `replace` `Some(entries)` writes the quantised colours into the listed palette entries by the rules of §4 and changes no pixel, no mode and no other entry; `None` keeps the behaviour of `convert-replace.md` §4.
- **Priority:** must

#### AC-PXL-909.1 — Range replacement

- **Criterion:** For 300 generated sprites in the three colour modes and generated entry lists (1 to 256 entries) with `max_colors` 1 to 256 and both methods, the palette after the command equals the palette before it except at the listed entries, which hold the first `min(max_colors, entries.len())` colours of the palette that §4 step 1 produces, in order; the colour mode and every cel are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(replace(command(K)) \== None())
        => holds(palette.entries_outside(palette(pxl.after(K)), option.value(replace(command(K))))
                 == palette.entries_outside(palette(pxl.before(K)), option.value(replace(command(K))))
                 and image.range_colours(palette(pxl.after(K)), option.value(replace(command(K))))
                     == array.concat(image.quantised_colours(pxl.before(K), command(K)),
                                     image.kept_tail(palette(pxl.before(K)), option.value(replace(command(K))), image.quantised_count(command(K))))
                 and mode(pxl.after(K)) == mode(pxl.before(K))
                 and cels(pxl.after(K)) == cels(pxl.before(K)))).
evidence := sampled(gen.QuantizeRangeCase, 300).
```

#### AC-PXL-909.2 — Refusals and undo

- **Criterion:** For 100 generated cases each, an empty list, a list that is not strictly increasing and a list with an entry equal to the palette length return `err:image.invalid_parameter`, `err:image.invalid_parameter` and `err:image.index_out_of_range` with the state unchanged; `max_colors` 1 with `with_alpha` true is accepted with a range; one `cmd:history.undo` restores a palette equal to the palette before.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, quantize_range_refusals(empty_list, non_increasing_list, entry_equal_to_palette_length)), generated(100, quantize_range_one_colour_with_alpha)].
do := [cmd("cmd:image.quantize"), cmd("cmd:history.undo")].
expect := [empty_list_result == Err("image.invalid_parameter"), non_increasing_result == Err("image.invalid_parameter"), out_of_palette_result == Err("image.index_out_of_range"), state_after_refusal == state_before, one_colour_with_alpha_is_ok == true, palette_after_undo == palette_before].
```

### REQ-PXL-910 — Adjustments on an Indexed sprite without a selection change the palette

- **Statement:** On an Indexed sprite with no pixel selection, brightness and contrast, hue and saturation and colour curves change the palette entries named by `entries` (all when `None`) by the per-pixel rule, write no cel, and are one undoable history entry.
- **Priority:** must

#### AC-PXL-910.1 — Palette form

- **Criterion:** For 300 generated Indexed sprites with no selection and each of the three commands, the palette after the command holds, at each changed entry, the result of the command's rule on the entry's colour with the selected channels, and is unchanged at every other entry; the palette length and every cel are unchanged; the receipt has `changed_pixels` 0. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, image.palette_adjustment_kind, all(K, pxl_command_case,
        (holds(command.kind(command(K)) == Kind and image.indexed_palette_mode(pxl.before(K), document(K), sprite(K))))
        => holds(palette(pxl.after(K)) == image.adjusted_palette(pxl.before(K), command(K))
                 and palette.len(palette(pxl.after(K))) == palette.len(palette(pxl.before(K)))
                 and cels(pxl.after(K)) == cels(pxl.before(K))
                 and changed_pixels(draw(receipt(K))) == 0))).
evidence := sampled_each(gen.IndexedPaletteAdjustment, 300).
```

#### AC-PXL-910.2 — Locks do not matter, undo is exact

- **Criterion:** For 200 generated Indexed sprites with every layer locked, the palette form succeeds; for 200 sprites, one `cmd:history.undo` restores a sprite equal by `PartialEq` to the sprite before the command, with one history entry added by the command.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, indexed_sprites_without_selection(all_layers_locked))].
do := [cmd("cmd:image.hue_saturation"), cmd("cmd:history.undo")].
expect := [result_is_ok == true, sprite_after_undo == sprite_before, history_length_after_command - history_length_before == 1].
```

### REQ-PXL-911 — Adjustments and filters on Indexed pixels, with the index channel

- **Statement:** On an Indexed sprite, whenever a command has no palette form or the pixel selection is not empty, adjustments, invert, convolution and despeckle read each pixel as its palette colour, apply their rule to the selected channels and write the Rgba to Indexed result of §3; the `index` channel applies the rule to the raw index; every written index is a palette index; the palette is unchanged.
- **Priority:** must

#### AC-PXL-911.1 — Colour path equals the reference

- **Criterion:** For 500 generated Indexed cels, palettes and each of the seven commands (brightness and contrast, hue and saturation, colour curve, invert, convolution with a preset, convolution with a user matrix, despeckle) with a pixel selection (or without, for the commands that have no palette form), the output indices equal `to_index` of the RGBA rule applied to `colour(p)` (neighbourhood commands over the colours of the window, positions outside reading 0), the palette is unchanged, and every output index is below the palette length. Zero differing indices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, image.indexed_pixel_command_kind, all(K, pxl_command_case,
        (holds(command.kind(command(K)) == Kind and \+ index(channels(command(K)))))
        => holds(image.scope_values(cmd.after(state(K), command(K)), command(K))
                 == image.indexed_reference_values(state(K), command(K))
                 and palette(pxl.after(K)) == palette(pxl.before(K))))).
evidence := sampled_each(gen.IndexedPixelCommand, 500).
```

#### AC-PXL-911.2 — A neutral setting is the identity

- **Criterion:** For 300 generated Indexed cels whose palette has duplicate colours, brightness 0 and contrast 0, hue, saturation, lightness and alpha 0, the identity curve and an invert applied twice each return the input cel bit-identically. Zero differing indices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(image.neutral_setting(command(K)))
        => holds(image.scope_values(cmd.after(state(K), command(K)), command(K)) == image.scope_values(state(K), command(K)))).
evidence := sampled(gen.IndexedNeutralCommand, 300).
```

#### AC-PXL-911.3 — The index channel

- **Criterion:** For 300 generated Indexed cels and each of invert, colour curve, convolution and despeckle with `index` selected, the output index equals the reference of §3.3 (the rule applied to the raw index, clamped to `0..=palette_length − 1`), and with `index` unselected the raw index is never read. Zero differing indices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, image.indexed_pixel_command_kind, all(K, pxl_command_case,
        (holds(command.kind(command(K)) == Kind and index(channels(command(K)))))
        => holds(image.scope_values(cmd.after(state(K), command(K)), command(K))
                 == image.index_channel_reference_values(state(K), command(K))))).
evidence := sampled_each(gen.IndexedIndexChannel, 300).
```

## 6. Tests

### TEST-PXL-906 — Verification of user matrices

- **Verifies:** AC-PXL-907.1, AC-PXL-907.2, AC-PXL-907.3, AC-PXL-908.1, AC-PXL-908.2, AC-PXL-908.3
- **Method:** property tests of the kernel against a reference implementation of §2.2 in exact integer arithmetic, of the preset equality, of the text parser against generated texts, and of the per-user library through a preferences round trip; table unit test of the faults.

### TEST-PXL-907 — Verification of the quantisation range

- **Verifies:** AC-PXL-909.1, AC-PXL-909.2
- **Method:** property test of the palette against a reference of §4 built from the existing octree and Rgb5a3 references; integration test of the refusals and undo.

### TEST-PXL-908 — Verification of Indexed adjustments and filters

- **Verifies:** AC-PXL-910.1, AC-PXL-910.2, AC-PXL-911.1, AC-PXL-911.2, AC-PXL-911.3
- **Method:** property tests of the palette form, the colour path and the index channel against references built from RAS `indexed_to_rgba` and the Rgba to Indexed rule; replay test of locks and undo.

## 7. Errors, and changes to other tables

| Code | Meaning | Returned by |
|---|---|---|
| `err:image.invalid_matrix` | A convolution matrix has a side outside `1..=17`, a centre outside the matrix, a wrong number of weights, a weight, divisor or bias of absolute value above 65535, a fixed divisor 0, or an invalid name. | `image.convolution_matrix`, `qry:image.parse_convolution_matrices` |
| `err:image.matrix_syntax` | Matrix definition text is malformed (§2.4); the details carry the 1-based line. | `qry:image.parse_convolution_matrices` |
| `err:image.matrix_text_too_large` | Matrix definition text exceeds 262,144 bytes. | `qry:image.parse_convolution_matrices` |
| `err:image.matrix_library_full` | A save of a new name while the per-user matrix library holds 64 matrices (§2.3). | `prefs.convolution_matrix_save` |
| `err:image.matrix_not_found` | A delete of a name that the per-user matrix library does not hold (§2.3). | `prefs.convolution_matrix_delete` |

`selection/errors.md` §4 gains the five codes above, drops the code `image.mode_unsupported` (retired by ADR-1211) and lists `image.quantize` for `err:image.index_out_of_range`; `err:image.invalid_parameter` is also returned by `image.quantize` for the range list. `ImageCommand` (`adjustments.md` §8) gains the variant `ConvolutionMatrix` and the fields `entries` and `replace`
named above. The preset list of `filters.md` §4.1 is unchanged. The per-user library of §2.3 is the preference of `part-d-preferences.md` §1.15.
