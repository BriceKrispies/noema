# Palette tools: ramps, harmonisation, analysis, optimisation, compliance and colour cycling

Owner: RAS (namespace `palette`, already RAS's). Identifiers: REQ-RAS-110 to REQ-RAS-117, TEST-RAS-110 to TEST-RAS-117, INV-RAS-110 to INV-RAS-112. Decisions: ADR-1361, ADR-1362, ADR-1363. This file is the owner brief section 8 items "automatic palette ramp generation", "palette harmonisation", "palette analysis", "palette optimisation", "palette compliance validation" and "colour cycling animation". It extends `palette.md` (the palette value, `cmd:palette.*` and the index map), `colour-modes.md` (OKLab Q12, nearest colour) and `palette-criteria.md`; it defines no second palette type. Retro hardware limits are `hardware-profiles.md`; the colour reference of ART ramps (`type:ColorRamp`, the `artdir.ramp_*` commands) is a different object (a shading ramp of the art direction): a generated ramp can be offered to ART as a `cmd:artdir.ramp_create` payload, and the two are never merged.

Reference behaviour (own terms): Pro Motion NG and the reference editor's palette editors, Lospec-style hue-shifted ramps, the OKLab/OKLCH colour model; colour cycling as in Mark Ferrari's palette-cycled scenes.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ramp_steps_min` | `2` | colours | `REQ-RAS-110` |
| `limit.ramp_steps_max` | `16` | colours | `REQ-RAS-110` |
| `limit.palette_near_delta_max` | `4096` | Q12 squared-distance units, the ceiling of a "near duplicate" threshold | `REQ-RAS-113` |
| `limit.palette_report_examples_max` | `16` | pixel locations per violation | `REQ-RAS-115` |
| `limit.palette_cycles_max` | `16` | cycle ranges per sprite | `REQ-RAS-116` |
| `limit.palette_cycle_rate_max_mhz` | `120000` | millihertz (steps per 1000 seconds), 120 steps per second | `REQ-RAS-116` |
| `limit.palette_cycle_bake_frames_max` | `1024` | frames of one cycle bake | `REQ-RAS-117` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-RAS-110 | Ramp generation in OKLab with hue shifting |
| Requirement | REQ-RAS-111 | Ramp between two entries and ramp detection |
| Requirement | REQ-RAS-112 | Palette harmonisation |
| Requirement | REQ-RAS-113 | Palette analysis |
| Requirement | REQ-RAS-114 | Palette optimisation with pixel remapping |
| Requirement | REQ-RAS-115 | Palette compliance validation |
| Requirement | REQ-RAS-116 | Colour cycling ranges and their evaluation |
| Requirement | REQ-RAS-117 | Cycle preview and baking |
| Invariant | INV-RAS-110 | No tool of this file changes an entry that is not named by the call |
| Invariant | INV-RAS-111 | Optimisation changes no pixel's colour by more than the reported error |
| Invariant | INV-RAS-112 | A cycle is a pure function of the time |
| Command | `cmd:palette.ramp_generate`, `cmd:palette.harmonize`, `cmd:palette.optimize`, `cmd:palette.policy_set`, `cmd:palette.cycle_add`, `cmd:palette.cycle_set`, `cmd:palette.cycle_remove`, `cmd:palette.cycle_bake` | §5 |
| Query | `qry:palette.ramp_preview`, `qry:palette.harmonize_preview`, `qry:palette.analyze`, `qry:palette.optimize_plan`, `qry:palette.compliance`, `qry:palette.cycle_frame` | §6 |

## 2. Colour arithmetic of this file

1. A colour is handled as OKLab Q12 `[L, a, b]` (`colour-modes.md` §8.4); chroma and hue are derived: `C = sqrt(a*a + b*b)` in `f64` and `h = atan2(b, a)` through `libm` (`contracts.md` §10 rule 3), expressed in 1/1024 degree as `round_half_even(h * 180 / pi * 1024)` normalised to `0..368640`; a colour with `C` below 16 (Q12 units) has no hue and keeps hue 0 and is never rotated.
2. **Inverse.** `colour.from_oklab_q12([L, a, b])` returns an `Rgba8` with alpha 255 that is the result of the integer pipeline `lab -> l'm's' -> cubes -> linear rgb -> encode` of the inverse matrices in the same Q14 and Q12 form as §8.4 of `colour-modes.md` (each inverse matrix is the exact inverse of the forward matrix, evaluated in arbitrary precision and rounded half even, and is checked against that generation rule as AC-RAS-013.1 checks the forward ones; the cube of the Q15 value `l'` is `(l'^3 + 2^28) >> 29` in Q16), where the sRGB encode of a linear value `x` in Q16 is the smallest byte `v` with `LIN16[v] >= x` of the `LIN16` table of §8.4 (ties to the lower byte); the 27 colours obtained by adding -1, 0 or +1 to each channel (clamped to 0..255) are then compared by squared Q12 distance of `oklab` to `[L, a, b]`, and the nearest is returned, ties to the lowest packed `r * 65536 + g * 256 + b`. The refinement makes the result a pure function that does not depend on rounding order.
3. **Gamut fit.** `fit(L, a, b)` returns the colour of the largest scale `s` in `0..=4096` (Q12) such that the pre-clamp linear channels of `(L, s*a/4096, s*b/4096)` all lie in `[0, 32768]` (Q15), found by binary search over `s` in 12 steps; `fit` is applied before `from_oklab_q12` whenever a tool changes lightness, chroma or hue.
4. `delta2(p, q)` is the squared Q12 OKLab distance between two colours (`colour-modes.md` §8.5); `delta_e(p, q) = isqrt(delta2)` in Q12 units.

## 3. Data structures

### type:RampSpec

- **Owner:** RAS

```rust
pub struct RampSpec {
    pub steps: u8,                    // limit.ramp_steps_min..=limit.ramp_steps_max, including the base colour
    pub base_position: u8,            // 0..steps; where the base colour sits in the ramp (0 = darkest end)
    pub lightness_dark: Option<i32>,  // Q12 L of the dark end; None = max(0, L_base - 1434) (about -0.35)
    pub lightness_light: Option<i32>, // Q12 L of the light end; None = min(4096, L_base + 1229) (about +0.30)
    pub chroma_dark: i32,             // Q12 scale of the base chroma at the dark end, 0..=8192, default 3686 (0.90)
    pub chroma_light: i32,            // Q12 scale of the base chroma at the light end, 0..=8192, default 2867 (0.70)
    pub hue_shift_dark: i32,          // 1/1024 degree, -92160..=92160 (+-90 degrees), default 20480 (+20 degrees); positive turns toward larger hue angle
    pub hue_shift_light: i32,         // 1/1024 degree, default -15360 (-15 degrees)
    pub easing: RampEasing,           // Linear | EaseInOut (smoothstep 3t^2 - 2t^3 in Q16)
}
```

### type:RampPlacement

- **Owner:** RAS

```rust
pub enum RampPlacement {
    InsertAfter(PaletteIndex),       // the new entries follow that index; later entries shift up (the index map is returned)
    Append,                          // at the end
    Overwrite { first: PaletteIndex }, // replace `steps` consecutive entries starting at `first`; the base entry may be one of them
}
```

### type:HarmonyScheme

- **Owner:** RAS

```rust
pub enum HarmonyScheme {
    Analogous { spread_1024: i32 },         // sectors at hue 0 and +-spread (default 30 degrees)
    Complementary,                           // 0 and 180
    SplitComplementary { spread_1024: i32 }, // 0 and 180 +- spread
    Triadic,                                 // 0, 120, 240
    Tetradic,                                // 0, 90, 180, 270
    Monochrome,                              // 0 only
}
```

### type:PaletteReport

- **Owner:** RAS

```rust
pub struct PaletteReport {
    pub colours: u16,
    pub entries: Vec<EntryReport>,            // one per index, ascending
    pub exact_duplicates: Vec<Vec<PaletteIndex>>,       // groups of indices with equal rgba, each sorted, groups sorted by first index
    pub near_duplicates: Vec<(PaletteIndex, PaletteIndex, u32)>, // pairs with delta2 <= threshold, with delta2; sorted by (first, second)
    pub unused: Vec<PaletteIndex>,            // indices no pixel of the scope uses (empty when no scope was given)
    pub hue_histogram: [u16; 12],             // number of chromatic entries in each 30 degree sector from hue 0
    pub lightness: LightnessStats,            // min, max, median (Q12) of L over non-transparent entries
    pub chroma: ChromaStats,                  // min, max, mean of C (Q12), integer mean rounded half even
    pub ramps: Vec<DetectedRamp>,             // see §4 rule 6
    pub harmony: HarmonyFit,                  // best scheme and its mean hue error, §4 rule 4
    pub contrast: ContrastReport,             // darkest-lightest delta_e, number of entry pairs with delta_e under 410 (0.1 in Q12)
}
pub struct EntryReport { pub index: PaletteIndex, pub lab: [i32; 3], pub chroma: i32, pub hue_1024: Option<i32>, pub pixels: u64, pub cels: u32 }
```

### type:ComplianceRules

- **Owner:** RAS

```rust
pub struct ComplianceRules {
    pub max_colours: Option<u16>,                 // the palette has at most this many non-transparent entries
    pub palette_locked: bool,                     // every non-transparent pixel colour of Rgba and Grayscale cels equals an entry of the palette (indexed always holds)
    pub required: Vec<Rgba8>,                     // each colour must be an entry
    pub forbid_alpha: bool,                       // every entry and every pixel is fully opaque or fully transparent
    pub min_contrast: Vec<(PaletteIndex, PaletteIndex, u32)>, // delta_e of the pair must be at least the value (Q12)
    pub ramp_step: Option<(u32, u32)>,            // inside every detected ramp each step's delta_e is within (min, max) Q12
    pub hardware: Option<HardwareProfileRef>,     // hardware-profiles.md: the profile's palette, colour-depth and tile rules apply too
}
```

The rules are stored with the sprite as its palette policy (`Sprite.palette_policy: Option<ComplianceRules>`, request to PXL, row 11); an export profile can require a clean `qry:palette.compliance` (`export/` request row 12).

### type:CycleRange

- **Owner:** RAS

```rust
pub struct CycleRange {
    pub id: CycleId,                  // sprite-local counter, never reused
    pub name: Option<CycleName>,      // 1..=64 scalar values
    pub first: PaletteIndex,
    pub last: PaletteIndex,           // first < last
    pub direction: CycleDirection,    // Forward | Backward | PingPong
    pub rate_mhz: u32,                // steps per 1000 seconds, 0..=limit.palette_cycle_rate_max_mhz; 0 = stopped
    pub enabled: bool,
    pub phase: u32,                   // starting step, 0..len
}
```

### type:CycleDirection

- **Owner:** RAS

```rust
pub enum CycleDirection { Forward, Backward, PingPong }
```

### type:CycleName

- **Owner:** RAS

```rust
pub struct CycleName(pub SmolStr);   // 1..=64 Unicode scalar values, no control characters
```

### type:CycleId

- **Owner:** RAS

```rust
pub struct CycleId(pub u32);   // sprite-local counter, never reused
```

Stored as `Sprite.cycles: Vec<CycleRange>` (request to PXL, row 11), ascending by `id`; ranges must not overlap (`err:palette.cycle_overlap`). Cycling applies only to Indexed sprites (`err:palette.cycle_needs_indexed`) and never changes a pixel index or a palette entry: it changes which entry is shown for an index at a time.

## 4. Rules

1. **Ramp generation.** With the base colour `B` (OKLab `[Lb, ab, bb]`, chroma `Cb`, hue `hb`), `n = steps`, `p = base_position`, `t_i` the position of step `i`: for `i < p`, `t = (p - i) / p` (1 at the dark end, 0 at the base), the lightness is `L = Lb + (Ld - Lb) * e(t)` with `Ld` the dark end, the chroma scale `s = 1 + (chroma_dark/4096 - 1) * e(t)`, the hue offset `d = hue_shift_dark * e(t)`; for `i > p` the same with `t = (i - p) / (n - 1 - p)` and the light parameters; step `p` is `B` exactly. `e` is the easing in Q16. The colour is `fit(L, a', b')` with `(a', b')` the base chroma `Cb * s` at hue `hb + d` (computed with libm `cos`, `sin` on the radian angle, rounded half even to Q12), then `from_oklab_q12`. `base_position = 0` or `n - 1` yields a one-sided ramp. All arithmetic is in the rules of §2, so the ramp is a pure function of `(B, spec)`.
2. **Ramp between.** `RampBetween { a, b, steps }` interpolates linearly in OKLab Q12 with `round_half_even` per coordinate between the colours of `a` and `b` (exclusive of both when `include_ends` is false), then `from_oklab_q12`; it never shifts hue.
3. **Placement.** The generated colours take names `"<base name or index> ramp <k>"`. `InsertAfter` and `Append` respect `limit.palette_max_entries` (`err:palette.size_limit`) and return the `PaletteIndexMap` of the shifted entries, applied to all pixels and to every colour reference of the non-destructive state in the same transaction (the rule of `editor/non-destructive/fx-bake.md` §6); `Overwrite` changes entries only and so leaves pixels unchanged, which changes their appearance and is the user's explicit choice.
4. **Harmonisation.** For a scheme with sectors at hues `H_k` (relative to the anchor entry's hue `h0`: `H_k = h0 + offset_k`), each selected chromatic entry `e` with hue `he` finds the nearest sector by circular distance (ties to the smaller offset), and its new hue is `he + round_half_even((H_k - he) * strength / 4096)` with `strength` in `0..=4096` (Q12; 4096 snaps fully); lightness and chroma are unchanged, then `fit`, then `from_oklab_q12`. Entries without hue and the `protect` list are unchanged. `HarmonyFit` in the report is the scheme of `HarmonyScheme` (default spreads) with the smallest mean absolute hue distance of the chromatic entries to their nearest sector (ties to the declaration order of `HarmonyScheme`), and that mean in 1/1024 degree.
5. **Analysis.** `qry:palette.analyze` computes every field of `PaletteReport` from the palette (and, with a scope, from pixel counts through `qry:palette.usage`); it changes nothing and is a pure function. Near duplicates use the threshold given in the query (at most `limit.palette_near_delta_max`; default 64).
6. **Detected ramps.** A ramp is a maximal run of at least 3 entries, consecutive in the index order, whose `L` is strictly monotone (all increasing or all decreasing) and whose consecutive hue difference is at most 60 degrees (entries without hue pass); `DetectedRamp { first, last, direction, steps, mean_delta_e }`. A palette index belongs to at most one ramp: runs are taken in ascending order of first index, the longest first when two overlap, ties to the earlier.
7. **Optimisation.** `cmd:palette.optimize` computes a plan (`OptimizePlan`): (a) every unused index (when `remove_unused`) is removed; (b) exact duplicates merge into the lowest index; (c) while the palette has more than `max_colours` non-transparent entries, or two entries have `delta2 <= near_threshold`, the pair with the smallest `delta2` (ties to the lowest first index, then second) merges: the kept entry is the one with more pixels (ties to the lower index) and keeps its colour; `protect` indices are never removed and, when both of a pair are protected, the pair is skipped. The plan's `index_map` sends every removed index to its keeper; the command applies `cmd:palette.remove` semantics for each (`remap_to`), so the pixels change by the map and the `max_error` (the largest `delta_e` between a pixel's colour before and after, in Q12) is returned and shown before the command (`qry:palette.optimize_plan`). The command refuses when the result still exceeds `max_colours` because of protected entries (`err:palette.optimize_infeasible`).
8. **Compliance.** `qry:palette.compliance` evaluates each rule of `ComplianceRules` against the palette and the pixels of the scope in raster order and returns `ComplianceReport { passed: bool, results: Vec<RuleResult> }`; a failing rule lists its violations (an entry index, a pair, or a pixel position with the offending colour) with at most `limit.palette_report_examples_max` examples and the exact total count. The result is deterministic; no rule is approximate.
9. **Cycling.** For a range of `len = last - first + 1` entries, a time `t_us >= 0` and the range's `rate_mhz`, `steps = floor(t_us * rate_mhz / 1_000_000_000)` (integer arithmetic in `u128`) plus `phase`, and `k = steps mod len` for `Forward` and `Backward`, and for `PingPong` `r = steps mod (2 * len - 2)` with `k = r` if `r < len` else `2 * len - 2 - r` (with `len` of 2: period 2). The shown colour of index `i` in the range is the colour of entry `first + ((i - first - k) mod len)` for `Forward`, of `first + ((i - first + k) mod len)` for `Backward` (and for `PingPong` the `Forward` rule with that `k`); a disabled or stopped range has `k = 0`. Indices outside every range show their own entry. The time `t_us` is the playback time of the viewport or of the exporter (`animation/time.md`), never the wall clock of the evaluation (INV-RAS-112).
10. **Cycle preview and bake.** `qry:palette.cycle_frame` flattens the frame (indices) and maps each index through the shown colour at `t_us`. `cmd:palette.cycle_bake` creates `frames` new frames after the last frame (or replaces nothing), whose cels are the source frame's cels with each index rewritten to the shown index (`i -> first + ((i - first - k) mod len)` for the sample time of the frame), so the sprite plays the cycle as ordinary frames; the loop length with `AutoLoop` is the least common multiple of the periods of the enabled ranges in steps at the frame rate, refused when it exceeds `limit.palette_cycle_bake_frames_max`.
11. **Export.** A format that cannot hold cycle data (GIF, PNG sheets) exports the sprite at one time or baked frames, as chosen in the export profile, and reports the dropped cycle ranges in the loss list (`export/` request row 13); the classic sprite format keeps the ranges in user data.

## 5. Commands

### cmd:palette.ramp_generate — Generate a hue-shifted ramp

- **Satisfies:** REQ-RAS-110, REQ-RAS-111
- **Payload:** `PaletteRampGenerate { target: PaletteTarget, base: PaletteIndex, spec: RampSpec, placement: RampPlacement }`
- **Result:** `RampReceipt { first: PaletteIndex, indices: Vec<PaletteIndex>, index_map: PaletteIndexMap }`.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range, err:palette.invalid_ramp, err:palette.size_limit, err:palette.locked
- **Undo:** One entry (the palette and the remapped pixels).
- **Surfaces:** `ui:panel.palette_tools` "Generate ramp"; MCP `palette_ramp_generate`; CLI `eidovra palette ramp`.

### cmd:palette.harmonize — Harmonise entries to a scheme

- **Satisfies:** REQ-RAS-112
- **Payload:** `PaletteHarmonize { target: PaletteTarget, scheme: HarmonyScheme, anchor: PaletteIndex, entries: Option<Vec<PaletteIndex>>, strength: i32, protect: Vec<PaletteIndex> }`
- **Result:** `HarmonizeReceipt { changed: Vec<PaletteIndex>, max_delta_e: u32 }`.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range, err:palette.invalid_strength, err:palette.anchor_achromatic, err:palette.locked
- **Undo:** One entry (entries only; no pixel changes).
- **Surfaces:** `ui:panel.palette_tools` "Harmonise"; MCP `palette_harmonize`; CLI `eidovra palette harmonize`.

### cmd:palette.optimize — Merge and remove entries

- **Satisfies:** REQ-RAS-114
- **Payload:** `PaletteOptimize { target: PaletteTarget, max_colours: Option<u16>, near_threshold: u32, remove_unused: bool, protect: Vec<PaletteIndex>, max_error_accepted: u32 }`
- **Result:** `OptimizeReceipt { removed: Vec<PaletteIndex>, index_map: PaletteIndexMap, max_error: u32, pixels_changed: u64 }`.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range, err:palette.optimize_infeasible, err:palette.error_too_large, err:palette.locked
- **Undo:** One entry (palette, pixels and non-destructive references).
- **Surfaces:** `ui:panel.palette_tools` "Optimise" (after the plan is shown); MCP `palette_optimize`; CLI `eidovra palette optimize`.

Rules: when the plan's `max_error` exceeds `max_error_accepted` the command refuses with `err:palette.error_too_large` (details `max_error`) and changes nothing; the UI passes the value the user accepted after seeing `qry:palette.optimize_plan`.

### cmd:palette.policy_set — Store the compliance rules

- **Satisfies:** REQ-RAS-115
- **Payload:** `PalettePolicySet { document: Id<Document>, sprite: Id<Sprite>, rules: Option<ComplianceRules> }`
- **Result:** `PolicyReceipt { rules: Option<ComplianceRules> }`.
- **Errors:** err:sprite.not_found, err:palette.invalid_rules
- **Undo:** One entry.
- **Surfaces:** `ui:panel.palette_compliance` rule editor; MCP `palette_policy_set`; CLI `eidovra palette policy`.

### cmd:palette.cycle_add — Add a cycle range

- **Satisfies:** REQ-RAS-116
- **Payload:** `PaletteCycleAdd { document: Id<Document>, sprite: Id<Sprite>, first: PaletteIndex, last: PaletteIndex, direction: CycleDirection, rate_mhz: u32, name: Option<CycleName> }`
- **Result:** `CycleReceipt { cycle: CycleId }`.
- **Errors:** err:sprite.not_found, err:palette.index_out_of_range, err:palette.cycle_invalid, err:palette.cycle_overlap, err:palette.cycle_limit, err:palette.cycle_needs_indexed
- **Undo:** One entry.
- **Surfaces:** `ui:panel.palette_cycling` "Add range"; MCP `palette_cycle_add`; CLI `eidovra palette cycle add`.

### cmd:palette.cycle_set — Change a cycle range

- **Satisfies:** REQ-RAS-116
- **Payload:** `PaletteCycleSet { document: Id<Document>, sprite: Id<Sprite>, cycle: CycleId, first: Option<PaletteIndex>, last: Option<PaletteIndex>, direction: Option<CycleDirection>, rate_mhz: Option<u32>, enabled: Option<bool>, phase: Option<u32>, name: Option<Option<CycleName>> }`
- **Result:** `CycleReceipt`.
- **Errors:** err:sprite.not_found, err:palette.cycle_not_found, err:palette.index_out_of_range, err:palette.cycle_invalid, err:palette.cycle_overlap
- **Undo:** One entry (drags coalesce).
- **Surfaces:** `ui:panel.palette_cycling` fields; MCP `palette_cycle_set`; CLI `eidovra palette cycle set`.

### cmd:palette.cycle_remove — Remove a cycle range

- **Satisfies:** REQ-RAS-116
- **Payload:** `PaletteCycleRemove { document: Id<Document>, sprite: Id<Sprite>, cycle: CycleId }`
- **Result:** `CycleReceipt`.
- **Errors:** err:sprite.not_found, err:palette.cycle_not_found
- **Undo:** One entry.
- **Surfaces:** `ui:panel.palette_cycling` "Remove"; MCP `palette_cycle_remove`; CLI `eidovra palette cycle remove`.

### cmd:palette.cycle_bake — Bake the cycle into frames

- **Satisfies:** REQ-RAS-117
- **Payload:** `PaletteCycleBake { document: Id<Document>, sprite: Id<Sprite>, source_frame: Id<Frame>, frames: CycleBakeFrames, frame_duration_ms: u32 }`; `CycleBakeFrames` is `Count(u32)` or `AutoLoop`.
- **Result:** `CycleBakeReceipt { first: Id<Frame>, count: u32 }`.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:palette.cycle_needs_indexed, err:palette.cycle_none, err:palette.cycle_bake_too_long, err:validate.id_exhausted
- **Undo:** One entry (the new frames are removed).
- **Surfaces:** `ui:panel.palette_cycling` "Bake to frames"; MCP `palette_cycle_bake`; CLI `eidovra palette cycle bake`.

## 6. Queries

### qry:palette.ramp_preview — Preview a ramp

- **Satisfies:** REQ-RAS-110, REQ-RAS-111
- **Parameters:** `{ target: PaletteTarget, base: PaletteIndex, spec: RampSpec }` or `{ target: PaletteTarget, between: (PaletteIndex, PaletteIndex), steps: u8, include_ends: bool }`
- **Result:** `Vec<Rgba8>` of the colours `cmd:palette.ramp_generate` would add, in order, and for each its `delta_e` to the previous one.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range, err:palette.invalid_ramp

### qry:palette.harmonize_preview — Preview a harmonisation

- **Satisfies:** REQ-RAS-112
- **Parameters:** the payload of `cmd:palette.harmonize`.
- **Result:** `Vec<(PaletteIndex, Rgba8, Rgba8)>` index, before, after, for every changed entry.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range, err:palette.invalid_strength, err:palette.anchor_achromatic

### qry:palette.analyze — Analyse a palette

- **Satisfies:** REQ-RAS-113
- **Parameters:** `{ target: PaletteTarget, scope: Option<OpScope>, near_threshold: u32 }`
- **Result:** `PaletteReport`.
- **Errors:** err:palette.not_found, err:palette.invalid_threshold

### qry:palette.optimize_plan — Plan an optimisation

- **Satisfies:** REQ-RAS-114
- **Parameters:** the payload of `cmd:palette.optimize`.
- **Result:** `OptimizePlan { removed: Vec<PaletteIndex>, index_map: PaletteIndexMap, max_error: u32, pixels_changed: u64, resulting_colours: u16, feasible: bool }`.
- **Errors:** err:palette.not_found, err:palette.index_out_of_range

### qry:palette.compliance — Validate against the rules

- **Satisfies:** REQ-RAS-115
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, rules: Option<ComplianceRules>, scope: Option<OpScope> }`; `None` rules uses the sprite's stored policy.
- **Result:** `ComplianceReport`.
- **Errors:** err:sprite.not_found, err:palette.invalid_rules, err:palette.no_policy

### qry:palette.cycle_frame — The frame as shown at a time

- **Satisfies:** REQ-RAS-117
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, time_us: i64 }`
- **Result:** `PixelBuffer` in Rgba mode, the flatten of the frame with the cycle mapping of §4 rule 9 at `time_us`.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:palette.cycle_needs_indexed, err:palette.cycle_time_invalid

## 7. Requirements

### REQ-RAS-110 — Ramp generation
- **Statement:** `cmd:palette.ramp_generate` follows §4 rule 1: the ramp is a pure function of the base colour and the spec, contains the base colour at `base_position` exactly, is monotone in lightness from the dark end to the light end, has every colour inside the sRGB gamut, and is placed by §4 rule 3.
- **Priority:** must

#### AC-RAS-110.1 — Reference ramp
- **Criterion:** For 1,000 random base colours and specs, the generated colours equal an independent integer reference of §4 rule 1 (including `fit` and `from_oklab_q12`), the colour at `base_position` equals the base, the lightness of the ramp's colours is non-decreasing with the index when `lightness_dark <= lightness_light`, and generation twice gives equal results. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_ramp_case,
        holds(palette.ramp_colours(C) == palette.reference_ramp_colours(C)) & holds(palette.ramp_base_exact(C)) & holds(palette.ramp_lightness_monotone(C))).
