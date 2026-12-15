# Compositing: opacity, source-over and the flatten pipeline

Owner: RAS. How one pixel source is placed over a backdrop, how layer and cel opacity combine with blend
modes, how a frame's visible layers are flattened in each colour mode, and how Indexed layers are merged.
The blend functions themselves are in `blend-modes.md`. Pixel storage is in `pixel-buffer.md`.

## 6. Data structures

### type:BlendMode

- **Owner:** RAS

The layer blend mode. The variant list and order are fixed; the formulas are in `blend-modes.md` §3.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum BlendMode {
    Normal, Multiply, Screen, Overlay, Darken, Lighten, ColorDodge, ColorBurn,
    HardLight, SoftLight, Difference, Exclusion,
    Hue, Saturation, Color, Luminosity,
    Addition, Subtract, Divide,
}
```

The 19 variants are the pixel editor's layer blend modes; the brief's list of blend modes (source-brief §8) is
the same set.

### type:CompositeParams

- **Owner:** RAS

The values that control how one source buffer is placed over a backdrop.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CompositeParams {
    pub cel_opacity: u8,     // 0..=255, the cel's opacity (255 is opaque)
    pub layer_opacity: u8,   // 0..=255, the layer's opacity
    pub blend: BlendMode,
}
```

`CompositeParams::OPAQUE_NORMAL` is `{ cel_opacity: 255, layer_opacity: 255, blend: Normal }`.

### type:DivisionRule

- **Owner:** RAS

The integer rounding rules shared by every formula of this file and of `blend-modes.md`. They are normative.

```rust
pub fn div255(n: u32) -> u32 { (n + 127) / 255 }                 // n >= 0; round(n / 255), half up
pub fn div255s(n: i32) -> i32 { if n < 0 { -div255((-n) as u32) as i32 } else { div255(n as u32) as i32 } }
pub fn divr(num: i32, den: i32) -> i32 { (2 * num + den).div_euclid(2 * den) } // den > 0; round(num / den), half up
pub fn mul255(a: u8, b: u8) -> u8 { div255(a as u32 * b as u32) as u8 }
```

`div255(n)` equals `floor(n / 255 + 0.5)` for every `n >= 0`: writing `n = 255 q + r` with `0 <= r <= 254`,
the result is `q + 1` exactly when `r >= 128`, and `q` otherwise. There is no tie (`r = 127.5` is not an
integer), so the rounding mode is unambiguous. `divr(num, den)` for `den > 0` and any integer `num` equals `floor(num / den + 1/2)`: the same half-up rule,
applied to signed numerators. Every formula below uses these four functions. `divr` is called only
with operands within the bounds of §16 (`|num| <= 2^24`, `1 <= den <= 2^17`), so `2 * num + den` and `2 * den` fit in
`i32` and no 64-bit integer appears on the canonical path. `blend-modes.md` §4.1 states the same for its calls.

```noema ras.division
def ras.div255 :: int -> int.
ras.div255(N) := (N + 127) / 255.

def ras.div255s :: int -> int.
ras.div255s(N) := ( N < 0 -> 0 - ras.div255(0 - N) ; ras.div255(N) ).

def ras.rem_euclid :: int -> int -> int.
ras.rem_euclid(A, B) := ((A rem B) + B) rem B.

def ras.floor_div :: int -> int -> int.
ras.floor_div(A, B) := (A - ras.rem_euclid(A, B)) / B.

def ras.divr :: int -> int -> int.
ras.divr(Num, Den) := ras.floor_div(2 * Num + Den, 2 * Den).

def ras.mul255 :: int -> int -> int.
ras.mul255(A, B) := ras.div255(A * B).
```

### type:CompositeLayer

- **Owner:** RAS

The input record of one layer for one frame, bottom-to-top order is the caller's responsibility (§8.5).

```rust
pub struct CompositeLayer<'a> {
    pub buffer: &'a PixelBuffer,   // the layer's cel at this frame; an absent cel is an empty buffer
    pub params: CompositeParams,
    pub visible: bool,
}
```

### type:IndexedContribution

- **Owner:** RAS

