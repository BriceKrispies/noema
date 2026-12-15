# Blend modes: exact integer formulas

Owner: RAS. The blend function `B(cb, cs)` of every `BlendMode` variant, written as exact integer
operations on 8-bit channels. The compositing that uses these functions is in `compositing.md`. The
rounding functions `div255`, `div255s`, `divr` are defined in `compositing.md` §6 (`type:DivisionRule`) and
are used unchanged here.

## 1. Scope and source of the definitions

- The 19 modes are the pixel editor's layer blend modes: Normal, Multiply, Screen, Overlay, Darken, Lighten,
  Color Dodge, Color Burn, Hard Light, Soft Light, Difference, Exclusion, Hue, Saturation, Color,
  Luminosity, Addition, Subtract, Divide. The brief lists the same set (source-brief §8).
- The real-valued definitions of the first sixteen modes are those of the W3C Compositing and Blending
  Level 1 specification (§10, read 2026-12-07 at https://www.w3.org/TR/compositing-1/). The non-separable
  helpers (`Lum`, `ClipColor`, `SetLum`, `Sat`, `SetSat`) are the W3C definitions with integer rounding.
- Addition, Subtract and Divide are named by pixel editor but their formulas are not in the surveyed official pages
  (the layers and colour-mode pages do not state them, and the blend-mode page was not retrievable in this pass,
  HTTP 404). Their formulas here are the plain arithmetic of their names with the rounding of §6, recorded as
  ADR-0354. They are verified against pixel editor 1.3.18 output by the fixture set named in `_interfaces.md`.
- No pixel editor source is consulted or copied; the formulas are written from the definitions above.
- Parity items recorded for the parity matrix, each with status `specified, unverified` until VER produces the
  fixtures (`_interfaces.md`, consumed from VER):
  1. Addition, Subtract, Divide formulas (ADR-0354; AC-RAS-035.2).
  2. Opacity order: cel opacity before layer opacity (§8.1 of `compositing.md`, ADR-0354). Because `mul255` is not
     associative, the other order changes some results by one unit. AC-RAS-035.3 fixes the order by fixture.
  3. Group compositing order (ADR-0356; `compositing.md` §8.7). Not a blend formula, but it is decided here by
     the same kind of fixture.
  4. The pixel editor blend-mode reference page was not retrievable in the research pass of this file (HTTP 404), so the
     non-separable helper rounding (§4.1) is the Eidovra definition and is fixture-checked by AC-RAS-034.3.

## 2. Notation

- `cb`, `cs`: backdrop and source colour channel, integers `0..=255`.
- `b`: blend result, integer `0..=255`. Every function returns a value in this range (clamped where the
  formula could leave it by rounding; the clamp is part of the definition).
- Triples `(r, g, b)` are written `C`.
- `min`, `max` are the integer minimum and maximum.

## 3. Separable modes

For each channel independently. `DIV255`, `DIV255s`, `DIVR` are the functions of `compositing.md` §6. `ras.blend_sep` of a non-separable mode returns the source channel `Cs`; the colour-mode checks of the commands exclude such a call (`err:draw.color_mode_mismatch`).

| Mode | `B(cb, cs)` | Notes |
|---|---|---|
| Normal | `cs` | |
| Multiply | `div255(cb * cs)` | |
| Screen | `cb + cs - div255(cb * cs)` | |
| Overlay | `HardLight(cs, cb)` | roles of `cb` and `cs` are swapped (§3.1) |
| Darken | `min(cb, cs)` | |
| Lighten | `max(cb, cs)` | |
| Color Dodge | §3.2 | |
| Color Burn | §3.3 | |
| Hard Light | §3.1 | |
| Soft Light | §3.4 | |
| Difference | `abs(cb - cs)` | |
| Exclusion | `clamp(cb + cs - 2 * div255(cb * cs), 0, 255)` | |
| Addition | `min(255, cb + cs)` | pixel editor name; §1 |
| Subtract | `max(0, cb - cs)` | pixel editor name; §1 |
| Divide | §3.5 | pixel editor name; §1 |

```noema ras.blend_sep
def ras.blend_sep :: blend_mode -> int -> int -> int.
ras.blend_sep(Mode, Cb, Cs) :=
    case(Mode,
         [ Normal() => Cs
         , Multiply() => ras.div255(Cb * Cs)
         , Screen() => Cb + Cs - ras.div255(Cb * Cs)
         , Overlay() => ras.hard_light(Cs, Cb)
         , Darken() => int.min(Cb, Cs)
         , Lighten() => int.max(Cb, Cs)
         , ColorDodge() => ras.dodge(Cb, Cs)
         , ColorBurn() => ras.burn(Cb, Cs)
         , HardLight() => ras.hard_light(Cb, Cs)
         , SoftLight() => ras.soft_light(Cb, Cs)
         , Difference() => int.max(Cb - Cs, Cs - Cb)
         , Exclusion() => ras.clamp255(Cb + Cs - 2 * ras.div255(Cb * Cs))
         , Addition() => int.min(255, Cb + Cs)
         , Subtract() => int.max(0, Cb - Cs)
         , Divide() => ras.divide(Cb, Cs)
         , _ => Cs ]).

def ras.clamp255 :: int -> int.
ras.clamp255(V) := int.min(255, int.max(0, V)).

def ras.in_byte_range :: int -> bool.
ras.in_byte_range(V) := 0 =< V and V =< 255.
```

### 3.1 Hard Light and Overlay

```
HardLight(cb, cs):
    if cs <= 127:  return div255(cb * (2 * cs))                     // 2*cs in 0..=254
    else:          s = 2 * cs - 255;  return cb + s - div255(cb * s) // s in 1..=255, Screen form
Overlay(cb, cs) = HardLight(cs, cb)
```

The threshold is `cs <= 127`, the integer form of `cs / 255 <= 0.5`. The value 127.5 is not an integer, so no
input sits on the threshold.

```noema ras.hard_light
def ras.hard_light :: int -> int -> int.
ras.hard_light(Cb, Cs) :=
    ( Cs =< 127 -> ras.div255(Cb * (2 * Cs)) ; Cb + (2 * Cs - 255) - ras.div255(Cb * (2 * Cs - 255)) ).
```

### 3.2 Color Dodge

```
if cb == 0:    return 0
if cs == 255:  return 255
return min(255, divr(cb * 255, 255 - cs))      // round(cb / (1 - cs)) on the 0..255 scale
```

```noema ras.dodge
def ras.dodge :: int -> int -> int.
ras.dodge(Cb, Cs) :=
    ( Cb == 0 -> 0 ; ( Cs == 255 -> 255 ; int.min(255, ras.divr(Cb * 255, 255 - Cs)) ) ).
```

### 3.3 Color Burn

```
if cb == 255:  return 255
if cs == 0:    return 0
return 255 - min(255, divr((255 - cb) * 255, cs))   // 1 - round((1 - cb) / cs) on the 0..255 scale
```

```noema ras.burn
def ras.burn :: int -> int -> int.
ras.burn(Cb, Cs) :=
    ( Cb == 255 -> 255 ; ( Cs == 0 -> 0 ; 255 - int.min(255, ras.divr((255 - Cb) * 255, Cs)) ) ).
```

### 3.4 Soft Light

```
if cs <= 127:
    term = div255((255 - 2 * cs) * div255(cb * (255 - cb)))
    return clamp(cb - term, 0, 255)
else:
    d = D255(cb)                                           // §3.4.1
    return clamp(cb + div255s((2 * cs - 255) * (d - cb)), 0, 255)
```

The `cs <= 127` threshold is the integer form of `cs <= 0.5` as in §3.1. `div255s` rounds negative products
by magnitude.

```noema ras.soft_light
def ras.soft_light :: int -> int -> int.
ras.soft_light(Cb, Cs) :=
    ( Cs =< 127
      -> ras.clamp255(Cb - ras.div255((255 - 2 * Cs) * ras.div255(Cb * (255 - Cb))))
      ;  ras.clamp255(Cb + ras.div255s((2 * Cs - 255) * (ras.d255(Cb) - Cb))) ).
```

#### 3.4.1 D255: the soft-light helper

The W3C helper is `D(x) = ((16x - 12)x + 4)x` for `x <= 0.25` and `sqrt(x)` otherwise, with `x = cb / 255`.
On the 0..255 scale it is `D255(cb) = round(255 * D(cb / 255))`:

```
if cb <= 63:                                         // cb/255 <= 0.25 exactly when 4 * cb <= 255
    N = 16 * cb^3 - 3060 * cb^2 + 260100 * cb        // N >= 0 for cb in 0..=63
    return divr(N, 65025)                            // 65025 = 255^2
else:
    m = 255 * cb                                     // round(255 * sqrt(cb / 255)) = round(sqrt(m))
    n = isqrt(m)                                     // floor(sqrt(m)), integer
    return n + (1 if m >= n * n + n + 1 else 0)
```

Derivation of the first branch: with `x = cb/255`, `255 * ((16x - 12)x + 4)x = (16 cb^3 - 3060 cb^2 + 260100 cb) / 65025`.
The second branch: `round(sqrt(m))` is `n + 1` exactly when `sqrt(m) >= n + 0.5`, that is `m >= n^2 + n + 0.25`, which
for integer `m` is `m >= n^2 + n + 1`. No tie occurs. The value `D255` is a table of 256 integers; the table is
normative and the implementation may precompute it, provided it equals this definition for every `cb`.

```noema ras.d255
def ras.d255 :: int -> int.
ras.d255(Cb) :=
    ( Cb =< 63
      -> ras.divr(16 * Cb * Cb * Cb - 3060 * Cb * Cb + 260100 * Cb, 65025)
      ;  ras.round_root(255 * Cb) ).

def ras.round_root :: int -> int.
ras.round_root(M) :=
    ( M >= ras.isqrt(M) * ras.isqrt(M) + ras.isqrt(M) + 1 -> ras.isqrt(M) + 1 ; ras.isqrt(M) ).

def ras.isqrt :: int -> int.
ras.isqrt(M) := array.len(array.filter(ras.square_le(M), array.range(1, 256))).

def ras.square_le :: int -> int -> bool.
ras.square_le(M, K) := K * K =< M.
```

### 3.5 Divide

```
if cs == 0:  return 255
return min(255, divr(cb * 255, cs))           // round(cb / cs) on the 0..255 scale
```

```noema ras.divide
def ras.divide :: int -> int -> int.
ras.divide(Cb, Cs) := ( Cs == 0 -> 255 ; int.min(255, ras.divr(Cb * 255, Cs)) ).
```

## 4. Non-separable modes

These modes use the whole colour triple `C = (r, g, b)`. Output is a triple.

### 4.1 Helpers (integer form of the W3C auxiliary functions)

```
lum(C)     = floor((77 * r + 151 * g + 28 * b + 128) / 256)  // weights 0.3, 0.59, 0.11 scaled by 256
           = (77 * r + 151 * g + 28 * b + 128).div_euclid(256) // the same value; `>> 8` on a signed integer is this floor
sat(C)     = max(r, g, b) - min(r, g, b)

clip_color(C):
    l = lum(C);  n = min(C);  x = max(C)
    if n < 0:      for each channel k:  C_k = l + divr_signed((C_k - l) * l, l - n)   // skip if l - n == 0: C_k = l
    if x > 255:    for each channel k:  C_k = l + divr_signed((C_k - l) * (255 - l), x - l)  // skip if x - l == 0: C_k = l
    return clamp each C_k to 0..=255

set_lum(C, l):
    d = l - lum(C);  C' = (r + d, g + d, b + d)
    return clip_color(C')

set_sat(C, s):
    let cmax, cmid, cmin be the channel values sorted descending (ties: identical values, so the choice of
    channel does not change the result)
    if cmax > cmin:
        cmid' = divr((cmid - cmin) * s, cmax - cmin)
        cmax' = s
        cmin' = 0
    else:
        all channels = 0
    return the triple with channels assigned back to their original positions
```

`divr_signed(num, den)` for `den > 0` is `divr(num, den)` of `compositing.md` §6 evaluated with `div_euclid`
(round half up for negative numerators too, since the formula `(2 num + den).div_euclid(2 den)` is `floor(num / den + 1/2)`
for all integers). `lum` is applied to signed channels in `clip_color` and `set_lum`: channels below zero are legal
intermediate values, so `lum` is defined as the floor above for every integer triple, never as a truncating division.
Rust's `>>` on `i32` is an arithmetic shift and gives the same floor, but the specification names `div_euclid(256)` so
that no implementation depends on the shift of a negative value. `clip_color` receives signed triples from `set_lum`
and clips them as written; the outputs are in `0..=255` by its last line.

All operands of this section and of §3 are `i32`. `divr` and `divr_signed` take and return `i32`.
Channels entering `clip_color` lie in `-255..=510` (`set_lum` adds `l - lum(C)`, a value in `-255..=255`, to a
channel in `0..=255`), so `|C_k - l| <= 765`, `|(C_k - l) * l| <= 195 075` and `|(C_k - l) * (255 - l)| <= 195 075`,
all below `2^18`; `den = l - n` and `den = x - l` are at most 510. The largest numerator of §3 is the soft-light
`N` of §3.4.1, at most 16 386 300 < 2^24. Every call therefore satisfies the bounds of `compositing.md` §16
(`|num| <= 2^24`, `1 <= den <= 2^17`), so `2 * num + den` fits in `i32`.

```noema ras.nonsep_helpers
def ras.lum :: array(int) -> int.
ras.lum(C) := ras.floor_div(77 * array.at(C, 0) + 151 * array.at(C, 1) + 28 * array.at(C, 2) + 128, 256).

def ras.cmax :: array(int) -> int.
ras.cmax(C) := int.max(int.max(array.at(C, 0), array.at(C, 1)), array.at(C, 2)).

def ras.cmin :: array(int) -> int.
ras.cmin(C) := int.min(int.min(array.at(C, 0), array.at(C, 1)), array.at(C, 2)).

def ras.sat :: array(int) -> int.
ras.sat(C) := ras.cmax(C) - ras.cmin(C).

def ras.set_sat_channel :: int -> int -> int -> int -> int.
ras.set_sat_channel(Ck, Mx, Mn, S) :=
    ( Mx =< Mn -> 0 ; ( Ck == Mx -> S ; ( Ck == Mn -> 0 ; ras.divr((Ck - Mn) * S, Mx - Mn) ) ) ).

def ras.set_sat :: array(int) -> int -> array(int).
ras.set_sat(C, S) :=
    array.tabulate(3, K, ras.set_sat_channel(array.at(C, K), ras.cmax(C), ras.cmin(C), S)).

def ras.clip_low :: int -> int -> int -> int.
ras.clip_low(Ck, L, N) := ( L - N == 0 -> L ; L + ras.divr((Ck - L) * L, L - N) ).

def ras.clip_high :: int -> int -> int -> int.
ras.clip_high(Ck, L, X) := ( X - L == 0 -> L ; L + ras.divr((Ck - L) * (255 - L), X - L) ).

def ras.clip_color :: array(int) -> array(int).
ras.clip_color(C) :=
    L is ras.lum(C),
    N is ras.cmin(C),
    X is ras.cmax(C),
    C1 is ( N < 0 -> array.tabulate(3, K, ras.clip_low(array.at(C, K), L, N)) ; C ),
    C2 is ( X > 255 -> array.tabulate(3, K, ras.clip_high(array.at(C1, K), L, X)) ; C1 ),
    array.tabulate(3, K, ras.clamp255(array.at(C2, K))).

def ras.set_lum :: array(int) -> int -> array(int).
ras.set_lum(C, L) := ras.clip_color(array.tabulate(3, K, array.at(C, K) + (L - ras.lum(C)))).
```

### 4.2 Mode definitions

| Mode | Triple result `B(C_b, C_s)` |
|---|---|
| Hue | `set_lum(set_sat(C_s, sat(C_b)), lum(C_b))` |
| Saturation | `set_lum(set_sat(C_b, sat(C_s)), lum(C_b))` |
| Color | `set_lum(C_s, lum(C_b))` |
| Luminosity | `set_lum(C_b, lum(C_s))` |

The results are clamped to `0..=255` per channel by `clip_color`.

```noema ras.blend_triple
def ras.blend_triple :: blend_mode -> array(int) -> array(int) -> array(int).
ras.blend_triple(Mode, Cb, Cs) :=
    case(Mode,
         [ Hue() => ras.set_lum(ras.set_sat(Cs, ras.sat(Cb)), ras.lum(Cb))
         , Saturation() => ras.set_lum(ras.set_sat(Cb, ras.sat(Cs)), ras.lum(Cb))
         , Color() => ras.set_lum(Cs, ras.lum(Cb))
         , Luminosity() => ras.set_lum(Cb, ras.lum(Cs))
         , _ => array.tabulate(3, K, ras.blend_sep(Mode, array.at(Cb, K), array.at(Cs, K))) ]).
```

### 4.3 Grayscale buffers

A grey value is the triple `(v, v, v)`. Non-separable modes evaluated on grey inputs produce a triple whose three
channels are equal, and the grey result is its first channel. For a grey source (`sat(C_s) = 0`), `set_sat` returns
zero, so Hue and Saturation return `lum(C_b)`, which is the backdrop value `vb`. Color also returns `vb`, because
`set_lum((v, v, v), vb)` shifts every channel to `vb`. Luminosity returns `lum(C_s) = v`, the source value. These
follow from §4.1 and are verified by AC-RAS-034.2.

## 5. Accuracy against the real-valued definitions

The integer forms approximate the real-valued W3C functions `B_real(cb/255, cs/255) * 255`. The bounds are:

| Modes | Bound (absolute, 8-bit units) | Applies to |
|---|---|---|
| Separable modes of §3 (Divide included, with its real value capped at 1, the same cap as §3.5) | 1 | every input |
| Non-separable modes of §4 | 3 | results where no `clip_color` branch changes a channel |

Separable derivation: Multiply, Screen, Exclusion, Hard Light, Color Dodge, Color Burn and Divide each have one
`div255` or `divr` of error at most 0.5, so their error is at most 0.5. Overlay and Soft Light compose two rounded
steps whose outer factor `|2 cs - 255| / 255` or `(255 - 2 cs) / 255` is at most 1, so their error is at most
0.5 + 0.5 = 1. Addition, Subtract, Darken, Lighten and Difference are exact. Soft Light's `D255` table is
rounded once (error 0.5, AC-RAS-033.3) and enters with factor at most 1, which keeps the total at most 1.

Non-separable derivation for unclipped results: `lum` against the real `0.3, 0.59, 0.11` weights differs by at most
`(0.000781 + 0.000156 + 0.000625) * 255 < 0.4` from the weight change, plus at most 0.5 from the floor, so below 0.9.
`set_sat` adds at most 0.5 (one `divr`), and `set_lum` forms `d = l - lum(C)` from two `lum` terms (at most 1.8) and adds
it to channels that carry at most 0.5 error, so the total is below 2.3 and the bound 3 has margin. Clipped results are not
covered by the bound: a `clip_color` division scales the error by a factor that grows as `l - n` or `x - l` approaches
zero, so their correctness is the exact definition of §4, checked by AC-RAS-034.3.

The bounds are tested in AC-RAS-033.2 and AC-RAS-034.1.

## 6. Rounding summary

Every integer division of this file is one of `div255`, `div255s`, `divr`, or an explicit `>> 8` on a non-negative
value. Rounding is half up in every case (a tie rounds toward the larger magnitude). No floating-point value is
computed.

## 7. Blend in the compositing pipeline

`compositing.md` §8.2 gives `cmix_k = divr(cs_k * (255 - ab) + B_k * ab, 255)`, where `B_k` is the channel `k` of
the triple of §4 or the value of §3. A mode with `ab == 0` is not evaluated (`cmix = cs`).

## 8. Invariants

#### INV-RAS-031 — Blend results are in range
- **Statement:** For every mode, every `cb`, `cs` in `0..=255` (and every triple `C_b`, `C_s` in `0..=255^3` for non-separable modes), `B` returns values in `0..=255`.
- **Verification:** exhaustive

```formal
statement := (all(M, blend_mode, all(Cb, u8, all(Cs, u8,
            holds(M \== Hue() and M \== Saturation() and M \== Color() and M \== Luminosity())
            => holds(ras.in_byte_range(ras.blend_u8(M, Cb, Cs)))))))
    & (all(M, blend_mode, all(Tb, ras.rgb_triple, all(Ts, ras.rgb_triple,
            (holds(M == Hue() or M == Saturation() or M == Color() or M == Luminosity()))
            => holds(array.all(ras.blend_triple_u8(M, Tb, Ts), ras.in_byte_range)))))).
evidence := [exhaustive, exhaustive].
```

## 9. Error behaviour

Blend functions are total and return no error. Their inputs are `u8` channels, so no input is out of range.

## 10. Edge cases

- `Color Dodge(0, cs)` = 0 for every `cs`; `Color Dodge(cb, 255)` = 255 for every `cb`.
- `Color Burn(255, cs)` = 255; `Color Burn(cb, 0)` = 0.
- `Hard Light(cb, 127)` = `div255(cb * 254)`; `Hard Light(cb, 128)` = `cb + 1 - div255(cb)`.
- `Soft Light(cb, 128)` with `cb = 0` = 0; with `cb = 255` = 255.
- `Divide(0, 0)` = 255 (the `cs == 0` rule applies first).
- Grey inputs `(v, v, v)` for every non-separable mode produce equal channels.

## 11. Mathematical semantics

For each mode the integer `B` is the real-valued W3C `B` scaled to 0..255 and rounded, except where §5 states a
bound. The functions of §3 are monotone in `cs` for Multiply, Screen and Lighten, and piecewise linear in `cs` for
Hard Light. No property beyond the bounds of §5 is claimed for the non-separable modes.

## 12. Invariants

Listed in §8 (INV-RAS-031).

## 13. Errors

None (§9).

## 14. Edge cases

Listed in §10.

## 15. Resource constraints

Each blend is O(1) for separable modes; non-separable modes are a constant number of operations on three
channels. `D255` may be precomputed as a 256-entry table (1 KiB as `u16`).

## 16. Platform considerations

All arithmetic is integer, so results are identical on every platform.

## 17. Security considerations

Not applicable: no input of this file is parsed or externally sized.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. The blend-mode selector is an ASE layer property shown by UI.

## 19. Testing requirements

`TEST-RAS-033` to `TEST-RAS-035` in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-033 — Separable blend formulas

- **Statement:** Each separable mode returns the formula of §3 for every pair of channel values, and its result is within one unit of the real-valued definition.
- **Priority:** must

#### AC-RAS-033.1 — Exact values

- **Criterion:** For each separable mode, every `(cb, cs)` in `0..=255 x 0..=255` (65 536 pairs) returns the value given by §3 evaluated in unbounded integer arithmetic, with each `divr` and `div255` applied as defined. The fixed cases of §10 hold.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(M, blend_mode, all(Cb, u8, all(Cs, u8,
            holds(M \== Hue() and M \== Saturation() and M \== Color() and M \== Luminosity())
            => holds(ras.blend_u8(M, Cb, Cs) == ras.blend_sep(M, Cb, Cs))))))
    & (all(X, u8,
            holds(ras.blend_u8(ColorDodge(), 0, X) == 0 and ras.blend_u8(ColorDodge(), X, 255) == 255
                  and ras.blend_u8(ColorBurn(), 255, X) == 255 and ras.blend_u8(ColorBurn(), X, 0) == 0
                  and ras.blend_u8(HardLight(), X, 127) == ras.div255(X * 254)
                  and ras.blend_u8(HardLight(), X, 128) == X + 1 - ras.div255(X))))
    & holds(ras.blend_u8(SoftLight(), 0, 128) == 0 and ras.blend_u8(SoftLight(), 255, 128) == 255
            and ras.blend_u8(Divide(), 0, 0) == 255)
    & (all(M, blend_mode, all(V, u8, all(W, u8,
            (holds(M == Hue() or M == Saturation() or M == Color() or M == Luminosity()))
            => holds(array.at(ras.blend_triple_u8(M, [V, V, V], [W, W, W]), 0) == array.at(ras.blend_triple_u8(M, [V, V, V], [W, W, W]), 1)
                     and array.at(ras.blend_triple_u8(M, [V, V, V], [W, W, W]), 1) == array.at(ras.blend_triple_u8(M, [V, V, V], [W, W, W]), 2)))))).