evidence := sampled(gen.PaletteRampCase, 1000).
```

#### AC-RAS-110.2 — Inverse conversion
- **Criterion:** For every one of the 16,777,216 opaque colours, `from_oklab_q12(oklab(c))` equals `c`; for 100,000 random Q12 triples, the result's `oklab` is at the minimum squared distance among the 27-colour neighbourhood and the lowest packed value on ties.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, rgb888, holds(colour.from_oklab_q12(colour.oklab(C)) == C)).
evidence := exhaustive.
```

#### AC-RAS-110.3 — Placement and limits
- **Criterion:** `InsertAfter(i)` places the `steps` colours at `i+1..i+steps` and returns an index map that sends each old index above `i` up by `steps`, applied to every pixel; `Overwrite` leaves every pixel index unchanged; a result over 256 entries is `err:palette.size_limit` and changes nothing; `steps` outside 2..=16 is `err:palette.invalid_ramp`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_ramp_placement_case,
        holds(palette.placement_indices(C) == palette.reference_placement_indices(C)) & holds(palette.placement_pixels_equal_map(C)) & holds(palette.refusals_change_nothing(C))).
evidence := sampled(gen.PaletteRampPlacementCase, 500).
```

### REQ-RAS-111 — Ramps between colours and ramp detection
- **Statement:** `RampBetween` interpolates in OKLab Q12 per §4 rule 2; detected ramps follow §4 rule 6.
- **Priority:** must

#### AC-RAS-111.1 — Between and detection
- **Criterion:** For 500 random pairs and step counts, the colours equal the reference; the first and last equal the ends when `include_ends`; for 300 random palettes the detected ramps equal the reference partition and no index lies in two ramps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_ramp_case,
        holds(palette.between_colours(C) == palette.reference_between_colours(C)) & holds(palette.detected_ramps(C) == palette.reference_detected_ramps(C)) & holds(palette.ramps_disjoint(C))).
evidence := sampled(gen.PaletteRampCase, 500).
```

