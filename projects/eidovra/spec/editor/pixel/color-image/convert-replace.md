# Colour replacement, colour mode conversion, colour quantisation, and palette-acting pixel operations

Owner: ASE (Part B). Namespace `image`. Pixel arithmetic and palette structure are RAS's (`raster/colour-modes.md`,
`raster/dithering.md`, `raster/palette.md`, consumed); this file defines what each Part B command does with them, on
which cels, and with what undo. Requirements REQ-ASE-240 to REQ-ASE-244, tests TEST-ASE-221 and TEST-ASE-222 are
defined here. Decisions: ADR-0476 (tolerance), ADR-0478 (conversion and quantisation; its use of a colour range is ADR-1210), ADR-0467 (Indexed rules; superseded by ADR-1211).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-240 | Colour replacement with tolerance |
| Requirement | REQ-ASE-241 | Colour mode conversion of the whole sprite |
| Requirement | REQ-ASE-242 | Colour quantisation (palette generation) |
| Requirement | REQ-ASE-243 | Palette-acting pixel operations go through the palette commands |
| Requirement | REQ-ASE-244 | Indexed colour operations keep indices |
| Command | cmd:image.replace_color | Replace a colour |
| Command | cmd:image.convert_mode | Convert the sprite's colour mode |
| Command | cmd:image.quantize | Generate a palette and convert to Indexed |
| Type | type:ConvertTarget | Target mode of a conversion |
| Type | type:QuantMethod | Octree, Rgb5a3, Default |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.quantize_colors_max` | `256` | colours | `REQ-ASE-242` |

**Decision predicates of §2 to §4.** `image.target_missing(State, Document, Sprite, Scope)` holds when a sprite, layer, frame or cel named by the payload or the scope is not in the document, and `image.target_missing(State, Document, Sprite, none())` is the same test for a sprite-level command (`err:image.target_not_found`). `image.scope_locked`, `image.scope_not_paintable` and `image.cels_scope_derived` are the predicates of `adjustments.md` §8. `image.colour_in_mode(State, Document, Sprite, Colour)` holds when the `PixelValue` `Colour` is of the colour mode of the sprite (ADR-0453; `structure/sprite.md` `pixel_value.in_mode`). `image.index_invalid(State, Document, Sprite, Colour)` holds for an Indexed sprite when the index of `Colour` is not less than the palette length and is not the transparent index (§7 rule 3); it is false for other sprites. `image.sprite_index_invalid(State, Document, Sprite)` holds when an Indexed cel of the sprite holds an index that fails the same test. `image.sprite_has_tileset(State, Document, Sprite)` and `image.sprite_has_derived(State, Document, Sprite)` are the sprite-level predicates of `canvas-and-size.md` §2 and §6. `image.scope_work`, `image.scope_cel_count`, `image.sprite_work` and `image.sprite_cel_count` are the work counts of `adjustments.md` §14 and `canvas-and-size.md` §8. `channels.none(Channels)` is the empty-set predicate of `adjustments.md` §2. The rows follow the `Errors` line of each command.

## 2. Colour replacement

### 2.1 Algorithm

Input: `from` and `to` (`PixelValue` in the sprite mode), `tolerance: u8`, `channels: ChannelSet`, and the scope.

- RGBA and Grayscale: a pixel `p` of the cel matches when `D(p, from) ≤ tolerance`, where `D` is the RAS flood-fill
  distance (ADR-0476; for Grayscale the value channel and alpha are compared). A matching pixel takes the channels of
  `to` in the selected channels; unselected channels keep their values.
- Indexed: a pixel matches when its index equals the index of `from`; the tolerance is not used (ADR-0467). A matching
  pixel takes the index of `to`. `ChannelSet` does not apply to Indexed (the index is one channel); an Indexed command
  with a `ChannelSet` that selects nothing is `err:image.invalid_parameter`.

The working region is the cel's stored bounds. Non-matching pixels are unchanged. The mask clip applies after the match.

### 2.2 Command

#### cmd:image.replace_color — Replace colour

- **Satisfies:** REQ-ASE-240, REQ-ASE-244, REQ-ASE-258
- **Gating:** REQ-ASE-240, REQ-ASE-244, REQ-ASE-257, REQ-ASE-258, REQ-ASE-259, REQ-ASE-260
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `ReplaceColor { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, from: PixelValue, to: PixelValue, tolerance: u8, channels: ChannelSet }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Image(ImageReceipt::Scope)`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.color_mode_mismatch, err:image.index_out_of_range, err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Adjustments > Replace Color (the pixel editor FilterChannels and from/to/tolerance parameters are the
  ones of pixel-editor.org/api/command/ReplaceColor; the menu location is the Eidovra menu); MCP tool `image_replace_color`;
  CLI `eidovra image replace-color`. (The MCP tool name is `image_replace_color`.)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-ASE-240` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-ASE-240` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-ASE-240` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-ASE-240` |
| 5 | `(\+ image.colour_in_mode(State, Document, Sprite, From)) or (\+ image.colour_in_mode(State, Document, Sprite, To))` | `err:image.color_mode_mismatch` | `REQ-ASE-240`, `ADR-0453` |
| 6 | `image.index_invalid(State, Document, Sprite, From) or image.index_invalid(State, Document, Sprite, To)` | `err:image.index_out_of_range` | `REQ-ASE-244` |
| 7 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-ASE-240`, `REQ-ASE-244` |
| 8 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-ASE-258` |
| 9 | `true` | `ok(image.replace_state(State, Document, Sprite, Scope, From, To, Tolerance, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-ASE-240`, `REQ-ASE-257` |

## 3. Colour mode conversion of the whole sprite

### 3.1 Targets

### type:ConvertTarget

- **Owner:** ASE

```rust
pub enum ConvertTarget {
    Rgba,                       // RGBA, 8-bit straight alpha
    Grayscale,                  // value and alpha
    Indexed { palette: Palette, transparent: PaletteIndex },   // palette and transparent index of the result
}
```

### 3.2 Rule

The conversion applies to every cel of every layer of every frame (a sprite-level change; the whole document of the sprite
changes mode together). Per cel, RAS does the pixel work:

| From → to | RAS function (consumed) | Notes |
|---|---|---|
| RGBA → Grayscale | `rgba_to_gray` per pixel (`colour-modes.md`), or `convert_buffer` | The luma rule is RAS's |
| Grayscale → RGBA | `gray_to_rgba` | Exact |
| Indexed → RGBA | `indexed_to_rgba` with the source palette | Transparent index becomes alpha 0 |
| RGBA or Grayscale → Indexed | `convert_buffer` with `ConvertOptions` (`dithering.md`) and the target palette: nearest colour by squared Euclidean distance over the integer Q12 OKLab tables (`colour-modes.md` §8.4 and §8.5, ADR-0361; contracts §11) | Ties to the lowest index |
| Indexed → Indexed (different palette) | `remap_indices` with an index map (RAS palette) | Only when the target palette differs |

The sprite palette for RGBA and Grayscale results is retained unchanged (it is then unused); it is replaced by the target
palette for Indexed. Converting Indexed to RGBA keeps the source palette in the sprite (a later conversion back can use it).

Conversion is one command and one history entry, covering all cels, the palette and the mode (REQ-ASE-257). Undo restores
every cel and the previous mode and palette exactly.

Dithering is requested by `ConvertOptions` of RAS (Ordered Bayer 2×2, 4×4, 8×8 or error diffusion, or none). The default is
none (ADR-0478).

### 3.3 Command

#### cmd:image.convert_mode — Convert colour mode

- **Satisfies:** REQ-ASE-241, REQ-ASE-244, REQ-ASE-258
- **Gating:** REQ-ASE-241, REQ-ASE-244, REQ-ASE-257, REQ-ASE-258, REQ-ASE-259, REQ-ASE-260
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `ConvertMode { document: Id<Document>, sprite: Id<Sprite>, target: ConvertTarget, options: ConvertOptions }`
  (`ConvertOptions` of RAS).
- **Result:** `ConvertReceipt` (`CommandReceipt::Image(ImageReceipt::Convert)`): `cels_converted: u32`, `palette_entries: u16`,
  `changed_pixels: u64` (§5).
- **Errors:** err:image.target_not_found, err:image.tileset_present, err:image.derived_layer, err:image.index_out_of_range,
  err:image.work_limit_exceeded
- **Undo:** Undoable, one entry over the whole sprite.
- **Surfaces:** Sprite > Color Mode > RGB / Grayscale / Indexed (the pixel editor Color Mode document gives the three modes and
  states that Indexed palettes hold up to 256 colours, pixel-editor.org/docs/color-mode/); MCP tool `image_convert_mode`; CLI
  `eidovra image convert`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-ASE-241` |
| 2 | `image.sprite_has_tileset(State, Document, Sprite)` | `err:image.tileset_present` | `REQ-ASE-241` |
| 3 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-ASE-241` |
| 4 | `image.sprite_index_invalid(State, Document, Sprite)` | `err:image.index_out_of_range` | `REQ-ASE-244` |
| 5 | `image.sprite_work(State, Document, Sprite) > limit.image_work_per_cel_max * image.sprite_cel_count(State, Document, Sprite)` | `err:image.work_limit_exceeded` | `REQ-ASE-258` |
| 6 | `true` | `ok(image.convert_mode_state(State, Document, Sprite, Target, Options), image.convert_receipt(State, Document, Sprite, Target, Options), [])` | `REQ-ASE-241`, `REQ-ASE-257` |

A missing palette field is refused by the decoder before the command (§3.1) with no `err:` code of this specification, and is not a refusal of this command. The rows follow the `Errors` line.

### 3.4 Tilesets, tilemap layers and bound sprites

A sprite that contains a tileset or a tilemap layer is refused with `err:image.tileset_present`, the same rule as sprite size
and flatten (`canvas-and-size.md` §3.4, ADR-0470). Tile pixels belong to the tileset, not to a cel, and a tilemap layer holds
tile references, so a mode change could rewrite tile pixels that other tilemap cells share. Tileset conversion is not
specified in this part. A conversion recolours every cel, so a sprite with a derived layer of a bound sprite is refused with
`err:image.derived_layer` (`selection/index.md` §13, ADR-0486); the derived layer is never recoloured by skipping.

## 4. Colour quantisation (palette generation)

### 4.1 Purpose

`cmd:image.quantize` makes an Indexed palette of at most `max_colors` entries from the composite of the sprite and then
converts the sprite to Indexed with that palette. It is the pixel editor ColorQuantization operation (pixel-editor.org/api/command/
ColorQuantization: `withAlpha`, `maxColors`, `useRange`, `algorithm` with values "default", "rgb5a3", "octree").

### type:QuantMethod

- **Owner:** ASE

```rust
pub enum QuantMethod { Octree, Rgb5a3, Default }   // Default is Octree (ADR-0478)
```

### 4.2 Octree (Gervautz and Purgathofer)

Input: the RGB values of the opaque pixels of the composite of all visible layers at each frame, in frame order, then
row-major pixel order (a fixed order, so the result does not depend on the thread count).

Classes of pixels (ADR-0478). A pixel is **transparent** when its alpha is below 128, the RAS threshold of
`raster/colour-modes.md` §8.5; every other pixel, including partly transparent ones, is **opaque** and contributes its RGB
values; its alpha is not used. These are the only classes; the rule covers every pixel of the composite.

1. Build an octree of depth 8: a leaf at depth 8 holds the exact 8-bit RGB value. Each node holds a count and the RGB sums
   of the colours inserted below it. Only opaque pixels are inserted when `with_alpha` is true. When `with_alpha` is false,
   transparent pixels are inserted with their RGB values as well, so every pixel has a palette colour.
2. Reserve one entry for the transparent colour when `with_alpha` is true and some pixel of the composite is transparent
   (that entry is index `0`, the pixel editor convention documented in pixel-editor.org/docs/color-mode/ for the transparent
   index). `max_colors = 1` with `with_alpha = true` is refused with `err:image.invalid_parameter`: the reserved entry would
   leave no opaque entry, and the reduction could never end. With no transparent pixel, nothing is reserved.
3. While the number of leaves exceeds `max_colors − reserved`, reduce: pick the deepest internal node whose children are
   all leaves, ties by the smallest Morton code; merge its children into it (sum the sums and counts). Repeat. The limit is at
   least 1 by step 2, so the loop ends with one leaf at the latest.
4. Palette entries are the leaves in Morton order, each the mean of its sums rounded half to even. When the composite has no
   opaque pixel and `with_alpha` is true, the palette holds only the reserved transparent entry, and every pixel maps to
   index `0`. When the composite is entirely transparent and `with_alpha` is false, the transparent pixels are the input
   colours of step 1 and map as in step 5.
5. Each opaque pixel maps to the nearest palette entry by squared Euclidean distance over the integer Q12 OKLab tables (`colour-modes.md` §8.5), ties to the lowest index.
   Each transparent pixel maps to index `0` when `with_alpha` is true, and otherwise maps to the nearest entry as an opaque
   colour.

### 4.3 Rgb5a3

Each RGBA pixel is reduced to 5 bits per RGB channel and 3 bits of alpha (`v >> 3` for colour, `a >> 5` for alpha), counted
in first-occurrence order over the composite. When `with_alpha` is false, every pixel's alpha is first set to 255, so the
3-bit alpha is always 7 and the transparent class is empty. If more than `max_colors` distinct reduced colours occur, the
`max_colors` most frequent ones are kept (ties by lower first occurrence). Palette entries expand back to 8 bits by
`(v5 << 3) | (v5 >> 2)` for colour and `(a3 << 5) | (a3 << 2) | (a3 >> 1)` for alpha. A pixel whose reduced colour is kept
maps to that entry. A pixel whose reduced colour was dropped maps to the nearest kept entry by the integer Q12 OKLab rule of §4.2
step 5 (compared on the expanded colour and alpha), with ties to the lowest index. The palette has no reserved index; its
transparent index, when `with_alpha` is true, is the lowest index whose expanded alpha is below 128, or none when there is no
such entry.

### 4.4 Command

#### cmd:image.quantize — Quantize to an Indexed palette

- **Satisfies:** REQ-ASE-242, REQ-ASE-241, REQ-ASE-258
- **Gating:** REQ-ASE-241, REQ-ASE-242, REQ-ASE-244, REQ-ASE-257, REQ-ASE-258, REQ-ASE-259, REQ-ASE-260
- **Effects:** none
- **Limits:** limit.quantize_colors_max, limit.image_work_per_cel_max
- **Payload:** `Quantize { document: Id<Document>, sprite: Id<Sprite>, max_colors: u16, method: QuantMethod, with_alpha: bool,
  options: ConvertOptions, replace: Option<Vec<u8>> }`. `max_colors` is `1..=256`. `replace` is the pixel editor `useRange`: `None` is the whole-palette
  form above; `Some(entries)` names palette indices, strictly increasing, whose colours the quantisation replaces and nothing else
  (`../parity-gaps/filters-indexed.md` §4).
- **Result:** `ConvertReceipt` (`CommandReceipt::Image(ImageReceipt::Convert)`, §5).
- **Errors:** err:image.target_not_found, err:image.invalid_parameter, err:image.index_out_of_range, err:image.derived_layer,
  err:image.work_limit_exceeded
- **Undo:** Undoable, one entry over the whole sprite (with `replace` Some: one entry that restores the palette).
- **Surfaces:** Sprite > Color Mode > Indexed with quantisation (the Eidovra menu for the palette operation); MCP tool
  `image_quantize`; CLI `eidovra image quantize`.

`image.replace_malformed(Replace)` holds when `Replace` is `Some(e)` and `e` is empty or not strictly increasing; `image.replace_out_of_palette(State, Document, Sprite, Replace)` holds when an entry of `Replace` is not less than the palette length of the sprite.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, none())` | `err:image.target_not_found` | `REQ-ASE-242` |
| 2 | `MaxColors < 1 or MaxColors > limit.quantize_colors_max or (WithAlpha == true and MaxColors == 1 and Replace == None()) or image.replace_malformed(Replace)` | `err:image.invalid_parameter` | `REQ-ASE-242`, `REQ-ASE-909` |
| 3 | `image.replace_out_of_palette(State, Document, Sprite, Replace)` | `err:image.index_out_of_range` | `REQ-ASE-909` |
| 4 | `Replace == None() and image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-ASE-242` |
| 5 | `image.sprite_work(State, Document, Sprite) > limit.image_work_per_cel_max * image.sprite_cel_count(State, Document, Sprite)` | `err:image.work_limit_exceeded` | `REQ-ASE-258` |
| 6 | `true` | `ok(image.quantize_state(State, Document, Sprite, MaxColors, Method, WithAlpha, Options, Replace), image.convert_receipt(State, Document, Sprite, MaxColors, Method, WithAlpha, Options, Replace), [])` | `REQ-ASE-242`, `REQ-ASE-241`, `REQ-ASE-257` |

`useRange` of the pixel editor API (replacing a colour range of the palette) is the payload field `replace` of §4.4 (ADR-1210; REQ-ASE-909,
`../parity-gaps/filters-indexed.md` §4). With `replace` `None` the palette is replaced as a whole and the sprite converted, as above.

## 5. Receipt type

### type:ConvertReceipt

- **Owner:** ASE

```rust
pub struct ConvertReceipt {
    pub cels_converted: u32,        // cels rewritten by the mode change
    pub palette_entries: u16,       // entries of the resulting palette (0 for RGBA and Grayscale results)
    pub changed_pixels: u64,        // pixels whose stored value changed
}
```

## 6. Palette-acting pixel operations (REQ-ASE-243)

Operations that change the palette and the pixels that use it are RAS's `palette.*` commands (`raster/palette.md` §6.5):
`palette.remove`, `palette.move`, `palette.sort`, `palette.resize`, `palette.edit`. When the target is a sprite, RAS
applies one index map to every cel of the sprite in the same transition (`palette.md` §8.4). Part B adds no new palette
command and does not duplicate that behaviour. The Part B requirement is that such operations, run through the Part B
selection, are not allowed to change pixels outside the mask: palette-index maps are applied to whole cels by RAS, so a
palette operation is never scoped to the mask (ADR-0467). Palette colour edits never move indices (RAS `palette.md` §8.2).

## 7. Indexed colour rules (REQ-ASE-244)

For Indexed cels, Part B obeys these rules in every command:

1. Index values are never blended. Any operation that would produce a blend of two indices is replaced by an index operation
   (Replace Color, convert, quantise) or maps its colour result to a palette index by RAS's Rgba to Indexed rule: adjustments,
   convolution and despeckle do the latter (`../parity-gaps/filters-indexed.md` §3, ADR-1211).
2. The transparent index is never replaced by a non-transparent value except by an explicit paint of a colour with
   alpha, which in Indexed mode is the paint of an index (Part A).
3. Index validity: an index not less than the palette length and not the transparent index is
   `err:image.index_out_of_range`.

## 8. Requirements

### REQ-ASE-240 — Colour replacement with tolerance

- **Statement:** Replace colour replaces every pixel matching `from` within `tolerance` by `to` in the selected channels (§2.1).
- **Priority:** must

#### AC-ASE-240.1 — Replacement set and values

- **Criterion:** For 1,000 random RGBA cels, colours and tolerances 0 to 255, drawn from a fixed seed recorded in the test, the changed pixels equal the match set of §2.1 and each has the `to` value in the selected channels and its original value elsewhere; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
              == array.map(image.scope_images(state(K), command(K)),
                           I => image.replace_rule(I, from(command(K)), to(command(K)), tolerance(command(K)), channels(command(K)))))).