One layer's contribution at one pixel of an Indexed flatten (§8.6). `index` is `None` when the layer has no
cel at the pixel or the pixel holds that buffer's transparent index.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IndexedContribution {
    pub index: Option<PaletteIndex>,   // None: absent cel or transparent index at this pixel
    pub params: CompositeParams,       // the layer's CompositeParams; the layer's visible flag is applied by the caller
}
```

For a `Some` index, the source alpha `a_src` of §8.1 is the alpha of the palette entry that
`indexed_to_rgba(index, P, t)` returns (`colour-modes.md` §8.3). An index with `index >= P.len()` is invalid (§8.6 step 0).

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `composite_pixel(backdrop, source, params)` | `Rgba8`, `Rgba8`, `CompositeParams` | `Rgba8` (canonical) | none |
| `composite_gray(backdrop, source, params)` | `Gray8`, `Gray8`, `CompositeParams` | `Gray8` (canonical) | none |
| `composite_buffer(backdrop, source, params, rect)` | `&PixelBuffer`, `&PixelBuffer`, `CompositeParams`, `RasterRect` | `PixelBuffer` | `raster.mode_mismatch`, `raster.invalid_rect`, `raster.tile_limit_exceeded` |
| `composite_indexed_pixel(stack, palette, t)` | `&[IndexedContribution]`, `&Palette`, `PaletteIndex` | `PaletteIndex` | `palette.index_out_of_range`, `raster.no_opaque_entry` |
| `flatten(mode, layers, rect, palette)` | `ColorMode`, `&[CompositeLayer]`, `RasterRect`, `Option<&Palette>` | `PixelBuffer` in `mode` | `raster.mode_mismatch`, `raster.invalid_rect`, `raster.tile_limit_exceeded`, `raster.palette_required`, `palette.index_out_of_range`, `raster.no_opaque_entry` |

`composite_buffer` accepts only Rgba and Grayscale buffers. An Indexed buffer passed to it returns
`raster.mode_mismatch`; Indexed layers are merged only by `flatten` (§8.6). `flatten` takes the mode
explicitly, so a flatten with zero layers is defined. `palette` is required whenever `mode` is Indexed,
including when no layer is visible, and it is ignored otherwise.

## 8. Functional transformations and algorithms

### 8.1 Opacity scaling

The effective source alpha of a pixel is

```
as = mul255(mul255(a_src, cel_opacity), layer_opacity)
```

The cel opacity is applied first, then the layer opacity. Both are applied to alpha only; colour is not
scaled. When `as == 0` the source contributes nothing, and `composite_*` returns the backdrop unchanged
(canonical form, INV-RAS-010).

```noema ras.effective_alpha
def ras.effective_alpha :: int -> int -> int -> int.
ras.effective_alpha(ASrc, CelOpacity, LayerOpacity) := ras.mul255(ras.mul255(ASrc, CelOpacity), LayerOpacity).
```

### 8.2 Separable and non-separable colour mixing

Let `cb` be the backdrop colour channel, `ab` the backdrop alpha, `cs` the source colour channel, and
`B` the blend function of `blend-modes.md` (for a non-separable mode the triple form of that file).

```
cmix_k = divr((cs_k * (255 - ab)) + (b_k * ab), 255)      // integer; 0..=255 (clamped)
```

This is the integer form of `(1 - ab) * cs + ab * B(cb, cs)` (W3C Compositing and Blending Level 1, §9.1.4),
rounded once to an integer. When `ab == 0`, `cmix = cs`. When `B(cb, cs) = cs`, which holds for Normal,
`cmix = cs`.

```noema ras.mix_channel
def ras.mix_channel :: int -> int -> int -> int -> int.
ras.mix_channel(Cs, Cb, B, Ab) := ( Ab == 0 -> Cs ; int.min(255, int.max(0, ras.divr(Cs * (255 - Ab) + B * Ab, 255))) ).
```

### 8.3 Source-over with one final rounding

With `as` from §8.1, `ab` the backdrop alpha, `cb_k` the backdrop channels and `cmix_k` from §8.2:

```
A   = as + div255(ab * (255 - as))                       // result alpha, integer 0..=255
if A == 0:  return TRANSPARENT                           // canonical empty value (cannot occur when as >= 1)
D   = 255 * as + ab * (255 - as)                         // exact integer; D >= 255 when as >= 1
N_k = 255 * as * cmix_k + (255 - as) * ab * cb_k          // exact integer numerator of the straight colour
C_k = min(255, divr(N_k, D))                             // straight colour, one final rounding
```

The straight colour is computed from the unrounded numerator `N_k` and divided by `D` once, so no
intermediate value is rounded before the final division. `N_k / D` is the W3C straight colour of the
composite in units of 0..255 (`(as/255 * cmix + (1 - as/255) * ab/255 * cb) / A_real`, with
`A_real = D / 65025`), and `D / 255` is the W3C result alpha in units of 0..255. The bound `N_k <= 255 * D`
holds because `cmix_k <= 255` and `cb_k <= 255`, so `C_k <= 255` and the `min` is never active; it is kept
as a guard. The result `Rgba8 { r: C_0, g: C_1, b: C_2, a: A }` is canonical.

For Grayscale, the same formulas apply to the single channel `v` with alpha `a`; the result is `Gray8 { v, a: A }`.

Check cases:

- `ab == 0`, `as == 255`, Normal: `A = 255`, `D = 65025`, `N = 65025 * cs`, `C = cs`. The source is copied exactly.
- `ab == 255`, `as == 255`, Normal: `cmix = cs`, `D = 65025`, `N = 65025 * cs`, `C = cs`.
- `ab == 0`, `as == 1`, `cs == 128`, Normal: `cmix = 128`, `A = 1`, `D = 255`, `N = 255 * 1 * 128 = 32640`,
  `C = divr(32640, 255) = 128`. The result is `Rgba8 { r: 128, g: 128, b: 128, a: 1 }`.
- `as == 0`: §8.1 returns the backdrop; §8.3 is not reached.

```noema ras.source_over
def ras.alpha_out :: int -> int -> int.
ras.alpha_out(ASrc, Ab) := ASrc + ras.div255(Ab * (255 - ASrc)).

def ras.den :: int -> int -> int.
ras.den(ASrc, Ab) := 255 * ASrc + Ab * (255 - ASrc).

def ras.colour_out :: int -> int -> int -> int -> int -> int.
ras.colour_out(CMix, CB, ASrc, Ab, D) := int.min(255, ras.divr(255 * ASrc * CMix + (255 - ASrc) * Ab * CB, D)).

