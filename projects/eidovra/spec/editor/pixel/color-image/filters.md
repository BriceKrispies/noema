# Filters: outline effect, convolution matrix, despeckle

Owner: PXL (Part B). Namespace `image`. Three filters that write the cels of an `OpScope`, clipped to the sprite mask.
Requirements REQ-PXL-249 to REQ-PXL-251, tests TEST-PXL-220 are defined here. The shared mode rule of Indexed sprites is
ADR-1211 (which supersedes ADR-0467); the convolution preset table is ADR-0468 (user matrices: ADR-1209, `../classic-gaps/filters-indexed.md`); the cel-growth and zeroing rules are stated in §2.3 and §4.2 of this file.
The derived-layer rules of bound sprites are in `../selection/index.md` §13 (ADR-0486).

the pixel editor's documentation (pixel-editor.org/docs/fx/) names the Outline, Convolution Matrix and Despeckle filters and says that
they apply to the sprite or the selected content. It gives no algorithm, no colour-mode support and, for Convolution
Matrix, no matrix values; it says that Convolution Matrix offers pre-defined matrices. The algorithms below are
therefore decided here (ADR-0468 for the presets).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-249 | Outline effect |
| Requirement | REQ-PXL-250 | Convolution matrix with fixed presets |
| Requirement | REQ-PXL-251 | Despeckle by median |
| Command | cmd:image.outline | Outline effect |
| Command | cmd:image.convolution | Convolution matrix |
| Command | cmd:image.despeckle | Median filter |
| Type | type:OutlinePlacement | Inside or Outside |
| Type | type:OutlineShape | Circle, Square, Horizontal, Vertical |
| Type | type:ConvolutionPreset | The fixed presets of §4 |

## 2. Outline effect

### 2.1 Types

### type:OutlinePlacement

- **Owner:** PXL

```rust
pub enum OutlinePlacement { Inside, Outside }
```

### type:OutlineShape

- **Owner:** PXL

```rust
pub enum OutlineShape { Circle, Square, Horizontal, Vertical }
```

Neighbourhoods `N(shape)` as offsets `(dx, dy)`:

| Shape | Offsets |
|---|---|
| `Circle` | `(±1, 0)`, `(0, ±1)` (4-neighbourhood) |
| `Square` | all eight offsets with `max(|dx|, |dy|) = 1` |
| `Horizontal` | `(±1, 0)` |
| `Vertical` | `(0, ±1)` |

The four-neighbourhood for `Circle` is a decision of this file, recorded with the filter presets in ADR-0468; the pixel editor's
documentation names the shapes and not their neighbourhoods.

### 2.2 Algorithm

Input: the source cel `P` (a sparse pixel buffer in mode `m`), the scope cel's stored bounds `B`, the outline colour `c`
(a `PixelValue` of mode `m`), an optional background `g`, placement, shape, and channels.

A pixel is **opaque** when its alpha is non-zero (RGBA, Grayscale) or its index is not the transparent index
(Indexed). Pixels outside `B` are transparent.

- **Outside**: the working region is `B` extended by 1 pixel in every direction. For each pixel `p` of the working region
  that is transparent, if any `p + o`, `o ∈ N(shape)`, is opaque, then `p` receives `c`. Other transparent pixels receive `g`
  when `g` is given, else stay transparent. The cel's stored bounds become the working region (§2.3).
- **Inside**: the working region is `B`. For each opaque pixel `p` with some `p + o`, `o ∈ N(shape)`, transparent (a
  canvas-external neighbour counts as transparent), `p` receives `c`. Other pixels are unchanged.

All tests read the original `P`, not the output; the effect is one pass. Channels not selected in `ChannelSet` keep the
original value of the pixel (the outline colour is written on selected channels only, and the rest of the pixel keeps
its original channel values).

Background: `g` applies only to `Outside`. The background layer is the unique root layer with the background flag, first in
the root list (ADR-0460; `structure/layers.md`). It is opaque: its transparent pixels composite as the background colour, so
its cels may hold transparent pixels. The default `g` is transparent on every layer except the background layer. On the
background layer the default is the value of the top-left pixel of the cel's stored bounds `B` (position `(B.x, B.y)`), and
that default is transparent when that pixel is transparent. the pixel editor's API gives the same default for the background
(pixel-editor.org/api/command/Outline). `g` is an explicit `Option<PixelValue>` in the payload, and `None` means the default
rule of this paragraph.

