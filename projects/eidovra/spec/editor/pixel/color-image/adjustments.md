# Colour adjustments: brightness and contrast, hue and saturation, colour curves, invert

Owner: PXL (Part B). Namespace `image` (contracts §9.1). These commands write the cels of an `OpScope`
(`../selection/state.md` §2), clipped to the sprite mask (INV-PXL-202). Requirements REQ-PXL-245 to REQ-PXL-248,
REQ-PXL-261; invariants INV-PXL-206; tests TEST-PXL-218 and TEST-PXL-219 are defined here.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-245 | Brightness and contrast |
| Requirement | REQ-PXL-246 | Hue and saturation |
| Requirement | REQ-PXL-247 | Colour curves |
| Requirement | REQ-PXL-248 | Invert |
| Requirement | REQ-PXL-261 | Adjustments on Indexed sprites follow the palette and pixel rules of ADR-1211 |
| Invariant | INV-PXL-206 | Adjustments map each channel value to a value of the same channel |
| Command | cmd:image.brightness_contrast | Brightness and contrast |
| Command | cmd:image.hue_saturation | Hue, saturation and lightness |
| Command | cmd:image.color_curve | Per-channel tone curve |
| Command | cmd:image.invert | Invert channels |
| Type | type:ChannelSet | Channels an adjustment touches |
| Type | type:HslModel | HSL or HSV |
| Type | type:CurvePoint | One control point of a tone curve |

## 2. Data structures

### type:ChannelSet

- **Owner:** PXL

```rust
pub struct ChannelSet { pub r: bool, pub g: bool, pub b: bool, pub a: bool, pub index: bool }
```

For RGBA: each flag selects that channel. For Grayscale: `r`, `g` or `b` selects the value channel (the three flags are
the same channel, so any of them selects it); `a` selects alpha. For Indexed sprites `r`, `g`, `b` and `a` select the channels of
the palette colour of each pixel, and `index` selects the raw palette index as one channel (`classic-gaps/filters-indexed.md` §3.3);
`index` has no effect on RGBA and Grayscale sprites. A set with no channel selected (none of the five flags) is
`err:image.invalid_parameter`.

### type:HslModel

- **Owner:** PXL

```rust
pub enum HslModel { Hsl, Hsv }
```

### type:CurvePoint

- **Owner:** PXL

```rust
pub struct CurvePoint { pub x: u8, pub y: u8 }
```

A curve has 2 to 16 points with strictly increasing `x`. Both axes use encoded values 0 to 255.

## 3. Shared rules

1. Pixel values are 8-bit encoded (contracts §11); arithmetic is `f64` with `+ − × ÷` only (contracts §10.2); every
   result is rounded with round-half-even (contracts §10.7) and clamped to `0..=255`.
2. A channel not selected in `ChannelSet` keeps its value bit-identically.
3. Adjustments are per pixel and do not read neighbouring pixels, so the result of a scope is independent of the order
   of the cels in the scope.
4. Indexed sprites are accepted (REQ-PXL-261, ADR-1211). Without a pixel selection, brightness and contrast, hue and saturation and
   colour curves change the palette entries and no pixel; every other case changes pixels, through the palette colour of each pixel and
   RAS's Rgba to Indexed rule (`classic-gaps/filters-indexed.md` §3).
5. The mask clip of `../selection/state.md` §3.3 applies after the value is computed.
6. Derived layers of a bound sprite are read-only: a `Cels` scope naming one is refused with `err:image.derived_layer`, and an
   `OpScope::Sprite` skips it and counts it in `skipped_layers` (`../selection/index.md` §13, ADR-0486).
7. The result is a `ScopeReceipt` (`../selection/state.md` §2): the `DrawReceipt` of part A with `skipped_cels` and
   `skipped_layers`.

## 4. Brightness and contrast

Parameters: `brightness`, `contrast`, integers in `-100..=100` (`err:image.invalid_parameter` otherwise). Let

```
s = brightness · 255 / 100                  (f64; brightness shift in encoded units)
C = contrast · 255 / 100                    (f64, in [-255, 255])
F = 259 · (C + 255) / (255 · (259 − C))     (f64; contrast factor; 259 − C ≥ 4 for all C in range)
```

For a selected channel value `v ∈ 0..=255`:

