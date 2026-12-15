# Testing requirements

The art direction's functional core is authored as Noema definitions and emitted as Rust and WGSL (ADR-0015).
Its tests are therefore of two kinds: agreement tests between the emitted code and Noema's reference machine,
and the fixtures below, which are the acceptance criteria written as data. The trusted Rust runtime that hosts
the core (egui, wgpu, the boundary) has its own Rust tests, and no test of ART is a Rust lint or a syn-based
check, because Noema's kernel guarantees purity and totality of the core (ADR-0015). Each test below names the
acceptance criteria and invariants it verifies. Fixtures are the reference data of `preset.md` and `reference-scenes.md`, which are the
only fixtures used for golden and constraint tests. Tests never write golden files (AC-ART-023.3).

### TEST-ART-001 — Override resolution

- **Verifies:** AC-ART-001.1, AC-ART-001.2
- **Method:** property tests over generated project and override values, plus an exhaustive pass over the subsets of the top-level fields.

### TEST-ART-002 — Scalar and projection validation

- **Verifies:** AC-ART-002.1, AC-ART-002.2
- **Method:** table of boundary values for `pixels_per_metre` (0.999, 1.0, 256.0, 256.001, 0.0, negative values, NaN, infinity) with the expected error (`field_out_of_range` for finite values outside [1, 256], `non_finite` for NaN and infinity), and keys (valid, too long, uppercase, unknown).

### TEST-ART-003 — Projection foreshortening

- **Verifies:** AC-ART-002.3
- **Method:** numerical check of the ground-square image of the `dimetric-2-1` preset: the ratio of raster height to raster width is compared with 0.5 at the 1e-12 tolerance.

### TEST-ART-004 — Palette, ramp validation and index stability

- **Verifies:** AC-ART-003.1, AC-ART-003.2, AC-ART-003.3, AC-ART-003.4, INV-ART-001, INV-ART-002, INV-ART-011
- **Method:** property tests over generated palettes and ramps with shrinking; exhaustive test of ramp lengths 0 to 9 and of duplicate indices in a ramp of length 2; `cmd:artdir.set_palette` cases over the current length `n`: length `n` (accepted), length `n - 1` with an unreferenced last slot (accepted), length `n - 1` with a ramp step at index `n - 1` (refused with `ramp_invalid`), length `n - 1` with a fixed outline index at `n - 1` (refused with `outline_invalid`), lengths `n - 2` and `n + 1` (refused with `palette_invalid`), and length 0 (refused with `palette_invalid`); a check that each palette index keeps its entry across `set_palette` and `ramp_derive`.

### TEST-ART-005 — Initial preset

- **Verifies:** AC-ART-029.1, AC-ART-029.2, AC-ART-029.3, AC-ART-007.2
- **Method:** unit test that builds `ArtDirPreset::Initial`, validates it, compares the 50 palette entries and the 10 ramps with `preset.md` by index, compares every scalar including the encoded thresholds, and compares `to_light` within 1e-12.

### TEST-ART-006 — Family, band and dither spacing rules

- **Verifies:** AC-ART-004.1, AC-ART-005.1, AC-ART-005.2, AC-ART-005.3, INV-ART-003, INV-ART-004
- **Method:** property tests over band counts 1 to 7, threshold sets generated with and without separations equal to `transition_width`, and an exhaustive check of the 12 family variants.

### TEST-ART-007 — Light and atmosphere validity

- **Verifies:** AC-ART-007.1, AC-ART-008.1
- **Method:** boundary tests for `|to_light|` at 1 - 1e-9, 1 + 1e-9 and 1 + 2e-9, `to_light.y` of 0 and of a tiny positive value, and atmosphere ranges: `near_m` 10.0 with `far_m` 10.001 (quantized equal, refused with `atmosphere_invalid`), `far_m` 65536.0 (accepted) and 65536.5 (refused), `near_m` of -0.0 accepted and of -0.001 refused.

### TEST-ART-008 — Scale, limits and refusal

