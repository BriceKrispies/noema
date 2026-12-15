# Requirements: visual constraints, reports, goldens and subjective review

These requirements bind the measures of `constraints-metrics.md`, the request checks, the golden images
of `reference-golden.md` and the subjective rubric. Each measure is a deterministic function of the
canonical `ShadeBuffer` at zoom 1. A failing measure is a result with `pass = false`, never an error.

### REQ-ART-020 — Structural measures

- **Statement:** Palette conformance, colours per asset, small features, orphan pixels, banding, dither density and the character-to-landmark ratio are measured by the exact algorithms of `constraints-metrics.md` and compared with the thresholds of `VisualConstraints` and `CharacterScale`.
- **Priority:** must

#### AC-ART-020.1 — Palette conformance

- **Criterion:** The count `V1` of covered pixels whose index is not a valid palette index is 0 when every covered pixel is valid, and the pass condition is `V1 == 0`. For every covered pixel the RGBA export equals the palette entry exactly, alpha 255. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, measure_input,
        (holds(artdir.all_covered_valid(buffer(M), palette_len(context(M)))) => holds(artdir.palette_violations(buffer(M), palette_len(context(M))) == 0))
      & holds(artdir.palette_pass(M) == (artdir.palette_violations(buffer(M), palette_len(context(M))) == 0))
      & all(P, covered_pixel, (holds(array.any(artdir.covered_pixels(buffer(M)), Same(P)) and artdir.is_valid_palette_index(P, palette_len(context(M))))
            => holds(artdir.rgba_export(P) == Rgba(red(palette_entry(context(M), index(P))), green(palette_entry(context(M), index(P))), blue(palette_entry(context(M), index(P))), 255))))).
evidence := universal.
```

#### AC-ART-020.2 — Colours per asset

- **Criterion:** For every asset, the number of distinct indices of its covered pixels is at most `max_colours_per_asset`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, ColoursPerAsset())) == (artdir.max_asset_colours(buffer(M)) =< max_colours_per_asset(constraints(M))))).
evidence := universal.
```

#### AC-ART-020.3 — Small features

- **Criterion:** Components that touch the buffer border, and components all of whose pixels are dithered or outlined, are exempt. For the others, `F = (sum of sizes of components smaller than min_feature_area_px) / covered_count` and the pass condition is `F <= max_small_feature_fraction`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, SmallFeatures())) == (artdir.small_feature_fraction(buffer(M), min_feature_area_px(constraints(M))) =< max_small_feature_fraction(constraints(M))))).
evidence := universal.
```

#### AC-ART-020.4 — Orphan pixels

- **Criterion:** An orphan is a covered pixel that is neither dithered nor outlined and has no `N8` neighbour with the same index. `O = orphans / covered_count`, or 0 when there is no covered pixel. Pass when `O <= max_orphan_fraction`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, OrphanPixels())) == (artdir.orphan_fraction(buffer(M)) =< max_orphan_fraction(constraints(M))))).
evidence := universal.
```

#### AC-ART-020.5 — Banding

- **Criterion:** Over the unordered pairs of 4-adjacent covered pixels with equal material and asset, neither dithered nor outlined, `Bd = (pairs with |band difference| > 1) / pairs`, or 0 when there are no pairs. Pass when `Bd <= max_banding_fraction`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, Banding())) == (artdir.banding_fraction(buffer(M)) =< max_banding_fraction(constraints(M))))).
evidence := universal.
```

#### AC-ART-020.6 — Dither density

- **Criterion:** Each 8 by 8 window anchored at multiples of 8 has at most `floor(max_window_density * 64)` dithered covered pixels, and the global value `G = (sum of window counts) / covered_count` is at most `max_global_dither_fraction`. Both must pass. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, DitherDensity()))
              == (artdir.max_window_dither_count(buffer(M), 8) =< f64.floor(dither_max_window_density(context(M)) * 64.0)
                  and artdir.global_dither_fraction(buffer(M)) =< max_global_dither_fraction(constraints(M))))).
evidence := universal.
```

