# Ink modes: how a painting tool writes a pixel

Owner: PXL (Part A). Ink is the rule that combines the stroke colour with the destination pixel.
pixel editor documents five inks (S3, S4): Simple, Alpha Compositing, Copy Alpha+Color, Lock Alpha and
Shading. Blur and Jumble are not inks in the documentation; they are stroke tools (ADR-0451). The
ink set below is the documented five, with the formulas Eidovra defines for them (ADR-0456).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-018 | Ink application for the four colour inks |
| Requirement | REQ-PXL-019 | Shading ink ramp steps |
| Requirement | REQ-PXL-1100 | The ink Opacity field (`ToolSettings.ink_opacity`, §2.6) |
| Invariant | INV-PXL-008 | Ink results keep the mode and canonical form |
| Types | type:InkMode, type:ShadeStep, type:InkParams | Defined in §1 and §2 |

Rounding helper used throughout (`rhe`, round half to even, contracts.md §10.7). For non-negative
integers `num` and `den > 0`: `q = num / den`, `r = num % den`; the result is `q + 1` when `2r > den`,
`q + (q mod 2)` when `2r = den`, and `q` otherwise. The helper is integer-only.

### type:InkMode

- **Owner:** PXL

```rust
pub enum InkMode {
    Simple,            // default (S3)
    AlphaCompositing,
    CopyAlphaColor,
    LockAlpha,
    Shading,           // §4; valid only for stroke tools and the paint bucket
}
```

Applicability: Pencil, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour,
Polygon, Spray and PaintBucket use the ink. Eraser ignores it (`pencil-eraser-spray.md` §3). Text always uses Simple (`text-tool.md` §4 step 7). Blur and
Jumble ignore it (`fill-gradient-effects.md` §4, §5). Gradient accepts the four colour inks; with
`Shading` it returns err:tool.invalid_combination (`fill-gradient-effects.md` §3). [checks: AC-PXL-018.4, AC-PXL-018.5, AC-PXL-018.6, AC-PXL-018.7, AC-PXL-1100.6, AC-PXL-1100.2]

### type:InkParams

- **Owner:** PXL

The inputs of one ink application. Internal to the pipeline; never serialized.

```rust
pub struct InkParams {
    pub ink: InkMode,
    pub src: PixelValue,   // the stroke colour, in the sprite's mode
    pub a8: u8,            // dynamics alpha scale, 0..=255 (symmetry-dynamics.md §3); 255 when no dynamics
    pub step: Option<ShadeStep>, // Shading only
    pub transparent: PaletteIndex, // the sprite's transparent index `t` (§2.3); read in Indexed mode only
}

```

### type:ShadeStep — Shading direction (§2 of this file)

- **Owner:** PXL

Set from the pointer button: `Primary` gives `TowardStart`, `Secondary` gives `TowardEnd` (`stroke-model.md` §2). [checks: AC-PXL-019.4]

```rust
pub enum ShadeStep { TowardStart, TowardEnd }
```

## 2. Application formulas

`ink_apply(params, dst) -> PixelValue` is a pure function. `dst` is the current value of the target
pixel. Canonical form (RAS, `raster/colour-modes.md`): a pixel with alpha 0 stores all colour channels
as 0. [checks: PC-C1-103]

### 2.1 RGBA mode

Let `sa = src.a`, `as = rhe(sa · a8, 255)` (effective source alpha, 0..=255), `da = dst.a`.

**Simple**

1. If `sa = 0` (mask colour): the ink acts as an eraser of strength `a8`. `da' = rhe(da · (255 − a8), 255)`;
   colour channels unchanged; canonicalise.
2. Else if `as = 255`: result is `(src.r, src.g, src.b, 255)`.
3. Else: the Alpha Compositing rule below.
[checks: AC-PXL-018.1]

**Alpha Compositing** (over operator with straight alpha, integer form)

```
out_a = as + rhe(da · (255 − as), 255)
if out_a = 0: result = (0, 0, 0, 0)
else for each colour channel c:
    out_c = rhe( src.c · as · 255 + dst.c · da · (255 − as), out_a · 255 )
result = (out_r, out_g, out_b, out_a)
```

Derivation: with `α = A/255` the premultiplied over operator gives `c_out = (c_s·α_s + c_d·α_d·(1 − α_s)) / α_out`;
multiplying numerator and denominator by `255²` gives the integer form above.

**Copy Alpha+Color** (replace, no compositing): if `a8 = 255`, result is `src` with alpha `sa`.
Otherwise every channel including alpha is `rhe(dst.k · (255 − a8) + src.k · a8, 255)`. [checks: AC-PXL-018.1]

**Lock Alpha**: if `da = 0` the result is `dst` unchanged. Otherwise the alpha stays `da` and each
colour channel is `rhe(dst.c · (255 − a8) + src.c · a8, 255)`. [checks: AC-PXL-018.1]

### 2.2 Grayscale mode

The same formulas with the single colour channel `v` in place of `(r, g, b)`, and `(v, a)` in place of
`(r, g, b, a)`.

### 2.3 Indexed mode

Indices cannot be blended. Let `t` be the sprite's transparent index. A palette index `i` has alpha 0 if
`i = t` and 255 otherwise, so `sa` and `da` come from the indices. The rules are: [checks: PC-C1-104, PC-C1-105, PC-C1-106]