def ras.numer :: int -> int -> int -> int -> int.
ras.numer(CMix, CB, ASrc, Ab) := 255 * ASrc * CMix + (255 - ASrc) * Ab * CB.
```

### 8.4 Pixel composite procedure

`composite_pixel(backdrop, source, params)`:

1. Canonicalise both inputs.
2. Compute `as` (§8.1). If `as == 0`, return the backdrop.
3. If `backdrop.a == 0`, set `cmix = cs` (no blend, B ignored) and go to step 5.
4. Compute `B` with the blend mode and `cs`, `cb` (§8.2) to obtain `cmix`.
5. Compute `A`, `D`, `N_k`, `C_k` (§8.3).
6. Return the canonical result.

`composite_gray` is the same procedure with one colour channel. For Grayscale the blend function of a
non-separable mode is evaluated on the triple `(v, v, v)` and its first channel is used (`blend-modes.md` §4.3).

```noema ras.composite_pixel
def ras.composite_pixel :: rgba8 -> rgba8 -> int -> int -> blend_mode -> rgba8.
ras.composite_pixel(Backdrop, Source, CelOpacity, LayerOpacity, Mode) :=
    ( ras.effective_alpha(a(Source), CelOpacity, LayerOpacity) == 0
      -> colour.canonicalise(Backdrop)
      ;  ras.composite_over(colour.canonicalise(Backdrop), colour.canonicalise(Source),
                            ras.effective_alpha(a(Source), CelOpacity, LayerOpacity), Mode) ).

def ras.composite_over :: rgba8 -> rgba8 -> int -> blend_mode -> rgba8.
ras.composite_over(Backdrop, Source, ASrc, Mode) :=
    Ab is a(Backdrop),
    Cb is ras.rgb(Backdrop),
    Cs is ras.rgb(Source),
    B is ras.blend_triple(Mode, Cb, Cs),
    Cmix is array.tabulate(3, K, ras.mix_channel(array.at(Cs, K), array.at(Cb, K), array.at(B, K), Ab)),
    A is ras.alpha_out(ASrc, Ab),
    D is ras.den(ASrc, Ab),
    ( A == 0
      -> Rgba8(0, 0, 0, 0)
      ;  Rgba8(ras.colour_out(array.at(Cmix, 0), array.at(Cb, 0), ASrc, Ab, D),
                ras.colour_out(array.at(Cmix, 1), array.at(Cb, 1), ASrc, Ab, D),
                ras.colour_out(array.at(Cmix, 2), array.at(Cb, 2), ASrc, Ab, D), A) ).

def ras.rgb :: rgba8 -> array(int).
ras.rgb(P) := [ r(P), g(P), b(P) ].

def ras.cmix :: rgba8 -> rgba8 -> blend_mode -> int -> int.
ras.cmix(Backdrop, Source, Mode, K) :=
    ras.mix_channel(array.at(ras.rgb(Source), K), array.at(ras.rgb(Backdrop), K),
                    array.at(ras.blend_triple(Mode, ras.rgb(Backdrop), ras.rgb(Source)), K), a(Backdrop)).
```

### 8.5 Flatten a frame

`flatten(mode, layers, rect, palette)` takes the list in bottom-to-top order (PXL orders layers; RAS does not
reorder). It runs these steps in order:

1. If `mode` is Indexed and `palette` is `None`, return `raster.palette_required`.
2. Every layer buffer, visible or not, must have variant `mode` (including, for Indexed, the same transparent
   index). Otherwise return `raster.mode_mismatch`. No partial result is returned.
3. Start with the empty buffer of `mode` over `rect` (`mode.empty_value()` everywhere). With zero layers the
   result is this buffer.
4. Dispatch on `mode`:
   - **Rgba or Grayscale:** for each layer in order, skip it when `visible` is false or its buffer is empty;
     otherwise `backdrop = composite_buffer(backdrop, layer.buffer, layer.params, rect)`. Grayscale uses the
     same `composite_buffer` through `composite_gray` on its pixels.
   - **Indexed:** for each pixel of `rect` covered by at least one visible layer's stored tile, build the stack
     of `IndexedContribution` values of the visible layers in bottom-to-top order (`index` is `None` when the
     layer has no cel there or holds its transparent index; `params` is the layer's `CompositeParams`), and set
     the result index to `composite_indexed_pixel(stack, palette, t)` with `t` the transparent index of `mode`.
     A pixel covered by no visible layer keeps the empty value `Indexed(t)`.
5. Return the backdrop. Tiles that no pixel changes are shared with the input layer tiles (INV-RAS-004).

`composite_buffer(backdrop, source, params, rect)` visits each stored tile of the source intersecting `rect`,
in ascending `TileCoord` order, and composites every pixel inside `rect` with the source pixel at that
coordinate (the empty value when absent). Pixels outside every source tile are unchanged when the backdrop is
also empty there (§8.4 step 2).

```noema ras.flatten_step
def ras.flatten_step :: rgba8 -> bool -> rgba8 -> int -> int -> blend_mode -> rgba8.
ras.flatten_step(Backdrop, Visible, Source, CelOpacity, LayerOpacity, Mode) :=
    ( Visible -> ras.composite_pixel(Backdrop, Source, CelOpacity, LayerOpacity, Mode) ; Backdrop ).
