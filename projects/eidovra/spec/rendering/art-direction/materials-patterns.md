# Materials, patterns and texture synthesis

A **material** is the visual definition of one kind of surface: which colour ramp it uses, whether a
procedural **pattern** modulates its tones, how glossy it is in discrete bands, whether it emits
light, and whether dithering may touch it. A **pattern** is a procedural function of surface-space
position that returns a tone offset. Both are project libraries, shared by every document of the
project and referenced by id from nodes (`cmd:material.assign`). Requirements are in
`requirements-materials.md` (REQ-ART-016 to REQ-ART-018, REQ-ART-028). Commands are in
`commands-material.md`.

## Texture synthesis approach

Surface texture is produced by evaluating procedural pattern functions at surface-space positions,
then applying the resulting tone offset to the shaded ramp step (`pixel-rules.md`). The approach is
fixed by ADR-0403 and is as follows:

1. No exemplar image is consumed. A pattern is fully described by its `PatternKind`, its `seed_key`
   and its `polarity`; no pixel data is an input to synthesis (AC-ART-028.1).
2. Every random value comes from a contracts section 12 stream: `Seed::derive` with a semantic key,
   then `draw_u64` with an explicit index (its top 16 bits are the lattice draw of this file). No other randomness exists.
3. Patterns are sampled at surface-metric coordinates, never at screen or raster coordinates, so the
   texture moves with the surface (AC-ART-019.2).
4. A pattern output is a tone offset `delta` in {-1, 0, +1}. It never produces a colour, so palette
   conformance (AC-ART-020.1) holds without a second pass (ADR-0400).

Reference images, if supplied later, are subjective-rubric material only and are never inputs to
synthesis (ADR-0014).

## Data structures

Every type here derives `Clone`, `Debug` and `PartialEq`; `Material` and `Pattern` also derive `Eq`
and `Ord` by id, because they are stored in ordered maps.

### type:Material

- **Owner:** ART

```rust
pub struct Material {
    pub id: Id<Material>,                 // DATA id; prefix table owned by DATA
    pub name: SmolStr,                    // matches [a-z0-9][a-z0-9_-]{0,63}; unique in the material library
    pub family: MaterialFamily,           // model.md
    pub ramp: RampId,                     // must exist in the project art direction (AC-ART-018.1)
    pub pattern: Option<Id<Pattern>>,     // must exist in the project pattern library when Some
    pub roughness: RoughnessBand,
    pub emissive: Option<EmissiveRule>,
    pub dither_allowed: bool,
}
```

### type:MaterialSpec

- **Owner:** ART

```rust
pub struct MaterialSpec {
    pub name: SmolStr,
    pub family: MaterialFamily,
    pub ramp: RampId,
    pub pattern: Option<Id<Pattern>>,
    pub roughness: RoughnessBand,
    pub emissive: Option<EmissiveRule>,
    pub dither_allowed: bool,
}
```

`MaterialSpec` is the payload of `cmd:material.create` and `cmd:material.update`. The id is allocated
by the transition on create (contracts section 6.2) and supplied on update.

### type:RoughnessBand

- **Owner:** ART

```rust
pub enum RoughnessBand { Matte, Satin, Gloss }
```

The roughness bonus is an integer in {0, 1} added to the shading step before clamping:

```text
roughness_bonus(Matte, band, n)  = 0
roughness_bonus(Satin, band, n)  = 1 if band == n - 1 else 0
roughness_bonus(Gloss, band, n)  = 1 if band + 2 >= n else 0        // the two lightest bands
```

`n` is the band count (`ShadingBands::band_steps.len()`). The bonus produces a discrete highlight in
the palette; no continuous roughness value exists.

### type:EmissiveRule

- **Owner:** ART

```rust
pub struct EmissiveRule {
    pub ramp: RampId,    // ramp whose step is emitted; usually a Glow-family ramp
    pub level: u8,       // step index, clamped to ramp length - 1
}
```

An emissive material skips shading, dithering, patterns, roughness, atmosphere and outlines
(`pixel-rules.md`, emissive branch). A material with an emissive rule is accepted only when it has no
pattern and `dither_allowed == false` (AC-ART-018.2, INV-ART-006); otherwise
`err:material.emissive_invalid`.

### type:MaterialRef

- **Owner:** ART

```rust
pub struct MaterialRef {
    pub material: Id<Material>,   // must name a material of the project library (AC-ART-032.1)
}
```

