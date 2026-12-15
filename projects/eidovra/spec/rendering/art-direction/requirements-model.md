# Requirements: art direction model

These requirements define the validity of `ArtDirection` (`model.md`), the resolution of document
overrides (ADR-0401), the palette and ramp rules, the derivation of ramps, the scale rules and the
project limits. Every error code named here is defined in `errors.md`. Every command that changes a
value is defined in `commands-artdir.md` and must enforce these rules before it changes state
(REQ-ART-030).

### REQ-ART-001 — Effective art direction resolution

- **Statement:** The effective art direction of a document is the document's own override when one is present, and the project value otherwise. No field is merged from one value into the other.
- **Priority:** must

#### AC-ART-001.1 — Selection by presence of override

- **Criterion:** For every project state `p` and every document `d`, `effective_art_direction(p, Some(d))` equals `d.art_direction` when that field is `Some`, and equals `p.art_direction` when it is `None`. Equality is structural equality of the whole `ArtDirection` value. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, resolution_case,
        (holds(option.is_some(override(C)))
            => holds(artdir.effective(project_art(C), override(C)) == option.value(override(C))))
      & (holds(option.is_none(override(C)))
            => holds(artdir.effective(project_art(C), override(C)) == project_art(C)))).
evidence := universal.
```

#### AC-ART-001.2 — No field merge

- **Criterion:** When an override is `Some(o)`, the result equals `o` for every combination of project value `p` and override `o` that differ in any subset of the fields of `ArtDirection`. Checked exhaustively over the 2^k subsets of the k top-level fields, with `p` and `o` each differing from the other in exactly that subset. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, field_subset,
        holds(artdir.effective(project_differing(S), Some(override_differing(S))) == override_differing(S))).
evidence := exhaustive.
```

### REQ-ART-002 — Scalars and projection key

- **Statement:** `pixels_per_metre` is a finite value in the range fixed by ADR-0423, and the projection is named by a key that REN resolves to a preset.
- **Priority:** must

#### AC-ART-002.1 — Pixel density range

- **Criterion:** `validate_art_direction` accepts `pixels_per_metre` if and only if it is finite and `1.0 <= pixels_per_metre <= 256.0`. A NaN or infinite value is refused with `NonFiniteInput` (`err:artdir.non_finite`). A finite value outside the range is refused with `FieldOutOfRange` and path `pixels_per_metre`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, f64,
        holds((artdir.pixels_per_metre_check(P) == Ok())
              == (f64.finite(P) and P >= limit.artdir_ppm_min and P =< limit.artdir_ppm_max)))
    & all(P, f64,
        (holds((\+ f64.finite(P)))
            => holds(artdir.pixels_per_metre_check(P) == Err("artdir.non_finite"))))
    & all(P, f64,
        (holds(f64.finite(P) and (P < limit.artdir_ppm_min or P > limit.artdir_ppm_max))
            => holds(artdir.pixels_per_metre_check(P) == Err("artdir.field_out_of_range")
                     and artdir.error_path(artdir.pixels_per_metre_check(P)) == "pixels_per_metre"))).
evidence := [universal, universal, universal].
```

#### AC-ART-002.2 — Projection key resolution

- **Criterion:** The key matches `[a-z][a-z0-9-]{0,47}` and is present in the REN preset table. A key that fails either test is refused with `UnknownProjection`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, str,
        holds((artdir.projection_check(K) == Ok())
              == (str.matches(K, "[a-z][a-z0-9-]{0,47}") and ren.projection_known(K))))
    & all(K, str,
        (holds((\+ (str.matches(K, "[a-z][a-z0-9-]{0,47}") and ren.projection_known(K))))
            => holds(artdir.projection_check(K) == Err("artdir.unknown_projection")))).
evidence := [universal, universal].
```

#### AC-ART-002.3 — Initial projection foreshortening