```

`layers` without the layer at index `I` is the same bottom-to-top list with that one entry removed and the order of the others unchanged:

```noema ras.layers_without
def ras.layers_without :: array(composite_layer) -> int -> array(composite_layer).
ras.layers_without(Layers, I) := array.tabulate(array.len(Layers) - 1, K, array.at(Layers, ( K < I -> K ; K + 1 ))).
```

### 8.6 Indexed flatten rule

Indexed buffers cannot hold blended colour, so an Indexed flatten resolves each pixel with
`composite_indexed_pixel(stack, P, t)`, where `stack` is the bottom-to-top list of `IndexedContribution`
values of §8.5, `P` is the sprite palette and `t` the transparent index of the target mode:

0. Validation, before any other step and for every entry of `stack` whatever its alpha or opacity: if some entry has
   `index == Some(i)` with `i >= P.len()`, return `palette.index_out_of_range`. An invalid stored index therefore gives
   the same error whichever layers lie above it (DEF-RAS-R7-205).
1. Let `L` be the topmost entry of `stack` whose `index` is `Some`. Its effective alpha `as` (§8.1, with `a_src` taken
   from `P` as in §6) is the palette entry alpha times the two opacities. If `L` exists, `as` is 255, and
   `L.params.blend == Normal`, return `L.index` exactly (no colour arithmetic). Entries above `L` have `index == None`
   by the definition of `L`, so they contribute only transparent pixels here.
2. Otherwise let `backdrop = Rgba8::TRANSPARENT`. For each entry of `stack` in bottom-to-top order whose `index`
   is `Some(i)` and whose effective alpha `as` is greater than zero:
   - `src = indexed_to_rgba(i, P, t)` (cannot fail after step 0);
   - `backdrop = composite_pixel(backdrop, src, params)`.
   Then return `t` when `backdrop.a < 128`; otherwise return `nearest_index(lut(P), backdrop, t)`
   (`colour-modes.md` §8.5), which returns `raster.no_opaque_entry` when `P` has no index other than `t`.
3. When `stack` contains no entry with `index == Some`, return `t`.

Rule 1 means a stack of opaque Normal indexed layers shows exactly the index of its topmost layer, even when two
palette entries share a colour. Rule 2 is needed only where colour arithmetic occurs. Rule 2 uses every visible
contributing layer, not only those above `L`, because a semi-transparent layer below an opaque one can still
change the blended colour.

### 8.7 Groups

A layer group is composited by PXL as follows. For an Rgba or Grayscale sprite, its children are flattened into
an intermediate buffer over a transparent backdrop with `flatten(mode, children, rect, palette)`, and that
intermediate buffer is composited over the parent with the group's `CompositeParams` through `composite_buffer`.
For an Indexed sprite, the intermediate buffer is contributed to the parent's stack as one layer whose
`IndexedContribution` values are the intermediate buffer's indices and whose `params` are the group's
`CompositeParams`; it counts as one layer for rule 1 of §8.6. Children do not see the parent's backdrop. This is
an Eidovra decision recorded in ADR-0356, because the pixel editor documentation does not state the group
compositing order.

```noema ras.group_step
def ras.group_step :: rgba8 -> bool -> rgba8 -> int -> blend_mode -> rgba8.
ras.group_step(Parent, Visible, Intermediate, GroupOpacity, Mode) :=
    ras.flatten_step(Parent, Visible, Intermediate, 255, GroupOpacity, Mode).
```

## 9. Algorithms

- `composite_pixel`: constant time per pixel, with one 32-bit integer division (`divr`) per channel and at most 15 `div255`
  evaluations per channel inside the blend formulas.
- `composite_buffer`: O(tiles of source intersecting `rect` * 4096).
- `flatten` in Rgba or Grayscale: O(layers * tiles) with one composite per source pixel.
- `flatten` in Indexed: O(covered pixels * layers) with at most 256 `nearest_index` calls per pixel, each
  O(256). Rule 2 may cache `nearest_index` per distinct RGBA value (ordered map); the cache must not change any result.

## 10. State transitions

Compositing is pure. A flatten result is a new buffer; the layer buffers are unchanged. The composite of a frame
is cached in `DerivedStore` keyed by the hash of its inputs (contracts.md §3).

## 11. Mathematical semantics

- `div255` and `divr` are the only rounding operations. Their values are specified in §6.
- The composite is source-over in premultiplied form with exact integer arithmetic and a single final rounding
  of the straight colour (§8.3). Its real-valued counterpart is the W3C formula
  (`https://www.w3.org/TR/compositing-1/`, §9.1.4). With `cmix` taken as the exact real value, the integer
  colour differs from the W3C colour by at most 0.5 units (rounding of `divr`), and the integer alpha differs
  from the W3C alpha by at most 0.5 units. The reference blend rounding of `cmix` adds at most 0.5 units more,
  because the weight of `cmix` in the straight colour is `255 * as / D <= 1`. AC-RAS-031.5 states the total
  bound for Normal.
- Opacity multiplies source alpha only.

## 12. Invariants

#### INV-RAS-030 — Composite is canonical and in range
- **Statement:** For every `composite_*` result, `A <= 255`, `C_k <= 255`, and `C_k` is zero when `A == 0`. The canonical form of §8.1 of `colour-modes.md` holds.
- **Verification:** property