```
x = v + s
y = F · (x − 128) + 128
out = clamp_0_255( round_half_even(y) )
```

The mapping is a 256-entry look-up table per parameter pair, built once from the formula, so every cel uses the same
table. Grayscale value and RGBA channels use the same table. This formula is Eidovra's: the pixel editor's documentation gives
the dialog's range and channels but not its formula (pixel-editor.org/docs/adjustments/; ADR-0467 records that the
formula is specified here).

Edge values: `contrast = 0` gives `F = 1` (identity); `brightness = 0` gives `s = 0`. Both zero is the identity table.

## 5. Hue and saturation

Parameters: `model` (`HslModel`), `hue` in `-180..=180` degrees, `saturation`, `lightness`, `alpha` in `-100..=100`.
Amounts are absolute percentage points of the component's range `[0, 1]`: `S' = clamp(S + saturation/100, 0, 1)`,
`L' = clamp(L + lightness/100, 0, 1)` (HSL) or `V' = clamp(V + lightness/100, 0, 1)` (HSV). Alpha:
`a' = clamp_0_255(round_half_even(a + alpha · 255 / 100))`.

RGB to HSL and back, with `r, g, b ∈ [0, 1]` (value `v/255` computed in `f64`):

```
max = max(r,g,b), min = min(r,g,b), d = max − min
L = (max + min) / 2
S = 0 if d = 0; else d / (1 − |2L − 1|)
H = 0 if d = 0; if max = r: 60 · (((g − b)/d) mod 6); if max = g: 60 · ((b − r)/d + 2); if max = b: 60 · ((r − g)/d + 4)
```

`mod 6` is the Euclidean remainder of `f64`. The hue shift is `H' = (H + hue) mod 360` (Euclidean). The inverse is the
standard sector formula with `C = (1 − |2L' − 1|) · S'`, `X = C · (1 − |(H'/60) mod 2 − 1|)`, `m = L' − C/2`, using
`f64` `+ − × ÷` and comparisons only, with the sector table below.

RGB to HSV and back (`model = HSV`), with the same `r, g, b`, `max`, `min`, `d` and the same hue formula `H` as the HSL block:

```
V = max
S = d / max if max > 0; else S = 0
H = 0 if d = 0; otherwise the hue formula above
```

The inverse uses `C = V' · S'`, `X = C · (1 − |(H'/60) mod 2 − 1|)` and `m = V' − C`. For HSL the inverse uses
`C = (1 − |2L' − 1|) · S'` and `m = L' − C/2`. Both models then use one sector table, with `(r₁, g₁, b₁)` chosen by the
sector of `H' ∈ [0, 360)` and the channels `(r, g, b) = (r₁ + m, g₁ + m, b₁ + m)`:

| Sector of `H'` | `(r₁, g₁, b₁)` |
|---|---|
| `[0, 60)` | `(C, X, 0)` |
| `[60, 120)` | `(X, C, 0)` |
| `[120, 180)` | `(0, C, X)` |
| `[180, 240)` | `(0, X, C)` |
| `[240, 300)` | `(X, 0, C)` |
| `[300, 360)` | `(C, 0, X)` |

For black (`max = 0`) both models give `S = 0`, `H = 0` and the inverse gives `(0, 0, 0)`, so the round trip is exact there.
Results are rounded to `0..=255` with round-half-even. A grey (`S = 0`) has an undefined hue; it keeps `H = 0`, and the
hue shift has no effect on it.

Grayscale sprites: the value channel is treated as `L` (HSL) with `r = g = b`; `saturation` has no effect; `hue` has no
effect; `lightness` applies; `alpha` applies. The ChannelSet rule of §2 applies: a triple is transformed as a unit, and
only selected channels of the triple are written back.

## 6. Colour curves

Parameters: `channels`, `points: Vec<CurvePoint>` with 2 to 16 entries and strictly increasing `x`; the first point
need not be at `x = 0`. Outside `[x_0, x_{n−1}]` the curve is constant (`y_0` below, `y_{n−1}` above).

Interpolation is monotone cubic Hermite (Fritsch and Carlson, "Monotone Piecewise Cubic Interpolation", SIAM Journal on
Numerical Analysis 17(2), 1980, pp. 238–246):