### 2.3 Cel bounds

`Outside` writes into the ring, so the cel's stored bounds become the working region `B` extended by 1 whenever the output
is computed for `Outside`; the cel origin moves by `(−1, −1)` and the stored size grows by 2 in each dimension. Ring pixels
outside the canvas are not written (the canvas clip of `state.md` §3.3). Part B states this size and origin for the cel
growth; part C's cel-growth rule that accepts it is requested in `selection/_interfaces.md` §2.

Indexed sprites: the outline colour is an index; the test "opaque" is the index test above. Supported (ADR-1211).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.despeckle_size_min` | `3` | pixels | `REQ-PXL-251` |
| `limit.despeckle_size_max` | `9` | pixels | `REQ-PXL-251` |

**Decision predicates of §3 to §5.** The scope-level predicates are those of `adjustments.md` §8: `image.target_missing(State, Document, Sprite, Scope)`, `image.scope_locked`, `image.scope_not_paintable`, `image.cels_scope_derived`, `image.scope_work` and `image.scope_cel_count`, and `channels.none(Channels)` (`adjustments.md` §2). `image.colour_in_mode(State, Document, Sprite, Colour)` and `image.index_invalid(State, Document, Sprite, Colour)` are those of `convert-replace.md` §2. `image.background_mismatch(State, Document, Sprite, Background)` holds when `Background` is `Some(c)` and `c` is not of the colour mode of the sprite; it is false for `None()`. The rows follow the `Errors` line of each command.

## 3. Commands for outline

### cmd:image.outline — Outline effect

- **Satisfies:** REQ-PXL-249, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-249, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `Outline { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, colour: PixelValue, background: Option<PixelValue>, placement: OutlinePlacement, shape: OutlineShape, channels: ChannelSet }`.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.color_mode_mismatch, err:image.index_out_of_range,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > FX > Outline (Shift+O in the pixel editor documentation, pixel-editor.org/docs/fx/); MCP tool `image_outline`;
  CLI `eidovra image outline`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-249` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-249` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-249` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-249` |
| 5 | `(\+ image.colour_in_mode(State, Document, Sprite, Colour)) or image.background_mismatch(State, Document, Sprite, Background)` | `err:image.color_mode_mismatch` | `REQ-PXL-249`, `ADR-0467` |
| 6 | `image.index_invalid(State, Document, Sprite, Colour)` | `err:image.index_out_of_range` | `REQ-PXL-249`, `REQ-PXL-244` |
| 7 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-249` |
| 8 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 9 | `true` | `ok(image.outline_state(State, Document, Sprite, Scope, Colour, Background, Placement, Shape, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-249`, `REQ-PXL-257` |

## 4. Convolution matrix

### 4.1 Presets