#### AC-ART-020.7 — Character to landmark

- **Criterion:** With `H(A)` the drawn height of the covered pixels of the assets `A` (`max_y - min_y + 1`, 0 when none), `H_c = H(character_assets)`, `H_l = H(landmark_assets)`: the measure is vacuous (`measured = 0`, pass) when `H_c == 0` or `H_l == 0`; otherwise `measured = H_l / H_c` and it passes when `H_l >= min_environment_ratio * H_c`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        (holds((artdir.character_height(M) == 0) or (artdir.landmark_height(M) == 0)) => holds(artdir.character_landmark_measured(M) == 0.0 and artdir.character_landmark_pass(M)))
        & (holds((\+ ((artdir.character_height(M) == 0) or (artdir.landmark_height(M) == 0)))) => holds(artdir.character_landmark_measured(M) == f64.of_int(artdir.landmark_height(M)) / f64.of_int(artdir.character_height(M))
              and artdir.character_landmark_pass(M) == (f64.of_int(artdir.landmark_height(M)) >= min_environment_ratio(context(M)) * f64.of_int(artdir.character_height(M)))))).
evidence := universal.
```

### REQ-ART-021 — Silhouette, outline and request measures

- **Statement:** Silhouette readability at half and quarter scale, outline continuity, and the request checks (reference character size and pattern periods) are measured by the algorithms of `constraints-metrics.md`.
- **Priority:** must

#### AC-ART-021.1 — Silhouette readability

- **Criterion:** At half scale `IoU2 = |S and U2| / |S or U2|` over the padded grid and the pass condition is `IoU2 >= min_readability_half`. At quarter scale the same with `H4` (at least 8 of 16 covered) and `min_readability_quarter`. Both sides are integer counts; the comparison is `intersection >= threshold * union` in `f64`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(pass(artdir.result_of(M, SilhouetteReadabilityHalf()))
              == (f64.of_int(artdir.silhouette_intersection(buffer(M), 2, 2)) >= min_readability_half(constraints(M)) * f64.of_int(artdir.silhouette_union(buffer(M), 2, 2)))
              and pass(artdir.result_of(M, SilhouetteReadabilityQuarter()))
              == (f64.of_int(artdir.silhouette_intersection(buffer(M), 4, 8)) >= min_readability_quarter(constraints(M)) * f64.of_int(artdir.silhouette_union(buffer(M), 4, 8))))).
evidence := universal.
```

#### AC-ART-021.2 — Outline continuity

- **Criterion:** When the outline mode is not `Off`, `K` is the `outline-continuity` measure of `constraints-metrics.md`: over the set `B` of covered pixels with a material that have an uncovered or outside `N4` neighbour, excluding the excluded families, `K = (pixels of B that are outlined and carry their outline colour) / |B|`, with `K = 1` when `B` is empty. A covered pixel with no material is not in `B` (AC-ART-012.1). The pass condition is `K >= min_outline_continuity`. When the mode is `Off` the measure passes by definition. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        (holds(outline_mode(context(M)) \== Off())
            => holds(pass(artdir.result_of(M, OutlineContinuity())) == (artdir.outline_continuity(M) >= min_outline_continuity(constraints(M)))))
      & (holds(outline_mode(context(M)) == Off())
            => holds(pass(artdir.result_of(M, OutlineContinuity())) == true))).