`MaterialRef` is the payload of the node component `Component::MaterialRef` (DATA, `data-model/components.md`).
It holds the reference and nothing else, so the reference is the only material slot of a node. Its
validation rule is AC-ART-032.1: the target exists in the project library, and the referenced material's ramp
exists in the project art direction. `cmd:material.assign` writes it (`commands-material.md`). The export's
`MaterialRefDecl` (`export/rig-physics-scene.md`) is derived from it: the export adds the material index, takes
the name from `Material::name`, and takes the colour from `flat_colour` (ADR-0427). It is not a second ART type.

### Flat colour

`flat_colour(m, art)` is the palette colour that an exporter uses for a material without its pattern or
shading. It is defined once:

```text
flat_colour(m, art):
  if m.emissive = Some(rule):  idx = ramp(rule.ramp).steps[min(rule.level, len - 1)]
  else:                        middle = (band_count - 1) / 2       // integer division
                               idx = ramp(m.ramp).steps[band_steps[middle]]
  return art.palette[idx]                                          // Rgba8, alpha 255
```

The middle band is the band whose index is the floor of half the number of bands minus one: band 1 of a
four-band art direction. `ramp(x)` is the ramp of `x` in `art.ramps`; a missing ramp is `err:artdir.ramp_not_found`.
The function reads no pattern and no roughness band, so it is a function of the art direction and the material
only (AC-ART-032.2).

### type:Pattern

- **Owner:** ART

```rust
pub struct Pattern {
    pub id: Id<Pattern>,
    pub name: SmolStr,              // matches [a-z0-9][a-z0-9_-]{0,63}; unique in the pattern library
    pub seed_key: SmolStr,          // matches [a-z0-9][a-z0-9_.-]{0,63}; the stream key of this pattern
    pub polarity: Polarity,         // sign of the tone offset inside a feature
    pub circumferential_period_m: f64,   // finite, in (0, 100]; period in the circumferential (t) coordinate (rule below)
    pub kind: PatternKind,
}
```

### type:PatternSpec

- **Owner:** ART

```rust
pub struct PatternSpec {
    pub name: SmolStr,
    pub seed_key: SmolStr,
    pub polarity: Polarity,
    pub circumferential_period_m: f64,   // as Pattern::circumferential_period_m
    pub kind: PatternKind,
}
```

### type:Polarity

- **Owner:** ART

```rust
pub enum Polarity { Light, Dark }   // Light => +1, Dark => -1
```

### type:StripeAxis

- **Owner:** ART

```rust
pub enum StripeAxis { U, V }        // the stripe coordinate is the surface's u or v metric coordinate
```

### type:PatternKind

- **Owner:** ART

```rust
pub enum PatternKind {
    /// Parallel bands along one surface axis.
    Stripes { axis: StripeAxis, period_m: f64, duty: f64 },
    /// Circular spots on a jittered cell lattice.
    Spots { cell_m: f64, radius_min_m: f64, radius_max_m: f64, probability: f64 },
    /// Rows of rounded cells, with an edge zone along each cell border.
    Scales { row_height_m: f64, cell_width_m: f64, edge_m: f64 },
    /// Vertical streaks from thresholded value noise.
    Bark { streak_period_m: f64, threshold: f64 },
    /// Clusters of foliage on a jittered cell lattice, with radius proportional to the cell.
    FoliageClusters { cell_m: f64, probability: f64, radius_fraction: f64 },
}
```

Parameter ranges, validated by `cmd:material.pattern_create` and `cmd:material.pattern_update`
(error `err:material.pattern_invalid`):

| Variant | Parameter | Range |
|---|---|---|
| Pattern | `circumferential_period_m` | finite, (0, 100]; and `256 * pixels_per_metre * value` must be a whole number `K`, with the lengths marked in the table of `Lattice conversion` dividing `K` (refusal with path `circumferential_period_m`) |
| Stripes | `period_m` | (0, 100] |
| Stripes | `duty` | (0, 1) |
| Spots | `cell_m` | [0.05, 100] |
| Spots | `radius_max_m` | (0, `cell_m / 2`] |
| Spots | `radius_min_m` | (0, `radius_max_m`] |
| Spots | `probability` | [0, 1] |
| Scales | `row_height_m`, `cell_width_m` | [0.05, 100] |
| Scales | `edge_m` | (0, min(`row_height_m`, `cell_width_m`) / 2) |
| Bark | `streak_period_m` | (0, 100] |
| Bark | `threshold` | (0, 1) |
| FoliageClusters | `cell_m` | [0.05, 100] |
| FoliageClusters | `probability` | [0, 1] |
| FoliageClusters | `radius_fraction` | (0, 0.5] |