```formal
statement := all(Q, ras.composite_case,
        holds(a(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) =< 255
              and r(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) =< 255
              and g(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) =< 255
              and b(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) =< 255
              and colour.canonicalise(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) == raster.composite_pixel(backdrop(Q), source(Q), params(Q)))
        & (holds(a(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) == 0)
           => holds(r(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) == 0
                    and g(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) == 0
                    and b(raster.composite_pixel(backdrop(Q), source(Q), params(Q))) == 0)))
    & all(Q, ras.composite_gray_case,
        holds(a(raster.composite_gray(backdrop(Q), source(Q), params(Q))) =< 255
              and v(raster.composite_gray(backdrop(Q), source(Q), params(Q))) =< 255
              and colour.canonical_gray(raster.composite_gray(backdrop(Q), source(Q), params(Q))) == raster.composite_gray(backdrop(Q), source(Q), params(Q)))
        & (holds(a(raster.composite_gray(backdrop(Q), source(Q), params(Q))) == 0)
           => holds(v(raster.composite_gray(backdrop(Q), source(Q), params(Q))) == 0))).
evidence := [universal, universal].
```

## 13. Error behaviour

Composite functions are total on canonical inputs and return no error. Buffer-level functions return the codes in
§7 for mode mismatch, invalid rectangles, tile limits, index mapping failures and missing palettes. A failed flatten
returns no partial buffer.

## 14. Edge cases

- `cel_opacity == 0` or `layer_opacity == 0`: `as == 0`, the backdrop is returned.
- `ab == 0` and Multiply: `cmix = cs`, so Multiply over transparency copies the source.
- `as == 255` with `ab == 255` and Normal: the source colour.
- `A` computed as `as + div255(ab*(255-as))` never exceeds 255.
- Low alpha: `as == 1`, `ab == 0`, `cs == 128` gives colour 128 (§8.3 check cases), not 255.
- A source pixel with alpha 0 and non-zero colour is canonicalised before composition.
- A flatten with no visible layers returns the empty buffer of `mode`; in Indexed mode it requires the palette
  (§8.5 step 1).
- An Indexed flatten over one opaque Normal layer returns that layer's index, including when the palette has
  duplicate colours (rule 1).

## 15. Resource constraints

`flatten` allocates one buffer per call and one tile per tile that changes, bounded by `MAX_TILES_PER_BUFFER`. The
number of layers per flatten is bounded by the sprite's layer limit (PXL), not by RAS. The per-call costs of §9 are
bounded synchronous calls. A flatten is driven by REN's canonical render job, which runs it between layers and checks
cancellation there (ADR-0360).

## 16. Platform considerations

All arithmetic of this file is integer, so results are identical on every platform. No floating point is used in
this file. `N_k = 255 * as * cmix_k + (255 - as) * ab * cb_k <= 255 * as * 255 + (255 - as) * 255 * 255 = 255^3 = 16 581 375`,
below `2^24`. `D = 255 * as + ab * (255 - as)` is linear in `ab`, so for fixed `as` its maximum is at `ab = 255`, and
`D <= 255^2 = 65 025`, attained whenever `as = 255` or `ab = 255`. Hence `2 * N_k + D <= 33 227 775 < 2^31`, and every
intermediate of §8.3 and of `divr` fits in `i32` on every platform, with no 64-bit integer operation on the canonical
path. AC-RAS-031.6 checks these bounds.

## 17. Security considerations

Layer buffers are untrusted when loaded from files; their tiles pass the checks of `pixel-buffer.md` §8.6 before
compositing. Opacity values are `u8`, so no input can overflow `mul255`.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. Opacity and blend controls are PXL layer properties and UI.

## 19. Testing requirements

`TEST-RAS-030` to `TEST-RAS-032` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-030 — Opacity order and scaling

- **Statement:** Cel opacity and layer opacity scale the source alpha, cel first then layer, with `mul255`, and never scale colour.
- **Priority:** must

#### AC-RAS-030.1 — Exact opacity scaling

- **Criterion:** For every `a` in `0..=255`, `cel` in `0..=255` and `layer` in `0..=255` (16 777 216 triples), `as = mul255(mul255(a, cel), layer)` and the colour of the source is unchanged by opacity. Checked exhaustively.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(A, u8, all(Cel, u8, all(L, u8,
            holds(raster.effective_alpha(A, Cel, L) == ras.mul255(ras.mul255(A, Cel), L))))))
    & (all(S, rgba8, all(Cel, u8, all(L, u8,
            holds(ras.rgb(raster.opacity_scaled_source(S, Cel, L)) == ras.rgb(S)))))).
evidence := [exhaustive, exhaustive].
```

#### AC-RAS-030.2 — Zero opacity leaves the backdrop

- **Criterion:** For 100 000 random backdrops and sources, with `cel_opacity == 0` or `layer_opacity == 0`, the result equals the backdrop.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.composite_case,
        (holds(cel_opacity(params(Q)) == 0 or layer_opacity(params(Q)) == 0))
        => holds(raster.composite_pixel(backdrop(Q), source(Q), params(Q)) == backdrop(Q))).
evidence := sampled(gen.CanonicalCompositeCase, 100000).
```

### REQ-RAS-031 — Exact integer source-over

- **Statement:** Source-over of one pixel over another is computed by §8.3 with integer arithmetic and one final rounding of the straight colour. Its result is canonical and within the bounds of §11 of the real-valued W3C result.
- **Priority:** must