evidence := universal.
```

#### AC-ART-021.3 — Request checks: character size and pattern period

- **Criterion:** The request check `CharacterSize` has `measured = reference_height_m * pixels_per_metre` and passes when it is at least `min_character_px`. The request check `PatternPeriod` has, for every pattern drawn, the period `pattern_repeat_m * pixels_per_metre`, and passes when every period is at least `min_pattern_period_px`; with no pattern drawn it passes with `measured = 0`. Both are reported in `ConstraintReport::request_checks`, not in `results`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input,
        holds(artdir.character_size_measured(M) == reference_height_m(context(M)) * pixels_per_metre(context(M))
              and artdir.character_size_pass(M) == (artdir.character_size_measured(M) >= f64.of_int(min_character_px(constraints(M)))))
        & (holds(array.length(pattern_lengths_m(context(M))) == 0) => holds(artdir.pattern_period_measured(M) == 0.0 and artdir.pattern_period_pass(M)))
        & (holds(array.length(pattern_lengths_m(context(M))) >= 1) => holds(artdir.pattern_period_pass(M) == (array.length(artdir.periods_below(M, min_pattern_period_px(constraints(M)))) == 0)))
        & holds(artdir.request_check_entries(M) == [CharacterSize(), PatternPeriod()] and (\+ artdir.in_results(M, CharacterSize())) and (\+ artdir.in_results(M, PatternPeriod())))).
evidence := universal.
```

### REQ-ART-022 — Constraint report contract

- **Statement:** `check_constraints` is pure, returns its results in a fixed order, lists at most 64 example locations, and a report is stored only for a checked render.
- **Priority:** must

#### AC-ART-022.1 — Result order

- **Criterion:** `ConstraintReport::results` contains exactly one entry for each of the ten `VisualConstraintKind` variants, in declaration order; `request_checks` contains exactly one entry for each of the two `RequestCheckKind` variants, in declaration order; and `all_pass` is true exactly when every entry of both lists passes. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, constraint_report, holds(array.map(kind, results(R)) == [PaletteConformance(), ColoursPerAsset(), SmallFeatures(), OrphanPixels(), OutlineContinuity(), Banding(), DitherDensity(), SilhouetteReadabilityHalf(), SilhouetteReadabilityQuarter(), CharacterToLandmark()]
        and array.map(kind, request_checks(R)) == [CharacterSize(), PatternPeriod()]
        and (all_pass(R) == (array.all(array.map(pass, results(R))) and array.all(array.map(pass, request_checks(R))))))).
evidence := universal.
```

#### AC-ART-022.2 — Example locations

- **Criterion:** `locations` holds the first at most 64 violating pixels in row-major order and is empty when the measure passes or is `CharacterToLandmark`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, measure_input, all(K, visual_constraint_kind,
        holds(locations(artdir.result_of(M, K)) == ((pass(artdir.result_of(M, K)) or K == CharacterToLandmark()) -> [] ; artdir.first_violations(M, K, 64))))).
evidence := universal.
```

#### AC-ART-022.3 — Buffer mismatch and size

- **Criterion:** `check_constraints` returns `BufferMismatch` when `input.len()` or `output.len()` differs from `width * height`, or when `width` or `height` is 0 or above 16384; it returns `BufferTooLarge` when `width * height` is above 4194304. The side and length checks come first: a buffer with a width or height above 16384 returns `BufferMismatch` even when `width * height` is also above 4194304 (ADR-1177). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, check_constraints_case,
        (holds(array.len(input(C)) \== width(C) * height(C) or array.len(output(C)) \== width(C) * height(C)
               or width(C) == 0 or height(C) == 0 or width(C) > 16384 or height(C) > 16384)
            => holds(artdir.check_constraints(C) == Err("artdir.buffer_mismatch")))
      & (holds(array.len(input(C)) == width(C) * height(C) and array.len(output(C)) == width(C) * height(C)
               and 1 =< width(C) and width(C) =< 16384 and 1 =< height(C) and height(C) =< 16384
               and width(C) * height(C) > 4194304)
            => holds(artdir.check_constraints(C) == Err("artdir.buffer_too_large")))).