Every pattern satisfies `L * pixels_per_metre >= min_pattern_period_px` at zoom 1, where `L` is the
repeat length `pattern_repeat_m(kind)`: `period_m`, `cell_m`, `row_height_m` or `streak_period_m`
(AC-ART-016.2). This is an acceptance rule, not a measured constraint (review DEF-ART-R1-005): a
pattern that does not satisfy it for the value it is used with is refused by `pattern_create`,
`pattern_update`, and by every art direction command that changes `pixels_per_metre` or
`min_pattern_period_px` for the scope it changes, with `err:material.pattern_invalid` and the path
`patterns.<id>` of the first offending pattern in the `Id` order of the library (AC-ART-016.3). The
check runs against the value that results from the command, and the command is refused without change
when any pattern fails it. Patterns are shared by all documents, so a `Document` scope command checks
every library pattern against the override it produces; a change of the project value does not re-check
document overrides, which keep their own value (ADR-0401).

## Public interfaces

| Function | Signature | Purpose |
|---|---|---|
| `pattern_seed` | `fn(&Pattern) -> Seed` | Seed of the pattern (algorithm below) |
| `pattern_lattice` | `fn(&Pattern, f64) -> Result<PatternLattice, ArtDirError>` | Boundary conversion of a pattern to lattice integers at a density; called once per pattern and density before the boundary (`Lattice conversion`, ADR-0428) |
| `sample_pattern` | `fn(&PatternLattice, [i32; 2]) -> Result<PatternSample, ArtDirError>` | Tone offset at a surface-metric lattice point (`surface_metric_q`). Integer only; its `delta` is what `shade_pixel` reads (ADR-0426, ADR-0428) |
| `flat_colour` | `fn(&Material, &ArtDirection) -> Result<Rgba8, ArtDirError>` | Flat colour of a material (AC-ART-032.2) |

### type:PatternSample

- **Owner:** ART

```rust
pub struct PatternSample { pub delta: i8 }   // delta in {-1, 0, +1}
```

### type:PatternLattice

- **Owner:** ART

```rust
pub struct PatternLattice {
    pub kind: LatticeKind,              // the integers of the pattern kind
    pub seed: Seed,                     // pattern_seed(p)
    pub sign: i8,                       // +1 for Light, -1 for Dark
    pub circumference_q: u32,           // K: lattice units in one circumferential period, 1 ..= 2^30 - 1
}
```

### type:LatticeKind

- **Owner:** ART

```rust
pub enum LatticeKind {
    Stripes { vertical: bool, period_q: u32, duty_q: u32 },                  // vertical = axis V
    Spots { cell_q: u32, presence_p16: u32, radius_min_q: u32, radius_max_q: u32 },
    Foliage { cell_q: u32, presence_p16: u32, radius_q: u32 },
    Scales { row_q: u32, cell_w_q: u32, edge_q: u32 },
    Bark { streak_q: u32, tc_q: u32, threshold_q16: u32 },
}
```

### Circumferential period (rule R-WRAP)

`circumferential_period_m` is the period of the pattern in the circumferential `t` coordinate of its surface metric
(GRM `04` section 2.2 binds each pattern with it). Every sampled pattern satisfies, for every lattice point
`(s, t)`, `sample_pattern(lat, (s, t + K)) = sample_pattern(lat, (s, t))` with `K = lat.circumference_q`. The
conversion refuses a pattern for which `K` is not a whole number or for which a `t` length does not divide `K`
(`Lattice conversion`). The preset fixtures of `preset.md` have values that satisfy the rule.

## Algorithms

Pattern sampling is integer arithmetic on the surface lattice of `pixel-rules.md` (ADR-0016, ADR-0428). The
conversion `pattern_lattice` runs once per pattern and density before the boundary and may use `f64`. The sampler
`sample_pattern` reads only the integers of the resulting `PatternLattice` and a `surface_metric_q` value, and
never reads `f64`. Products and quotients that can exceed 32 bits are `Wide<2>` values with the operations of
ADR-0425. `round_half_even(x / 2^k)` is the `Wide` division by a power of two with round half to even.