### REQ-RAS-112 — Harmonisation
- **Statement:** `cmd:palette.harmonize` follows §4 rule 4: chromatic selected entries move toward the nearest sector of the scheme by the strength, lightness and chroma are kept (before gamut fit), achromatic and protected entries and entries outside the selection are unchanged, and strength 0 changes nothing.
- **Priority:** must

#### AC-RAS-112.1 — Reference harmonisation
- **Criterion:** For 500 random palettes, schemes, anchors and strengths, the new colours equal the reference; entries outside the selection or in `protect` or achromatic (chroma below 16) are bit-identical; strength 0 gives an identical palette; at strength 4096 the mean hue distance of the changed entries to their sectors is at most 2 degrees plus the effect of the gamut fit (checked as the hue of the result before `from_oklab_q12` rounding).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_harmonize_case,
        holds(palette.harmonized(C) == palette.reference_harmonized(C)) & holds(palette.unselected_unchanged(C)) & holds(palette.strength_zero_identity(C))).
evidence := sampled(gen.PaletteHarmonizeCase, 500).
```

#### AC-RAS-112.2 — No pixel changes
- **Criterion:** After `cmd:palette.harmonize` the pixel buffers of every cel are bit-identical, and undo restores the previous palette exactly.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_harmonize_case,
        holds(palette.pixels_hash_after(C) == palette.pixels_hash_before(C)) & holds(palette.undo_restores(C))).
evidence := sampled(gen.PaletteHarmonizeCase, 200).
```