- **Verifies:** AC-ART-015.1, AC-ART-027.1, AC-ART-027.2
- **Method:** boundary tests of every limit in REQ-ART-027, and comparison of the state encoding before and after each refused command.

### TEST-ART-009 — Ramp derivation fixtures

- **Verifies:** AC-ART-006.1, AC-ART-006.2, AC-ART-006.3
- **Method:** fixtures of derived ramps for `n = 2` to `8` from three base colours (one at the gamut edge, one neutral, one saturated), compared exactly with the stored outputs; the gamut bisection of `model.md` is exercised on the edge colour; parameter boundary tests; a fixture whose quantized steps collide to check the refusal.

### TEST-ART-010 — Bayer matrices

- **Verifies:** AC-ART-010.1, AC-ART-010.2
- **Method:** exhaustive table comparison for `D2`, `D4` and `D8`, a permutation check, and recurrence reproduction.

### TEST-ART-011 — Shading value, encoding, band and normal fixtures

- **Verifies:** AC-ART-009.1, AC-ART-009.2, AC-ART-009.3, AC-ART-009.4
- **Method:** exhaustive over the 26 unit normals of the cube faces, edges and corners, quantized to Q14 by round half to even, with both shadow flags, and the integer rules of `pixel-rules.md` evaluated on them; the encoded values compared exactly with `SRGB_ENCODE_Q16`; every residue class of `surface_metric_q >> 8` modulo 8 for each Bayer kind; thresholds of the preset and of two other Q16 threshold sets; normals whose Q14 squared length is 2^28 + 65536, 2^28 - 65536 - 1, 2^28 / 4 and 0 for the normal check; a dither window with `x2 * k^2 == (2 d + 1) * w` to check the strict comparison.

### TEST-ART-012 — Outline placement fixtures

- **Verifies:** AC-ART-012.1, AC-ART-012.2, AC-ART-012.3, AC-ART-012.4
- **Method:** hand-drawn shading buffers of 8 by 8 pixels covering each mode, the interior and external edge cases, a depth difference equal to the threshold, a covered pixel with no material next to an uncovered pixel (which must keep `index = None`), and a permutation of the evaluation order.

### TEST-ART-013 — Atmosphere levels and ramp shift

- **Verifies:** AC-ART-013.1, AC-ART-013.2, AC-ART-013.3, AC-ART-008.2
- **Method:** exhaustive over integer distances in 1/256 metre on the grid of 0.5 m steps from 0 to 100 m for the preset, a Glow material, and a level-zero configuration; the level-zero case also checks `atmosphere_level` for the values 0, 1, 10, 100 and 10000 metres of AC-ART-008.2; the integer rule is compared with the closed form on the metre values wherever both are defined.

### TEST-ART-014 — Seed derivation and lattice draws

- **Verifies:** AC-ART-017.1, AC-ART-017.2
- **Method:** unit tests with fixed expected values computed once from the contracts section 12 definitions, and value noise at lattice corners and midpoints.

### TEST-ART-015 — Per-kind pattern fixtures

- **Verifies:** AC-ART-017.3
- **Method:** for each of the four preset example patterns, a 64 by 64 metric grid with expected samples stored as a fixture, an exhaustive check of the 3 by 3 neighbourhood bound, and a Stripes case with an out-of-bound unused coordinate that must still return a delta.

### TEST-ART-016 — Pattern and material validity

- **Verifies:** AC-ART-016.1, AC-ART-016.2, AC-ART-016.3, AC-ART-016.4, AC-ART-018.1, AC-ART-018.2, AC-ART-018.3, INV-ART-005, INV-ART-006, INV-ART-012
- **Method:** exhaustive over the boundary values of each pattern parameter in the table of `materials-patterns.md`; the minimum period at the boundary of `pattern_repeat_m * pixels_per_metre = min_pattern_period_px`; the two in-range refusals of AC-ART-016.1 (`Spots` with `cell_m` 0.7 and `radius_max_m` 0.35 at 16 pixels per metre, `r_max_q` 1434 against `cell_q / 2` 1433; `Stripes` on axis U with `period_m` 0.125 and `duty` 0.0001 at 16 pixels per metre, `duty_q` 0), each refused by `pattern_create` and `pattern_update`; a `bark-streaks` circumferential period of 3277/4096 m refused by `set_pixels_per_metre` at 15.5, with K = 3174.6875; integration cases in which `set_pixels_per_metre` from 16 to 4 is refused for the `bark-streaks` pattern and accepted after the pattern is updated; emissive combinations of pattern and dither flags; name classes; in-use removal across two documents.