The circumferential coordinate of a surface is its `t` component (GRM `04` section 2.2 places the circumferential
coordinate second). `K` below is the number of lattice units in one circumferential period.

### Lattice conversion (boundary, f64)

```text
Q(x) = round_half_even(256 * ppm * x)              // a length in lattice units; 256 * ppm * x is correctly rounded

pattern_lattice(p, ppm) -> Result<PatternLattice, ArtDirError>:
  K = 256 * ppm * p.circumferential_period_m
  if K is not a whole number, or K >= 2^30:             return Err(PatternInvalid), path circumferential_period_m
  for each length x of the kind (table below):          Q(x) must be in [1, 2^23], else Err(PatternInvalid)
  compute the integers of the kind (table below); a failed rule gives Err(PatternInvalid) with the parameter as path
  every length of the kind marked "t" in the table must divide K exactly, else Err(PatternInvalid), path circumferential_period_m
  return PatternLattice { kind, seed: pattern_seed(p), sign, circumference_q: K }
```

```noema pattern.lattice
def pattern.q :: f64 -> f64 -> i64.
def pattern.circumference :: f64 -> f64 -> option(i64).
def pattern.duty_q :: f64 -> i64 -> option(i64).
pattern.q(Ppm, X) := float.to_int(float.round_half_even((256.0 * Ppm) * X)).
pattern.circumference(Ppm, PeriodM) := (float.is_whole((256.0 * Ppm) * PeriodM) and (256.0 * Ppm) * PeriodM < 1073741824.0 -> Some(float.to_int((256.0 * Ppm) * PeriodM)) ; None()).
pattern.duty_q(Duty, PeriodQ) := (1 =< float.to_int(float.round_half_even(Duty * float.of(PeriodQ))) and float.to_int(float.round_half_even(Duty * float.of(PeriodQ))) =< PeriodQ - 1 -> Some(float.to_int(float.round_half_even(Duty * float.of(PeriodQ)))) ; None()).
```

`Q(x)` is `round_half_even((256 * ppm) * x)`: `256 * ppm` is exact (a power of two times `ppm`), the product with `x` is one correctly rounded `f64` multiplication, and the rounding to an integer sends a tie to the even integer. The `Q(x)` of every length must lie in `[1, 2^23]`, the other integers of the table follow the same pattern (`round_half_even` of one rounded `f64` product, then the range of the table), and a failed rule returns `None()` for that integer, that is `err:material.pattern_invalid`. `pattern.circumference` is `K`, whole and below `2^30`. The remaining integers of the table (spots, foliage, scales, bark) are stated in the table and not repeated here.

| Kind | Integers | Lengths along `t` (must divide K) |
|---|---|---|
| `Stripes` (axis U) | `period_q = Q(period_m)`; `duty_q = round_half_even(duty * period_q)`, required in `[1, period_q - 1]` | none |
| `Stripes` (axis V) | as above | `period_q` |
| `Spots` | `cell_q = Q(cell_m)`; `r_min_q = Q(radius_min_m)`, `r_max_q = Q(radius_max_m)`, required `r_min_q <= r_max_q <= cell_q / 2` (integer division); `presence_p16 = round_half_even(probability * 65536)` in `[0, 65536]` | `cell_q` |
| `FoliageClusters` | `cell_q = Q(cell_m)`; `presence_p16` as above; `radius_q = round_half_even(radius_fraction * cell_q)`, required in `[1, cell_q / 2]` | `cell_q` |
| `Scales` | `row_q = Q(row_height_m)`; `cell_w_q = Q(cell_width_m)`; `edge_q = Q(edge_m)`, required `2 * edge_q < min(row_q, cell_w_q)`; `K / row_q` must be even | `row_q` |
| `Bark` | `streak_q = Q(streak_period_m)`; `tc_q = Q(4 * streak_period_m)`; `threshold_q16 = round_half_even(threshold * 65536)` in `[1, 65535]` | `tc_q` |

### Lattice draws

```text
pack(ix, iy)          = (ix as u32 as u64) | ((iy as u32 as u64) << 32)      // two's complement of i32
draw16(seed, ix, iy)  = draw_u64(seed, pack(ix, iy)) >> 48                    // in [0, 65535]
wrap(iy, n)           = iy rem_euclid n
```