### REQ-RAS-113 — Palette analysis
- **Statement:** `qry:palette.analyze` returns every field of `PaletteReport` as a pure function of the palette, the optional pixel scope and the threshold, and changes nothing.
- **Priority:** must

#### AC-RAS-113.1 — Report equals the reference
- **Criterion:** For 500 random palettes (1 to 256 entries, with duplicates and transparent entries) and random sprites, every field equals an independent reference; the sum of `hue_histogram` equals the number of chromatic entries; `unused` equals the indices whose `pixels` count is 0; the query leaves the document hash unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_analysis_case,
        holds(palette.report(C) == palette.reference_report(C)) & holds(palette.histogram_total(C) == palette.chromatic_count(C)) & holds(palette.document_unchanged(C))).
evidence := sampled(gen.PaletteAnalysisCase, 500).
```

### REQ-RAS-114 — Palette optimisation
- **Statement:** `cmd:palette.optimize` follows §4 rule 7: the plan is a pure function; the result has no unused entries (when asked), no exact duplicates, at most `max_colours` entries when feasible; every pixel's colour moves by at most the reported `max_error`; protected entries survive; the pixels, and the non-destructive references, are remapped in the same transaction.
- **Priority:** must

#### AC-RAS-114.1 — Plan and result
- **Criterion:** For 500 random indexed sprites and options, the plan's removed set and index map equal the reference; applying the command makes `pixels_changed` equal the number of pixels whose index is in the map's domain; the largest `delta_e` between each pixel's colour before and after equals `max_error`; protected indices are not removed; an infeasible request is `err:palette.optimize_infeasible` and a plan whose error exceeds `max_error_accepted` is `err:palette.error_too_large`, both changing nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_optimize_case,
        holds(palette.optimize_plan(C) == palette.reference_optimize_plan(C)) & holds(palette.pixels_changed(C) == palette.reference_pixels_changed(C))
        & holds(palette.measured_max_error(C) == palette.reported_max_error(C)) & holds(palette.protected_survive(C)) & holds(palette.refusals_change_nothing(C))).
evidence := sampled(gen.PaletteOptimizeCase, 500).
```

