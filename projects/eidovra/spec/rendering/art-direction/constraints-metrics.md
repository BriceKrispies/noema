# Visual constraints, request checks and validation metrics

This file defines the objective constraints an art direction imposes on rendered output, the exact
algorithm that measures each one, the request checks that depend on scale and not on the drawn pixels,
the report that carries the results, and the rule for the subjective judgement that remains. The
measures run on the canonical renderer's output (`ShadeBuffer`) at zoom 1, never on the GPU preview
(contracts section 13). Every measure is a deterministic function of the buffer, the `CheckContext`
and the thresholds in `VisualConstraints` (`model.md`). Requirements are in
`requirements-constraints.md` (REQ-ART-020 to REQ-ART-025).

## Measured input

### type:ShadeBuffer

- **Owner:** ART

```rust
pub struct ShadeBuffer {
    pub width: u32,                    // output pixels at zoom 1, 1 ..= 16384
    pub height: u32,                   // output pixels at zoom 1, 1 ..= 16384
    pub input: Vec<ShadeInput>,        // row-major, len = width * height
    pub output: Vec<ArtPixel>,         // row-major, same length; output[i] is the result for input[i]
}
```

The canonical renderer constructs a buffer for one render request at zoom 1 (ADR-0421, ADR-0422).
The length invariant is `input.len() == output.len() == width * height` (INV-ART-008), and
`width * height <= 4194304` (AC-ART-027.3). A buffer is immutable once built. A `ShadeInput` is at most
128 bytes and an `ArtPixel` at most 5 bytes (AC-ART-027.3), so a buffer at the pixel limit holds at
most 532 MiB of per-pixel data (`4194304 * 133` bytes, AC-ART-027.3), within the 4 GiB address space of wasm32.

### type:MaterialCheckInfo

- **Owner:** ART

```rust
pub struct MaterialCheckInfo {
    pub family: MaterialFamily,         // family of the material, for the excluded-family rule
    pub outline_colour: PaletteIndex,   // the colour the outline rule gives this material (pixel-rules.md)
}
```

### type:CheckContext

- **Owner:** ART

```rust
pub struct CheckContext {
    pub palette_len: u16,                                  // 1 ..= 256; the valid index range is 0 .. palette_len
    pub outline_mode: OutlineMode,                         // from the effective OutlinePolicy
    pub excluded_families: Vec<MaterialFamily>,            // OutlinePolicy::excluded_families
    pub pixels_per_metre: f64,                             // from the effective ArtDirection
    pub reference_height_m: f64,                           // CharacterScale::reference_height_m
    pub min_environment_ratio: f64,                        // CharacterScale::min_environment_ratio
    pub dither_max_window_density: f64,                    // DitherPattern::max_window_density of the effective art direction, in [0.0, 0.5]
    pub character_assets: Vec<Id<Asset>>,                  // assets carrying the tag `character` in the render request
    pub landmark_assets: Vec<Id<Asset>>,                   // assets carrying the tag `landmark` in the render request
    pub materials: OrdMap<Id<Material>, MaterialCheckInfo>, // one entry for every material drawn in the buffer
    pub pattern_lengths_m: Vec<f64>,                       // pattern_repeat_m of every pattern drawn, in metres
    pub art_direction_hash: ContentHash,
    pub render_hash: ContentHash,
}
```

`materials` contains every material that appears in `input`; a buffer that names a material missing
from `materials` is refused with `ArtDirError::BufferMismatch`. The render request builds the context
from the effective art direction, from the material libraries and from the asset tags, so the check is
a pure function of its inputs. The zoom is not a field: every check is defined at zoom 1 (ADR-0421).

`dither_max_window_density` is the per-window bound of `DitherPattern` (`pixel-rules.md`). It is a field of this
context, not of `VisualConstraints`, so `check_constraints(c, buf, ctx)` has every input of the dither-density
measure. The `ArtConstraintCheck` job takes this `CheckContext` as its input (`architecture/effects-jobs.md`), so the
bound travels with the job and needs no further input (DEF-ART-R7-241).

### Neighbourhoods and components

- `N4(p)`: the four orthogonal neighbours of `p` inside the buffer.
- `N8(p)`: the eight neighbours of `p` inside the buffer.
- `covered(p)`: `input[p].covered`.
- A **component** is a maximal set of covered pixels connected through `N4` that all have the same
  `output[p].index`.