### TEST-ART-017 — Structural measure fixtures

- **Verifies:** AC-ART-020.1, AC-ART-020.2, AC-ART-020.3, AC-ART-020.4, AC-ART-020.5, AC-ART-020.6
- **Method:** hand-counted buffers for each measure, each with its expected measured value and pass result. The
  dither-density case is the fixture `dither-window-only` of `fixtures.md`, which fails only the per-window condition.

### TEST-ART-018 — Silhouette, outline, character and request fixtures

- **Verifies:** AC-ART-020.7, AC-ART-021.1, AC-ART-021.2, AC-ART-021.3
- **Method:** hand-counted silhouettes at half and quarter scale; outline continuity cases including mode `Off`, and a covered pixel with no material next to an uncovered pixel, which is not in `B` and does not change `K`; character-to-landmark cases with both sets present, one set absent (vacuous), and a ratio exactly at `min_environment_ratio`; the request checks `CharacterSize` and `PatternPeriod` at the preset and at a ppm that fails them.

### TEST-ART-019 — Reference scenes pass the constraints

- **Verifies:** AC-ART-020.1, AC-ART-021.2
- **Method:** integration test that renders the views of the three reference scenes at the preset (`reference-golden.md`), runs the constraint check, and asserts that every structural and outline measure passes. A failure is a test failure even when a golden matches.

### TEST-ART-020 — Golden format round trip

- **Verifies:** AC-ART-023.1, AC-ART-023.4, INV-ART-009
- **Method:** encode and decode property test over random palettes of length 1 to 256 and random record arrays; header and length checks; the header of each stored golden equals its scene canvas at zoom 1.

### TEST-ART-021 — Exact golden comparison and difference report

- **Verifies:** AC-ART-023.2, AC-ART-023.3
- **Method:** golden-image test over the stored goldens; a seeded single-record mutation to check that the first differing record is reported; a digest check of the golden directory before and after the run.

### TEST-ART-022 — Golden regeneration command

- **Verifies:** AC-ART-024.1, AC-ART-024.2, AC-ART-024.3, AC-ART-024.4, INV-ART-010
- **Method:** integration test in a scratch project: empty reason, whitespace-only reason, a reason of 501 characters, a repeated identical render (success, no write, no revision), and a manifest digest check after each step; `qry:artdir.golden_status` read for a project with one stored render equal to its golden, one stored render that differs by one record and one view with no stored render, expecting `Match`, `Differs` and `NotRendered` with the digests of each, an unknown document id expecting `err:artdir.document_not_found`, and an unchanged `ProjectState` hash and an empty job list after the read.

### TEST-ART-023 — Detail density and feature admission

- **Verifies:** AC-ART-014.1, AC-ART-014.2
- **Method:** numerical check of the density at 0, 40 and 80 metres, and a boundary test of the admission predicate at footprints equal to, one ULP below and one ULP above `min_feature_px` at zoom 1; a check that a scene scattered at the same art direction yields the same admitted feature list at every view zoom (the predicate has no zoom input).

### TEST-ART-024 — Scene fixtures: counts, pivots and landmark height

- **Verifies:** AC-ART-015.2
- **Method:** unit test that builds each reference scene from `reference-scenes.md` and checks the object counts (REF-01 10, REF-02 6, REF-03 22), the tags, the pivots and orientations of the creatures, and that the oak height of REF-01 (14.5 m) is at least `min_environment_ratio * reference_height_m` (12.8 m).