1. Secant slopes `δ_k = (y_{k+1} − y_k) / (x_{k+1} − x_k)`.
2. Interior tangents `m_k = 0` if `δ_{k−1} δ_k ≤ 0` (a flat or turning segment), else the harmonic mean
   `2 / (1/δ_{k−1} + 1/δ_k)` (computed as `2 δ_{k−1} δ_k / (δ_{k−1} + δ_k)`, which is equal and needs no reciprocal of zero).
   This interior rule is the one of Fritsch and Butland (1984), not the one-sided three-point rule of the 1980 paper.
3. End tangents `m_0 = δ_0` and `m_{n−1} = δ_{n−2}`, the secant of the end interval. Monotonicity: with `α_k = m_k / δ_k` and
   `β_k = m_{k+1} / δ_k`, the harmonic mean gives `α_k, β_k ∈ [0, 2]` and the end tangents give `α_0 = 1` and
   `β_{n−2} = 1`. Hence `α_k² + β_k² ≤ 8 < 9`, the sufficient condition of Fritsch and Carlson (1980) for a monotone
   cubic on each interval. A flat end segment (`δ_0 = 0`) gives `m_0 = 0` and a constant first interval.
4. For `x` in `[x_k, x_{k+1}]`, with `t = (x − x_k) / h_k` and the standard cubic Hermite basis, evaluate in `f64`.

A 256-entry table `T[v] = clamp_0_255(round_half_even(curve(v)))` is built per curve. Two points `(0, 0)` and
`(255, 255)` give the identity table exactly (the Hermite cubic is linear when both tangents equal the secant).

Curve points are validated first: count (err:image.invalid_curve), strictly increasing `x` (err:image.invalid_curve),
and `x, y ∈ 0..=255` (the `u8` type; a decoder value out of range is err:image.invalid_curve).

## 7. Invert

For each selected channel, `out = 255 − v`. Alpha, if selected, inverts the same way. For Grayscale the value channel
inverts. Invert is an involution: `invert(invert(p)) = p` bit-identically.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.adjust_amount_max` | `100` | percent | `REQ-PXL-245`, `REQ-PXL-246` |
| `limit.adjust_hue_max` | `180` | degrees | `REQ-PXL-246` |
| `limit.curve_points_min` | `2` | points | `REQ-PXL-247` |
| `limit.curve_points_max` | `16` | points | `REQ-PXL-247` |

**Decision predicates of §8.** `image.target_missing(State, Document, Sprite, Scope)` holds when a sprite, layer, frame or cel named by the payload or by `Scope` is not in the document (`err:image.target_not_found`). `image.scope_locked(State, Document, Sprite, Scope)` and `image.scope_not_paintable(State, Document, Sprite, Scope)` hold when a layer of the scope is locked, or is a group, a tilemap layer or a reference layer (`../selection/state.md` §2). `image.cels_scope_derived(State, Document, Sprite, Scope)` holds when the scope is a `Cels` scope that names a derived layer of a bound sprite; a `Sprite` scope does not refuse it and counts the layer in `skipped_layers` (§3 rule 6). `image.indexed_palette_mode(State, Document, Sprite)` holds when the sprite is Indexed and has no pixel selection (`classic-gaps/filters-indexed.md` §3.1); in that case the three commands that have a palette form write no cel, so rows 2 to 4 do not apply. `channels.none(Channels)` holds when no flag of `ChannelSet` is set (§2). `image.scope_work(State, Document, Sprite, Scope)` is the pixel count of the scope and `image.scope_cel_count(State, Document, Sprite, Scope)` is its number of cels (§14). The rows follow the `Errors` line of each command, and the first failing row decides; the target checks come before any cel is read (§13).

```noema image.scope_predicates
def channels.none :: channel_set -> bool.
channels.none(C) := (\+ r(C)) and (\+ g(C)) and (\+ b(C)) and (\+ a(C)) and (\+ index(C)).

def image.scope_layers :: app_state -> id(document) -> id(sprite) -> op_scope -> array(layer).
image.scope_layers(State, Document, Sprite, Scope) := case(Scope, [
    Cels(Targets) => array.map(array.filter(Targets, T => map.has(layers(sprite_of(State, Document, Sprite)), layer(T))),
                               T => map.get(layers(sprite_of(State, Document, Sprite)), layer(T))),
    Sprite(_) => array.empty() ]).