- **Criterion:** The preset `dimetric-2-1` resolves to a `Projection` whose image of the ground unit square, with corners `(0,0,0)`, `(1,0,0)`, `(1,0,1)` and `(0,0,1)`, has a raster height equal to 0.5 times its raster width, with an absolute error of the ratio (height divided by width) at most 1e-12. Approximate, tolerance 1e-12.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(f64.abs(art.raster_height(art.ground_square_image(art.preset_projection("dimetric-2-1")))
                          / art.raster_width(art.ground_square_image(art.preset_projection("dimetric-2-1"))) - 0.5) =< 1.0e-12).
evidence := concrete.
```

### REQ-ART-003 — Palette and ramp validity

- **Statement:** The palette of an art direction holds between 1 and 256 entries, is the only palette of that art direction, and every palette index used by the art direction is valid in it. Each ramp is a strictly lightness-ordered sequence of distinct palette indices.
- **Priority:** must

#### AC-ART-003.1 — Palette size

- **Criterion:** `validate_art_direction` accepts a palette whose length is between 1 and 256 inclusive, and every entry has alpha 255. Any other palette is refused with `PaletteInvalid`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, palette,
        holds((artdir.palette_check(P) == Ok())
              == (palette.len(P) >= limit.artdir_palette_min and palette.len(P) =< limit.artdir_palette_max and palette.all_opaque(P))))
    & all(P, palette,
        (holds((\+ (palette.len(P) >= limit.artdir_palette_min and palette.len(P) =< limit.artdir_palette_max and palette.all_opaque(P))))
            => holds(artdir.palette_check(P) == Err("artdir.palette_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-003.2 — Ramp shape

- **Criterion:** Each ramp id matches `[a-z][a-z0-9-]{0,47}` and is unique within the art direction. Each ramp has between 2 and 8 steps inclusive. Every step is a valid index of the palette, and no palette index appears twice in one ramp. Any violation is refused with `RampInvalid` and the path of the offending ramp. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, ramp_case,
        holds((artdir.ramp_check(R) == Ok())
              == (str.matches(ramp_id(R), "[a-z][a-z0-9-]{0,47}") and artdir.ramp_id_unique(R)
                  and limit.artdir_ramp_steps_min =< array.len(steps(R)) and array.len(steps(R)) =< limit.artdir_ramp_steps_max
                  and artdir.steps_in_palette(R) and artdir.steps_distinct(R))))
    & all(R, ramp_case,
        (holds((\+ (str.matches(ramp_id(R), "[a-z][a-z0-9-]{0,47}") and artdir.ramp_id_unique(R)
                  and limit.artdir_ramp_steps_min =< array.len(steps(R)) and array.len(steps(R)) =< limit.artdir_ramp_steps_max
                  and artdir.steps_in_palette(R) and artdir.steps_distinct(R))))
            => holds(artdir.ramp_check(R) == Err("artdir.ramp_invalid") and artdir.error_path(artdir.ramp_check(R)) == ramp_path(R)))).
evidence := [universal, universal].
```

#### AC-ART-003.3 — Lightness order

- **Criterion:** For every ramp and every consecutive pair of steps `(steps[i], steps[i+1])`, the OKLab lightness `L` of `palette[steps[i]]` is strictly less than that of `palette[steps[i+1]]`, computed by the transform in `model.md`. A ramp that violates this is refused with `RampNotMonotonic`. Exact, since the comparison is between `f64` values computed by the same fixed sequence of operations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, adjacent_step_case,
        holds((artdir.lightness_pair_check(C) == Ok()) == (oklab.lightness(lower_entry(C)) < oklab.lightness(upper_entry(C)))))
    & all(C, adjacent_step_case,
        (holds((\+ (oklab.lightness(lower_entry(C)) < oklab.lightness(upper_entry(C)))))
            => holds(artdir.lightness_pair_check(C) == Err("artdir.ramp_not_monotonic")))).