## Measures

Each measure produces one `ConstraintResult` with `measured`, `threshold`, `pass` and `locations`.

### palette-conformance

Every covered pixel's index must be a valid index of the palette. The measure is
`V1 = count(covered p with index >= palette_len)`. It passes when `V1 == 0`. The RGBA export form of
the same pixels must equal the palette entry exactly, with alpha 255; the export owner checks this
with the same count (`export/`). The threshold is 0.

### colours-per-asset

For each asset `a`, let `C(a)` be the set of distinct indices of covered pixels whose
`input.asset == Some(a)`. It passes when `max over a of |C(a)| <= max_colours_per_asset`. The
measured value is that maximum. The brief's per-sprite limit is this measure: a render binding
produces one sprite per asset view (contracts section 3.1), so the colours of one asset in one render
request are the colours of one sprite.

### small-features

A component `K` is **exempt** when it touches the buffer border, or when every pixel of `K` is
dithered or outlined. For the others, a component with `|K| < min_feature_area_px` is a small
feature. Measure `F = (sum of |K| over small features) / covered_count`, or 0 when there is no covered
pixel. It passes when `F <= max_small_feature_fraction`.

### orphan-pixels

A covered pixel `p` is an **orphan** when it is not dithered, not outlined, and no pixel of `N8(p)`
has the same index. `O = orphan_count / covered_count`, or 0 when there is no covered pixel. It passes
when `O <= max_orphan_fraction`.

### outline-continuity

Let `B` be the covered pixels `p` with `input[p].material == Some(m)` that have an `N4` neighbour that is
uncovered or outside the buffer, excluding pixels whose family `materials[m].family` is in `excluded_families`.
A covered pixel with no material is not in `B`: the outline pass never outlines it (AC-ART-012.1), so the
silhouette it forms is not a continuity case. For `p` in `B`, `outline_colour(p) = materials[m].outline_colour`
is total, because `materials` holds every material of the buffer (`BufferMismatch` otherwise). Measure
`K = |{p in B: outlined(p) and index(p) == outline_colour(p)}| / |B|`, with `K = 1` when `B` is empty.
It passes when `K >= min_outline_continuity`. When `outline_mode` is `Off` the measure passes by
definition and its measured value is 1.

### banding

A **banding pair** is an unordered pair `{p, q}` of 4-adjacent covered pixels with the same
`input.material` and the same `input.asset`, where neither pixel is dithered or outlined. A pair is a
violation when `|band(p) - band(q)| > 1`. Measure `Bd = violations / pairs`, or 0 when there are no
pairs. It passes when `Bd <= max_banding_fraction`.

### dither-density

The windows are the 8 by 8 blocks anchored at multiples of 8, clipped to the buffer. For each window
`w`, `d_w` is the number of covered dithered pixels in `w`. Each window must satisfy
`d_w <= floor(ctx.dither_max_window_density * 64)`, where `dither_max_window_density` is the `max_window_density` of
`DitherPattern` carried by `CheckContext`. The fixture `dither-window-only` of `fixtures.md` fails only this condition. The global measure is `G = sum of d_w / covered_count`, or 0
when there is no covered pixel, and it must satisfy `G <= max_global_dither_fraction`. Both
conditions must hold. The measured value is `G`.

### silhouette-readability

Let `S` be the set of covered pixels, and pad the buffer with uncovered pixels so that both sides are
multiples of 4.

- Half scale: `H2(x, y)` is true when at least 2 of the 4 covered pixels of the 2 by 2 block at
  `(2x, 2y)` are covered. `U2(x, y) = H2(floor(x / 2), floor(y / 2))` is the nearest-neighbour
  upsample. `IoU2 = |S and U2| / |S or U2|` over the padded grid, with `IoU2 = 1` when the union is
  empty. It passes when `IoU2 >= min_readability_half`.
- Quarter scale: `H4(x, y)` is true when at least 8 of the 16 covered pixels of the 4 by 4 block at
  `(4x, 4y)` are covered. `U4` is the nearest-neighbour upsample by 4. `IoU4` is defined as above. It
  passes when `IoU4 >= min_readability_quarter`.

The counts are integers. The only division is the final ratio, and the comparison is performed as
`intersection >= threshold * union` in `f64` (AC-ART-021.1).