def image.scope_locked :: app_state -> id(document) -> id(sprite) -> op_scope -> bool.
image.scope_locked(State, Document, Sprite, Scope) :=
    array.any(image.scope_layers(State, Document, Sprite, Scope), L => locked(flags(L))).

def image.scope_not_paintable :: app_state -> id(document) -> id(sprite) -> op_scope -> bool.
image.scope_not_paintable(State, Document, Sprite, Scope) :=
    array.any(image.scope_layers(State, Document, Sprite, Scope), L => kind(L) \== Image() or reference(flags(L))).

def image.cels_scope_derived :: app_state -> id(document) -> id(sprite) -> op_scope -> bool.
image.cels_scope_derived(State, Document, Sprite, Scope) :=
    array.any(image.scope_layers(State, Document, Sprite, Scope), L => derived(flags(L))).
```

## 8. Commands

### type:ImageCommand — Payload enum of the `image` namespace

- **Owner:** PXL

One variant per `cmd:image.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ImageCommand {
    BrightnessContrast { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, brightness: i32, contrast: i32, channels: ChannelSet, entries: Option<Vec<u8>> },
    HueSaturation { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, model: HslModel, hue: i32, saturation: i32, lightness: i32, alpha: i32, channels: ChannelSet, entries: Option<Vec<u8>> },
    ColorCurve { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, channels: ChannelSet, points: Vec<CurvePoint>, entries: Option<Vec<u8>> },
    Invert { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, channels: ChannelSet },
    CanvasSize { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement, trim_outside: bool },
    SpriteSize { document: Id<Document>, sprite: Id<Sprite>, width: u32, height: u32, method: ResizeMethod },
    Crop { document: Id<Document>, sprite: Id<Sprite>, rect: Option<RasterRect> },
    Trim { document: Id<Document>, sprite: Id<Sprite> },
    Flatten { document: Id<Document>, sprite: Id<Sprite>, visible_only: bool },
    ReplaceColor { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, from: PixelValue, to: PixelValue, tolerance: u8, channels: ChannelSet },
    ConvertMode { document: Id<Document>, sprite: Id<Sprite>, target: ConvertTarget, options: ConvertOptions },
    Quantize { document: Id<Document>, sprite: Id<Sprite>, max_colors: u16, method: QuantMethod, with_alpha: bool, options: ConvertOptions, replace: Option<Vec<u8>> },
    Outline { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, colour: PixelValue, background: Option<PixelValue>, placement: OutlinePlacement, shape: OutlineShape, channels: ChannelSet },
    Convolution { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, preset: ConvolutionPreset, channels: ChannelSet },
    ConvolutionMatrix { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, matrix: ConvolutionMatrix, channels: ChannelSet },
    Despeckle { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, width: u8, height: u8, channels: ChannelSet },
    Clear { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope },
    CreateDerivedLayer { document: Id<Document>, sprite: Id<Sprite>, name: Option<LayerName> },
}
```

### cmd:image.brightness_contrast — Brightness and contrast

- **Satisfies:** REQ-PXL-245, REQ-PXL-261, REQ-PXL-910, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-245, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261, REQ-PXL-910
- **Effects:** none
- **Limits:** limit.adjust_amount_max, limit.image_work_per_cel_max
- **Payload:** `BrightnessContrast { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, brightness: i32, contrast: i32, channels: ChannelSet, entries: Option<Vec<u8>> }`. `entries` is read only in the palette form of an Indexed sprite (`classic-gaps/filters-indexed.md` §3.1) and names the palette indices to change; `None` is every entry.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`): `draw.changed_pixels`, `draw.tiles_touched`, `draw.bounds`;
  `skipped_cels`, `skipped_layers` (`../selection/state.md` §2).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry covering every changed cel (REQ-PXL-257).
- **Surfaces:** Edit > Adjustments > Brightness/Contrast; MCP tool `image_brightness_contrast`; CLI
  `eidovra image brightness-contrast`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-245` |
| 2 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-245` |
| 3 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-245` |
| 4 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-245` |
| 5 | `Brightness < 0 - limit.adjust_amount_max or Brightness > limit.adjust_amount_max or Contrast < 0 - limit.adjust_amount_max or Contrast > limit.adjust_amount_max or channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-245` |
| 6 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 7 | `true` | `ok(image.brightness_contrast_state(State, Document, Sprite, Scope, Brightness, Contrast, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-245`, `REQ-PXL-257` |