the pixel editor's Convolution Matrix takes pre-defined matrices from a resource file that its public documentation does not
list (pixel-editor.org/api/command/ConvolutionMatrix: "fromResource", "future versions should support customized
convolution matrices"). Eidovra therefore fixes its own table of presets (ADR-0468) for `cmd:image.convolution`. A matrix of the user's own is applied by
`cmd:image.convolution_matrix` (`../classic-gaps/filters-indexed.md` §2, ADR-1209), which generalises the algorithm of §4.2.

### type:ConvolutionPreset

- **Owner:** PXL

```rust
pub enum ConvolutionPreset { Blur, Gaussian, Sharpen, Emboss, EdgeDetect }
```

| Preset | Kernel `k` (3 × 3, row-major) | Divisor `d` | Offset |
|---|---|---|---|
| `Blur` | `1 1 1 / 1 1 1 / 1 1 1` | 9 | 0 |
| `Gaussian` | `1 2 1 / 2 4 2 / 1 2 1` | 16 | 0 |
| `Sharpen` | `0 −1 0 / −1 5 −1 / 0 −1 0` | 1 | 0 |
| `Emboss` | `−2 −1 0 / −1 1 1 / 0 1 2` | 1 | 128 |
| `EdgeDetect` | `−1 −1 −1 / −1 8 −1 / −1 −1 −1` | 1 | 0 |

The preset table of §4.1 is the following block. The index `I * 3 + J` is the row-major position of the kernel entry, `I` the row and `J` the column (0 to 2).

```noema image.convolution_presets
def image.kernel :: convolution_preset -> u64 -> u64 -> i64.
image.kernel(blur, _, _) := 1.
image.kernel(gaussian, I, J) := case(I * 3 + J, [0 => 1, 1 => 2, 2 => 1, 3 => 2, 4 => 4, 5 => 2, 6 => 1, 7 => 2, 8 => 1]).
image.kernel(sharpen, I, J) := case(I * 3 + J, [0 => 0, 1 => 0 - 1, 2 => 0, 3 => 0 - 1, 4 => 5, 5 => 0 - 1, 6 => 0, 7 => 0 - 1, 8 => 0]).
image.kernel(emboss, I, J) := case(I * 3 + J, [0 => 0 - 2, 1 => 0 - 1, 2 => 0, 3 => 0 - 1, 4 => 1, 5 => 1, 6 => 0, 7 => 1, 8 => 2]).
image.kernel(edge_detect, I, J) := case(I * 3 + J, [0 => 0 - 1, 1 => 0 - 1, 2 => 0 - 1, 3 => 0 - 1, 4 => 8, 5 => 0 - 1, 6 => 0 - 1, 7 => 0 - 1, 8 => 0 - 1]).
def image.divisor :: convolution_preset -> u64.
image.divisor(blur) := 9.
image.divisor(gaussian) := 16.
image.divisor(sharpen) := 1.
image.divisor(emboss) := 1.
image.divisor(edge_detect) := 1.
def image.offset :: convolution_preset -> u64.
image.offset(emboss) := 128.
image.offset(_) := 0.
```


### 4.2 Algorithm

For each selected channel, over the working region (the cel's stored bounds `B` extended by 1 in each direction, so that
the 3 × 3 window of every pixel of `B` is defined):

```
s = Σ_{i,j} k[i][j] · v(x + j − 1, y + i − 1)
out = clamp_0_255( round_half_even( s / d ) + offset )
```

`v(·)` is the encoded channel value; a position outside the cel's stored bounds reads `0` for every channel (transparent
black). Filtering is on straight (non-premultiplied) channel values, as the selected channels are independent (no
premultiplication is applied). Alpha is convolved when selected.

The working region is `B` extended by 1 in each direction, and the cel's stored bounds become that region (the same growth
as §2.3). The `offset` of the preset (128 for Emboss) is added to the colour channels only: an alpha channel that is
selected receives no offset, so the offset never makes a transparent pixel opaque.

Zeroing rule: when alpha is selected and the output alpha of a pixel is 0, every selected colour channel of that output
pixel is set to 0. Unselected channels are never changed by this rule and keep their input values (`adjustments.md` §3,
rule 2).

Indexed sprites: the channels are those of the palette colour of each pixel (`indexed_to_rgba`, with the position outside the cel
read as 0 in every channel), the result colour is converted by RAS's Rgba to Indexed rule, and the `index` channel convolves the
raw indices (`../classic-gaps/filters-indexed.md` §3.2; ADR-1211, REQ-PXL-261 applies to this command too).

The preset is one of the five of §4.1; the decoder rejects any other value.

### 4.3 Command

#### cmd:image.convolution — Convolution matrix

- **Satisfies:** REQ-PXL-250, REQ-PXL-261, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-250, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `Convolve { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, preset: ConvolutionPreset,
  channels: ChannelSet }`.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > FX > Convolution Matrix (F9 in the pixel editor documentation); MCP tool `image_convolution`; CLI
  `eidovra image convolve`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-250` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-250` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-250` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-250` |