### TEST-ART-025 — Propagation rules

- **Verifies:** AC-ART-026.1, AC-ART-026.2, AC-ART-026.3, AC-ART-026.4
- **Method:** property test over hash equality and encoding equality; integration test that changes each class of `propagation.md` and diffs the project state and the golden directory.

### TEST-ART-026 — Subjective rubric review

- **Verifies:** AC-ART-025.1
- **Method:** human-visual review of the golden views of the reference scenes (each as its RGBA expansion in the golden viewer), scored by two reviewers against R1 to R5 in `constraints-metrics.md`, recorded as VER `ReviewRecord` values, with the third reviewer's record when the two scores differ by 2 or more.

### TEST-ART-027 — Review record format and pairing table

- **Verifies:** AC-ART-025.2, AC-ART-025.3
- **Method:** unit tests over VER `ReviewRecord` values for one golden view that reject a missing score, a score of 0 or 6, a question with one or four scores, a third score present when the first two differ by at most 1, a score that differs from the review rule, and a record whose reviewer and implementer labels are equal (the VER check); and a test that compares the pairing table in code with the table in `constraints-metrics.md`.

### TEST-ART-028 — Command atomicity, dry run, undo and the golden exception

- **Verifies:** AC-ART-030.1, AC-ART-030.2, AC-ART-030.3, AC-ART-030.4
- **Method:** property test over generated command sequences that compares state encodings before and after errors, a dry-run equality test, an undo round trip through the revision cursor, and a check that `golden_regenerate` followed by undo leaves the golden file and its history in place.

### TEST-ART-029 — Surface anchoring and dither stability

- **Verifies:** AC-ART-019.1, AC-ART-019.2
- **Method:** integration test that renders a surface at two camera positions and compares band, dither flag and index per sample inside a dither window; a static check of the signatures of `shade_pixel` and `sample_pattern` (no screen or zoom parameter, and no `f64` parameter in `shade_pixel`, AC-ART-033.1).

### TEST-ART-030 — Procedural texture without exemplars

- **Verifies:** AC-ART-028.1, AC-ART-028.2
- **Method:** static check of the public signatures of the pattern module; property test that patterns with equal kind, seed key and polarity but different names and ids return equal samples at every metric in the test set.

### TEST-ART-031 — Pattern domain and grid fuzzing

- **Verifies:** AC-ART-017.4, AC-ART-017.5, AC-ART-017.6, INV-ART-007
- **Method:** fuzz test of `sample_pattern` with lattice metrics (`[i32; 2]`) drawn from the whole `i32` range, including values at and beyond `2^30`, checking that the result is either a valid delta or `PatternDomain`, and never a panic; a check that `sample_pattern(lat, (s, t + K)) = sample_pattern(lat, (s, t))` on every fuzzed point (AC-ART-017.6); grids with non-finite origins, zero or non-finite steps and sizes 0, 1, 1024 and 1025, which must return `GridInvalid` or a valid result; the Stripes case in which only the selected coordinate is out of bound.

### TEST-ART-032 — Dither eligibility and emissive pixels

- **Verifies:** AC-ART-011.1, AC-ART-011.2, AC-ART-011.3
- **Method:** exhaustive over the four eligibility conditions as a truth table of 16 rows, checked against the branch taken; the outline-over-dither case, where `dithered` keeps its dither value and `outlined` is true; and emissive pixels at every level of a ramp.

### TEST-ART-033 — Constraint report contract

- **Verifies:** AC-ART-022.1, AC-ART-022.2, AC-ART-022.3, AC-ART-022.4, INV-ART-008
- **Method:** property test over random buffers checking result order for both lists, the 64-location cap, row-major order, buffer mismatch and size cases, and repeated calls for equal output.

### TEST-ART-034 — Command surfaces

- **Verifies:** AC-ART-031.1, AC-ART-031.2
- **Method:** mcp-contract test that lists generated tools for every artdir and material command and query and compares their input schemas with the payload fields; a static check of the Surfaces field in both command files.