### cmd:image.hue_saturation — Hue, saturation and lightness

- **Satisfies:** REQ-PXL-246, REQ-PXL-261, REQ-PXL-910, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-246, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261, REQ-PXL-910
- **Effects:** none
- **Limits:** limit.adjust_amount_max, limit.adjust_hue_max, limit.image_work_per_cel_max
- **Payload:** `HueSaturation { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, model: HslModel, hue: i32, saturation: i32, lightness: i32, alpha: i32, channels: ChannelSet, entries: Option<Vec<u8>> }`. `entries` is as for brightness and contrast.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Adjustments > Hue/Saturation (Ctrl+U in the pixel editor documentation); MCP tool `image_hue_saturation`;
  CLI `eidovra image hue-saturation`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-246` |
| 2 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-246` |
| 3 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-246` |
| 4 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-246` |
| 5 | `Hue < 0 - limit.adjust_hue_max or Hue > limit.adjust_hue_max or Saturation < 0 - limit.adjust_amount_max or Saturation > limit.adjust_amount_max or Lightness < 0 - limit.adjust_amount_max or Lightness > limit.adjust_amount_max or Alpha < 0 - limit.adjust_amount_max or Alpha > limit.adjust_amount_max or channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-246` |
| 6 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 7 | `true` | `ok(image.hue_saturation_state(State, Document, Sprite, Scope, Model, Hue, Saturation, Lightness, Alpha, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-246`, `REQ-PXL-257` |

### cmd:image.color_curve — Colour curve

- **Satisfies:** REQ-PXL-247, REQ-PXL-261, REQ-PXL-910, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-247, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261, REQ-PXL-910
- **Effects:** none
- **Limits:** limit.curve_points_min, limit.curve_points_max, limit.image_work_per_cel_max
- **Payload:** `ColourCurve { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, channels: ChannelSet, points: Vec<CurvePoint>, entries: Option<Vec<u8>> }`. `entries` is as for brightness and contrast.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_curve, err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Adjustments > Color Curve (Ctrl+M); MCP tool `image_color_curve`; CLI `eidovra image curve`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-247` |
| 2 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-247` |
| 3 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-247` |
| 4 | `(\+ image.indexed_palette_mode(State, Document, Sprite)) and image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-247` |
| 5 | `array.len(Points) < limit.curve_points_min or array.len(Points) > limit.curve_points_max or image.curve_not_increasing(Points)` | `err:image.invalid_curve` | `REQ-PXL-247` |
| 6 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-247` |
| 7 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 8 | `true` | `ok(image.colour_curve_state(State, Document, Sprite, Scope, Channels, Points), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-247`, `REQ-PXL-257` |

### cmd:image.invert — Invert