evidence := sampled(gen.ReplaceColourCase, 1000).
```

### REQ-ASE-241 — Colour mode conversion

- **Statement:** Convert mode converts every cel with the RAS functions of §3.2 and is one history entry.
- **Priority:** must

#### AC-ASE-241.1 — Conversion equals RAS

- **Criterion:** For 500 random sprites and each target, drawn from a fixed seed recorded in the test, every converted cel equals RAS `convert_buffer` (or the named RAS function) of the original cel with the same options, zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, ase_convert_kind, all(K, ase_command_case,
        (holds(image.target_kind(target(command(K))) == Kind))
        => holds(array.all(map.values(cels(ase.before(K))),
                 C => image.cel_image(map.get(cels(ase.after(K)), id(C)))
                      == ras.convert_buffer(image.cel_image(C), colour_mode(ase.before(K)), target(command(K)), options(command(K))))))).
evidence := sampled_each(gen.ConvertSprite, 500).
```

#### AC-ASE-241.3 — Tileset refusal

- **Criterion:** For 200 random sprites with one tileset or tilemap layer, every target returns `err:image.tileset_present` and the sprite is unchanged; zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Kind, ase_convert_kind, all(K, ase_command_case,
        (holds(image.target_kind(target(command(K))) == Kind))
        => holds(cmd.apply(state(K), command(K)) == Err("image.tileset_present")
                 and cmd.after(state(K), command(K)) == state(K)))).