### character-to-landmark

This measure compares the drawn height of characters with the drawn height of landmarks, in output
pixels of the same buffer. For a set of assets `A`, let `H(A)` be `max_y - min_y + 1` over the covered
pixels `p` with `input[p].asset` in `A`, and `0` when no such pixel exists. Let `H_c = H(character_assets)`
and `H_l = H(landmark_assets)`.

- When `H_c == 0` or `H_l == 0` the measure is vacuous: `measured = 0`, `pass = true`, `locations`
  empty. The reference scenes' fixture test (TEST-ART-024) guards the scenes that have both.
- Otherwise `measured = H_l / H_c` and the pass condition is `H_l >= min_environment_ratio * H_c`,
  evaluated as an `f64` comparison of the two integer counts with the `f64` product of the ratio and
  `H_c`. `threshold = min_environment_ratio`.

The measure is the buffer form of REQ-ART-015: a landmark at least `min_environment_ratio` times the
reference character is at least that multiple of the character's drawn height.

## Request checks

Request checks depend on the scale of the request and on no drawn pixel. They are reported separately
from the measures (review DEF-ART-R1-012) so that a reader does not take them for measurements of the
output.

### character-size

`measured = reference_height_m * pixels_per_metre`, the reference character's height in output pixels
at zoom 1. It passes when `measured >= min_character_px`.

### pattern-period

For each pattern in `pattern_lengths_m`, the period in output pixels is `length * pixels_per_metre`. It
passes when every period is at least `min_pattern_period_px`. With no pattern in the render the check
passes vacuously with `measured = 0`. The minimum is also an acceptance rule for patterns
(REQ-ART-016, AC-ART-016.3), so this check fails only when a request was built from a pattern that
should have been refused; it is kept as the request's own statement of that fact.

## ConstraintReport

### type:VisualConstraintKind

- **Owner:** ART

```rust
pub enum VisualConstraintKind {
    PaletteConformance, ColoursPerAsset, SmallFeatures, OrphanPixels, OutlineContinuity,
    Banding, DitherDensity, SilhouetteReadabilityHalf, SilhouetteReadabilityQuarter,
    CharacterToLandmark,
}
```

### type:RequestCheckKind

- **Owner:** ART

```rust
pub enum RequestCheckKind { CharacterSize, PatternPeriod }
```

### type:ConstraintResult

- **Owner:** ART

```rust
pub struct ConstraintResult {
    pub kind: VisualConstraintKind,
    pub measured: f64,              // the measure; for count-based measures the count as f64
    pub threshold: f64,             // the bound from VisualConstraints, or the exact bound (0 for PaletteConformance)
    pub pass: bool,
    pub locations: Vec<[u32; 2]>,   // at most 64 violating pixel coordinates [x, y], row-major order
}
```

`locations` holds the first at most 64 violating pixels in row-major order. It is for display only
and is not part of the pass decision. `CharacterToLandmark` has no locations (it is a ratio).

### type:RequestCheckResult

- **Owner:** ART

```rust
pub struct RequestCheckResult {
    pub kind: RequestCheckKind,
    pub measured: f64,              // the request value in output pixels (CharacterSize) or the smallest period (PatternPeriod); 0 when vacuous
    pub threshold: f64,             // VisualConstraints::min_character_px or min_pattern_period_px
    pub pass: bool,
}
```

### type:ConstraintReport

- **Owner:** ART

```rust
pub struct ConstraintReport {
    pub art_direction_hash: ContentHash,      // DATA type; hash of the effective ArtDirection (propagation.md)
    pub render_hash: ContentHash,             // hash of the render request (propagation.md)
    pub results: Vec<ConstraintResult>,       // always one entry per VisualConstraintKind, in declaration order
    pub request_checks: Vec<RequestCheckResult>, // always one entry per RequestCheckKind, in declaration order
    pub all_pass: bool,                       // true when every entry of results and request_checks passes
}
```

All ten measure kinds and both request-check kinds are always present. A kind whose measure is
vacuous passes with its vacuous value (OutlineContinuity when the mode is `Off`, CharacterToLandmark
when either set is empty, PatternPeriod when no pattern is drawn). This makes the report shape fixed
and the order a property of the types alone (AC-ART-022.1).