| Ink | Result |
|---|---|
| Simple, Alpha Compositing | if `sa = 0`: alpha becomes `rhe(da · (255 − a8), 255)`; if that is `< 128` the index becomes `t`, else unchanged. Else if `as ≥ 128`: index becomes `src`'s index; else unchanged. |
| Copy Alpha+Color | if `a8 ≥ 128`: index becomes `src`'s index (including `t`); else unchanged. |
| Lock Alpha | if `da = 0`: unchanged. Else if `a8 ≥ 128` and `src` is not `t`: index becomes `src`'s index; else unchanged. |
[checks: AC-PXL-018.2]

Alpha-threshold rule: `128` is the boundary for every indexed decision, so that an indexed stroke with
`a8 = 127` never changes a pixel. [checks: AC-PXL-018.2]

### 2.4 Canonical outputs

Every result is canonicalised. The output's variant equals `dst`'s variant (INV-PXL-008). [checks: INV-PXL-008]

### 2.5 Formulas as blocks

The block below states `ink_apply` for the four colour inks in the three modes, from §2.1 to §2.4 (decision P1 of
ADR-1645). `rhe(N, D)` of this file is `math.round_half_even_div(N, D)` (`animation/clip-commands.md`), the only
round-half-even division in the spec (ledger WG-6781-C, row 24). Grayscale applies the RGBA formulas to `(v, v, v, a)` and
keeps `v` and `a` (§2.2: "the same formulas with the single colour channel `v`"); every formula is per channel, so this is
the same arithmetic. Indexed reads `sa` and `da` from the transparent index `transparent` (§2.3). Shading is §4 and is not
applied through this function, so its arm returns `dst`. A source and destination of different variants cannot occur
(INV-PXL-008: the stroke colour is in the sprite's mode); the function then returns `dst`. The draw pipeline still applies
only the inks and modes that `draw.ink_supported` of `stroke-model.md` §4.0 admits; for the others the commands that would apply them return `err:draw.not_supported` before any pixel is written (ledger WG-6781-C, "Remaining"; WG-6877). `a8 = 255` (no dynamics) makes `as = sa`.
[checks: PC-C1-107, PC-C1-108, PC-C1-109, AC-PXL-018.8]

```noema ink.apply
def ink.apply :: ink_params -> pixel_value -> pixel_value.
ink.apply(P, Dst) :=
    case(src(P),
         [ Rgba(S) => case(Dst, [ Rgba(D) => Rgba(ink.rgba(ink(P), S, a8(P), D)), _ => Dst ]),
           Gray(S) => case(Dst, [ Gray(D) => Gray(ink.gray(ink(P), S, a8(P), D)), _ => Dst ]),
           Indexed(S) => case(Dst, [ Indexed(D) => Indexed(ink.indexed(ink(P), S, a8(P), D, transparent(P))), _ => Dst ]) ]).

def ink.rgba :: ink_mode -> rgba8 -> int -> rgba8 -> rgba8.
ink.rgba(I, S, A8, D) :=
    case(I,
         [ Simple() => ink.simple_rgba(S, A8, D),
           AlphaCompositing() => ink.over(S, D, math.round_half_even_div(a(S) * A8, 255), a(D)),
           CopyAlphaColor() => ( A8 == 255 -> colour.canonicalise(S)
                               ; colour.canonicalise(Rgba8(ink.mix(r(D), r(S), A8), ink.mix(g(D), g(S), A8),
                                                           ink.mix(b(D), b(S), A8), ink.mix(a(D), a(S), A8))) ),
           LockAlpha() => ( a(D) == 0 -> D
                          ; colour.canonicalise(Rgba8(ink.mix(r(D), r(S), A8), ink.mix(g(D), g(S), A8),
                                                      ink.mix(b(D), b(S), A8), a(D))) ),
           Shading() => D ]).

def ink.mix :: int -> int -> int -> int.
ink.mix(Dk, Sk, A8) := math.round_half_even_div(Dk * (255 - A8) + Sk * A8, 255).

def ink.gray :: ink_mode -> gray8 -> int -> gray8 -> gray8.
ink.gray(I, S, A8, D) :=
    O is ink.rgba(I, Rgba8(v(S), v(S), v(S), a(S)), A8, Rgba8(v(D), v(D), v(D), a(D))),
    Gray8(r(O), a(O)).

def ink.index_alpha :: palette_index -> palette_index -> int.
ink.index_alpha(X, T) := ( X == T -> 0 ; 255 ).

def ink.indexed :: ink_mode -> palette_index -> int -> palette_index -> palette_index -> palette_index.
ink.indexed(I, S, A8, D, T) :=
    Sa is ink.index_alpha(S, T), Da is ink.index_alpha(D, T),
    case(I,
         [ Simple() => ink.indexed_over(S, A8, D, T, Sa, Da),
           AlphaCompositing() => ink.indexed_over(S, A8, D, T, Sa, Da),
           CopyAlphaColor() => ( A8 >= 128 -> S ; D ),
           LockAlpha() => ( Da == 0 -> D ; ( A8 >= 128 and S \== T -> S ; D ) ),
           Shading() => D ]).

def ink.indexed_over :: palette_index -> int -> palette_index -> palette_index -> int -> int -> palette_index.
ink.indexed_over(S, A8, D, T, Sa, Da) :=
    ( Sa == 0 -> ( math.round_half_even_div(Da * (255 - A8), 255) < 128 -> T ; D )
    ; ( math.round_half_even_div(Sa * A8, 255) >= 128 -> S ; D ) ).

def ink.simple_rgba :: rgba8 -> int -> rgba8 -> rgba8.
ink.simple_rgba(S, A8, D) :=
    Sa is a(S), Da is a(D),
    As is math.round_half_even_div(Sa * A8, 255),
    ( Sa == 0 -> colour.canonicalise(Rgba8(r(D), g(D), b(D), math.round_half_even_div(Da * (255 - A8), 255)))
    ; ( As == 255 -> Rgba8(r(S), g(S), b(S), 255)
      ; ink.over(S, D, As, Da) ) ).

def ink.over :: rgba8 -> rgba8 -> int -> int -> rgba8.
ink.over(S, D, As, Da) :=
    OutA is As + math.round_half_even_div(Da * (255 - As), 255),
    ( OutA == 0 -> Rgba8(0, 0, 0, 0)
    ; Rgba8(ink.over_c(r(S), r(D), As, Da, OutA), ink.over_c(g(S), g(D), As, Da, OutA),
            ink.over_c(b(S), b(D), As, Da, OutA), OutA) ).

def ink.over_c :: int -> int -> int -> int -> int -> int.
ink.over_c(Sc, Dc, As, Da, OutA) :=
    math.round_half_even_div(Sc * As * 255 + Dc * Da * (255 - As), OutA * 255).
```

### 2.6 Ink opacity (REQ-PXL-1100)

The Opacity field of the pixel editor Context Bar (S1, the context bar page) is a percentage from 0 to 100 percent that makes the paint of
a tool more or less transparent. The page says it is shown for most painting tools and only with some inks, and does not
list them; the table below is the Eidovra rule, recorded here and in `colour.md` §3.

**Setting.** `ToolSettings.ink_opacity` (`colour.md` §3), a `u8` in `0..=255`, default 255, one value per tool (every `ToolId` has its own). The control
shows percent: the shown value of `v` is `rhe(v · 100, 255)` and a value `p` typed or dragged (an integer in `0..=100`) stores `rhe(p · 255, 100)`, so that
0 percent is 0, 100 percent is 255 and a shown value converts back to the same percent. The setting changes only through `cmd:tool.set_settings` (the whole entry
is replaced, as for every setting); it is session state and is not undoable. While the flag `tools.share_ink` is on the value is shared by every tool
(`classic-gaps/editor-options-gaps.md` §1). [checks: PC-C1-110, AC-PXL-1100.4, AC-PXL-1100.5]

**Which tools and inks.**

| Tool | Opacity applies | Notes |
|---|---|---|
| Pencil, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon, Spray | with Simple, Alpha Compositing, Copy Alpha+Color and Lock Alpha | outline and fill alike |
| PaintBucket, Gradient | with the same four inks | Gradient never takes Shading (§1) |
| any of the above with Shading | no | Shading moves pixels along the ramp and has no alpha; the field is hidden and the stored value is kept |
| Eraser, Blur, Jumble, Text and every non-painting tool | no | they have no ink (`type:InkMode` applicability); the field is hidden |

**Effect.** The `a8` of `ink_apply` is `ink.effective_a8(a8_dyn, ink_opacity) = rhe(a8_dyn · ink_opacity, 255)`, where `a8_dyn` is the dynamics alpha of
the sample (`symmetry-dynamics.md` §3.2; 255 without dynamics) and, for the cells of a fill, a filled shape interior, the paint bucket and the gradient, 255
(so `a8 = ink_opacity`). The four formulas of §2.1 to §2.3 then apply unchanged: Simple and Alpha Compositing composite the source at alpha
`rhe(sa · a8, 255)` (an opaque stroke at 50 percent covers a pixel with half of its colour), the mask colour erases with strength `a8` (§2.1 Simple step 1), Copy
Alpha+Color moves every channel toward the source by `a8 / 255`, and Lock Alpha moves the colour channels and keeps the alpha. At 255 every result equals
the result without the setting. At 0 Simple, Alpha Compositing and Lock Alpha change nothing, and Copy Alpha+Color changes nothing. In Indexed mode the
threshold of §2.3 decides: an effective `a8` under 128 changes no pixel, so 0 to 49 percent (`ink_opacity` 0 to 127) changes nothing and 50 to 100 percent writes
whole indices. [checks: PC-C1-111, PC-C1-112, AC-PXL-1100.1]

**Where it is applied.** In the core, where the pipeline builds the `InkParams` of a visit (`stroke-model.md` §4 steps 4 and 6, the fills of `fill-gradient-effects.md`
and `shapes.md`). The payload carries `settings.ink_opacity` because `StrokeInput.settings` is the whole `ToolSettings` snapshot of the tool, so the boundary
adds nothing and a replayed payload gives the same pixels (INV-PXL-002). The first slice of the draw pipeline (§2.5) runs only at `ink_opacity = 255`; any other value
reaches an `unreachable("draw.slice.ink-opacity")` arm until the full pipeline. [checks: PC-C1-113, AC-PXL-1100.7]

```noema ink.effective_a8
def ink.effective_a8 :: int -> int -> int.
ink.effective_a8(A8Dyn, Opacity) := math.round_half_even_div(A8Dyn * Opacity, 255).
```

## 3. Summary table

| Ink | RGBA | Grayscale | Indexed |
|---|---|---|---|
| Simple | §2.1 Simple | §2.2 | §2.3 |
| Alpha Compositing | §2.1 | §2.2 | §2.3 (threshold) |
| Copy Alpha+Color | §2.1 | §2.2 | §2.3 |
| Lock Alpha | §2.1 | §2.2 | §2.3 |
| Shading | §4 | §4 | §4 |

## 4. Shading ink

Documentation (S4): Shading moves existing pixels along a gradient built from colours selected in the colour
bar; a left click moves pixels toward the left end, a right click toward the right end.

- **Ramp.** `ToolSettings.shade_ramp` is an ordered list of 2 to 256 `PixelValue`s of one variant, no
  duplicates (colour.md §3, rule 3). Index 0 is the left end.
- **Membership.** A destination value `v` is on the ramp when it equals an entry exactly (all channels in
  RGBA and Grayscale; index in Indexed). A value not on the ramp is unchanged.
- **Step.** Let `k` be the entry index of `v`. `TowardStart`: `k' = max(k − 1, 0)`. `TowardEnd`:
  `k' = min(k + 1, n − 1)`. The result is `ramp[k']`.
- **Strength.** A visit with `a8 < 128` changes nothing and does not enter the pixel into `shaded`
  (Eidovra decision, recorded in ADR-0456).
- **Once per stroke.** Each pixel moves at most one step per stroke, however many stamps cover it. The
  pipeline keeps a set `shaded` of pixel positions for the stroke. A pixel enters `shaded` only when a visit
  applies its ramp step; a visit to a pixel already in `shaded` changes nothing. A visit with `a8 < 128`, or a
  visit to a pixel that is off the ramp, changes nothing and leaves `shaded` unchanged. So a weak visit followed by
  a strong one moves the pixel one step, and a strong visit followed by any number of visits moves it one step in
  total.
- **Paint bucket.** The bucket applies Shading to each matched pixel once (`fill-gradient-effects.md` §1).
- **Colour unused.** `colour` is not read. A stroke with Shading and `colour` set still moves along the ramp.
- **Ramp of one entry** is invalid (colour.md §3 rule 3). Shading with a missing or invalid ramp returns
  err:tool.setting_out_of_range.
[checks: PC-C1-114, PC-C1-115, PC-C1-116, PC-C1-117, AC-PXL-019.5, AC-PXL-019.6, AC-PXL-019.7]

The **Step** and **Membership** rules above as functions of the ramp (`n` is the number of entries): `shade.step_index` is the new index `k'`; the function that applies a step to a pixel value in the pipeline (`shade.step_value`) is production behaviour and is not defined here, so that the criteria of §6 compare it with these formulas.

```noema shade.step
def shade.step_index :: shade_step -> int -> int -> int.
shade.step_index(Step, K, N) :=
    ( Step == TowardStart()
      -> ( K - 1 > 0 -> K - 1 ; 0 )
      ; ( K + 1 < N - 1 -> K + 1 ; N - 1 )).
```

Requirement REQ-PXL-019 and its acceptance criteria are in §6.

## 5. Invariant

#### INV-PXL-008 — Ink results keep the mode and canonical form

- **Statement:** `ink_apply` returns a value of the same variant as `dst`, every colour channel is in its range, and every fully transparent result stores zero colour channels.
- **Verification:** property

```formal
statement := all(T, (ink_params, pixel_value),
        holds(pixel_value.in_mode(pixel_value.mode_of(snd(T)), ink.apply(fst(T), snd(T)))
              and pixel_value.channels_in_range(ink.apply(fst(T), snd(T)))
              and (pixel_value.alpha_of(ink.apply(fst(T), snd(T))) == 0 -> pixel_value.colour_channels_zero(ink.apply(fst(T), snd(T))) ; true))).
evidence := universal.
```

## 6. Acceptance criteria

### REQ-PXL-018 — Ink application for the four colour inks

- **Statement:** Simple, Alpha Compositing, Copy Alpha+Color and Lock Alpha produce exactly the results of §2 for every colour mode.
- **Priority:** must

#### AC-PXL-018.1 — Formula equality

- **Criterion:** For 1,000,000 random `(src, dst, a8)` triples in RGBA mode, `ink_apply` equals an independent reference evaluation of §2.1 (exact integer arithmetic) for all four inks. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (rgba8, rgba8),
        all(A, range(int, 0, 255), all(I, one_of(ink_mode, [Simple(), AlphaCompositing(), CopyAlphaColor(), LockAlpha()]),
        holds(ink.apply(InkParams(I, Rgba(fst(P)), A, None(), PaletteIndex(0)), Rgba(snd(P))) == Rgba(ink.rgba_reference(I, fst(P), snd(P), A)))))).