evidence := sampled_each(gen.TilesetSprite, 200).
```

#### AC-ASE-241.2 — Conversion undo

- **Criterion:** After convert then undo, the sprite's cels, mode and palette equal the originals; zero mismatches over 500 random sprites.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(cels(ase.undone(K)) == cels(ase.before(K))
              and colour_mode(ase.undone(K)) == colour_mode(ase.before(K))
              and palette(ase.undone(K)) == palette(ase.before(K)))).
evidence := sampled(gen.ConvertSprite, 500).
```

### REQ-ASE-242 — Colour quantisation

- **Statement:** Quantize produces a palette and an Indexed conversion by the methods of §4.2 and §4.3.
- **Priority:** must

#### AC-ASE-242.1 — Octree palette size and mapping

- **Criterion:** For 500 random composites, drawn from a fixed seed recorded in the test, the octree palette has at most `max_colors` entries (`max_colors − 1` when a transparent entry is reserved), and every opaque pixel maps to the nearest entry of §4.2 step 5; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(palette.len(palette(ase.after(K)))
              =< max_colors(command(K))
                 - ( with_alpha(command(K)) and array.any(image.composite_pixels(ase.before(K)), P => alpha(P) < 128) -> 1 ; 0 ))
        & holds(array.all(array.range(0, array.len(image.composite_pixels(ase.before(K)))),
                I => alpha(array.at(image.composite_pixels(ase.before(K)), I)) < 128
                     or array.at(image.composite_indices(ase.after(K)), I)
                        == image.nearest_entry(palette(ase.after(K)), array.at(image.composite_pixels(ase.before(K)), I))))).