The named streams are `Seed::derive` of `pattern_seed(p)` with the keys `"presence"`, `"jitter-x"`, `"jitter-y"` and
`"radius"`. The Bark stream is `pattern_seed(p).derive(&StreamKey("streak"))`. Each stream is indexed by lattice point
through `pack`. Where a draw takes a `t` index, that index is wrapped (`wrap`) as stated in the algorithms below.

### Sampling

```text
sample_pattern(lat, m) -> Result<PatternSample, ArtDirError>:    // m = surface_metric_q, two i32 values
  if |m.s| >= 2^30 or |m.t| >= 2^30:                     return Err(PatternDomain), path metric
  K = lat.circumference_q
  t = m.t rem_euclid K                                    // circumferential reduction; K = 0 never occurs
  feature = evaluation of the kind (below)
  delta   = feature ? lat.sign : 0
```

Every kind satisfies `feature(s, t) = feature(s, t + K)` for all `s` and `t` (the circumferential wrap). The reduction
`t rem_euclid K` makes this hold by construction, and every `t`-indexed draw is wrapped modulo the number of cells in one
circumference.

- **Stripes:** `c = (axis U) ? m.s : t`; `phase = c rem_euclid period_q`; `feature = phase < duty_q`.
- **Spots and FoliageClusters (3 by 3 search):**

```text
cx = m.s div_euclid cell_q;   cy = t div_euclid cell_q              // cy in [0, K / cell_q)
found = false
for i in -1 ..= 1, j in -1 ..= 1:
    gx = cx + i;  gy = cy + j                                       // gy may be -1 or K / cell_q (unwrapped geometry)
    wy = wrap(gy, K / cell_q)                                       // the draws are wrapped
    if draw16(presence, gx, wy) < presence_p16:
        jx = min(cell_q - 1, round_half_even(cell_q * draw16(jitter-x, gx, wy) / 65536))      // Wide<2>
        jy = min(cell_q - 1, round_half_even(cell_q * draw16(jitter-y, gx, wy) / 65536))      // Wide<2>
        centre_x = gx * cell_q + jx;   centre_y = gy * cell_q + jy                           // Wide<2>
        r = Spots:           r_min_q + round_half_even((r_max_q - r_min_q) * draw16(radius, gx, wy) / 65536)   // Wide<2>
            Foliage:         radius_q
        dx = m.s - centre_x;  dy = t - centre_y                       // Wide<2>; |dx|, |dy| <= 2 * cell_q
        if dx * dx + dy * dy <= r * r: found = true                   // Wide<2>
feature = found
```

The 3 by 3 search is complete: each centre lies inside its own cell and `r <= cell_q / 2`, so no spot two cells away
reaches the sample. The `Wide<2>` products are exact (`dx * dx` for `|dx| <= 2^24`, and `r * r` for `r <= 2^22`).

- **Scales:**

```text
row   = t div_euclid row_q                                          // in [0, K / row_q), an even count
shift = (row rem_euclid 2 == 1) ? cell_w_q / 2 : 0                  // integer division, rounded down
sx    = m.s + shift
x     = sx rem_euclid cell_w_q;   y = t rem_euclid row_q
edge  = min(x, cell_w_q - x, y, row_q - y)
feature = edge < edge_q
```

- **Bark:** `n = vnoise16(streak_seed, m.s, t, streak_q, tc_q, K)`; `feature = n > threshold_q16` (a strict comparison).

```text
vnoise16(seed, X, Y, CX, CY, K):                  // X, Y are i32; the Y lattice has K / CY cells in one circumference
  ix = X div_euclid CX;  fx = X rem_euclid CX
  iy = Y div_euclid CY;  fy = Y rem_euclid CY
  u = min(65535, round_half_even(fx * 65536 / CX))              // Wide<2> product and division
  v = min(65535, round_half_even(fy * 65536 / CY))
  su = min(65535, round_half_even(u * u * (196608 - 2 * u) / 2^32))   // smoothstep 3u^2 - 2u^3 in Q16, Wide<2>
  sv = min(65535, round_half_even(v * v * (196608 - 2 * v) / 2^32))
  n = K / CY                                                     // cells in one circumference
  c00 = draw16(seed, ix, wrap(iy, n));       c10 = draw16(seed, ix + 1, wrap(iy, n))
  c01 = draw16(seed, ix, wrap(iy + 1, n));   c11 = draw16(seed, ix + 1, wrap(iy + 1, n))
  a = c00 + round_half_even((c10 - c00) * su / 65536)
  b = c01 + round_half_even((c11 - c01) * su / 65536)
  return a + round_half_even((b - a) * sv / 65536)              // in [0, 65535]
```