evidence := [universal, universal].
```

#### AC-ART-003.4 — One palette, stable indices, render palette

- **Criterion:** The palette of an art direction is `ArtDirection::palette`; no other palette is consulted by the art direction. An `Indexed` render output of a request uses the palette of the effective art direction of that request, entry for entry (the RGBA export of an index is that entry, alpha 255). No ART command reorders a palette entry. The only removal is the trailing slot of `cmd:artdir.set_palette`, whose new length is the current length or one less (AC-ART-034.1). `cmd:artdir.set_palette` replaces entries in place and refuses any change that would leave a ramp step or a fixed outline index out of range (`err:artdir.ramp_invalid`, `err:artdir.outline_invalid`). Exact.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-ART-003.4 combines ART state rules (one palette; set_palette keeps every slot; only the trailing slot may be removed; out-of-range changes are refused) with a render rule (an Indexed render output uses the palette of the effective art direction, entry for entry). The render sentence concerns REN output, not an ART value. Should it be left out of this formal block (it belongs to a REN criterion), or stated over a render function?

### REQ-ART-004 — Family to ramp mapping

- **Statement:** Every material family has exactly one default ramp, and that ramp exists. `family_ramps` is the only record of family defaults.
- **Priority:** must

#### AC-ART-004.1 — Complete family table

- **Criterion:** `family_ramps` has exactly one entry for each of the <!--n:variants:MaterialFamily-->12 variants of `MaterialFamily`, and each entry names a ramp present in `ramps`. A missing entry is refused with `err:artdir.family_unmapped` (`FamilyUnmapped`), and a dangling name with `err:artdir.ramp_not_found` (`RampNotFound`). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.len(material_family_variants()) == 12)
    & all(C, family_case,
        (holds(artdir.validate_family(art(C)) == Ok())
            => holds(artdir.family_entry_count(family_ramps(art(C)), family(C)) == 1 and artdir.family_ramp_present(art(C), family(C)))))
    & all(C, family_case,
        (holds(artdir.family_entry_count(family_ramps(art(C)), family(C)) == 0)
            => holds(artdir.validate_family(art(C)) == Err("artdir.family_unmapped"))))
    & all(C, family_case,
        (holds(artdir.family_ramp_dangling(art(C), family(C)))
            => holds(artdir.validate_family(art(C)) == Err("artdir.ramp_not_found")))).
evidence := [concrete, universal, universal, universal].
```

### REQ-ART-005 — Shading band validity

- **Statement:** The shading band description has between 2 and 6 bands, ordered thresholds in the encoded shading value and band steps, and every ramp that a material or family default uses has enough steps for the highest band.
- **Priority:** must

#### AC-ART-005.1 — Band count and threshold count