evidence := sampled(gen.Composite, 500).
```

#### AC-ASE-242.3 — Octree transparent classes

- **Criterion:** For 200 random composites with `with_alpha` true and false, and with `max_colors` 1 and 2, including an all-transparent composite: `max_colors = 1` with `with_alpha = true` returns `err:image.invalid_parameter`; an all-transparent composite with `with_alpha = true` gives a one-entry palette and index `0` everywhere; every pixel with alpha below 128 maps to index `0` when `with_alpha` is true; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        (holds(max_colors(command(K)) == 1 and with_alpha(command(K)) == true)
         => holds(cmd.apply(state(K), command(K)) == Err("image.invalid_parameter")))
        & (holds(with_alpha(command(K)) == true
                 and array.all(image.composite_pixels(ase.before(K)), P => alpha(P) < 128)
                 and not_err(cmd.apply(state(K), command(K)), "image.invalid_parameter"))
           => holds(palette.len(palette(ase.after(K))) == 1
                    and array.all(image.composite_indices(ase.after(K)), I => I == PaletteIndex(0))))
        & (holds(with_alpha(command(K)) == true)
           => holds(array.all(array.range(0, array.len(image.composite_pixels(ase.before(K)))),
                    I => alpha(array.at(image.composite_pixels(ase.before(K)), I)) >= 128
                         or array.at(image.composite_indices(ase.after(K)), I) == PaletteIndex(0))))).
evidence := sampled(gen.OctreeComposite, 200).
```