evidence := [exhaustive, exhaustive, concrete, exhaustive].
```

#### AC-RAS-033.2 — Bounded difference from the real definition

- **Criterion:** For each separable mode, `|B_int(cb, cs) - 255 * B_real(cb/255, cs/255)| <= 1` for every `(cb, cs)` in `0..=255^2` (Divide: with its real value capped at 1, as in §3.5), with `B_real` the real-valued W3C function (Addition, Subtract and Divide: the real arithmetic of their names).
- **Verification:** exhaustive
- **Class:** approximate

```formal
statement := all(M, blend_mode, all(Cb, u8, all(Cs, u8,
        holds(M \== Hue() and M \== Saturation() and M \== Color() and M \== Luminosity())
        => holds(f64.abs(f64.of_int(ras.blend_u8(M, Cb, Cs)) - 255.0 * ras.blend_real(M, f64.of_int(Cb) / 255.0, f64.of_int(Cs) / 255.0)) =< 1.0)))).
evidence := exhaustive.
```

#### AC-RAS-033.3 — Soft Light helper table

- **Criterion:** `D255(cb)` equals `round(255 * D(cb / 255))` evaluated in exact rational and square-root arithmetic (the square root by comparing squares) for every `cb` in `0..=255`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Cb, u8, holds(ras.d255(Cb) == ras.d255_exact(Cb))).
evidence := exhaustive.
```