### TEST-ART-035 — Golden and report exactness on wasm32

- **Verifies:** AC-ART-023.2, AC-ART-022.4
- **Method:** golden-image test on the wasm32 target that renders the four golden views and runs the constraint check, the Bayer, value-noise and pattern fixtures of TEST-ART-010, TEST-ART-014 and TEST-ART-015, and compares the output with the stored golden files and the stored BLAKE3 digests of the reports and fixtures. No tolerance applies.

### TEST-ART-036 — Band hysteresis

- **Verifies:** AC-ART-009.5, AC-ART-019.3, AC-ART-009.3
- **Method:** a value of `e` that oscillates within 1311 Q16 units (0.02) of a threshold, with `temporal_band` equal to the lower and the upper band in turn; every case of AC-ART-009.5 (no memory, rising, falling, jump over two bands, `temporal_band` out of range); the boundary values `e = t + 1311` and `e = t - 1311` for each direction, with the strict and non-strict comparisons of `pixel-rules.md`; and a two-render test that carries the band from one render to the next.

### TEST-ART-037 — Buffer sizes and pixel limit

- **Verifies:** AC-ART-027.3, AC-ART-022.3
- **Method:** unit checks of `size_of::<ShadeInput>()` and `size_of::<ArtPixel>()` on native and wasm32 targets; a buffer of exactly 4194304 pixels accepted and one of 4194305 pixels refused with `buffer_too_large`; a side of 16385 refused with `buffer_mismatch` in the check.

### TEST-ART-038 — Constraint check job and report storage

- **Verifies:** AC-ART-022.5, AC-ART-026.3
- **Method:** integration test in a scratch project: `check_render` on an unknown hash (`buffer_not_found`); with a scope whose art direction hash differs from the request's, on a document override render checked with `Project` scope (`scope_mismatch`); on a stored request at zoom 2 (`field_out_of_range` at `zoom`); on a stored zoom-1 request without a buffer (first step: `CanonicalRender` job, no report); on the same hash after the buffer is stored (second step: `ArtConstraintCheck` job, then report stored once under the hash); `qry:artdir.report` returning `ReportNotFound` before the second step and the stored report after it; a diff of the golden directory and the project state after the command.

### TEST-ART-039 — Landmark admission for placements

- **Verifies:** AC-ART-015.3
- **Method:** unit test of `landmark_admitted` returning `Ok(())` at a height equal to and one ULP above `min_environment_ratio * reference_height_m`, and `LandmarkTooSmall` one ULP below; and an ENV placement test that refuses a `landmark` object of 12.79 m with `err:artdir.landmark_too_small` and accepts one of 12.8 m.

### TEST-ART-040 — Encoding table, integer widths and agreement with the reference machine

- **Verifies:** AC-ART-033.1, AC-ART-033.2, AC-ART-033.3, AC-ART-033.4
- **Method:** exhaustive check that `SRGB_ENCODE_Q16` has 4097 entries equal to the `f64` reference formula of AC-ART-033.2; a property test over `ShadeInput` values drawn from the ranges of AC-ART-033.3 that asserts every named intermediate lies in `[-2^31, 2^31)`; a conformance run that evaluates `shade_pixel` and `quantize` for the fixtures of TEST-ART-011 and TEST-ART-036 and for every covered pixel of the three reference scenes in the emitted Rust, in the emitted WGSL and in Noema's reference machine, and requires the three `ArtPixel` results to be identical.

### TEST-ART-041 — Material reference and flat colour

- **Verifies:** AC-ART-032.1, AC-ART-032.2
- **Method:** unit tests of `cmd:material.assign` with an unknown material (`err:material.not_found`), with an unknown document (`err:artdir.document_not_found`), with a node of another document (`err:material.node_not_found`) and with a node that has no `Geometry` component (`err:material.no_surface_component`); exhaustive over the band counts 2 to 6 and the ramp shapes of the preset for `flat_colour`, comparing against the palette entry of the middle band, and over every emissive level for the emissive exception.