evidence := sampled(1000).
```

#### AC-PXL-018.2 — Indexed threshold

- **Criterion:** For every pair of palette indices and every `a8` in `0..=255`, the production result equals the result of an independent implementation of the §2.3 table, written as a separate truth-table function that shares no code with the production path; for Copy Alpha+Color the result index is `src`'s index (the transparent index included) when `a8 ≥ 128` and `dst`'s index otherwise. Zero differences over the 256 × 256 × 256 cases with a 256-entry palette and transparent index 0.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, one_of(ink_mode, [Simple(), AlphaCompositing(), CopyAlphaColor(), LockAlpha()]), all(S, palette_index, all(D, palette_index, all(A, u8,
        holds(ink.apply(InkParams(K, Indexed(S), A, None(), PaletteIndex(0)), Indexed(D)) == Indexed(ink.indexed_truth_table(K, S, D, A, 0)))))))
    & all(S, palette_index, all(D, palette_index, all(A, u8,
        holds(ink.apply(InkParams(CopyAlphaColor(), Indexed(S), A, None(), PaletteIndex(0)), Indexed(D)) == Indexed(( A >= 128 -> S ; D )))))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-018.3 — Mask colour erases

- **Criterion:** With Simple ink and `src.a = 0`, 10,000 random destinations at `a8 = 255` become fully transparent (`a = 0`, colour 0), and at `a8 = 0` are unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, (range(int, 0, 16777215), rgba8),
        holds(ink.apply(InkParams(Simple(), Rgba(Rgba8(fst(T) rem 256, (fst(T) / 256) rem 256, fst(T) / 65536, 0)), 255, None(), PaletteIndex(0)), Rgba(snd(T)))
              == Rgba(Rgba8(0, 0, 0, 0))
              and ink.apply(InkParams(Simple(), Rgba(Rgba8(fst(T) rem 256, (fst(T) / 256) rem 256, fst(T) / 65536, 0)), 0, None(), PaletteIndex(0)), Rgba(snd(T)))
              == Rgba(snd(T)))).
evidence := sampled(10000).
```