- **Satisfies:** REQ-PXL-248, REQ-PXL-261, REQ-PXL-258
- **Gating:** REQ-PXL-244, REQ-PXL-248, REQ-PXL-257, REQ-PXL-258, REQ-PXL-259, REQ-PXL-260, REQ-PXL-261
- **Effects:** none
- **Limits:** limit.image_work_per_cel_max
- **Payload:** `InvertChannels { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, channels: ChannelSet }`.
- **Result:** `ImageReceipt::Scope(ScopeReceipt)` (`CommandReceipt::Image`).
- **Errors:** err:image.target_not_found, err:image.layer_locked, err:image.layer_not_paintable, err:image.derived_layer,
  err:image.invalid_parameter, err:image.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Adjustments > Invert (no shortcut is specified here; the keymap is Part D's); MCP tool `image_invert`;
  CLI `eidovra image invert`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `image.target_missing(State, Document, Sprite, Scope)` | `err:image.target_not_found` | `REQ-PXL-248` |
| 2 | `image.scope_locked(State, Document, Sprite, Scope)` | `err:image.layer_locked` | `REQ-PXL-248` |
| 3 | `image.scope_not_paintable(State, Document, Sprite, Scope)` | `err:image.layer_not_paintable` | `REQ-PXL-248` |
| 4 | `image.cels_scope_derived(State, Document, Sprite, Scope)` | `err:image.derived_layer` | `REQ-PXL-248` |
| 5 | `channels.none(Channels)` | `err:image.invalid_parameter` | `REQ-PXL-248` |
| 6 | `image.scope_work(State, Document, Sprite, Scope) > limit.image_work_per_cel_max * image.scope_cel_count(State, Document, Sprite, Scope)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 7 | `true` | `ok(image.invert_state(State, Document, Sprite, Scope, Channels), image.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-248`, `REQ-PXL-257` |

## 9. Requirements

### REQ-PXL-245 — Brightness and contrast

- **Statement:** Brightness and contrast apply the table of §4 to each selected channel.
- **Priority:** must

#### AC-PXL-245.1 — Table equals formula

- **Criterion:** For all 201 × 201 parameter pairs and all 256 values of a channel, the table entry equals the formula of §4
  evaluated in `f64` with round-half-even; zero differing entries.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, i8, all(C, i8, all(V, u8,
        holds(0 - limit.adjust_amount_max =< B and B =< limit.adjust_amount_max and 0 - limit.adjust_amount_max =< C and C =< limit.adjust_amount_max)
        => all(S, f64, all(Cf, f64, all(F, f64,
            (holds(S == f64.of_int(B) * 255.0 / 100.0 and Cf == f64.of_int(C) * 255.0 / 100.0
                   and F == 259.0 * (Cf + 255.0) / (255.0 * (259.0 - Cf))))
            => holds(array.at(image.brightness_lut(B, C), V)
                     == f64.to_int(f64.clamp(f64.round_half_even(F * ((f64.of_int(V) + S) - 128.0) + 128.0), 0.0, 255.0))))))))).
evidence := exhaustive.
```

### REQ-PXL-246 — Hue and saturation

- **Statement:** Hue and saturation apply §5 in HSL or HSV, with ChannelSet semantics.
- **Priority:** must

#### AC-PXL-246.1 — Zero adjustment is identity

- **Criterion:** For 100,000 random RGBA pixels drawn from a fixed seed recorded in the test, `hue = 0`, `saturation = 0`,
  `lightness = 0`, `alpha = 0` returns the input bit-identically in both models; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rgba8,
        all(M, hsl_model,
            holds(image.hue_saturation_pixel(M, 0, 0, 0, 0, P) == P))).
evidence := sampled(gen.RgbaPixel, 100000).
```

#### AC-PXL-246.2 — Round trip without adjustment

- **Criterion:** For 100,000 random RGB triples drawn from a fixed seed recorded in the test, plus every grey triple `(v, v, v)`
  and black, RGB to HSL and back without adjustment, after round-half-even to `0..=255`, gives each input channel exactly; zero
  mismatches. The same for HSV.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (u8, u8, u8),
        all(M, hsl_model,
            holds(image.hsl_round_trip(M, P) == P)))
    & all(V, u8,
        all(M, hsl_model,
            holds(image.hsl_round_trip(M, (V, V, V)) == (V, V, V)))).
evidence := [sampled(gen.RgbTriple, 100000), exhaustive].
```

### REQ-PXL-247 — Colour curves

- **Statement:** A colour curve applies the monotone cubic of §6 as a 256-entry table per selected channel.
- **Priority:** must

#### AC-PXL-247.1 — Identity curve

- **Criterion:** The curve `[(0,0), (255,255)]` returns every input value unchanged for all 256 values and all channels; zero
  mismatches.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, u8, all(C, pxl_channel,
        holds(image.curve_apply([CurvePoint(0, 0), CurvePoint(255, 255)], C, V) == V))).
evidence := exhaustive.
```

#### AC-PXL-247.2 — Monotonicity

- **Criterion:** For 10,000 random valid curves drawn from a fixed seed recorded in the test, the table is non-decreasing when the
  control points are non-decreasing in `y`; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ps, array(curve_point),
        (holds(limit.curve_points_min =< array.len(Ps) and array.len(Ps) =< limit.curve_points_max
               and (\+ image.curve_not_increasing(Ps))
               and array.non_decreasing(array.map(Ps, Q => y(Q)))))
        => holds(array.non_decreasing(image.curve_table(Ps)))).
evidence := sampled(gen.ValidColourCurve, 10000).
```