### REQ-RAS-034 — Non-separable blend formulas

- **Statement:** Hue, Saturation, Color and Luminosity return the triple of §4 for every pair of triples, with channels clamped to `0..=255`, and grey inputs behave as §4.3.
- **Priority:** must

#### AC-RAS-034.1 — Bounded difference from the real definition

- **Criterion:** For 1 000 000 random pairs of triples whose §4 evaluation contains no `clip_color` branch that changes a channel (checked by instrumenting the reference), each channel of `B_int` differs from `255 * B_real` by at most 3, where `B_real` is the real W3C function with `Lum` weights 0.3, 0.59, 0.11, evaluated in IEEE f64. The bound is derived in §5.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, ras.nonsep_case,
        holds((\+ ras.blend_clip_changes_channel(mode(P), backdrop(P), source(P))))
        => all(K, ras.channel_index,
               holds(f64.abs(f64.of_int(array.at(ras.blend_triple_u8(mode(P), backdrop(P), source(P)), K))
                             - 255.0 * array.at(ras.blend_real_triple(mode(P), backdrop(P), source(P)), K)) =< 3.0))).
evidence := sampled(gen.NonSepCase(0), 1000000).
```

#### AC-RAS-034.3 — Signed intermediate channels

- **Criterion:** For 100 000 random triples `C_b` and `C_s` in `0..=255^3` and each of Hue, Saturation, Color and Luminosity, the implementation equals a reference that evaluates §4 in exact integer arithmetic with `lum` as `div_euclid(256)` and `divr_signed` as defined, including the triples where `set_lum` produces negative channels before `clip_color`. Triples with `d` such that `C + d` has a negative channel are at least 10 000 of the cases. The case `set_lum((0, 0, 0), -3)` clips to `(0, 0, 0)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.nonsep_case,
        holds(ras.blend_triple_u8(mode(P), backdrop(P), source(P)) == ras.blend_triple(mode(P), backdrop(P), source(P))))
    & holds(ras.set_lum([0, 0, 0], -3) == [0, 0, 0]).