#### AC-RAS-031.1 — Normal over opaque and transparent backdrops

- **Criterion:** For every source `(cs, as)` in `{0..255} x {0..255}` over an opaque backdrop of colour `cb` in `{0, 128, 255}` and over a transparent backdrop, the Normal result equals §8.3 evaluated in unbounded integer arithmetic with `D` and `N_k` as written and a single `divr` at the end, checked exhaustively for 65 536 source values per backdrop.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(Cb, u8, all(Cs, u8, all(As, u8,
            holds(Cb == 0 or Cb == 128 or Cb == 255)
            => holds(raster.composite_gray(Gray8(Cb, 255), Gray8(Cs, As), CompositeParams(255, 255, Normal()))
                     == ( ras.alpha_out(As, 255) == 0 -> Gray8(0, 0)
                        ; Gray8(ras.colour_out(Cs, Cb, As, 255, ras.den(As, 255)), ras.alpha_out(As, 255)) ))))))
    & (all(Cs, u8, all(As, u8,
            holds(raster.composite_gray(Gray8(0, 0), Gray8(Cs, As), CompositeParams(255, 255, Normal()))
                  == ( ras.alpha_out(As, 0) == 0 -> Gray8(0, 0)
                     ; Gray8(ras.colour_out(Cs, 0, As, 0, ras.den(As, 0)), ras.alpha_out(As, 0)) ))))).
evidence := [exhaustive, exhaustive].
```

#### AC-RAS-031.2 — Single final rounding bound

- **Criterion:** For every integer triple of `cmix_k`, `cb_k` and `(as, ab)` drawn for 1 000 000 random pixel pairs in all modes (with `cmix_k` taken from the integer blend of §8.2), `|C_k - N_k / D| <= 1/2` holds in exact rational arithmetic for each channel, and `|A - D / 255| <= 1/2` holds for the alpha, with `C_k` and `A` as returned by `composite_pixel`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.composite_case,
        all(K, ras.channel_index,
            (holds(ras.den(ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q))) > 0))
            => holds(2 * raster.iabs(array.at(ras.rgb(raster.composite_pixel(backdrop(Q), source(Q), params(Q))), K)
                                     * ras.den(ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q)))
                                     - ras.numer(ras.cmix(backdrop(Q), source(Q), blend(params(Q)), K), array.at(ras.rgb(backdrop(Q)), K),
                                                 ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q))))
                     =< ras.den(ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q)))
                     and 2 * raster.iabs(255 * a(raster.composite_pixel(backdrop(Q), source(Q), params(Q)))
                                         - ras.den(ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q)))) =< 255))).
evidence := sampled(gen.CanonicalCompositeCase, 1000000).
```

#### AC-RAS-031.3 — Concrete low-alpha case

- **Criterion:** `composite_pixel(Rgba8::TRANSPARENT, Rgba8 { r: 128, g: 128, b: 128, a: 255 }, CompositeParams { cel_opacity: 1, layer_opacity: 255, blend: Normal })` returns `Rgba8 { r: 128, g: 128, b: 128, a: 1 }`. Here `as = 1` (§8.1), `ab = 0`, `cmix = 128`, `D = 255`, `N = 32640`, `C = 128`, `A = 1`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(raster.composite_pixel(Rgba8(0, 0, 0, 0), Rgba8(128, 128, 128, 255), CompositeParams(1, 255, Normal())) == Rgba8(128, 128, 128, 1)
        and ras.effective_alpha(255, 1, 255) == 1
        and ras.cmix(Rgba8(0, 0, 0, 0), Rgba8(128, 128, 128, 255), Normal(), 0) == 128
        and ras.den(1, 0) == 255
        and ras.numer(128, 0, 1, 0) == 32640
        and ras.colour_out(128, 0, 1, 0, 255) == 128
        and ras.alpha_out(1, 0) == 1).
evidence := concrete.
```

#### AC-RAS-031.4 — Every low alpha from 1 to 16

- **Criterion:** For every `as` in `1..=16`, every `ab` in `0..=255`, every `cb` in `0..=255` and every `cs` in `{0, 128, 255}`, the Normal result has `C_k == divr(N_k, D)` and `|C_k - N_k / D| <= 1/2` in exact arithmetic, and `A == as + div255(ab * (255 - as))`. Checked exhaustively (16 * 256 * 256 * 3 = 3 145 728 cases).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(As, u8, all(Ab, u8, all(Cb, u8, all(Cs, u8,
        (holds(1 =< As and As =< 16 and (Cs == 0 or Cs == 128 or Cs == 255)))
        => holds(v(raster.composite_gray(Gray8(Cb, Ab), Gray8(Cs, As), CompositeParams(255, 255, Normal())))
                     == ras.divr(ras.numer(Cs, Cb, As, Ab), ras.den(As, Ab))
                 and 2 * raster.iabs(v(raster.composite_gray(Gray8(Cb, Ab), Gray8(Cs, As), CompositeParams(255, 255, Normal()))) * ras.den(As, Ab)
                                     - ras.numer(Cs, Cb, As, Ab)) =< ras.den(As, Ab)
                 and a(raster.composite_gray(Gray8(Cb, Ab), Gray8(Cs, As), CompositeParams(255, 255, Normal())))
                     == As + ras.div255(Ab * (255 - As))))))).
evidence := exhaustive.
```

#### AC-RAS-031.5 — Bounded difference from the real-valued W3C result