#### AC-PXL-018.4 — Polygon, Spray and PaintBucket apply the ink

- **Criterion:** Polygon, Spray and PaintBucket are tools that use the ink (§1, applicability). Fails when the applicability of any one of them is "no ink".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(tool.uses_ink(Polygon()) and tool.uses_ink(Spray()) and tool.uses_ink(PaintBucket())).
evidence := concrete.
```

#### AC-PXL-018.5 — A text edit uses the Simple ink

- **Criterion:** For every settings value of the Text tool, whatever `ink` it stores, the text edit uses the Simple ink (`text-tool.md` §4 step 7). Fails when a text edit with any stored `ink` uses another ink.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, tool_settings,
        holds(tool(S) == Text()) => holds(text.ink_used(S) == Simple())).
evidence := universal.
```

#### AC-PXL-018.6 — Blur and Jumble ignore the ink

- **Criterion:** For every Blur and every Jumble stroke, the ink of its settings is not applied to any pixel. Fails when a Blur or Jumble stroke applies its ink to a pixel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, tool_settings,
        holds((tool(S) == Blur() or tool(S) == Jumble())) => holds(draw.ink_applied(S) == false)).
evidence := universal.
```

#### AC-PXL-018.7 — Gradient accepts the four colour inks

- **Criterion:** `cmd:draw.gradient` accepts each of the four colour inks, Simple, Alpha Compositing, Copy Alpha+Color and Lock Alpha. Fails when a gradient with one of these four inks is refused.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, one_of(ink_mode, [Simple(), AlphaCompositing(), CopyAlphaColor(), LockAlpha()]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               fx.refused(cmd:draw.gradient(fx.gradient_input(F, I), state(F))) == ""))).
evidence := exhaustive.
```