```noema pattern.sample
def pattern.pack :: i32 -> i32 -> u64.
def pattern.draw16 :: seed -> i32 -> i32 -> u16.
def pattern.wrap :: i64 -> i64 -> i64.
def pattern.stripes :: i64 -> i64 -> i64 -> bool.
def pattern.scales :: i64 -> i64 -> i64 -> i64 -> i64 -> bool.
def pattern.smooth :: i64 -> i64.
def pattern.vnoise16 :: seed -> i32 -> i32 -> i64 -> i64 -> i64 -> i64.
pattern.as_u32(X) := (X >= 0 -> X ; X + 4294967296).
pattern.pack(Ix, Iy) := pattern.as_u32(Ix) \/ (pattern.as_u32(Iy) << 32).
pattern.draw16(Seed, Ix, Iy) := draw_u64(Seed, pattern.pack(Ix, Iy)) >> 48.
pattern.wrap(Iy, N) := int.rem_euclid(Iy, N).
pattern.stripes(C, PeriodQ, DutyQ) := int.rem_euclid(C, PeriodQ) < DutyQ.
pattern.scales(S, T, RowQ, CellWQ, EdgeQ) := int.min(int.min(int.rem_euclid(S + pattern.scales_shift(T, RowQ, CellWQ), CellWQ), CellWQ - int.rem_euclid(S + pattern.scales_shift(T, RowQ, CellWQ), CellWQ)), int.min(int.rem_euclid(T, RowQ), RowQ - int.rem_euclid(T, RowQ))) < EdgeQ.
pattern.scales_shift(T, RowQ, CellWQ) := (int.rem_euclid(int.div_euclid(T, RowQ), 2) == 1 -> CellWQ / 2 ; 0).
pattern.smooth(U) := int.min(65535, int.round_half_even_div(U * U * (196608 - 2 * U), 4294967296)).
pattern.vnoise16(Seed, X, Y, Cx, Cy, K) := pattern.vnoise_mix(Seed, int.div_euclid(X, Cx), int.div_euclid(Y, Cy), int.min(65535, int.round_half_even_div(int.rem_euclid(X, Cx) * 65536, Cx)), int.min(65535, int.round_half_even_div(int.rem_euclid(Y, Cy) * 65536, Cy)), K / Cy).
pattern.vnoise_mix(Seed, Ix, Iy, U, V, N) := pattern.vnoise_blend(pattern.smooth(V), pattern.vnoise_row(Seed, Ix, Iy, pattern.smooth(U), N), pattern.vnoise_row(Seed, Ix, Iy + 1, pattern.smooth(U), N)).
pattern.vnoise_row(Seed, Ix, Iy, Su, N) := pattern.vnoise_lerp(pattern.draw16(Seed, Ix, pattern.wrap(Iy, N)), pattern.draw16(Seed, Ix + 1, pattern.wrap(Iy, N)), Su).
pattern.vnoise_lerp(C0, C1, S) := C0 + int.round_half_even_div((C1 - C0) * S, 65536).
pattern.vnoise_blend(Sv, A, B) := A + int.round_half_even_div((B - A) * Sv, 65536).
```

The block is exact integer arithmetic with no wrap: the spec's `Wide<2>` products are the unbounded products of the grammar, and `int.round_half_even_div(A, B)` is the nearest integer to the rational `A / B`, a tie going to the even integer, for `B > 0` and `A` of either sign (the text writes it `round_half_even(A / B)`). `int.rem_euclid` and `int.div_euclid` are the Euclidean remainder (in `[0, N)`) and the floor quotient for `N > 0`. The `Bark` feature is `pattern.vnoise16(streak_seed, S, T, streak_q, tc_q, K) > threshold_q16`. The wrap of `T` with `K` and the search of `Spots` and `FoliageClusters` follow the text above; the 3 by 3 search is not repeated in a block.

The smoothstep has zero derivative at the cell borders, so the noise is continuous across them. Every lerp of two
values in `[0, 65535]` with a weight in `[0, 65535]` stays between its endpoints, so the result stays in `[0, 65535]`.