evidence := universal.
```

#### AC-ART-022.4 — Determinism

- **Criterion:** Two calls with equal inputs return reports that are equal in every field, including the `f64` values, on native and wasm32. Exact.
- **Verification:** property
- **Class:** exact
- **Formal:** ? AC-ART-022.4 says two calls with equal inputs return equal reports, on native and wasm32. In the statement language equal inputs are one value, so `check(I) == check(I)` is a tautology. Readings: (a) purity, the report is a function of its inputs and nothing else, stated over one generated input; (b) equal outputs on the two platforms, a cross-platform comparison that is a `conformance` check (reference native_build), not a `property`. Which one should the block state?

#### AC-ART-022.5 — Report stored per render hash

- **Criterion:** `cmd:artdir.check_render` for a render hash whose buffer is stored stores exactly one `ConstraintReport` under that hash after its job completes; `qry:artdir.report` returns `ReportNotFound` for a hash for which no check has completed, and returns the stored report otherwise. A check of an unknown hash returns `BufferNotFound` and stores nothing. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [render_request_with_stored_buffer(render_hash), unknown_render_hash].
do := [qry:artdir.report(render_hash), cmd:artdir.check_render(render_hash), complete_check_job(render_hash), qry:artdir.report(render_hash), cmd:artdir.check_render(unknown_render_hash)].
expect := [first_report == Err("artdir.report_not_found"), stored_reports_under(render_hash) == 1, second_report == Ok(stored_report(render_hash)), unknown_result == Err("artdir.buffer_not_found"), stored_reports_under(unknown_render_hash) == 0].
```

### REQ-ART-023 — Golden format and exact comparison

- **Statement:** A golden is the canonical byte encoding of one view's output at zoom 1, and a golden test passes only on byte equality.
- **Priority:** must

#### AC-ART-023.1 — Header and record layout

- **Criterion:** A golden file begins with the 8-byte magic `EDGOLD01`, then `u32` width, `u32` height, `u16` palette length from 1 to 256, `4 * palette_len` bytes of RGBA palette, and `2 * width * height` bytes of `u16` records in row-major order, with `0xFFFF` for uncovered pixels. Its length equals `18 + 4 * palette_len + 2 * width * height`. Exact.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [golden_values(palette_len_range(1, 256))].
forward := golden_encode.
backward := golden_decode.
expect := [backward(forward(value)) == value, magic_bytes == "EDGOLD01", header_bytes == 18, encoded_length == 18 + 4 * palette_len + 2 * width * height, uncovered_record_code == 0xFFFF].
```

#### AC-ART-023.2 — Byte equality and difference report

- **Criterion:** A golden test passes if and only if the freshly rendered bytes equal the stored bytes, on native and on wasm32 (TEST-ART-035). On failure it reports the first differing record in row-major order, its expected and actual values, and the BLAKE3 digests of both files. Exact.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [stored_golden_file(golden_path), fresh_render_at_zoom_1(view)].
do := [run_golden_test("native"), run_golden_test("wasm32")].
golden := stored_golden_bytes.
tolerance := exact.
expect := [passes == (fresh_bytes == stored_bytes), (passes == true) or (first_difference == first_differing_record_row_major and expected_and_actual_reported == true and digests_reported == [blake3_digest(fresh_bytes), blake3_digest(stored_bytes)])].
```

#### AC-ART-023.3 — Tests never write goldens

- **Criterion:** Running the golden test suite leaves every file in the golden directory unchanged, verified by digest before and after the run. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [golden_directory_digests()].
do := [run_golden_test_suite()].
expect := [golden_directory_digests_after == golden_directory_digests_before].
```

#### AC-ART-023.4 — Zoom is presentation, not golden

- **Criterion:** A golden exists only at zoom 1 (`reference-scenes.md`). A zoomed presentation of a golden is nearest-neighbour export scaling of its records and is never stored as a golden, and no golden header carries a zoom. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(G, golden_file, holds(golden_zoom(G) == 1 and (\+ header_has_zoom(G)))).
evidence := static("golden files of the reference scenes, reference-golden.md").
```