#### AC-PXL-247.3 — Flat ends

- **Criterion:** For 1,000 random curves whose first or last segment is flat (`δ_0 = 0` or `δ_{n−2} = 0`) and whose other segments
  are random, the table is non-decreasing and constant on the flat end segment; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ps, array(curve_point),
        (holds(limit.curve_points_min =< array.len(Ps) and array.len(Ps) =< limit.curve_points_max
               and (\+ image.curve_not_increasing(Ps))
               and array.non_decreasing(array.map(Ps, Q => y(Q)))
               and (y(array.get(Ps, 1)) == y(array.get(Ps, 0))
                    or y(array.get(Ps, array.len(Ps) - 2)) == y(array.get(Ps, array.len(Ps) - 1)))))
        => (holds(array.non_decreasing(image.curve_table(Ps)))
            & all(V, u8,
                (holds(y(array.get(Ps, 1)) == y(array.get(Ps, 0)) and x(array.get(Ps, 0)) =< V and V =< x(array.get(Ps, 1)))
                 => holds(array.get(image.curve_table(Ps), V) == y(array.get(Ps, 0))))
                & (holds(y(array.get(Ps, array.len(Ps) - 2)) == y(array.get(Ps, array.len(Ps) - 1))
                         and x(array.get(Ps, array.len(Ps) - 2)) =< V and V =< x(array.get(Ps, array.len(Ps) - 1)))
                   => holds(array.get(image.curve_table(Ps), V) == y(array.get(Ps, array.len(Ps) - 1))))))).
evidence := sampled(gen.FlatEndCurve, 1000).
```

### REQ-PXL-248 — Invert

- **Statement:** Invert maps each selected channel `v` to `255 − v`.
- **Priority:** must

#### AC-PXL-248.1 — Double invert is identity

- **Criterion:** For 100,000 random cels, `invert` applied twice returns the input bit-identically; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(image.scope_images(cmd.after(cmd.after(state(K), command(K)), command(K)), command(K))
              == image.scope_images(state(K), command(K)))).
evidence := sampled(gen.InvertCase, 100000).
```

#### AC-PXL-248.2 — Unselected channels of transparent pixels are kept

- **Criterion:** For 10,000 random pixels with alpha 0 and random colour channels, every adjustment and `invert` with a
  `ChannelSet` that leaves a colour channel unselected returns that channel bit-identically (rule 2 of §3); zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_adjust_pixel_case,
        all(C, pxl_channel,
            (holds(alpha(pixel(K)) == 0 and C \== A() and (\+ image.channel_selected(command(K), C)))
             => holds(image.channel_value(image.adjust_pixel(command(K), pixel(K)), C) == image.channel_value(pixel(K), C))))).
evidence := sampled(gen.TransparentPixelCase, 10000).
```

### REQ-PXL-261 — Adjustments on Indexed sprites follow the palette and pixel rules

- **Statement:** The four adjustment commands accept Indexed sprites (ADR-1211, which supersedes ADR-0467). Brightness and contrast, hue and saturation and colour curves, on a sprite with no pixel selection, change palette entries; in every other case they and invert change pixels through the palette colour of each pixel. The rules are REQ-PXL-910 and REQ-PXL-911 (`../classic-gaps/filters-indexed.md`); the code `image.mode_unsupported` is retired.
- **Priority:** must

#### AC-PXL-261.1 — Indexed is accepted

- **Criterion:** For each of the four commands over 500 random Indexed sprites with valid parameters, the result is an `Ok` receipt, every index of every cel after the command is a valid index of the palette after the command, and no result is a refusal for the colour mode. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Kind, image.adjustment_kind, all(K, pxl_command_case,
        (holds(command.kind(command(K)) == Kind))
        => holds(result.is_ok(cmd.apply(state(K), command(K)))
                 and array.all(image.output_indices(cmd.after(state(K), command(K))), I => colour.index_in(cmd.after(state(K), command(K)), I))))).
evidence := sampled_each(gen.IndexedAdjustmentCase, 500).
```

## 10. Invariants

#### INV-PXL-206 — Adjustments keep channels

- **Statement:** An adjustment changes only selected channels and maps each channel value to a value of the same channel, with no
  cross-channel leak except within the HSL/HSV triple of §5.