- **Criterion:** For 1 000 000 random Normal pixel pairs, computed against the real-valued W3C source-over of `compositing-1` §9.1.4 evaluated in IEEE f64 (tolerance covers the f64 evaluation error, below 1e-9 units), each colour channel of the integer result differs from the real straight colour in 0..255 units by at most 1.0, and the alpha by at most 0.5.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(Q, ras.composite_case,
        all(K, ras.channel_index,
            (holds(blend(params(Q)) == Normal()
                   and ras.den(ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q))), a(backdrop(Q))) > 0))
            => holds(f64.abs(f64.of_int(array.at(ras.rgb(raster.composite_pixel(backdrop(Q), source(Q), params(Q))), K))
                             - array.at(ras.w3c_source_over(backdrop(Q), source(Q),
                                        ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q)))), K)) =< 1.0
                     and f64.abs(f64.of_int(a(raster.composite_pixel(backdrop(Q), source(Q), params(Q))))
                                 - array.at(ras.w3c_source_over(backdrop(Q), source(Q),
                                            ras.effective_alpha(a(source(Q)), cel_opacity(params(Q)), layer_opacity(params(Q)))), 3)) =< 0.5))).
evidence := sampled(gen.CanonicalCompositeCase, 1000000).
```

#### AC-RAS-031.6 — 32-bit bounds of the Normal composite

- **Criterion:** For every `as`, `ab` in `0..=255` and every `cb_k`, `cmix_k` in `{0, 127, 255}` (589 824 cases), the values `D`, `N_k` and `2 * N_k + D` computed in `i32` equal the unbounded values, no `i32` operation overflows, and `D <= 65 025`, `N_k <= 16 581 375`. The maximum of `D` is attained whenever `as = 255` or `ab = 255`; the maximum of `N_k` at `as = 255` with `cmix_k = cb_k = 255`, or at `as = 0` with `ab = cb_k = 255`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(As, u8, all(Ab, u8, all(Cb, u8, all(Cmix, u8,
        (holds((Cb == 0 or Cb == 127 or Cb == 255) and (Cmix == 0 or Cmix == 127 or Cmix == 255)))
        => holds(raster.i32_den(As, Ab) == Ok(ras.den(As, Ab))
                 and raster.i32_numer(Cmix, Cb, As, Ab) == Ok(ras.numer(Cmix, Cb, As, Ab))
                 and raster.i32_two_n_plus_d(Cmix, Cb, As, Ab) == Ok(2 * ras.numer(Cmix, Cb, As, Ab) + ras.den(As, Ab))
                 and ras.den(As, Ab) =< 65025
                 and ras.numer(Cmix, Cb, As, Ab) =< 16581375)
           & (holds(As == 255 or Ab == 255) => holds(ras.den(As, Ab) == 65025))
           & (holds((As == 255 and Cmix == 255 and Cb == 255) or (As == 0 and Ab == 255 and Cb == 255))
              => holds(ras.numer(Cmix, Cb, As, Ab) == 16581375)))))).
evidence := exhaustive.
```

### REQ-RAS-032 — Flatten pipeline and Indexed rule

- **Statement:** A flatten composites visible non-empty layers bottom to top with their parameters. An Indexed flatten returns the exact topmost opaque Normal index when one exists, and otherwise uses colour arithmetic and nearest-colour mapping.
- **Priority:** must

#### AC-RAS-032.1 — Hidden and empty layers are skipped

- **Criterion:** For 1 000 random layer stacks, flatten with a layer hidden or empty returns the same buffer `==` as flatten of the stack without that layer.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ras.layer_stack,
        all(I, int,
            holds(0 =< I and I < array.len(layers(S))
                  and ((\+ visible(array.at(layers(S), I))) or ras.layer_buffer_empty(array.at(layers(S), I))))
            => holds(raster.flatten(stack_mode(S), layers(S), stack_rect(S), stack_palette(S))
                     == raster.flatten(stack_mode(S), ras.layers_without(layers(S), I), stack_rect(S), stack_palette(S))))).
evidence := sampled(gen.LayerStack, 1000).
```

#### AC-RAS-032.2 — Indexed opaque stack shows the top index

- **Criterion:** For 1 000 random Indexed stacks of opaque Normal layers with full opacity, every pixel of the result equals the index of the topmost layer at that pixel, including when two palette entries have equal colours.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ras.indexed_opaque_stack,
        all(X, int, all(Y, int,
            holds(0 =< X and X < width(stack_rect(S)) and 0 =< Y and Y < height(stack_rect(S)))
            => holds(ras.pixel_at(raster.flatten(stack_mode(S), layers(S), stack_rect(S), Some(stack_palette(S))), X, Y)
                     == Indexed(ras.topmost_index_at(layers(S), X, Y)))))).
evidence := sampled(gen.IndexedOpaqueStack, 1000).
```

#### AC-RAS-032.3 — Zero-layer flatten

- **Criterion:** `flatten(mode, [], rect, palette)` returns a buffer with every pixel equal to `mode.empty_value()` for each of `Rgba`, `Grayscale` and `Indexed { transparent: 0 }` with `palette` `Some` of 1 entry, and returns `raster.palette_required` for `Indexed` with `palette == None`.
- **Verification:** unit
- **Class:** exact