### REQ-ART-024 — Golden regeneration

- **Statement:** A golden changes only through `artdir.golden_regenerate` with a stated reason, and every previous digest is kept.
- **Priority:** must

#### AC-ART-024.1 — Reason required

- **Criterion:** The reason, after trimming whitespace, has between 1 and 500 characters. Otherwise `err:artdir.golden_reason_missing` is returned and nothing is written. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, str, (holds((\+ (1 =< string.length(string.trim(R)) and string.length(string.trim(R)) =< limit.artdir_golden_reason_max))) => holds(artdir.golden_reason_result(R) == Err("artdir.golden_reason_missing"))))
    & all(P, pair(app_state, str), (holds((\+ (1 =< string.length(string.trim(second(P))) and string.length(string.trim(second(P))) =< limit.artdir_golden_reason_max))) => holds(effects(artdir.golden_reason_outcome(first(P), second(P))) == []))).
evidence := [universal, universal].
```

#### AC-ART-024.2 — Identical digest is a no-op

- **Criterion:** When the new bytes have the same BLAKE3 digest as the stored file, the command returns success with no write of a file and no `GoldenRevision` appended. The command returns no error for this case. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [golden_manifest_entry(digest), golden_file_with_digest(digest), stored_render_buffer_encoding_to_same_bytes(render_hash)].
do := [cmd:artdir.golden_regenerate(scene, view, reason, render_hash)].
expect := [result == Unchanged(), golden_files_written == 0, golden_revisions_appended == 0, returns_error == false].
```

#### AC-ART-024.3 — Manifest digests match files

- **Criterion:** After every command, each `GoldenManifestEntry::digest` equals the BLAKE3 digest of the stored file it names, and the newest `GoldenRevision::new_digest` equals that digest. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [golden_manifest(entries), golden_files(stored), golden_revision_history].
do := [cmd:artdir.golden_regenerate(changed_view), cmd:artdir.golden_regenerate(unchanged_view)].
expect := [manifest_digest_equals_file_digest == true, newest_revision_new_digest_equals_entry_digest == true].
```

#### AC-ART-024.4 — Golden status query

- **Criterion:** `qry:artdir.golden_status` for a document returns one `GoldenStatus` row per `GoldenKey` of the golden manifest, ordered by key. For a key whose stored canonical render has the same digest as the manifest digest the state is `Match`; for a stored render with a different digest it is `Differs` with `render_digest` equal to that digest; for a key with no stored render it is `NotRendered` with `render_digest` equal to `None`. A document that does not exist returns `err:artdir.document_not_found`. The query writes nothing and starts no job. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_reference_views, golden_manifest_rows_by_key, stored_render_matching_manifest_digest, stored_render_with_other_digest, view_without_stored_render].
do := [qry:artdir.golden_status(document), qry:artdir.golden_status(missing_document)].
expect := [row_order == keys_ordered_by_key, state_of_matching_rows == Match(), state_of_differing_rows == Differs(), render_digest_of_differing_rows == stored_render_digest, state_of_unrendered_rows == NotRendered(), render_digest_of_unrendered_rows == None(), missing_document_result == Err("artdir.document_not_found"), writes_made == 0, jobs_started == 0].
```

### REQ-ART-025 — Subjective review

- **Statement:** The questions that the measures cannot answer are scored by human reviewers against a fixed rubric with a fixed scoring rule, and each rubric question is paired with measurable constraints.
- **Priority:** must

#### AC-ART-025.1 — Rubric scoring