#### AC-ASE-242.2 — Rgb5a3 reduction

- **Criterion:** For 500 random composites, drawn from a fixed seed recorded in the test, the Rgb5a3 palette contains exactly the most frequent reduced colours of §4.3; each pixel whose reduced colour is kept maps to it, and each dropped pixel maps to the nearest kept entry by integer Q12 OKLab distance with ties to the lowest index; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(palette(ase.after(K)) == image.rgb5a3_palette(image.composite_pixels(ase.before(K)), max_colors(command(K)), with_alpha(command(K))))
        & holds(array.all(array.range(0, array.len(image.composite_pixels(ase.before(K)))),
                I => array.at(image.composite_indices(ase.after(K)), I)
                     == ( option.is_some(image.palette_index_of(palette(ase.after(K)), image.rgb5a3_expand(array.at(image.composite_pixels(ase.before(K)), I))))
                          -> option.value(image.palette_index_of(palette(ase.after(K)), image.rgb5a3_expand(array.at(image.composite_pixels(ase.before(K)), I))))
                          ; image.nearest_entry(palette(ase.after(K)), image.rgb5a3_expand(array.at(image.composite_pixels(ase.before(K)), I))) )))).
evidence := sampled(gen.Rgb5a3Composite, 500).
```

#### AC-ASE-242.4 — Octree mapping of partly transparent and transparent pixels

- **Criterion:** For 200 random composites with pixels of alpha 0 to 255, for each `with_alpha` value: a pixel with alpha below
  128 maps to index `0` when `with_alpha` is true, and to the nearest palette entry by its RGB values (as an opaque colour) when
  `with_alpha` is false; a pixel with alpha from 128 to 254 maps by its RGB values to the nearest entry in both modes, and its
  alpha is not used; with `with_alpha` true the reserved index `0` is never the image of an opaque pixel (alpha 128 to 255). The
  palettes are those of §4.2 steps 1 to 4. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, bool, all(K, ase_command_case,
        (holds(with_alpha(command(K)) == W))
        => holds(array.all(array.range(0, array.len(image.composite_pixels(ase.before(K)))),
                I => ( alpha(array.at(image.composite_pixels(ase.before(K)), I)) < 128
                       -> array.at(image.composite_indices(ase.after(K)), I)
                          == ( W -> PaletteIndex(0) ; image.nearest_entry(palette(ase.after(K)), array.at(image.composite_pixels(ase.before(K)), I)) )
                       ; array.at(image.composite_indices(ase.after(K)), I)
                         == image.nearest_entry(palette(ase.after(K)), array.at(image.composite_pixels(ase.before(K)), I)) )
                     and ( (W == true and alpha(array.at(image.composite_pixels(ase.before(K)), I)) >= 128)
                           -> array.at(image.composite_indices(ase.after(K)), I) \== PaletteIndex(0) ; true ))))).
evidence := sampled_each(gen.OctreeAlphaComposite, 200).
```