### check_constraints

```text
check_constraints(c: &VisualConstraints, buf: &ShadeBuffer, ctx: &CheckContext)
  -> Result<ConstraintReport, ArtDirError>
```

The function is pure: it reads the buffer and the context, and returns the report. It returns
`ArtDirError::BufferMismatch` when `input` or `output` has a length other than `width * height`, or
when `width` or `height` is 0 or above 16384 (this check comes first). It returns `ArtDirError::BufferTooLarge` when
`width * height` is above 4194304. A material of `input` missing from `ctx.materials` is also
`BufferMismatch`. A threshold outside its declared range is refused earlier by validation; if it is
reached, the function returns `ArtDirError::ConstraintsInvalid`.

The working memory is bounded by the buffer: the component search uses one union-find array of 4
bytes per pixel, and no other per-pixel array is allocated.

## Subjective judgement

Subjective judgement answers the questions the measures cannot answer: whether the environment reads
as detailed nature, whether creatures look patterned rather than noisy, whether the layers read as
depth and whether the dithering looks deliberate. The rubric is applied to the golden images of the
reference scenes (`reference-golden.md`), each shown as its canonical RGBA expansion (palette entry
per covered pixel, transparent for `0xFFFF`) in the golden viewer.

| Rubric | Question | 1 | 3 | 5 |
|---|---|---|---|---|
| R1 detail | Does the environment read as detailed natural ground and vegetation? | Flat fills, no secondary features | Ground and canopy visible, few secondary features | Ground litter, shrubs and canopy each distinct at zoom 1 |
| R2 creatures | Do creatures read as patterned without noise? | Pattern is noise or absent | Pattern visible at one zoom | Pattern reads at zoom 1 and follows the form |
| R3 layering | Does depth read through vegetation layers? | All layers the same tone | Two layers distinct | Three or more layers with the haze shift visible |
| R4 palette | Is the palette muted and harmonious? | Saturated or clashing hues | Muted but uneven | Muted, consistent, ramps read as one family |
| R5 dither | Does dithering read as deliberate? | Random speckle | Dither confined to transitions | Dither confined to transitions, with a consistent direction |

### Review rule (AC-ART-025.1)

- Exactly two reviewers score each rubric question with an integer from 1 to 5. Their scores are
  `a` and `b`.
- When `|a - b| <= 1`, the question's score is `(a + b) / 2` in `f64`.
- When `|a - b| >= 2`, a third reviewer scores the question with an integer from 1 to 5, and the score
  is the median of the three integers, which is the middle value.
- A question passes when its score is at least 3.0.

### Records of the review (VER)

The record of a review is VER's `type:ReviewRecord` (`verification/types.md`), and each score of it is
a `type:RubricScore` (scene, rubric item, score 1 to 5). ART defines no record type of its own (ADR-0427).
The five questions R1 to R5 are the rubric items of this file; VER's `RubricItem` must carry one
variant for each of them (`reviews/resolutions/r2-art.yaml` raises the request to VER). Until VER adds
them, the mapping is by the question names above.

For one question of one golden view, the review rule is applied to the `RubricScore` values that VER's
review records hold for that question: two scores, or three when the first two differ by 2 or more.
Each reviewer appears in its own `ReviewRecord`, and the reviewer and implementer labels of VER's
record must differ (VER, AC-VER-011.6). The record check of AC-ART-025.2 is the VER record check
together with the score-count and review-rule checks stated here. No command writes a record: the review
is a human act, and the record is checked by the test suite.

### Pairing with measures

| Rubric | Measures and request checks |
|---|---|
| R1 | `small-features`, `colours-per-asset`, `character-to-landmark` |
| R2 | `pattern-period` (request check), `silhouette-readability` at both scales |
| R3 | the atmosphere level rule (REQ-ART-013) |
| R4 | `palette-conformance` |
| R5 | `dither-density` |

## Algorithm complexity

Each measure is one or two linear passes over the buffer. Components are found by union-find or by
breadth-first search over `N4`; the 8 by 8 windows are counted in one pass. The cost is
O(width * height).

### Job counter and step bound of ArtConstraintCheck (ADR-1070)