### Domain

The domain of `sample_pattern` is `|m.s| < 2^30` and `|m.t| < 2^30` (AC-ART-017.4). It bounds every lattice index,
every `Wide<2>` product of the table above, and the `i32` arithmetic of the Stripes, Scales and index computations.
The surface metric that `metric_fixed` produces already lies in this domain, so a value outside it is a defect of the
caller.

## State transitions

Materials and patterns are value state. `cmd:material.pattern_create` adds one entry;
`cmd:material.pattern_update` replaces its value; `cmd:material.pattern_remove` deletes it only when
no material refers to it (`err:material.pattern_in_use`). A material whose pattern is replaced keeps
its id and its reference, and the next render uses the new definition (`propagation.md`).

## Mathematical semantics

- A pattern is a function from surface-metric points to {-1, 0, +1}, deterministic for a given
  `(PatternKind, seed_key, polarity)`.
- A material's tone step is `clamp(band_step + delta + roughness_bonus, 0, len - 1)`
  (`pixel-rules.md`).

## Invariants

`requirements-materials.md`: INV-ART-005 (references resolve), INV-ART-006 (emissive exclusivity),
INV-ART-007 (pattern domain).

## Error behaviour

| Condition | Error |
|---|---|
| The ramp of a material is missing from the project art direction | `err:artdir.ramp_not_found` |
| A material or command names a missing pattern | `err:material.pattern_not_found` |
| A parameter is out of range | `err:material.pattern_invalid` |
| An emissive material has a pattern or `dither_allowed` | `err:material.emissive_invalid` |
| A metric coordinate fails the domain check | `err:material.pattern_domain` |
| A sampling grid has a non-finite origin or step, a zero step component, or a size outside 1 to 1024 | `err:material.grid_invalid` |
| A pattern would fail the minimum period for the value a command produces | `err:material.pattern_invalid` (path `patterns.<id>`) |
| A material or pattern name is malformed or taken | `err:material.name_invalid`, `err:material.name_taken` |

## Edge cases

- A material with `pattern = None` has delta 0 everywhere.
- `Spots` with `probability = 0` never produces a feature; with `probability = 1` every cell holds a
  spot candidate. Both are valid.
- `Stripes` with `duty` close to 1 is valid; the feature then covers almost all of each period.
- A negative `s` or `t` is valid for every kind; `floor` and `rem_euclid` handle it.

## Resource constraints

- Patterns per project: 1024 (REQ-ART-027). Materials per project: 4096.
- Evaluation: at most 9 presence tests and 9 spot tests for Spots and FoliageClusters; 4 lattice
  draws per value-noise evaluation; O(1) for Stripes and Scales. Evaluation does not allocate.
- Pattern bitmaps are not stored; each sample is computed.
- `qry:material.sample_pattern` accepts grids of at most 1024 by 1024 samples.

## Platform considerations

Pattern sampling is integer arithmetic: 32-bit words, with `Wide<2>` values (ADR-0425) for the products of the
table in `Algorithms`, and the SplitMix64 finalizer of contracts section 12 for the draws. Only `pattern_lattice`
uses `f64`, before the boundary. Output is bit-identical on native, on wasm32 and in WGSL (ADR-0016, ADR-0428).

## Security considerations

`seed_key` and `name` are validated against their character classes and are never used as paths.
Patterns are data, not code: no expression language exists.

## Interaction behaviour

The material editor shows a pattern on a sample surface by calling `qry:material.sample_pattern` over
a grid. The grid size is the editor's choice; the values are those of the canonical renderer.

## Testing requirements

TEST-ART-014 (seed derivation and lattice draws), TEST-ART-015 (per-kind fixtures), TEST-ART-016
(material and parameter validity), TEST-ART-030 (procedural texture), TEST-ART-031 (domain fuzzing).
See `testing.md`.

## Acceptance criteria

`requirements-materials.md`: REQ-ART-016, REQ-ART-017, REQ-ART-018 and REQ-ART-028.

## References

- Contracts section 12 (randomness; `Seed::derive`, `draw_u64`, `draw_unit_f64`): `spec/architecture/contracts.md`
- ADR-0008 (f64 numerics), ADR-0012 (counter-based randomness), ADR-0014 (no reference images), ADR-0400 (palette indices), ADR-0403 (procedural texture), ADR-0404 (constant pattern root): `spec/decisions/`