#### AC-PXL-018.8 — An unsupported ink or mode is refused before any pixel is written

- **Criterion:** A draw command with an ink other than the four colour inks, or on a Grayscale or Indexed sprite, in the first slice of the draw pipeline returns `err:draw.not_supported` and writes no pixel. Fails when such a command returns another result, or writes any pixel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Grayscale()),
               P is fx.stroke_input(F, Pencil(), Gray(Gray8(0, 255)), Cells),
               fx.refused(fx.stroke(F, P)) == "draw.not_supported"
               and obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                   == obs.layer_image(state(F), F, layer(F), 32, 32))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               P is fx.with_ink(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), Shading()),
               fx.refused(fx.stroke(F, P)) == "draw.not_supported"))).
evidence := [sampled(1000), sampled(1000)].
```

### REQ-PXL-019 — Shading ink ramp steps

- **Statement:** Shading moves each pixel on the ramp at most one step per stroke, in the direction given by the pointer button, and leaves off-ramp pixels unchanged.
- **Priority:** must

The ramp of length `N` used by AC-PXL-019.1 has the distinct entries `Indexed(0)` .. `Indexed(N - 1)`; any ramp of distinct
values serves, because the step rule depends only on the position of the matching entry.

```noema fixture.ramp
def fixture.ramp :: int -> array(pixel_value).
fixture.ramp(N) := array.tabulate(N, fixture.ramp_entry).

def fixture.ramp_entry :: int -> pixel_value.
fixture.ramp_entry(I) := Indexed(PaletteIndex(I)).
```

#### AC-PXL-019.1 — Step rules

- **Criterion:** For every ramp length `n` in `2..=256` and every entry `k`, `TowardStart` gives `max(k−1, 0)` and `TowardEnd` gives `min(k+1, n−1)`. Off-ramp values are unchanged: a value is off the ramp when it equals no entry exactly (all channels in RGBA and Grayscale, the index in Indexed). Zero differences over all `(n, k)` pairs and the off-ramp cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, range(int, 2, 256), all(K, range(int, 0, 255),
        holds(K < N)
        => holds((R is fixture.ramp(N),
                  shade.step_value(R, TowardStart(), array.at(R, K)) == array.at(R, ( K > 0 -> K - 1 ; 0 ))
                  and shade.step_value(R, TowardEnd(), array.at(R, K)) == array.at(R, ( K + 1 =< N - 1 -> K + 1 ; N - 1 ))))))
    & all(R, array(pixel_value, 2, 256), all(V, pixel_value, holds((\+ array.contains(R, V)))
        => all(S, shade_step,
        holds(shade.step_value(R, S, V) == V)))).
evidence := [exhaustive, sampled(1000)].
```