#### AC-RAS-114.2 — Undo and idempotence
- **Criterion:** One undo restores the palette, every pixel and every non-destructive colour reference; running the command a second time with the same options removes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_optimize_case,
        holds(palette.undo_restores_all(C)) & holds(palette.second_run_removed(C) == [])).
evidence := sampled(gen.PaletteOptimizeCase, 300).
```

### REQ-RAS-115 — Palette compliance validation
- **Statement:** `qry:palette.compliance` evaluates every rule of §4 rule 8 exactly, lists at most `limit.palette_report_examples_max` examples and the exact total of each violation, never approximates, and combines with a hardware profile when one is named; the stored policy round-trips.
- **Priority:** must

#### AC-RAS-115.1 — Rules equal the reference
- **Criterion:** For 500 random sprites in each colour mode and random rules, each `RuleResult` equals the reference, the totals equal the exact counts, the examples are the first violations in raster order, and `passed` equals the conjunction of the rules.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_compliance_case,
        holds(palette.compliance(C) == palette.reference_compliance(C))).
evidence := sampled(gen.PaletteComplianceCase, 500).
```

#### AC-RAS-115.2 — Policy storage
- **Criterion:** `cmd:palette.policy_set` followed by `qry:palette.compliance` with no rules equals the query with the same rules given explicitly; setting `None` and querying is `err:palette.no_policy`; undo restores the previous policy.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(palette.stored_policy_equals_explicit()) & holds(palette.no_policy_code() == Err("palette.no_policy")) & holds(palette.policy_undo_restores()).
evidence := [concrete, concrete, concrete].
```

### REQ-RAS-116 — Colour cycling ranges
- **Statement:** Cycle ranges are stored on indexed sprites, disjoint, bounded by `limit.palette_cycles_max`; the shown colour of an index at a time follows §4 rule 9; cycling changes no index and no entry; it is a pure function of the time and the ranges.
- **Priority:** must

#### AC-RAS-116.1 — Shown colour
- **Criterion:** For 1,000 random ranges (`Forward`, `Backward`, `PingPong`; lengths 2 to 64; phases; rates 0 to 120000 mHz) and times 0 to 10^10 microseconds, the shown colour of every index equals the reference of §4 rule 9; at rate 0 or disabled it is the entry itself; the shown map is a permutation of the range's entries for `Forward` and `Backward`; one full period later it repeats.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_cycle_case,
        holds(palette.shown_map(C) == palette.reference_shown_map(C)) & holds(palette.stopped_is_identity(C)) & holds(palette.shown_is_permutation(C)) & holds(palette.periodic(C))).
evidence := sampled(gen.PaletteCycleCase, 1000).
```