The check runs as the job `ArtConstraintCheck` (`architecture/effects-jobs.md` section 3.2; DEF-ART-R2-764). Its
counted unit is the unit of ADR-1070: **one pixel of the render checked against one constraint**, that is, one visit
of one pixel by the pass of one `VisualConstraintKind` (or one `RequestCheckKind` pixel visit, where a request
check reads the buffer). The job holds the pending pixel index and the pending constraint index as its state, and each
step visits at most `JOB_STEP_BUDGET_UNITS` = 2^20 units (`performance/budgets.md`, ADR-1054), in row-major pixel order
within each constraint pass, the constraints in declaration order. A full buffer of 4 194 304 pixels with the ten
constraints is 41 943 040 units, so it takes at most 40 steps. The reference input of this bound is `WL-CAN-VIEW`
(the canonical render of 1920 by 1080 output pixels at zoom 1, `performance/workloads.md`). It has 2 073 600 pixels, so
the ten constraint passes are 20 736 000 units and the whole check takes at most 20 steps. The component search of a
pass keeps its union-find state in the job state between steps.

## Error behaviour

| Condition | Error |
|---|---|
| A buffer length differs from `width * height` | `ArtDirError::BufferMismatch` |
| A width or height is 0 or above 16384 | `ArtDirError::BufferMismatch` |
| `width * height` is above 4194304 | `ArtDirError::BufferTooLarge` |
| A material of the buffer is missing from the context | `ArtDirError::BufferMismatch` |
| A threshold is outside its declared range (not reachable after validation) | `ArtDirError::ConstraintsInvalid` |

A failing measure is a result with `pass = false`, never an error.

## Edge cases

- A buffer with no covered pixels passes every measure with measured value 0, except two measures. The
  readability measures, whose union is empty, measure 1. Outline-continuity, whose set `B` is empty, measures
  `K = 1` and passes with measured value 1, as it does when `outline_mode` is `Off`. The other measures measure 0.
- A single covered pixel on the border is exempt from the small-feature measure; an interior single
  pixel is a small feature.
- A component whose pixels are all dithered is exempt from the small-feature measure. A dithered pixel
  is never counted as an orphan.
- Out-of-bounds neighbours count as uncovered. A covered region that touches the buffer edge therefore
  has silhouette on that edge, and the outline rule and the continuity measure both treat it so.
- A view with a character and no landmark drawn is vacuous for `character-to-landmark`; the scene
  fixture test is what checks the landmark.

## Resource constraints

- Maximum buffer: 16384 by 16384 pixels per side and 4194304 pixels in total (REQ-ART-027). A render
  request whose buffer would be larger is refused with `err:artdir.buffer_too_large`.
- Memory: the two vectors of the buffer (at most 133 bytes per pixel, AC-ART-027.3) plus a union-find
  array of 4 bytes per pixel for the component search.

## Platform considerations

Counts and integer geometry are exact, and the ratios and thresholds are `f64` comparisons. Output is
identical on native and wasm32. The check runs as a job of kind `ArtConstraintCheck` (ARCH job
mechanism, `_interfaces.md`), so that a large buffer does not block the UI.

## Security considerations

The check reads only the buffer and the context. Example locations are numbers, never text.

## Interaction behaviour

The constraint panel shows each result with its measured value and threshold, and highlights the
`locations`. Clicking a location selects that pixel for inspection, which reads its `ArtPixel`. The
panel reads stored reports through `qry:artdir.report`. When no report is stored for the render it
shows the state "not checked" and offers `cmd:artdir.check_render`; it never shows a report for a render
hash that has none.

## Testing requirements

TEST-ART-017 (hand-counted fixtures for each structural measure), TEST-ART-018 (silhouette,
outline and request-check fixtures), TEST-ART-019 (reference scenes pass at the preset), TEST-ART-026
(subjective review), TEST-ART-027 (review record and pairing table), TEST-ART-033 (report contract),
TEST-ART-038 (report storage through the job). See `testing.md`.

## Acceptance criteria

`requirements-constraints.md`: REQ-ART-020 to REQ-ART-025.

## References

- Dither matrices and the density bound: `pixel-rules.md`.
- Contracts section 10 (numerics), section 13 (rendering authority): `spec/architecture/contracts.md`.
- ADR-0004 (canonical renderer authoritative), ADR-0014 (textual target), ADR-0421 (zoom 1 reference
  scenes), ADR-0422 (amendments): `spec/decisions/`.