- **Criterion:** Exactly two reviewers score each of R1 to R5 (`constraints-metrics.md`) from 1 to 5 against the rubric text and the golden views of the reference scenes. The score is the mean of the two scores when they differ by at most 1, and the median of three scores when a third reviewer is needed (they differ by 2 or more). A question passes when its score is at least 3.0. Subjective.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := [reviewers(2), questions(["R1", "R2", "R3", "R4", "R5"]), scale(1, 5), against(rubric_text, golden_views(reference_scenes)), third_reviewer_when_difference_at_least(2)].
expect := [score == mean_of_two_when_difference_at_most(1), score == median_of_three_otherwise, question_passes_when(score >= 3.0)].
```

#### AC-ART-025.2 — Score record

- **Criterion:** The VER `ReviewRecord` values of one golden view hold, for each of R1 to R5, one `RubricScore` per reviewer, each an integer from 1 to 5 (`constraints-metrics.md`, ADR-0427). The check of the review rule rejects a question with a score outside 1 to 5, with fewer than two or more than three scores, with a score that differs from the review rule, or with three scores when the first two differ by at most 1. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, artdir.review_question, holds(artdir.review_rule_rejects(Q) == (artdir.any_score_out_of_range(Q) or array.length(scores(Q)) < 2 or array.length(scores(Q)) > 3 or recorded_score(Q) \== artdir.review_rule_score(Q) or (array.length(scores(Q)) == 3 and artdir.first_two_differ_at_most_one(Q)))))
    & all(V, artdir.review_record, all(R, rubric_question,
        (holds(array.any(["R1", "R2", "R3", "R4", "R5"], Same(R)))
            => all(I, u64, (holds(I < array.len(artdir.reviewers(V)))
                => holds(array.len(artdir.scores_of(V, R, I)) == 1 and 1 =< artdir.score_of(V, R, I) and artdir.score_of(V, R, I) =< 5)))))).
evidence := [universal, universal].
```

#### AC-ART-025.3 — Pairing with measures

- **Criterion:** The pairing table in code maps R1 to `small-features`, `colours-per-asset` and `character-to-landmark`; R2 to the request check `pattern-period` and to both silhouette measures; R3 to the atmosphere level rule (REQ-ART-013); R4 to `palette-conformance`; R5 to `dither-density`. The unit test asserts this table equals the table in `constraints-metrics.md`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(artdir.pairing("R1") == ["small-features", "colours-per-asset", "character-to-landmark"]
    and artdir.pairing("R2") == ["pattern-period", "silhouette-readability-half", "silhouette-readability-quarter"]
    and artdir.pairing("R3") == ["REQ-ART-013"]
    and artdir.pairing("R4") == ["palette-conformance"]
    and artdir.pairing("R5") == ["dither-density"]).
evidence := concrete.
```

### INV-ART-008 — Buffer length invariant

- **Statement:** A `ShadeBuffer` has `input.len() == output.len() == width * height`, with `width` and `height` in 1 to 16384 and `width * height` at most 4194304.
- **Verification:** property

```formal
statement := all(B, shade_buffer, holds(array.length(input(B)) == width(B) * height(B) and array.length(output(B)) == width(B) * height(B) and 1 =< width(B) and width(B) =< limit.artdir_buffer_side_max and 1 =< height(B) and height(B) =< limit.artdir_buffer_side_max and width(B) * height(B) =< limit.artdir_buffer_pixels_max)).
evidence := universal.
```

### INV-ART-009 — Golden header matches scene

- **Statement:** Every stored golden's width and height equal its scene canvas at zoom 1, and its palette length is between 1 and 256.
- **Verification:** property

```formal
statement := all(G, golden_file, holds(width(G) == artdir.scene_width(scene(G), view(G)) and height(G) == artdir.scene_height(scene(G), view(G)) and limit.artdir_palette_min =< palette_len(G) and palette_len(G) =< limit.artdir_palette_max)).
evidence := universal.
```

### INV-ART-010 — Manifest digests

- **Statement:** Every manifest digest equals the BLAKE3 digest of its stored file (AC-ART-024.3).
- **Verification:** property

```formal
statement := all(E, golden_manifest_entry, holds(digest(E) == blake3_digest(stored_bytes(E)))).
evidence := universal.
```