#### AC-RAS-116.2 — Constraints
- **Criterion:** Overlapping ranges are `err:palette.cycle_overlap`; `first >= last` or a rate above the limit is `err:palette.cycle_invalid`; the 17th range is `err:palette.cycle_limit`; an Rgba sprite is `err:palette.cycle_needs_indexed`; nothing changes; pixels and palette are bit-identical after any sequence of cycle commands.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ras.palette_cycle_sequence,
        holds(palette.cycle_refusals(S) == palette.expected_cycle_refusals(S)) & holds(palette.pixels_and_palette_hash_after(S) == palette.pixels_and_palette_hash_before(S))).
evidence := sampled(gen.PaletteCycleSequence, 300).
```

### REQ-RAS-117 — Cycle preview and baking
- **Statement:** `qry:palette.cycle_frame` shows the frame at a time; `cmd:palette.cycle_bake` writes frames whose cels hold the rewritten indices of the shown mapping at each frame time, so that playing them equals the cycle; `AutoLoop` covers the least common multiple of the periods.
- **Priority:** must

#### AC-RAS-117.1 — Baked frames equal the preview
- **Criterion:** For 300 random indexed sprites with 1 to 4 ranges, the flatten of each baked frame in Rgba equals `qry:palette.cycle_frame` at the frame's time; the `AutoLoop` count equals the reference least common multiple, the last frame's mapping at one more step equals the first's, and a count above 1,024 is `err:palette.cycle_bake_too_long` with no change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.palette_cycle_bake_case,
        holds(palette.baked_frame_hashes(C) == palette.preview_frame_hashes(C)) & holds(palette.auto_loop_count(C) == palette.reference_loop_count(C)) & holds(palette.loop_closes(C))).
evidence := sampled(gen.PaletteCycleBakeCase, 300).
```