| 5 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-250` |
| 6 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 7 | `true` | `ok(image.convolution_state(State, Document, Sprite, Scope, Preset, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-250`, `REQ-PXL-257` |

An unknown preset name is refused by the decoder before the command (the preset names are a closed set of the decoder) with no `err:` code of this specification, and is not a refusal of this command.

## 5. Despeckle (median)

### 5.1 Parameters

`width` and `height`, each an odd integer in `3..=9` (default 3 and 3, the pixel editor API defaults for `width` and `height`;
pixel-editor.org/api/command/Despeckle). Any other value is err:image.invalid_parameter.

### 5.2 Algorithm

For each selected channel and each pixel `(x, y)` of the cel's stored bounds `B`, the window is the `width × height`
rectangle centred on `(x, y)`. The window values include outside-of-cel positions as `0` (as in §4.2). The output is the
median of the `width · height` values: sort ascending, take the element at index `(n − 1)/2` (an odd count, so the median
is an element, not an average). Ties are irrelevant because the value is the element itself.

The working region is `B` (no extension: a despeckle never adds content outside the cel bounds, and its stored bounds do
not change). The zeroing rule of §4.2 applies to the selected channels of every output pixel whose selected alpha is 0.

Indexed sprites: the median of each channel is taken over the palette colours of the window, or over the raw indices for the `index` channel, with positions outside the cel read as 0 (`../classic-gaps/filters-indexed.md` §3.2, ADR-1211).

The median index of §5.2 is the following block. It is an integer on a non-negative operand (`Width * Height` is at least 9), so `/` is truncating division and the index is the floor of `(n - 1) / 2`.

```noema image.median_index
def image.median_index :: u64 -> u64 -> u64.
image.median_index(Width, Height) := (Width * Height - 1) / 2.
```


### 5.3 Command

#### cmd:image.despeckle — Despeckle

- **Satisfies:** REQ-PXL-251, REQ-PXL-261, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-251, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261
- **Effects:** none
- **Limits:** limit.despeckle_size_min, limit.despeckle_size_max, limit.image_work_per_cel_max
- **Payload:** `Despeckle { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, width: u8, height: u8,
  channels: ChannelSet }`.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > FX > Despeckle; MCP tool `image_despeckle`; CLI `eidovra image despeckle`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-251` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-251` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-251` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-251` |
| 5 | `Width rem 2 == 0 or Width < limit.despeckle_size_min or Width > limit.despeckle_size_max or Height rem 2 == 0 or Height < limit.despeckle_size_min or Height > limit.despeckle_size_max or channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-251` |
| 6 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 7 | `true` | `ok(image.despeckle_state(State, Document, Sprite, Scope, Width, Height, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-251`, `REQ-PXL-257` |

## 6. Requirements

### REQ-PXL-249 — Outline effect

- **Statement:** The outline effect writes the colour exactly on the pixels of §2.2 for the chosen placement and shape.
- **Priority:** must

#### AC-PXL-249.1 — Outline pixel set

- **Criterion:** For 1,000 random RGBA cels, shapes and placements, drawn from a fixed seed recorded in the test, the set of
  pixels written equals the set computed by the rule of §2.2 from the original cel, zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
              == array.map(image.scope_images(state(K), command(K)),
                           I => image.outline_rule(I, colour(command(K)), background(command(K)), placement(command(K)), shape(command(K)), channels(command(K)))))).
evidence := sampled(gen.OutlineCase, 1000).
```

#### AC-PXL-249.2 — Outline Outside on the background layer

- **Criterion:** For 500 random background-layer cels with transparent pixels, with `Outside` and `background = None`, the
  transparent pixels that receive the outline are exactly those of §2.2, and the transparent pixels that do not receive it take
  the top-left default of §2.2 (transparent when that pixel is transparent); zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(placement(command(K)) == Outside() and background(command(K)) == None()))
        => holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
                 == array.map(image.scope_images(state(K), command(K)),
                              I => image.outline_rule(I, colour(command(K)), None(), Outside(), shape(command(K)), channels(command(K)))))).
evidence := sampled(gen.BackgroundOutsideCase, 500).
```

### REQ-PXL-250 — Convolution matrix

- **Statement:** The convolution applies the kernel and divisor of §4.1 by the rule of §4.2.
- **Priority:** must

#### AC-PXL-250.1 — Kernel equals reference

- **Criterion:** For 500 random RGBA cels and each preset, drawn from a fixed seed recorded in the test, the output equals the §4.2
  reference computed in exact integer arithmetic (the sum, then round-half-even division, then offset on colour channels only),
  zero differing values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, convolution_preset, all(K, pxl_command_case,
        (holds(preset(command(K)) == P))
        => holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
                 == array.map(image.scope_images(state(K), command(K)),
                              I => image.convolution_rule(I, P, channels(command(K))))))).
evidence := sampled_each(gen.ConvolutionCase, 500).
```

#### AC-PXL-250.2 — Emboss on a transparent ring

- **Criterion:** For 500 random cels inside a transparent ring, Emboss with alpha selected leaves every output pixel of the ring
  with alpha 0 and every selected colour channel 0 (zeroing rule of §4.2); with alpha not selected, the colour channels of the ring
  equal the reference with offset 128 and alpha is unchanged. Zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(preset(command(K)) == Emboss() and a(channels(command(K))) == true)
         => holds(array.all(array.map(image.scope_images(cmd.after(state(K), command(K)), command(K)), I => image.ring_pixels(I)),
                    Ps => array.all(Ps, P => alpha(P) == 0 and r(P) == 0 and g(P) == 0 and b(P) == 0))))
        & (holds(preset(command(K)) == Emboss() and a(channels(command(K))) == false)
           => (holds(array.map(image.scope_images(cmd.after(state(K), command(K)), command(K)), I => image.ring_pixels(I))
                     == array.map(image.scope_images(state(K), command(K)), I => image.ring_pixels(image.convolution_rule(I, Emboss(), channels(command(K))))))
               & holds(array.all(array.map(image.scope_images(cmd.after(state(K), command(K)), command(K)), I => image.ring_pixels(I)),
                         Ps => array.all(Ps, P => alpha(P) == 0)))))).