evidence := [sampled(gen.NonSepCase(10000), 100000), concrete].
```

#### AC-RAS-034.2 — Grey behaviour

- **Criterion:** For every grey backdrop `vb` and every grey source `v`, both in `0..=255` (65 536 pairs), Hue, Saturation and Color return `vb`, and Luminosity returns `v`, all as in §4.3.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Vb, u8, all(V, u8,
        holds(array.at(ras.blend_triple_u8(Hue(), [Vb, Vb, Vb], [V, V, V]), 0) == Vb
              and array.at(ras.blend_triple_u8(Saturation(), [Vb, Vb, Vb], [V, V, V]), 0) == Vb
              and array.at(ras.blend_triple_u8(Color(), [Vb, Vb, Vb], [V, V, V]), 0) == Vb
              and array.at(ras.blend_triple_u8(Luminosity(), [Vb, Vb, Vb], [V, V, V]), 0) == V))).
evidence := exhaustive.
```

### REQ-RAS-035 — pixel editor-named modes and channel range

- **Statement:** Addition, Subtract and Divide return the §3 formulas. Every mode returns values in range for every input.
- **Priority:** must

#### AC-RAS-035.1 — Range for every mode

- **Criterion:** For every mode and 1 000 000 random inputs (triples for non-separable), the output channels are in `0..=255` and the function returns without panic.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(C, ras.blend_case,
        holds(array.all(ras.blend_apply_u8(mode(C), backdrop(C), source(C)), ras.in_byte_range)
              and (\+ raster.panics(ras.blend_apply_u8(mode(C), backdrop(C), source(C)))))).