### TEST-ART-042 — Palette index stability and the editor view

- **Verifies:** AC-ART-034.1, AC-ART-034.2, AC-ART-003.4
- **Method:** property test over random valid palettes and palette replacements accepted by `cmd:artdir.set_palette`, checking that every ramp keeps its `steps` and every fixed outline index keeps its value, and that the command result is a `ContentHash`; a property test of `art_direction_view` against the source value and the material library.

### TEST-ART-045 — Document-scoped pattern tunes

- **Verifies:** AC-ART-035.1, AC-ART-035.2, AC-ART-035.3
- **Method:** an integration test with two documents of one project where `doc_TREES` has an override: `cmd:artdir.set_pattern_tune` issued from an agent envelope on a document branch with a `Stripes` duty of 0.5 against a library duty of 0.25, comparing the `ContentHash` of `ProjectState` before and after, the `moved` list of the revision, and the `pattern_sample` grids of both documents; an exhaustive run over the parameter table of `materials-patterns.md` with one out-of-range value per parameter and a different variant, expecting `err:material.pattern_invalid` with an unchanged state; and `cmd:material.pattern_remove` and `cmd:material.pattern_update` against a stored tune.

### TEST-ART-043 — One surface lattice for dither and patterns

- **Verifies:** AC-ART-019.4, AC-ART-019.1
- **Method:** fixtures of `metric_fixed` at metric values on the lattice boundaries (`k / 256 / ppm` and the values one ULP either side), and a comparison of `surface_metric_q >> 8` with `floor(metric * pixels_per_metre)` on the same products; an integration test in which REN's rendering of a fixed scene at two camera positions passes `qry:geometry.surface_metric` unchanged and produces the same dither decisions per surface sample.

### TEST-ART-044 — Surface lattice fixtures for the dither windows

- **Verifies:** AC-ART-009.2, AC-ART-010.1, AC-ART-019.4
- **Method:** for each Bayer kind and each residue of `xa = surface_metric_q[0] >> 8` and `ya = surface_metric_q[1] >> 8` modulo `k` (indexing `D[ya mod k][xa mod k]`, as AC-ART-009.2), for negative and positive values of `surface_metric_q` components, the dither band of a set of Q16 values of `e` inside the windows of the preset, checked against the rational value `(2 d + 1) / (2 k^2)` computed in the test crate with exact rational arithmetic.

### TEST-ART-046 — Document scope of the sample query

- **Verifies:** AC-ART-017.7
- **Method:** a unit test on a project with the `Stripes` pattern of AC-ART-017.7 (library duty 0.25), a document `D` whose override holds the duty 0.5 tune, and a document `E` without a tune; `qry:material.sample_pattern` is run with the same `origin`, `step`, `width` and `height` for `document: Some(D)`, `document: Some(E)` and `document: None`, and each result is compared with the samples computed directly from `effective_pattern` of the art direction in force; an unknown document id and an unknown pattern id are each run once and must return their error codes with the paths of AC-ART-017.7.

### TEST-ART-047 — Procedural band dither

- **Verifies:** AC-ART-009.6
- **Method:** a property test over 500 random `DitherKind::Hash` cases, each with a random `seed` (u32), a random `surface_metric_q` (components in `(-2^30, 2^30)`), a preset-like threshold set and transition width `w` in `1..=13107`, and random `e` inside the window of one threshold. For each case the test computes `x2`, `xa = surface_metric_q[0] >> 8`, `ya = surface_metric_q[1] >> 8` and `level = (255 * x2 + w) div (2 * w)` directly, and compares the band of `quantize` with `i + 1` if and only if `dither_select(BandDither::Hash { seed }, xa, ya, level)` returns true, `i` otherwise, in 100% of cases. Fixed cases: `x2 = 0` gives `level = 0`, `x2 = 2w` gives `level = 255`, and for `w = 1..=13107` the level is non-decreasing over `x2` in `0..=2w`. The `Bayer` kinds of the same cases are not compared with this test (TEST-ART-010, TEST-ART-044).