- **Criterion:** `band_steps.len()` is between 2 and 6 inclusive, and `thresholds.len() == band_steps.len() - 1`. Otherwise `BandsInvalid`. Exact.
  Thresholds are integers in Q16 (`pixel-rules.md`), so the rule is checked on the stored integers.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, shading_bands,
        holds((artdir.bands_check(B) == Ok())
              == (array.len(band_steps(B)) >= 2 and array.len(band_steps(B)) =< 6
                  and array.len(thresholds(B)) == array.len(band_steps(B)) - 1)))
    & all(B, shading_bands,
        (holds((\+ (array.len(band_steps(B)) >= 2 and array.len(band_steps(B)) =< 6
                  and array.len(thresholds(B)) == array.len(band_steps(B)) - 1)))
            => holds(artdir.bands_check(B) == Err("artdir.bands_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-005.2 — Value ranges and ordering

- **Criterion:** `ambient` is in `[0.0, 1.0)`. Each threshold is an integer in `1 ..= 65535` (Q16 of the encoded scalar) and the thresholds are strictly increasing. `band_steps` is strictly increasing, and each element is at most 7. Otherwise `BandsInvalid`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, shading_bands,
        holds((artdir.bands_check(B) == Ok())
              == (ambient(B) >= 0.0 and ambient(B) < 1.0
                  and array.all_in(thresholds(B), 1, 65535) and array.strictly_increasing(thresholds(B))
                  and array.strictly_increasing(band_steps(B)) and array.all_at_most(band_steps(B), 7))))
    & all(B, shading_bands,
        (holds((\+ (ambient(B) >= 0.0 and ambient(B) < 1.0
                  and array.all_in(thresholds(B), 1, 65535) and array.strictly_increasing(thresholds(B))
                  and array.strictly_increasing(band_steps(B)) and array.all_at_most(band_steps(B), 7))))
            => holds(artdir.bands_check(B) == Err("artdir.bands_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-005.3 — Band steps fit the ramps

- **Criterion:** For every ramp referenced by `family_ramps`, and for every ramp referenced by a material in the project library, `steps.len() > max(band_steps)`. Otherwise `BandRampTooShort`. The material check is performed by the material commands (`commands-material.md`) and by the art direction commands that change `band_steps` or a ramp. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, ramp_band_case,
        (holds(array.len(steps(ramp(C))) =< array.max(band_steps(art(C))))
            => holds(artdir.band_check(C) == Err("artdir.band_ramp_too_short"))))
    & all(C, ramp_band_case,
        holds((artdir.band_check(C) == Ok()) == (array.len(steps(ramp(C))) > array.max(band_steps(art(C)))))).
evidence := [universal, universal].
```

### REQ-ART-006 — Ramp derivation

- **Statement:** `derive_ramp` produces a ramp of `n` steps from a base colour and a `RampDerivation` by one fixed sequence of operations. The result is valid under REQ-ART-003 or the derivation is refused.
- **Priority:** must

#### AC-ART-006.1 — Derivation algorithm

- **Criterion:** For `n` steps with `t_i = i / (n - 1)` for `i` in `0..n`, and `(L0, C0, h0)` the OKLCH values of `base`: `L_i = lightness_lo + (lightness_hi - lightness_lo) * t_i`; `h_i = h0 + shadow_hue_shift_deg * (1 - t_i) + highlight_hue_shift_deg * t_i` in degrees; `C_i = C0 * (chroma_lo * (1 - t_i) + chroma_hi * t_i)`. The candidate `C_i` is passed through `gamut_chroma(L_i, C_i, h_i)` of `model.md` (32 bisection iterations, `in_gamut` tested on the linear channels before the sRGB transfer). Each channel of the result is converted to linear sRGB, encoded by the sRGB transfer of `model.md`, and quantized by `round(255 * c)` with round half to even; alpha is 255. The output is bit-identical to the reference fixtures in `TEST-ART-009`. Exact.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-ART-006.1 is a full algorithm (OKLCH steps, the 32-step gamut bisection, sRGB encoding and rounding) whose output must also be bit-identical to the reference fixtures of TEST-ART-009. The algorithm can be stated, but the fixture values are not in this criterion. Should the block restate the algorithm in full, or should the fixture comparison be a separate conformance criterion?

#### AC-ART-006.2 — Derivation parameters

- **Criterion:** `derive_ramp` refuses with `RampDerivationInvalid` when `n` is not between 2 and 8, when `lightness_lo` or `lightness_hi` is outside `[0.0, 1.0]`, when `lightness_lo >= lightness_hi`, when a hue shift is outside `[-60.0, 60.0]`, or when a chroma multiplier is outside `[0.0, 1.5]`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, derivation_case,
        (holds(n(C) < 2 or n(C) > 8 or lightness_lo(C) < 0.0 or lightness_lo(C) > 1.0
               or lightness_hi(C) < 0.0 or lightness_hi(C) > 1.0 or lightness_lo(C) >= lightness_hi(C)
               or shadow_hue_shift_deg(C) < -60.0 or shadow_hue_shift_deg(C) > 60.0
               or highlight_hue_shift_deg(C) < -60.0 or highlight_hue_shift_deg(C) > 60.0
               or chroma_lo(C) < 0.0 or chroma_lo(C) > 1.5 or chroma_hi(C) < 0.0 or chroma_hi(C) > 1.5)
            => holds(artdir.derive_ramp(C) == Err("artdir.ramp_derivation_invalid")))).
evidence := universal.
```

#### AC-ART-006.3 — Derived ramp is valid

- **Criterion:** After quantization, the derived entries satisfy AC-ART-003.3. A derivation whose quantized entries are not strictly lightness-ordered is refused with `RampNotMonotonic` and no palette entry is appended. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, derivation_case,
        (holds(artdir.derive_ramp(C) == Ok()) => holds(artdir.derived_strictly_ordered(C))))
    & all(C, derivation_case,
        (holds((\+ artdir.derived_strictly_ordered(C)))
            => holds(artdir.derive_ramp(C) == Err("artdir.ramp_not_monotonic") and artdir.appended_count(C) == 0))).
evidence := [universal, universal].
```

### REQ-ART-007 — Light convention

- **Statement:** The key light direction is a unit vector that points upward, so that surfaces facing up are lit.
- **Priority:** must

#### AC-ART-007.1 — Unit length and upward direction

- **Criterion:** `to_light` is accepted if and only if `| |to_light| - 1 | <= 1e-9` and `to_light.y > 0`. Otherwise `LightInvalid`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, vec3,
        holds((artdir.light_check(V) == Ok())
              == (f64.abs(f64.sqrt(vec3.x(V) * vec3.x(V) + vec3.y(V) * vec3.y(V) + vec3.z(V) * vec3.z(V)) - 1.0) =< 1.0e-9
                  and vec3.y(V) > 0.0)))
    & all(V, vec3,
        (holds((\+ (f64.abs(f64.sqrt(vec3.x(V) * vec3.x(V) + vec3.y(V) * vec3.y(V) + vec3.z(V) * vec3.z(V)) - 1.0) =< 1.0e-9
                  and vec3.y(V) > 0.0)))
            => holds(artdir.light_check(V) == Err("artdir.light_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-007.2 — Preset light vector

- **Criterion:** The preset `to_light` equals `(-1, 1, 1) / sqrt(3)` with each component within 1e-12 of the reference value. Approximate, tolerance 1e-12.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(f64.abs(vec3.x(art.preset_to_light()) - (-1.0 / f64.sqrt(3.0))) =< 1.0e-12
        and f64.abs(vec3.y(art.preset_to_light()) - (1.0 / f64.sqrt(3.0))) =< 1.0e-12
        and f64.abs(vec3.z(art.preset_to_light()) - (1.0 / f64.sqrt(3.0))) =< 1.0e-12).
evidence := concrete.
```

### REQ-ART-008 — Atmospheric perspective validity

- **Statement:** The atmospheric perspective has a non-negative start distance, an end distance beyond the start, at most four levels and an existing haze ramp.
- **Priority:** must

#### AC-ART-008.1 — Atmosphere validation

- **Criterion:** `near_m` and `far_m` are finite with `0.0 <= near_m <= 65536.0` and `0.0 <= far_m <= 65536.0`; `far_q > near_q`, where `near_q = round_half_even(near_m * 256)` and `far_q = round_half_even(far_m * 256)` (`pixel-rules.md`, Atmospheric perspective); `0 <= levels <= 4`; and `haze_ramp` names a ramp in `ramps`. Violations of the first three return `AtmosphereInvalid`; a missing haze ramp returns `RampNotFound`. A pair with `far_m - near_m` below 1/256 m, for example `near_m` 10.0 and `far_m` 10.001, quantizes to `far_q == near_q` and is refused, so the division of `atmosphere_level` never has a zero divisor. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, atmosphere_case,
        (holds(f64.finite(near_m(A)) and f64.finite(far_m(A))
               and near_m(A) >= 0.0 and near_m(A) =< 65536.0 and far_m(A) >= 0.0 and far_m(A) =< 65536.0
               and pixel.atmosphere_q(far_m(A)) > pixel.atmosphere_q(near_m(A))
               and levels(A) >= 0 and levels(A) =< 4 and artdir.has_ramp(art(A), haze_ramp(A)))
            => holds(artdir.atmosphere_check(A) == Ok())))
    & all(A, atmosphere_case,
        (holds((\+ (f64.finite(near_m(A)) and f64.finite(far_m(A))
               and near_m(A) >= 0.0 and near_m(A) =< 65536.0 and far_m(A) >= 0.0 and far_m(A) =< 65536.0
               and pixel.atmosphere_q(far_m(A)) > pixel.atmosphere_q(near_m(A))
               and levels(A) >= 0 and levels(A) =< 4)))
            => holds(artdir.atmosphere_check(A) == Err("artdir.atmosphere_invalid"))))
    & all(A, atmosphere_case,
        (holds((f64.finite(near_m(A)) and f64.finite(far_m(A))
               and near_m(A) >= 0.0 and near_m(A) =< 65536.0 and far_m(A) >= 0.0 and far_m(A) =< 65536.0
               and pixel.atmosphere_q(far_m(A)) > pixel.atmosphere_q(near_m(A))
               and levels(A) >= 0 and levels(A) =< 4 and (\+ artdir.has_ramp(art(A), haze_ramp(A)))))
            => holds(artdir.atmosphere_check(A) == Err("artdir.ramp_not_found")))).
evidence := [universal, universal, universal].
```

#### AC-ART-008.2 — Disabled atmosphere

- **Criterion:** When `levels == 0`, `atmosphere_level(d)` returns 0 for every finite `d`. This follows from the first branch of the level rule (`levels == 0` returns 0 before any other value is read), and the unit test checks the branch for the set `{0, 1, 10, 100, 10000}` metres. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, atmosphere_case, all(D, f64,
        (holds(levels(A) == 0 and f64.finite(D)) => holds(pixel.atmosphere_level(pixel.atmosphere_q(D), pixel.atmosphere_q(near_m(A)), pixel.atmosphere_q(far_m(A)), levels(A)) == 0)))).
evidence := universal.
```

### REQ-ART-015 — Character scale

- **Statement:** The reference character height and the minimum environment ratio are within fixed ranges, and the landmark objects of scenes respect the ratio.
- **Priority:** must

#### AC-ART-015.1 — Scale ranges

- **Criterion:** `reference_height_m` is accepted in `[0.5, 3.0]` and `min_environment_ratio` in `[1.0, 50.0]`. Otherwise `ScaleInvalid`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, character_scale,
        holds((artdir.scale_check(S) == Ok())
              == (reference_height_m(S) >= 0.5 and reference_height_m(S) =< 3.0
                  and min_environment_ratio(S) >= 1.0 and min_environment_ratio(S) =< 50.0)))
    & all(S, character_scale,
        (holds((\+ (reference_height_m(S) >= 0.5 and reference_height_m(S) =< 3.0
                  and min_environment_ratio(S) >= 1.0 and min_environment_ratio(S) =< 50.0)))
            => holds(artdir.scale_check(S) == Err("artdir.scale_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-015.2 — Landmark height in scene fixtures

- **Criterion:** In every reference scene (`reference-scenes.md`), the height of the `landmark` asset is at least `min_environment_ratio * reference_height_m` metres. In `meadow-edge` the oak is 14.5 m and the threshold is 12.8 m. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, reference_scene,
        holds(landmark_height(S) >= min_environment_ratio(scale_of(S)) * reference_height_m(scale_of(S))))
    & holds(landmark_height(meadow_edge) == 14.5 and landmark_threshold(meadow_edge) == 12.8).
evidence := [exhaustive, concrete].
```

#### AC-ART-015.3 — Landmark admission for placements

- **Criterion:** `landmark_admitted(h, scale)` returns `Ok(())` if and only if `h >= scale.min_environment_ratio * scale.reference_height_m`, where `h` is the height in metres of the placed object (its top minus its base), and returns `Err(ArtDirError::LandmarkTooSmall)`, which is `err:artdir.landmark_too_small`, otherwise. ENV refuses every placement of a `landmark`-tagged object for which the function returns the error (DEF-ENV-R7-770). The check is the placement rule; the buffer measure `character-to-landmark` (AC-ART-020.7) is its drawn counterpart. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, landmark_case,
        holds((artdir.landmark_admitted(height(C), scale(C)) == Ok())
              == (height(C) >= min_environment_ratio(scale(C)) * reference_height_m(scale(C)))))
    & all(C, landmark_case,
        (holds((\+ (height(C) >= min_environment_ratio(scale(C)) * reference_height_m(scale(C)))))
            => holds(artdir.landmark_admitted(height(C), scale(C)) == Err("artdir.landmark_too_small"))))
    & all(C, landmark_case,
        (holds(landmark_tagged(object(C)))
            => holds(env.landmark_too_small(app(C), document(C), object(C)) == (artdir.landmark_admitted(height(C), scale(C)) \== Ok())))).
evidence := [universal, universal, universal].
```

### REQ-ART-027 — Resource limits

- **Statement:** Every collection in an art direction, in the project libraries and in a render buffer has a fixed maximum, and a change or request that would exceed it is refused.
- **Priority:** must

#### AC-ART-027.1 — Limit table

- **Criterion:** The following limits are enforced exactly: palette entries 1 to 256; ramps 1 to 64; steps per ramp 2 to 8; bands 2 to 6; materials per project 4096; patterns per project 1024; render buffer side 1 to 16384 pixels; render buffer pixels 4194304 at most; golden views per scene 1 to 8; scenes 3. Exceeding a ramp limit returns `err:artdir.limit_reached`; exceeding a palette limit returns `PaletteFull` (`err:artdir.palette_full`) when appending or `PaletteInvalid` (`err:artdir.palette_invalid`) when setting; exceeding a material or pattern limit returns `err:material.limit_reached`; exceeding a buffer limit returns `err:artdir.buffer_too_large`. Exact.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-ART-027.1 lists the limits and the error each exceeded limit returns, but the commands that enforce each limit (ramp creation, palette append and set, material and pattern creation, the render buffer request) are not all named, and the limits for bands (2 to 6), the render buffer side minimum (1), golden views per scene (1 to 8) and scenes (3) have no limit.* definition. Should the block state the limit constants under new names and the error of each enforcing command, and which command names should it use?

#### AC-ART-027.2 — Refusal leaves state unchanged

- **Criterion:** A command refused by a limit returns its error and the project state is identical, byte for byte in its canonical encoding, to the state before the command. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_state("S0"), command_at_limit("limit_cmd")].
do := [cmd("limit_cmd")].
expect := [refused_by_limit(result) == true, canonical_encoding(state_after) == canonical_encoding(state("S0"))].
```

#### AC-ART-027.3 — Buffer sizes

- **Criterion:** `size_of::<ShadeInput>() <= 128` and `size_of::<ArtPixel>() <= 5` on native and wasm32, asserted by a compile-time or unit check. At the pixel limit of 4194304 the two per-pixel vectors of a `ShadeBuffer` therefore hold at most `4194304 * 133` bytes (557842432 bytes, about 532 MiB), within the 4 GiB address space of wasm32, and a request that would exceed the pixel limit is refused before allocation. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(mem.size_of_native("ShadeInput") =< 128 and mem.size_of_wasm32("ShadeInput") =< 128)
    & holds(mem.size_of_native("ArtPixel") =< 5 and mem.size_of_wasm32("ArtPixel") =< 5)
    & holds(limit.artdir_buffer_pixels_max * (128 + 5) == 557842432 and 557842432 < 4294967296)
    & all(R, buffer_request,
        (holds(pixels(R) > limit.artdir_buffer_pixels_max)
            => holds(artdir.request_result(R) == Err("artdir.buffer_too_large") and allocated_bytes(R) == 0))).
evidence := [concrete, concrete, concrete, universal].
```

### REQ-ART-034 — Palette index identity and the editor's view

- **Statement:** A palette index names a slot of the palette for as long as the slot exists; the art direction never remaps indices, and the value the editor reads about the art direction is a derived view with no state of its own (ADR-0427).
- **Priority:** must

#### AC-ART-034.1 — Index stability under palette replacement

- **Criterion:** For every valid art direction `a` and every palette replacement `p'` accepted by `cmd:artdir.set_palette`, `p'` has the length of `a.palette` or one less, the result keeps every slot it has at the same index, every ramp of `a` has the same `steps` in the result, every fixed outline index is unchanged, and `set_palette` returns a `ContentHash` and no index map. A replacement of any other length is refused with `err:artdir.palette_invalid` (`ADR-0435`). Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, palette_replacement_case,
        (holds(artdir.set_palette_accepted(C))
            => holds((palette.len(new_palette(C)) == palette.len(palette(art(C)))
                      or palette.len(new_palette(C)) == palette.len(palette(art(C))) - 1)
                     and artdir.slots_kept(C)
                     and ramp_steps_map(artdir.art_after_set_palette(C)) == ramp_steps_map(art(C))
                     and artdir.outline_fixed_indices(artdir.art_after_set_palette(C)) == artdir.outline_fixed_indices(art(C))
                     and artdir.result_kind(cmd:artdir.set_palette(C)) == "content_hash")))
    & all(C, palette_replacement_case,
        (holds((\+ (palette.len(new_palette(C)) == palette.len(palette(art(C))) or palette.len(new_palette(C)) == palette.len(palette(art(C))) - 1)))
            => holds(cmd:artdir.set_palette(C) == Err("artdir.palette_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-034.2 — View equals its source

- **Criterion:** For every valid art direction `a` and material library `m`, `art_direction_view(a, m)` has `palette` equal to `a.palette`, `ramps` mapping each `RampId` to the `steps` of `a.ramps[id]`, `band_count` equal to `a.shading.band_steps.len()`, and `materials` mapping each `Id<Material>` of `m` to its `ramp`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, view_case,
        holds(palette(view(C)) == palette(art(C))
              and ramps(view(C)) == ramp_steps_map(art(C))
              and band_count(view(C)) == array.len(band_steps(shading(art(C))))
              and materials(view(C)) == material_ramps(library(C)))).
evidence := universal.
```

### INV-ART-001 — Art direction validity

- **Statement:** Every `ArtDirection` stored in the project or in a document override satisfies `validate_art_direction`.
- **Verification:** property

```formal
statement := all(A, stored_art_direction, holds(artdir.validate_art_direction(A) == Ok())).
evidence := universal.
```

### INV-ART-002 — Ramp lightness order

- **Statement:** Every ramp of every stored art direction has strictly increasing OKLab lightness across its steps (AC-ART-003.3).
- **Verification:** property

```formal
statement := all(C, art_ramp_case, all(I, u64,
        (holds(I + 1 < array.len(steps(ramp(C))))
            => holds(oklab.lightness(palette.at(palette(art(C)), array.get(steps(ramp(C)), I))) < oklab.lightness(palette.at(palette(art(C)), array.get(steps(ramp(C)), I + 1))))))).
evidence := universal.
```

### INV-ART-003 — Band steps fit the ramps

- **Statement:** For every ramp referenced by `family_ramps` or by a material, the ramp has more steps than the highest band step (AC-ART-005.3).
- **Verification:** property

```formal
statement := all(C, ramp_band_case, holds(array.len(steps(ramp(C))) > array.max(band_steps(art(C))))).
evidence := universal.
```

### INV-ART-004 — Thresholds are separated by more than the dither width

- **Statement:** For consecutive thresholds, `thresholds[i+1] - thresholds[i] > dither.transition_width`, in the Q16 units of the encoded shading value `e` (ADR-0424, ADR-0426), so that no value `e` lies in two dither windows (ADR-0403, `pixel-rules.md`).
- **Verification:** property

```formal
statement := all(C, consecutive_threshold_case,
        holds(second(C) - first(C) > transition_width(dither(art(C))))).
evidence := universal.
```

### INV-ART-011 — Palette indices are in range and stable

- **Statement:** Every palette index held by a stored art direction (ramp steps and `OutlineColour::Fixed`) is less than the palette length, and the palette entry at an index is changed only by `cmd:artdir.set_palette` or `cmd:artdir.ramp_derive`, which never move an entry.
- **Verification:** property
- **Formal:** ? INV-ART-011 has two claims: every palette index held by a stored art direction (ramp steps and `OutlineColour::Fixed`) is less than the palette length, which can be stated over the ramp steps and the fixed outline index; and the palette entry at an index changes only through `cmd:artdir.set_palette` or `cmd:artdir.ramp_derive`, which never move an entry, a transition claim already carried by AC-ART-034.1 and AC-ART-003.4. Should the block state the range claim only, or the transition claim too?