evidence := sampled(gen.EmbossRingCase, 500).
```

### REQ-PXL-251 — Despeckle by median

- **Statement:** Despeckle writes the median of §5.2 for each selected channel.
- **Priority:** must

#### AC-PXL-251.1 — Median equals reference

- **Criterion:** For 500 random cels and windows 3 × 3 to 9 × 9 (odd), drawn from a fixed seed recorded in the test, the output
  equals the sorted-median reference, zero differing values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(limit.despeckle_size_min =< width(command(K)) and width(command(K)) =< limit.despeckle_size_max
               and width(command(K)) rem 2 == 1 and height(command(K)) == width(command(K))))
        => holds(image.scope_images(cmd.after(state(K), command(K)), command(K))
                 == array.map(image.scope_images(state(K), command(K)),
                              I => image.median_rule(I, width(command(K)), height(command(K)), channels(command(K)))))).
evidence := sampled(gen.DespeckleCase, 500).
```

#### AC-PXL-251.2 — Single speck removal

- **Criterion:** A 3 × 3 window despeckle of a uniform opaque cel with one pixel changed to a different colour returns the uniform
  colour everywhere in the cel; checked for 1,000 random uniform colours and speck positions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_speck_case,
        holds(array.all(image.scope_values(cmd.after(state(K), command(K)), command(K)), V => V == Rgba(uniform(K))))).
evidence := sampled(gen.UniformSpeckCase, 1000).
```

## 7. Invariants and tests

- INV-PXL-202 (clip) and INV-PXL-204 are not affected: filters are not transforms.
- Pixel-set and value references are exact; the tests use the references in the criteria.

### TEST-PXL-220 — Verification of AC-PXL-249.1, AC-PXL-250.1, AC-PXL-251.1, AC-PXL-251.2

- **Verifies:** AC-PXL-249.1, AC-PXL-249.2, AC-PXL-250.1, AC-PXL-250.2, AC-PXL-251.1, AC-PXL-251.2
- **Method:** property comparison of the outline pixel set, convolution values and median values with their references in exact
  integer arithmetic over seeded samples; unit tests of AC-PXL-249.2 and AC-PXL-251.2.

## 8. Edge cases

| Case | Result |
|---|---|
| Outline of a fully transparent cel, Inside | No pixel written |
| Outline Outside of a cel touching the canvas edge | Outline written outside the canvas is dropped (the canvas clip of `state.md` §3.3); the stored bounds still grow (§2.3) |
| Convolution `EdgeDetect` on a uniform cel | Interior values `0` in selected channels; border values depend on the outside-zero rule of §4.2 |
| Despeckle with `width = 1` | `err:image.invalid_parameter` (range is 3 to 9) |
| Any filter with a `Cels` scope naming a derived cel of a bound sprite | `err:image.derived_layer`; nothing changes |

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlSpeckCase

- **Owner:** PXL

```rust
/// A sprite whose scope is one uniform colour, with a despeckle command (AC-PXL-251.2).
pub struct PxlSpeckCase {
    pub command: ImageCommand,
    pub state: AppState,
    pub uniform: Rgba8,
}
```