### REQ-ASE-243 — Palette-acting pixel operations

- **Statement:** Palette operations that act on pixels are RAS palette commands applied to whole cels, and Part B adds no mask scope to them.
- **Priority:** must

#### AC-ASE-243.1 — Palette remove remaps every cel

- **Criterion:** For 500 random sprites with two cels each, `palette.remove` of an index remaps every pixel of both cels by the same map that RAS's `palette.md` §8.3 gives, with the mask set to any value; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(array.all(map.values(cels(ase.before(K))),
                C => image.cel_image(map.get(cels(ase.after(K)), id(C)))
                     == ras.remap_indices(image.cel_image(C), palette.remove_map(palette(ase.before(K)), index(command(K)), remap_to(command(K))))))).
evidence := sampled(gen.PaletteRemoveCase, 500).
```

### REQ-ASE-244 — Indexed colour rules

- **Statement:** The rules of §7 hold for every Part B command on Indexed cels.
- **Priority:** must

#### AC-ASE-244.1 — No blended index

- **Criterion:** For 1,000 random Indexed cels and each Part B command that writes, every output value is an index present in the input or the palette, zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, ase.writing_command_kind, all(K, ase_command_case,
        (holds(command.kind(command(K)) == Kind))
        => holds(array.all(image.scope_values(cmd.after(state(K), command(K)), command(K)),
                 V => array.any(image.scope_values(state(K), command(K)), U => U == V) or colour.index_in(ase.after(K), V))))).
evidence := sampled_each(gen.IndexedCel, 1000).
```