#### AC-PXL-019.2 — One step per stroke

- **Criterion:** For 1,000 random strokes whose stamps overlap heavily (diameter 1 to 32), no pixel of the output differs from its input by more than one ramp step. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               P is fx.with_shade_ramp(fx.stroke_input(F, Shading(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
                                       [Rgba(Rgba8(0, 0, 0, 255)), Rgba(Rgba8(128, 128, 128, 255)), Rgba(Rgba8(255, 255, 255, 255))]),
               shade.max_ramp_distance(shade_ramp(settings(P)), obs.layer_image(state(F), F, layer(F), 32, 32),
                                       obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)) =< 1))).
evidence := sampled(1000).
```

#### AC-PXL-019.3 — Weak visit does not enter the stroke set

- **Criterion:** For 10,000 random `(pixel, ramp index)` pairs with a ramp of 2 to 256 entries, a visit with `a8` in `0..=127` followed by a visit with `a8` in `128..=255` on the same pixel moves the pixel exactly one step, and two visits with `a8 ≥ 128` move it exactly one step; a weak visit alone changes nothing. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (range(int, 2, 256), range(int, 0, 255)),
        all(W, one_of(int, [0, 127]), all(S1, one_of(int, [128, 255]), all(S2, one_of(int, [128, 255]),
        holds(snd(T) < fst(T))
        => (holds(shade.after_visits(shade.ramp_of_length(fst(T)), TowardStart(), array.get(shade.ramp_of_length(fst(T)), snd(T)), [W, S1]) == array.get(shade.ramp_of_length(fst(T)), shade.step_index(TowardStart(), snd(T), fst(T))))
            & holds(shade.after_visits(shade.ramp_of_length(fst(T)), TowardStart(), array.get(shade.ramp_of_length(fst(T)), snd(T)), [S1, S2]) == array.get(shade.ramp_of_length(fst(T)), shade.step_index(TowardStart(), snd(T), fst(T))))
            & holds(shade.after_visits(shade.ramp_of_length(fst(T)), TowardStart(), array.get(shade.ramp_of_length(fst(T)), snd(T)), [W]) == array.get(shade.ramp_of_length(fst(T)), snd(T)))))))).
evidence := sampled(10000).
```

#### AC-PXL-019.4 — The pointer button sets the shading direction

- **Criterion:** A `Primary` pointer button gives the shading direction `TowardStart` and a `Secondary` pointer button gives `TowardEnd`, for both values of the button. Fails when `Primary` gives `TowardEnd`, or `Secondary` gives `TowardStart`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, pointer_button,
        holds(shade.step_of_button(B) == case(B, [ Primary() => TowardStart(), Secondary() => TowardEnd() ]))).
evidence := exhaustive.
```

#### AC-PXL-019.5 — A shade ramp outside its validity is refused

- **Criterion:** `cmd:tool.set_settings` refuses every non-empty `shade_ramp` that has fewer than `limit.shade_ramp_min` (2) or more than `limit.shade_ramp_max` (256) entries, entries of two `PixelValue` variants, or a duplicate entry, with `err:tool.setting_out_of_range`. Fails when such a ramp is accepted, or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.shade_ramp_min == 2 and limit.shade_ramp_max == 256)
    & all(S, tool_settings,
        holds(array.len(shade_ramp(S)) > 0
              and (array.len(shade_ramp(S)) < limit.shade_ramp_min
                   or array.len(shade_ramp(S)) > limit.shade_ramp_max
                   or (\+ pixel_values_one_variant(shade_ramp(S)))
                   or pixel_values_repeat(shade_ramp(S))))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_settings(fx.project(F), S, state(F))) == "tool.setting_out_of_range"))).
evidence := [concrete, universal].
```

#### AC-PXL-019.6 — The paint bucket shades each matched pixel once

- **Criterion:** A paint bucket fill with Shading moves each matched pixel of a region on the ramp exactly one step, once. Fails when a matched pixel moves zero steps, or more than one step, or a pixel is moved twice.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ramp", shade_ramp(4)), fixture("bucket-region", pixels_at_index(1, 5))].
do := [cmd:draw.fill(seed("bucket-region"), ink(Shading()), shade_ramp_of("ramp"))].
expect := [pixels_moved_one_step == 5, pixels_moved_more_than_once == 0].
```

#### AC-PXL-019.7 — A Shading stroke with a colour still moves along the ramp

- **Criterion:** A `cmd:draw.stroke` with the Shading ink and `colour` set moves each pixel on the path one step along the ramp, as the same stroke without `colour` does. Fails when a pixel on the path does not move one step, or the `colour` value is written to any pixel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ramp", shade_ramp(4)), fixture("path-over-index-1", pixels_at_index(1, 3)), colour(Rgba(255, 0, 0, 255))].
do := [cmd:draw.stroke(ink(Shading()), colour(Rgba(255, 0, 0, 255)), path("row"))].
expect := [pixels_on_path_moved_one_step == 3, pixels_with_colour_written == 0].
```