evidence := sampled(gen.BlendCase, 1000000).
```

#### AC-RAS-035.2 — pixel editor fixture agreement for Addition, Subtract and Divide

- **Criterion:** For a fixture set of 1 000 (backdrop, source) pairs for each of Addition, Subtract and Divide, recorded from pixel editor 1.3.18 by the owner (`_interfaces.md`, consumed from VER), the integer result matches in 100% of pairs. Until the fixture set exists, this criterion is not satisfied and the parity matrix marks the three modes as `specified, unverified`.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [fixture_set("pixel-editor-1.3.18-blend-addition", 1000), fixture_set("pixel-editor-1.3.18-blend-subtract", 1000), fixture_set("pixel-editor-1.3.18-blend-divide", 1000)].
golden := ["pixel-editor-1.3.18-blend-addition", "pixel-editor-1.3.18-blend-subtract", "pixel-editor-1.3.18-blend-divide"].
do := [for_each_pair(ras.blend_u8(M, Cb, Cs))].
tolerance := exact.
expect := [count_mismatched_pairs == 0].
```

#### AC-RAS-035.3 — Opacity order fixture

- **Criterion:** For a fixture set of 1 000 (backdrop, source, cel opacity, layer opacity, blend mode) tuples recorded from pixel editor 1.3.18 by the owner (`_interfaces.md`, consumed from VER), chosen so that cel-then-layer and layer-then-cel scaling of alpha (§8.1 of `compositing.md`) give different results for at least 100 tuples, the Eidovra composite (cel first) matches pixel editor in 100% of tuples. Until the fixture set exists the order is `specified, unverified` in the parity matrix (§1 item 2).
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [fixture_set("pixel-editor-1.3.18-composite-tuples", 1000), count_where_cel_then_layer_differs_from_layer_then_cel >= 100].
golden := ["pixel-editor-1.3.18-composite-tuples"].
do := [for_each_tuple(ras.composite_pixel_cel_first(Backdrop, Source, CelOpacity, LayerOpacity, Mode))].
tolerance := exact.
expect := [count_mismatched_tuples == 0].
```

## References

- W3C, Compositing and Blending Level 1, https://www.w3.org/TR/compositing-1/ (§10.1 blend functions, §10.2 non-separable helpers).
- pixel editor documentation, Layers page, https://www.pixel-editor.org/docs/layers/ (read 2026-12-07; the layer blend-mode list is not stated there).
- ADR-0354 in `spec/decisions/`.
- pixel editor documentation, Layers page (layer blend modes list): https://www.pixel-editor.org/docs/layers/ (read 2026-12-07). Blend-mode formula page not located (HTTP 404 in this pass); see §1.