## 9. Invariants and tests

#### INV-ASE-207 — Index-only results on Indexed cels

- **Statement:** Every Part B writing command applied to an Indexed cel produces only indices that appear in the input cel or the target palette.
- **Verification:** property

```formal
statement := all(K, ase_command_case,
        holds(array.all(image.scope_values(cmd.after(state(K), command(K)), command(K)),
                V => array.any(image.scope_values(state(K), command(K)), U => U == V) or colour.index_in(ase.after(K), V)))).
evidence := universal.
```

### TEST-ASE-221 — Verification of AC-ASE-240.1, AC-ASE-241.1, AC-ASE-241.2, AC-ASE-243.1, AC-ASE-244.1, INV-ASE-207

- **Verifies:** AC-ASE-240.1, AC-ASE-241.1, AC-ASE-241.2, AC-ASE-241.3, AC-ASE-243.1, AC-ASE-244.1, INV-ASE-207
- **Method:** property comparisons with the RAS references, unit test of the tileset refusal, property tests of undo, and the palette remap comparison.

### TEST-ASE-222 — Verification of AC-ASE-242.1, AC-ASE-242.2, AC-ASE-242.3, AC-ASE-242.4

- **Verifies:** AC-ASE-242.1, AC-ASE-242.2, AC-ASE-242.3, AC-ASE-242.4
- **Method:** property reference comparison of the octree and Rgb5a3 palettes and maps on seeded random composites, with the unit cases of AC-ASE-242.3.

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:AseConvertKind

- **Owner:** ASE

```rust
/// The kind of a conversion target: the variant of `ConvertTarget` without its fields (AC-ASE-241.1, AC-ASE-241.3); the colour mode kind of a sprite (colour.md AC-ASE-036.1, AC-ASE-051.1).
pub enum AseConvertKind {
    ToRgba,
    ToGrayscale,
    ToIndexed,
}
```

```noema image.target_kind
def image.target_kind :: convert_target -> ase_convert_kind.
image.target_kind(T) := case(T, [ Rgba() => ToRgba(), Grayscale() => ToGrayscale(), Indexed(_, _) => ToIndexed() ]).
```