### REQ-PXL-1100 — Ink opacity

- **Statement:** The ink Opacity field is `ToolSettings.ink_opacity`; for the tools and inks of §2.6 the `a8` of every ink application is `rhe(a8_dyn · ink_opacity, 255)`, the control converts percent and the stored value by the rule of §2.6, and Shading, Eraser, Blur, Jumble and Text ignore the value.
- **Priority:** must

#### AC-PXL-1100.1 — Effective alpha and default

- **Criterion:** For 100,000 random `(a8_dyn, ink_opacity)` pairs `ink.effective_a8` equals the independent integer reference of §2.6 (the quotient of `a8_dyn · ink_opacity` by 255, plus 1 when twice the remainder exceeds 255), `ink.effective_a8(a8, 255) == a8` for every `a8`, and `ink.effective_a8(a8, 0) == 0`. A stroke built with `ink_opacity = 255` produces the same pixels as a stroke whose payload lacks the field's effect (the settings of before). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (range(int, 0, 255), range(int, 0, 255)),
        holds(ink.effective_a8(fst(T), snd(T)) == (fst(T) * snd(T)) / 255 + ( 2 * ((fst(T) * snd(T)) rem 255) > 255 -> 1 ; 0 ))
        & holds(ink.effective_a8(fst(T), 255) == fst(T))
        & holds(ink.effective_a8(fst(T), 0) == 0)).
evidence := sampled(100000).
```

#### AC-PXL-1100.2 — Effect on each tool and ink

- **Criterion:** For 5,000 generated strokes and fills (every tool of the first row of §2.6 and PaintBucket and Gradient, each of the four inks, each colour mode, random `ink_opacity`, random dynamics), the written pixels equal a reference that applies the formulas of §2.1 to §2.3 with `a8 = rhe(a8_dyn · ink_opacity, 255)` to every visited cell; Shading, Eraser, Blur, Jumble and Text strokes with random `ink_opacity` write the same pixels as with 255. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(draw.applied_pixels(P) == draw.reference_with_opacity(P))).
evidence := sampled(5000).
```

#### AC-PXL-1100.3 — Control and command

- **Criterion:** In 1,000 generated edits of the Opacity control the stored value equals `rhe(p · 255, 100)` for the integer percent `p` in `0..=100`, the shown percent of every stored value `0..=255` equals `rhe(v · 100, 255)`, converting a shown percent to the stored value and back returns the same percent for all 101 percents, the control issues exactly one `cmd:tool.set_settings` per edit and no other command, and the control is hidden exactly for the tools and inks the last two rows of the table in §2.6 name, and selecting such a tool or ink keeps the stored value. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, "edits of the Opacity control over every tool and ink"), "panel ui:panel.tool_options", "workspace pixel-edit tool-options bar"].
do := [drag("Opacity control of the tool options"), type("Opacity field of the tool options"), select_tool_or_ink_with_hidden_control()].
expect := [stored_value_after_hidden_selection == stored_value_before_hidden_selection, commands_per_edit == 1, command_of_each_edit == "cmd:tool.set_settings", stored_value == rhe(percent * 255, 100), shown_percent == rhe(stored * 100, 255), round_trip_percents_changed == 0, control_hidden_for(Shading, Eraser, Blur, Jumble, Text) == true].
```

#### AC-PXL-1100.4 — Opacity defaults to 255 for every tool

- **Criterion:** In a new session every tool's `ink_opacity` is 255, for every `ToolId` and in each session start. Fails when the `ink_opacity` of any tool in a new session is not 255.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, tool_id,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               ink_opacity(fx.settings(state(F), T)) == 255))).
evidence := exhaustive.
```

#### AC-PXL-1100.5 — A shared opacity is shown by every tool

- **Criterion:** While the flag `tools.share_ink` is on, setting the Opacity of one tool gives every tool the same `ink_opacity`. Fails when, with the flag on, a tool keeps an `ink_opacity` that differs from the value that was set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("session", "tools.share_ink is on"), panel("ui:panel.tool_options")].
do := [cmd:tool.set_settings(project("P"), tool_settings("Pencil", ink_opacity(128)))].
expect := [ink_opacity_of_every_tool == 128].
```

#### AC-PXL-1100.6 — A non-painting tool hides the opacity and has no effect

- **Criterion:** For every tool that uses no ink, the Opacity field is hidden and the stored `ink_opacity` has no effect on its pixels. Fails when such a tool shows the field, or its pixels depend on `ink_opacity`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, tool_id,
        holds(tool.uses_ink(T) == false) => holds(ui.opacity_field_hidden(T) == true and ink.opacity_effect(T) == false)).
evidence := exhaustive.
```

#### AC-PXL-1100.7 — A stroke at an opacity other than 255 reaches the unreachable arm

- **Criterion:** In the first slice of the draw pipeline, a stroke whose `ink_opacity` is other than 255 reaches `unreachable("draw.slice.ink-opacity")`. Fails when such a stroke does not reach that arm.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, stroke_input,
        holds(draw.first_slice(I) == true and ink_opacity(settings(I)) \== 255)
        => holds(draw.reaches_unreachable(I, "draw.slice.ink-opacity") == true)).