- **Verification:** property

```formal
statement := all(K, pxl_adjust_pixel_case, all(C, pxl_channel,
        (holds(\+ image.channel_selected(command(K), C))
         => holds(image.channel_value(image.adjust_pixel(command(K), pixel(K)), C) == image.channel_value(pixel(K), C)))
        & all(D, pxl_channel, all(V, u8,
            holds(D \== C and (\+ (image.command_kind(command(K)) == HueSaturation() and C \== A() and D \== A())))
            => holds(image.channel_value(image.adjust_pixel(command(K), image.with_channel(pixel(K), D, V)), C)
                     == image.channel_value(image.adjust_pixel(command(K), pixel(K)), C)))))).
evidence := universal.
```

## 11. Testing requirements

### TEST-PXL-218 — Verification of AC-PXL-245.1, AC-PXL-246.1, AC-PXL-246.2, AC-PXL-248.1, AC-PXL-248.2

- **Verifies:** AC-PXL-245.1, AC-PXL-246.1, AC-PXL-246.2, AC-PXL-248.1, AC-PXL-248.2, INV-PXL-206
- **Method:** exhaustive table check over the enumerated parameter pairs of AC-PXL-245.1; property identity and round-trip checks
  over seeded random pixels; property test of double invert and of unselected channels (AC-PXL-248.2).

### TEST-PXL-219 — Verification of AC-PXL-247.1, AC-PXL-247.2, AC-PXL-247.3, AC-PXL-261.1

- **Verifies:** AC-PXL-247.1, AC-PXL-247.2, AC-PXL-247.3, AC-PXL-261.1
- **Method:** exhaustive identity test; property test of monotonicity; unit test of Indexed rejection.

## 12. Edge cases

| Case | Result |
|---|---|
| `contrast = -100` | `F = 0`, every selected value becomes 128 |
| `contrast = 100` | `F ≈ 129.5`; values saturate to 0 or 255 |
| Hue shift of a grey pixel | No change (§5) |
| Curve with two points at the same `x` | `err:image.invalid_curve` (not strictly increasing) |
| Empty ChannelSet | `err:image.invalid_parameter` |
| Grayscale with `hue` non-zero | No effect; no error |
| `Cels` scope naming a derived cel of a bound sprite | `err:image.derived_layer`; nothing changes |

## 13. Error behaviour

Codes are in `../selection/errors.md`. Every command validates parameters before reading any cel; a failure changes
nothing.

## 14. Resource constraints

The per-command work limit of `../selection/errors.md` (`image.work_limit_exceeded`) applies: the pixel count of the
scope. The tables of §4 and §6 are 256 entries each.

## 15. References

- pixel editor documentation: Adjustments, Brightness/Contrast, Hue/Saturation, Color Curve: https://www.pixel-editor.org/docs/adjustments/
  (channels, scope and dialog names; formulas and ranges not given there).
- pixel editor API, command parameters: https://www.pixel-editor.org/api/command/BrightnessContrast ,
  https://www.pixel-editor.org/api/command/HueSaturation , https://www.pixel-editor.org/api/command/ColorCurve (parameter names,
  ranges `-100..100`, `-180..180`, curve points as `{x, y}` tables).
- Fritsch, F. N. and Carlson, R. E. (1980). Monotone Piecewise Cubic Interpolation. SIAM Journal on Numerical Analysis
  17(2), 238–246 (the sufficient condition `α² + β² ≤ 9` of §6 step 3).
- Fritsch, F. N. and Butland, J. (1984). A Method for Constructing Local Monotone Piecewise Cubic Interpolants. SIAM Journal on
  Scientific and Statistical Computing 5(2), 300–304 (the harmonic-mean interior tangent of §6 step 2).

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlChannel

- **Owner:** PXL

```rust
/// One channel of an RGBA pixel (INV-PXL-206, AC-PXL-247.1, AC-PXL-248.2).
pub enum PxlChannel {
    R,
    G,
    B,
    A,
}
```

### type:PxlAdjustPixelCase

- **Owner:** PXL

```rust
/// An adjustment command and one pixel it is applied to (AC-PXL-248.2, INV-PXL-206).
pub struct PxlAdjustPixelCase {
    pub command: ImageCommand,
    pub pixel: Rgba8,
}
```