### INV-RAS-110 — No tool changes an entry it does not name
- **Statement:** After `cmd:palette.ramp_generate` (outside the placed range), `cmd:palette.harmonize` (outside the selection) and `cmd:palette.optimize` (kept entries), every other entry keeps its colour and name.
- **Verification:** property

### INV-RAS-111 — Optimisation error is bounded by the report
- **Statement:** For every pixel changed by `cmd:palette.optimize`, the `delta_e` between its colour before and after is at most the returned `max_error`.
- **Verification:** property

### INV-RAS-112 — A cycle is a pure function of the time
- **Statement:** The shown colour of an index is a function of the palette, the ranges and the time argument only.
- **Verification:** property

## Tests

### TEST-RAS-110 — Ramps
- **Verifies:** AC-RAS-110.1, AC-RAS-110.2, AC-RAS-110.3, AC-RAS-111.1, INV-RAS-110
- **Method:** property tests against an independent integer reference; an exhaustive test of the inverse over all colours.

### TEST-RAS-112 — Harmonisation
- **Verifies:** AC-RAS-112.1, AC-RAS-112.2
- **Method:** property tests.

### TEST-RAS-113 — Analysis
- **Verifies:** AC-RAS-113.1
- **Method:** property test.

### TEST-RAS-114 — Optimisation
- **Verifies:** AC-RAS-114.1, AC-RAS-114.2, INV-RAS-111
- **Method:** property tests with an independent measure of the pixel error.