evidence := universal.
```

## 7. Testing requirements

### TEST-PXL-023 — Verification of AC-PXL-018.1, INV-PXL-008

- **Verifies:** AC-PXL-018.1, INV-PXL-008
- **Method:** exhaustive reference comparison.

### TEST-PXL-024 — Verification of AC-PXL-018.2

- **Verifies:** AC-PXL-018.2
- **Method:** exhaustive table test.

### TEST-PXL-025 — Verification of AC-PXL-018.3

- **Verifies:** AC-PXL-018.3
- **Method:** unit test.

### TEST-PXL-026 — Verification of AC-PXL-019.1

- **Verifies:** AC-PXL-019.1
- **Method:** exhaustive table test.

### TEST-PXL-027 — Verification of AC-PXL-019.2, AC-PXL-019.3

- **Verifies:** AC-PXL-019.2, AC-PXL-019.3
- **Method:** property test with fixed seeds.

### TEST-PXL-1100 — Verification of the ink opacity

- **Verifies:** AC-PXL-1100.1, AC-PXL-1100.2, AC-PXL-1100.3
- **Method:** property tests of the effective alpha and of the written pixels over every tool, ink and colour mode, and a UI interaction test of the Opacity control checking the stored value, the shown percent and the commands issued.


### TEST-PXL-1429 — Verification of AC-PXL-018.4 to AC-PXL-018.8

- **Verifies:** AC-PXL-018.4, AC-PXL-018.5, AC-PXL-018.6, AC-PXL-018.7, AC-PXL-018.8
- **Method:** unit and exhaustive tests of the applicability table and of the four colour inks; property test of the first-slice refusals before any write.

### TEST-PXL-1430 — Verification of AC-PXL-019.4 to AC-PXL-019.7

- **Verifies:** AC-PXL-019.4, AC-PXL-019.5, AC-PXL-019.6, AC-PXL-019.7
- **Method:** exhaustive test of the two pointer buttons; unit test of ramp validity; integration tests of a paint bucket and of a stroke with a colour set.

### TEST-PXL-1431 — Verification of AC-PXL-1100.4 to AC-PXL-1100.7

- **Verifies:** AC-PXL-1100.4, AC-PXL-1100.5, AC-PXL-1100.6, AC-PXL-1100.7
- **Method:** unit test of the defaults; integration test of the shared opacity flag; exhaustive test over the tool identities; property test of the first-slice unreachable arm.

## 8. References

- S3 (Ink), S4 (Shading) in `../baseline.md`.
- contracts.md §10.7 (rounding), §11 (colour).
- RAS `raster/colour-modes.md` (canonical form, `PixelValue`).

## 9. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlInkOpacityCase

- **Owner:** PXL

```rust
/// A dynamics alpha and an ink opacity (AC-PXL-1100.1).
pub struct PxlInkOpacityCase {
    pub a8_dyn: u8,
    pub ink_opacity: u8,
}
```

### type:PxlInkOpacityStrokeCase

- **Owner:** PXL

```rust
/// A stroke or fill with an ink opacity (AC-PXL-1100.2).
pub struct PxlInkOpacityStrokeCase {
    pub project: Id<Project>,
    pub target: DrawTarget,
    pub payload: StrokeInput,
}
```

### type:PxlInkApplyCase

- **Owner:** PXL

```rust
/// An ink applied to a destination pixel (INV-PXL-008).
pub struct PxlInkApplyCase {
    pub dst: PixelValue,
    pub params: InkParams,
    pub palette: Palette,
}
```

### type:PxlRgbaInkTripleCase

- **Owner:** PXL

```rust
/// A colour ink, a source, a destination and a dynamics alpha in RGBA mode (AC-PXL-018.1).
pub struct PxlRgbaInkTripleCase {
    pub ink: InkMode,
    pub src: Rgba8,
    pub a8: u8,
    pub dst: Rgba8,
}
```

### type:PxlMaskColourDestinationCase

- **Owner:** PXL

```rust
/// A source and a destination in RGBA mode, for the mask colour (AC-PXL-018.3).
pub struct PxlMaskColourDestinationCase {
    pub src: Rgba8,
    pub dst: Rgba8,
}
```

### type:PxlOffRampCase

- **Owner:** PXL

```rust
/// A ramp and a value that is not on it (AC-PXL-019.1).
pub struct PxlOffRampCase {
    pub ramp: Vec<PixelValue>,
    pub value: PixelValue,
}
```

### type:PxlOverlappingStampStrokeCase

- **Owner:** PXL

```rust
/// A Shading stroke whose stamps overlap (AC-PXL-019.2).
pub struct PxlOverlappingStampStrokeCase {
    pub ramp: Vec<PixelValue>,
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub ink_params: InkParams,
    pub points: Vec<StrokeSample>,
}
```

### type:PxlPixelRampVisitCase

- **Owner:** PXL

```rust
/// A pixel on a ramp and the visits of one stroke to it (AC-PXL-019.3).
pub struct PxlPixelRampVisitCase {
    pub ramp: Vec<PixelValue>,
    pub step: ShadeStep,
    pub value: PixelValue,
    pub weak_a8: u8,
    pub strong_a8: u8,
    pub strong2_a8: u8,
    pub k: u32,
}
```