```formal
statement := (all(Rc, raster_rect,
            holds(is_valid_rect(Rc))
            => all(X, int, all(Y, int,
                holds(0 =< X and X < width(Rc) and 0 =< Y and Y < height(Rc))
                => holds(ras.pixel_at(raster.flatten(Rgba(), [], Rc, None()), X, Y) == color_mode.empty_value(Rgba()))))))
    & (all(Rc, raster_rect,
            holds(is_valid_rect(Rc))
            => all(X, int, all(Y, int,
                holds(0 =< X and X < width(Rc) and 0 =< Y and Y < height(Rc))
                => holds(ras.pixel_at(raster.flatten(Grayscale(), [], Rc, None()), X, Y) == color_mode.empty_value(Grayscale()))))))
    & (all(Rc, raster_rect, all(Pal, palette,
            holds(is_valid_rect(Rc) and array.len(entries(Pal)) == 1)
            => all(X, int, all(Y, int,
                holds(0 =< X and X < width(Rc) and 0 =< Y and Y < height(Rc))
                => holds(ras.pixel_at(raster.flatten(Indexed(PaletteIndex(0)), [], Rc, Some(Pal)), X, Y)
                         == color_mode.empty_value(Indexed(PaletteIndex(0)))))))))
    & (all(Rc, raster_rect,
            holds(is_valid_rect(Rc))
            => holds(raster.flatten(Indexed(PaletteIndex(0)), [], Rc, None()) == Err("raster.palette_required")))).
evidence := [universal, universal, universal, universal].
```

#### AC-RAS-032.4 — Indexed rule 1 versus rule 2

- **Criterion:** For the palette `0: (0, 0, 0)`, `1: (255, 255, 255)`, `2: (255, 0, 0)` with transparent index `3`, and the bottom-to-top stack `[ {index: Some(1), params: OPAQUE_NORMAL}, {index: Some(2), params: { cel_opacity: 128, layer_opacity: 255, Normal }} ]`, `composite_indexed_pixel` returns `nearest_index(lut(P), Rgba8 { r: 255, g: 127, b: 127, a: 255 }, 3)`, because the top layer is not opaque (rule 2 applies; the straight colour is `(255, 127, 127)` with `A = 255`). With the top layer at cel opacity 255 the same call returns `2` (rule 1). Both results are checked against the value computed by the reference of §8.6 in exact integer arithmetic.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(raster.composite_indexed_pixel(
                  [IndexedContribution(Some(PaletteIndex(1)), CompositeParams(255, 255, Normal())),
                   IndexedContribution(Some(PaletteIndex(2)), CompositeParams(128, 255, Normal()))],
                  palette.of_rgba([Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255)]), PaletteIndex(3))
              == colour.nearest_index(palette.lut(palette.of_rgba([Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255)])),
                                      Rgba8(255, 127, 127, 255), PaletteIndex(3)))
    & holds(raster.composite_indexed_pixel(
                  [IndexedContribution(Some(PaletteIndex(1)), CompositeParams(255, 255, Normal())),
                   IndexedContribution(Some(PaletteIndex(2)), CompositeParams(255, 255, Normal()))],
                  palette.of_rgba([Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255)]), PaletteIndex(3))
              == Ok(PaletteIndex(2))).
evidence := [concrete, concrete].
```

#### AC-RAS-032.5 — Invalid index under an opaque top layer

- **Criterion:** With the palette of AC-RAS-032.4 (length 3), `composite_indexed_pixel` returns `palette.index_out_of_range` for the bottom-to-top stack `[ {index: Some(7), params: OPAQUE_NORMAL}, {index: Some(1), params: OPAQUE_NORMAL} ]`, and returns the same error for the stack whose top entry is `{index: Some(1), params: { cel_opacity: 128, layer_opacity: 255, Normal }}`. Both are checked against step 0 of §8.6.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(raster.composite_indexed_pixel(
                  [IndexedContribution(Some(PaletteIndex(7)), CompositeParams(255, 255, Normal())),
                   IndexedContribution(Some(PaletteIndex(1)), CompositeParams(255, 255, Normal()))],
                  palette.of_rgba([Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255)]), PaletteIndex(3))
              == Err("palette.index_out_of_range"))
    & holds(raster.composite_indexed_pixel(
                  [IndexedContribution(Some(PaletteIndex(7)), CompositeParams(255, 255, Normal())),
                   IndexedContribution(Some(PaletteIndex(1)), CompositeParams(128, 255, Normal()))],
                  palette.of_rgba([Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255)]), PaletteIndex(3))
              == Err("palette.index_out_of_range")).
evidence := [concrete, concrete].
```

## Provides / depends

See `_interfaces.md`. `CompositeLayer` and `IndexedContribution` are consumed by PXL and REN; the flatten of a frame
is REN's canonical render input.

## References

- W3C, Compositing and Blending Level 1, https://www.w3.org/TR/compositing-1/ (§9.1.4 source-over, §10 blend functions).
- pixel editor documentation, Layers page, https://www.pixel-editor.org/docs/layers/ (read 2026-12-07): layer and cel properties.
- ADR-0009, ADR-0353, ADR-0354, ADR-0356, ADR-0360 in `spec/decisions/`.

Note on §8.5 Rgba/Grayscale: `composite_buffer` dispatches on the buffer mode to `composite_pixel` (Rgba) or
`composite_gray` (Grayscale); the Indexed mode never reaches it.