### TEST-RAS-115 — Compliance
- **Verifies:** AC-RAS-115.1, AC-RAS-115.2
- **Method:** property and unit tests.

### TEST-RAS-116 — Cycling
- **Verifies:** AC-RAS-116.1, AC-RAS-116.2, INV-RAS-112
- **Method:** property tests.

### TEST-RAS-117 — Cycle bake
- **Verifies:** AC-RAS-117.1
- **Method:** property test.

## Terms

- **Hue-shifted ramp** (`term:hue-shifted-ramp`): A ramp whose darker colours turn toward one hue and whose lighter colours toward another while the lightness changes, generated in OKLab.
- **Colour cycling** (`term:colour-cycling`): The display of the colours of a palette range rotated through its indices as a function of time, without changing any pixel or entry.

## Generated cases of the criteria

### type:RasPaletteRampCase

- **Owner:** RAS

```rust
pub struct RasPaletteRampCase { pub palette: Palette, pub base: PaletteIndex, pub spec: RampSpec, pub between: (PaletteIndex, PaletteIndex), pub steps: u8, pub include_ends: bool }
```

### type:RasPaletteRampPlacementCase

- **Owner:** RAS

```rust
pub struct RasPaletteRampPlacementCase { pub sprite: Id<Sprite>, pub base: PaletteIndex, pub spec: RampSpec, pub placement: RampPlacement }
```

### type:RasPaletteHarmonizeCase

- **Owner:** RAS

```rust
pub struct RasPaletteHarmonizeCase { pub sprite: Id<Sprite>, pub scheme: HarmonyScheme, pub anchor: PaletteIndex, pub entries: Option<Vec<PaletteIndex>>, pub strength: i32, pub protect: Vec<PaletteIndex> }
```

### type:RasPaletteAnalysisCase

- **Owner:** RAS

```rust
pub struct RasPaletteAnalysisCase { pub sprite: Id<Sprite>, pub scope: Option<OpScope>, pub near_threshold: u32 }
```

### type:RasPaletteOptimizeCase

- **Owner:** RAS

```rust
pub struct RasPaletteOptimizeCase { pub sprite: Id<Sprite>, pub max_colours: Option<u16>, pub near_threshold: u32, pub remove_unused: bool, pub protect: Vec<PaletteIndex>, pub max_error_accepted: u32 }
```

### type:RasPaletteComplianceCase

- **Owner:** RAS

```rust
pub struct RasPaletteComplianceCase { pub sprite: Id<Sprite>, pub rules: ComplianceRules, pub scope: Option<OpScope> }
```

### type:RasPaletteCycleCase

- **Owner:** RAS

```rust
pub struct RasPaletteCycleCase { pub palette: Palette, pub ranges: Vec<CycleRange>, pub time_us: i64 }
```

### type:RasPaletteCycleSequence

- **Owner:** RAS

```rust
pub struct RasPaletteCycleSequence { pub sprite: Id<Sprite>, pub commands: Vec<CycleCommand> }
```

### type:RasPaletteCycleBakeCase

- **Owner:** RAS

```rust
pub struct RasPaletteCycleBakeCase { pub sprite: Id<Sprite>, pub source_frame: Id<Frame>, pub frames: CycleBakeFrames, pub frame_duration_ms: u32 }
```
