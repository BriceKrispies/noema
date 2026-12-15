# Requirements: per-pixel rules

These requirements fix the output of `shade_pixel` (`pixel-rules.md`): the shading value, the encoded
band scalar, band quantization, the band hysteresis, dithering, the outline pass, atmospheric
perspective, detail density and the surface anchoring of dither and pattern samples. Each rule is pure
and exact unless a tolerance is stated.

### REQ-ART-009 — Shading value, encoded scalar and band quantization

- **Statement:** The shading value, its sRGB encoding, the band and the dither flag of a covered pixel are computed by the formulas of `pixel-rules.md` and nothing else.
- **Priority:** must

#### AC-ART-009.1 — Shading value and encoding

- **Criterion:** With `N = input.normal` (Q14 integers), `L = LIGHT_Q14`, `a = AMBIENT_Q15`: `d = 0` when `input.in_shadow` and `cast_shadow_zeroes_diffuse` are both true; otherwise `dot = N.x * L.x + N.y * L.y + N.z * L.z` and `d = clamp(((dot + 4096) >> 13), 0, 32768)`. `s = a + ((((32768 - a) * d) + 16384) >> 15)` in linear Q15, so `s` lies in `[a, 32768]`. `e = SRGB_ENCODE_Q16[(s + 4) >> 3]`, where the table is generated once from the sRGB transfer of `model.md` (AC-ART-033.2). These formulas are the ones of the `shade_value` procedure of `pixel-rules.md` (Shading value), with the operator grouping stated there: a `>>` whose left operand is compound has that operand in parentheses, and no reader relies on the default C, Rust or WGSL operator order. Every operation is 32-bit integer arithmetic. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, shade_case,
        holds(pixel.shade_value(normal(C), light_q14(C), in_shadow(C), zeroes(C), ambient_q15(C))
              == pixel.srgb_encode_q16(((pixel.linear_light(ambient_q15(C), pixel.diffuse(normal(C), light_q14(C), in_shadow(C), zeroes(C))) + 4) >> 3)))).
evidence := universal.
```

#### AC-ART-009.2 — Band quantization with dither windows

- **Criterion:** `quantize` returns the band and dither flag exactly as the dither branch of `pixel-rules.md` states, with the Q16 scalar `e`. The dither window of threshold `t_i` is `0 <= x2 <= 2w` with `x2 = 2 (e - t_i) + w` (equivalently `|e - t_i| <= w / 2`). For `DitherKind::Bayer2`, `Bayer4` and `Bayer8`, a dithered band is `i + 1` exactly when `x2 * k^2 > (2 D + 1) * w`, with `D = D[ya mod k][xa mod k]` (row `y` first), the Bayer index of the surface lattice, where `xa = surface_metric_q[0] >> 8` and `ya = surface_metric_q[1] >> 8` are the surface lattice coordinates of `pixel-rules.md` (the same `xa` and `ya` as AC-ART-009.6), and `mod k` is the residue in `0 .. k-1` (`xa & (k - 1)` and `ya & (k - 1)` in `pixel-rules.md`). This is the integer form of `f > tau` for `f = x2 / (2w)` and `tau = (2D + 1) / (2 k^2)`. For `DitherKind::Hash`, the band is given by AC-ART-009.6. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, bayer_window_case,
        (holds(pixel.window_index(e(C), thresholds(C), dither_on(C), w(C)) == Some(i(C)) and dither_on(C) and w(C) > 0
               and (kind(C) == Bayer2() or kind(C) == Bayer4() or kind(C) == Bayer8()))
            => holds(pixel.quantize(e(C), thresholds(C), mx(C), my(C), dither_on(C), w(C), kind(C), prev(C))
                     == pair((( 2 * (e(C) - array.get(thresholds(C), i(C))) + w(C)) * pixel.bayer_k(kind(C)) * pixel.bayer_k(kind(C))
                               > (2 * pixel.bayer_d(pixel.bayer_k(kind(C)), int.rem_euclid(mx(C) >> 8, pixel.bayer_k(kind(C))), int.rem_euclid(my(C) >> 8, pixel.bayer_k(kind(C)))) + 1) * w(C)
                               -> i(C) + 1 ; i(C)), true)))).
evidence := universal.
```

#### AC-ART-009.3 — Band range and non-window band

- **Criterion:** The returned band is in `0..n` where `n = band_steps.len()`. When no dither window applies and the hysteresis rule (AC-ART-009.5) does not hold a previous band, the band equals the number of thresholds `t_i` with `t_i <= e`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, quantize_case,
        holds(pair.fst(pixel.quantize(e(C), thresholds(C), mx(C), my(C), dither_on(C), w(C), kind(C), prev(C))) >= 0
              and pair.fst(pixel.quantize(e(C), thresholds(C), mx(C), my(C), dither_on(C), w(C), kind(C), prev(C))) < array.len(thresholds(C)) + 1))
    & all(C, quantize_case,
        (holds(pixel.window_index(e(C), thresholds(C), dither_on(C), w(C)) == None()
               and pixel.hysteresis(e(C), thresholds(C), prev(C)) == pixel.base_band(e(C), thresholds(C)))
            => holds(pair.fst(pixel.quantize(e(C), thresholds(C), mx(C), my(C), dither_on(C), w(C), kind(C), prev(C))) == array.count_at_most(thresholds(C), e(C))))).
evidence := [universal, universal].
```

#### AC-ART-009.4 — Normal length check

- **Criterion:** `shade_pixel` returns `err:artdir.normal_invalid` (`NormalInvalid`) for a covered pixel with a material whose Q14 normal satisfies `|N.x^2 + N.y^2 + N.z^2 - 2^28| > 65536` (`NORMAL_TOL_Q28`), and it accepts every normal within that tolerance. Every Q14 rounding of a unit vector is within the tolerance (`pixel-rules.md`), so no correctly quantized normal is refused. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, normal_case,
        (holds((\+ (int.abs(normal_norm_sq(C) - 268435456) =< 65536)))
            => holds(pixel.shade_check(C) == Err("artdir.normal_invalid"))))
    & all(C, normal_case,
        (holds(int.abs(normal_norm_sq(C) - 268435456) =< 65536)
            => holds(pixel.shade_check(C) \== Err("artdir.normal_invalid"))))
    & all(V, unit_vector,
        holds(int.abs(normal_norm_sq(pixel.quantize_normal(V)) - 268435456) =< 65536)).
evidence := [universal, universal, universal].
```

#### AC-ART-009.5 — Band hysteresis

- **Criterion:** With `H = HYSTERESIS_Q16 = 1311` (0.02 in Q16), `b0` the base band of AC-ART-009.3 and `prev` the `temporal_band` (`None`, or a value `>= n` treated as `None`), and when the dither branch does not apply: if `prev` is `None` the band is `b0`; if `b0 == prev + 1` the band is `b0` when `e >= t_prev + H` and `prev` otherwise; if `b0 + 1 == prev` the band is `b0` when `e < t_(prev-1) - H` and `prev` otherwise; in every other case the band is `b0`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, hysteresis_case,
        (holds(prev(C) == None() and no_window(C))
            => holds(pixel.hysteresis(e(C), thresholds(C), prev(C)) == pixel.base_band(e(C), thresholds(C)))))
    & all(C, hysteresis_case,
        (holds(prev(C) \== None() and no_window(C) and pixel.base_band(e(C), thresholds(C)) == option.value(prev(C)) + 1)
            => holds(pixel.hysteresis(e(C), thresholds(C), prev(C))
                     == (e(C) >= array.get(thresholds(C), option.value(prev(C))) + 1311 -> pixel.base_band(e(C), thresholds(C)) ; option.value(prev(C))))))
    & all(C, hysteresis_case,
        (holds(prev(C) \== None() and no_window(C) and pixel.base_band(e(C), thresholds(C)) + 1 == option.value(prev(C)))
            => holds(pixel.hysteresis(e(C), thresholds(C), prev(C))
                     == (e(C) < array.get(thresholds(C), option.value(prev(C)) - 1) - 1311 -> pixel.base_band(e(C), thresholds(C)) ; option.value(prev(C))))))
    & all(C, hysteresis_case,
        (holds(prev(C) \== None() and no_window(C) and pixel.base_band(e(C), thresholds(C)) \== option.value(prev(C)) + 1
               and pixel.base_band(e(C), thresholds(C)) + 1 \== option.value(prev(C)))
            => holds(pixel.hysteresis(e(C), thresholds(C), prev(C)) == pixel.base_band(e(C), thresholds(C)))))
    & all(C, hysteresis_case,
        (holds(prev(C) \== None() and option.value(prev(C)) >= array.len(thresholds(C)) + 1 and no_window(C))
            => holds(pixel.hysteresis(e(C), thresholds(C), prev(C)) == pixel.base_band(e(C), thresholds(C))))).
evidence := [universal, universal, universal, universal, universal].
```

#### AC-ART-009.6 — Procedural band dither

- **Criterion:** For `DitherKind::Hash { seed }`, when the dither branch applies (the window of AC-ART-009.2 holds, `dither_on` and `w > 0`) and with `xa = surface_metric_q[0] >> 8` and `ya = surface_metric_q[1] >> 8` (the surface lattice coordinates of `pixel-rules.md`, the same as the Bayer kinds), `level = (255 * x2 + w) div (2 * w)` (integer division, `x2` as in AC-ART-009.2), the band is `i + 1` exactly when `dither_select(BandDither::Hash { seed }, xa, ya, level)` is true, and `i` otherwise. `dither_select` is the function of `raster/dithering.md` section 8.6 (REQ-RAS-043, ADR-0363). The level is 0 at `x2 = 0`, 255 at `x2 = 2w`, and non-decreasing in `x2`, so the band is monotone in `e` on a window for a fixed surface position. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, hash_dither_case,
        (holds(in_window(C) and dither_on(C) and w(C) > 0)
            => holds(pixel.quantize(e(C), thresholds(C), mx(C), my(C), dither_on(C), w(C), Hash(seed(C)), prev(C))
                     == pair((dither_select(Hash(seed(C)), xa(C), ya(C), pixel.blend_level(x2(C), w(C))) -> i(C) + 1 ; i(C)), true))))
    & all(W, window_width, (holds(W > 0) => holds(pixel.blend_level(0, W) == 0 and pixel.blend_level(2 * W, W) == 255)))
    & all(C, monotone_case,
        (holds(x2_lo(C) =< x2_hi(C))
            => holds(pixel.blend_level(x2_lo(C), w(C)) =< pixel.blend_level(x2_hi(C), w(C))))).
evidence := [universal, universal, universal].
```

### REQ-ART-010 — Bayer matrices

- **Statement:** The ordered-dither matrices are exactly the Bayer index matrices of `pixel-rules.md`.
- **Priority:** must

#### AC-ART-010.1 — Matrix values

- **Criterion:** `D2`, `D4` and `D8` equal the values in `pixel-rules.md` entry for entry, and each is a permutation of `0 .. k*k`. The recurrence `D_{2k}(x,y) = 4 D_k(x mod k, y mod k) + D2(floor(x/k), floor(y/k))` reproduces `D4` from `D2` and `D8` from `D4`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(pixel.bayer_table(2) == [[0, 2], [3, 1]]
        and pixel.bayer_table(4) == [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
        and pixel.bayer_table(8) == [[0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26], [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22], [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25], [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21]])
    & all(K, bayer_size, holds(array.is_permutation(array.flatten(pixel.bayer_table(K)), array.range(0, K * K))))
    & all(X, coord4, all(Y, coord4, holds(pixel.bayer_d(4, X, Y) == 4 * pixel.bayer_d(2, X rem 2, Y rem 2) + pixel.bayer_d(2, X / 2, Y / 2))))
    & all(X, coord8, all(Y, coord8, holds(pixel.bayer_d(8, X, Y) == 4 * pixel.bayer_d(4, X rem 4, Y rem 4) + pixel.bayer_d(2, X / 4, Y / 4)))).
evidence := [concrete, exhaustive, exhaustive, exhaustive].
```

#### AC-ART-010.2 — Threshold values

- **Criterion:** For each kind the set of thresholds `(D + 0.5) / k^2` has `k^2` distinct values, all in `(0, 1)`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, bayer_size,
        holds(array.distinct_count(pixel.bayer_thresholds(K)) == K * K and array.all_open_unit(pixel.bayer_thresholds(K)))).
evidence := exhaustive.
```

### REQ-ART-011 — Dither eligibility

- **Statement:** A pixel takes the dither branch only when every eligibility condition of `pixel-rules.md` holds. The dither decision is made before the outline pass, and the outline pass never clears the dither flag.
- **Priority:** must

#### AC-ART-011.1 — Four conditions

- **Criterion:** The dither branch is taken if and only if all of these hold: `kind != None`; `transition_width > 0`; `material.dither_allowed`; and the material family is in `allowed_families`. The outline state does not enter the condition. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, bool, all(B, bool, all(F, bool, all(G, bool,
        holds(pixel.dither_branch(A, B, F, G) == ((\+ A) and B and F and G)))))).
evidence := exhaustive.
```

#### AC-ART-011.2 — Outline wins over dither

- **Criterion:** An outlined pixel has `outlined = true`, its index equals the outline colour (REQ-ART-012), and its `dithered` flag is the value computed by the dither decision before the outline pass. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, outline_case,
        (holds(outline_marked(C))
            => holds(index(pixel.outline_result(C)) == Some(colour(C)) and outlined(pixel.outline_result(C)) == true
                     and dithered(pixel.outline_result(C)) == dither_decision(C)))).
evidence := universal.
```

#### AC-ART-011.3 — Emissive pixels

- **Criterion:** An emissive material returns `band = 0`, `dithered = false`, and the palette index `steps[min(level, len - 1)]` of its emissive ramp, for every shading input. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, emissive_case,
        holds(pixel.shade_pixel(C) == ArtPixel(Some(array.get(emissive_steps(C), int.min(emissive_level(C), array.len(emissive_steps(C)) - 1))), 0, false, false))).
evidence := universal.
```

### REQ-ART-012 — Outline pass

- **Statement:** Outlines are one pixel wide, 4-connected, placed only on covered pixels that have a material, and computed from the shading inputs and the pixel's own index.
- **Priority:** must

#### AC-ART-012.1 — Coverage is unchanged

- **Criterion:** The outline pass changes only `index` and `outlined` of covered pixels. An uncovered pixel and a covered pixel whose material is `None` (its `index` is `None`) keep `index = None` and `outlined = false`, including a covered pixel with no material next to an uncovered pixel. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, outline_coverage_case,
        (holds((\+ covered(C)) or material_none(C))
            => holds(index(outline_out(C)) == None() and outlined(outline_out(C)) == false)))
    & all(C, outline_coverage_case,
        holds(same_except_index_outlined(outline_out(C), pixel_in(C)))).
evidence := [universal, universal].
```

#### AC-ART-012.2 — Selective and full modes

- **Criterion:** With `dd = depth(p) - depth(q)` for a covered neighbour `q` in `N4(p)` and `thr = interior_depth_threshold_m`, `Selective` marks `p` when `dd > thr` and the edge qualifies; `Full` marks `p` when `|dd| > thr` and the edge qualifies. A pixel with an uncovered or out-of-bounds 4-neighbour is always marked when the mode is not `Off`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, outline_neighbour_case,
        (holds(mode(C) \== Off())
            => holds(outlined_mark(C)
                     == (silhouette_neighbour(C)
                         or pixel.outline_edge_marks(mode(C), depth_diff(C), qualifies(C), pixel.outline_threshold(interior_depth_threshold_m)))))).
evidence := universal.
```

#### AC-ART-012.3 — Interior and external edges

- **Criterion:** An edge is external when the two pixels belong to different assets, and interior when they belong to the same asset (two `None` assets count as the same asset). An interior edge qualifies only when `interior` is true; an external edge always qualifies. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, outline_edge_case,
        (holds(asset_p(E) \== asset_q(E)) => holds(qualifies(E) == true)))
    & all(E, outline_edge_case,
        (holds(asset_p(E) == asset_q(E)) => holds(qualifies(E) == interior(E)))).
evidence := [universal, universal].
```

#### AC-ART-012.4 — Order independence

- **Criterion:** The outline decision of each pixel reads only its `ShadeInput` values and its own `index`, never the `ArtPixel` values of other pixels. Permuting the evaluation order of the pixels produces an identical output buffer. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, outline_grid_case,
        holds(outline_pass_reordered(G, perm(G)) == outline_pass(G)))
    & all(G, outline_grid_case,
        holds(outline_decision(G, p(G)) == outline_decision(replace_others(G, other_values(G)), p(G)))).
evidence := [universal, universal].
```

### REQ-ART-013 — Atmospheric ramp shift

- **Statement:** Distant pixels move to the haze ramp by the level rule of `pixel-rules.md`, except emissive pixels.
- **Priority:** must

#### AC-ART-013.1 — Level rule

- **Criterion:** With `d_q`, `near_q` and `far_q` the view distance, `near_m` and `far_m` in 1/256 metre (`round_half_even(value * 256)`), `atmosphere_level(d_q)` returns 0 when `levels == 0` or `d_q < near_q`; otherwise `min(levels, (d_q - near_q) * (levels + 1) / (far_q - near_q))` with integer division. This equals `min(levels, floor(n * (levels + 1)))` with `n = min(1, (d - near_m) / (far_m - near_m))` on the metre values. Validation requires `far_q > near_q` and refuses it otherwise with `err:artdir.atmosphere_invalid` (errors.md, path `atmosphere`; ADR-1177). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, atmosphere_case,
        (holds(far_q(C) > near_q(C))
            => holds(pixel.atmosphere_level(d_q(C), near_q(C), far_q(C), levels(C))
                     == ((levels(C) == 0 or d_q(C) < near_q(C)) -> 0
                         ; int.min(levels(C), (d_q(C) - near_q(C)) * (levels(C) + 1) / (far_q(C) - near_q(C)))))))
    & all(C, atmosphere_case,
        (holds(far_q(C) =< near_q(C))
            => holds(artdir.validate_atmosphere(C) == Err("artdir.atmosphere_invalid")))).
evidence := [exhaustive, exhaustive].
```

#### AC-ART-013.2 — Shifted index

- **Criterion:** For level `L >= 1` and a non-`Glow` material with shading step `k`, the index is `haze.steps[min(k + L - 1, len(haze) - 1)]`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, shift_case,
        (holds(levels_of(C) >= 1 and family(C) \== Glow())
            => holds(index_at(C) == array.get(haze(C), int.min(k(C) + levels_of(C) - 1, array.len(haze(C)) - 1))))).
evidence := universal.
```

#### AC-ART-013.3 — Glow exemption

- **Criterion:** For a material of family `Glow` the atmosphere is not applied: the index is taken from the material's own ramp at step `k` for every level. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, glow_case,
        (holds(family(C) == Glow())
            => holds(index_at(C) == array.get(own_ramp(C), k(C))))).
evidence := universal.
```

### REQ-ART-014 — Detail density and feature admission

- **Statement:** The density of ground detail falls off exponentially with view distance, and a detail feature is admitted only when it is large enough to be drawn in pixels.
- **Priority:** must

#### AC-ART-014.1 — Density function

- **Criterion:** `density(d) = per_m2_base * 2^(-d / falloff_m)` features per square metre, for view distance `d` in metres. At the preset (`per_m2_base = 6.0`, `falloff_m = 40.0`) the values are 6.0 at 0 m, 3.0 at 40 m and 1.5 at 80 m, each within an absolute error of 1e-12. Approximate, tolerance 1e-12.
- **Verification:** numerical
- **Class:** approximate

- **Formal:** ? AC-ART-014.1 gives an exact-form density `6.0 * 2^(-d / 40.0)` with an absolute tolerance of 1e-12 that applies only to the three preset values. The criterion's Class is `approximate`, yet the formula is stated for every view distance `d` with no tolerance attached to the general formula. Should the block check the three preset values within 1e-12 only, or should the general formula also carry a tolerance (and if so, which value)?

#### AC-ART-014.2 — Feature admission

- **Criterion:** A detail feature of diameter `D` metres is admitted if and only if `D * pixels_per_metre >= min_feature_px`, evaluated at zoom 1 (the only zoom of the canonical output, ADR-0414, ADR-0421). The predicate has no zoom parameter: a feature's admission cannot depend on the view zoom, because the scatter of a canonical scene is the same at every zoom. The generator that scatters features calls this predicate; a feature it refuses is not emitted. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, feature_case,
        holds(artdir.feature_admitted(diameter_m(D), pixels_per_metre(D), detail(D))
              == (diameter_m(D) * pixels_per_metre(D) >= f64.of_int(min_feature_px(detail(D)))))).
evidence := universal.
```

### REQ-ART-019 — Surface anchoring and temporal stability

- **Statement:** Dither thresholds and pattern samples depend only on the surface metric and the art direction, never on screen position or camera. Band memory is an explicit input, so a band is a function of its inputs and of nothing else.
- **Priority:** must

#### AC-ART-019.1 — Dither phase stable under camera motion

- **Criterion:** For two renders of the same scene that differ only in camera position, a covered surface sample with the same `surface_metric_q`, normal, shadow flag, material and view distance, and that lies inside a dither window, has the same `band`, `dithered` flag and palette index in both renders. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_fixture("camera_a"), scene_fixture("camera_b")].
do := [render(scene_fixture("camera_a")), render(scene_fixture("camera_b"))].
expect := [all(S, matched_covered_sample,
        (holds(in_dither_window(S))
            => holds(band_a(S) == band_b(S) and dithered_a(S) == dithered_b(S) and palette_index_a(S) == palette_index_b(S))))].
```

#### AC-ART-019.2 — No screen input

- **Criterion:** The signature of `shade_pixel` and of `sample_pattern` has no screen coordinate, raster coordinate, camera or zoom parameter. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, dither_pattern_signature, all(P, param,
        (holds(array.any(params(F), Same(P)))
            => holds((\+ is_screen_coordinate(P)) and (\+ is_raster_coordinate(P)) and (\+ is_camera(P)) and (\+ is_zoom(P)))))).
evidence := static("signature inspection of shade_pixel and sample_pattern").
```

#### AC-ART-019.3 — Band stable under camera motion for a given memory

- **Criterion:** For two renders in which a covered surface sample has the same `surface_metric_q`, normal, shadow flag, material, view distance and `temporal_band`, the `band`, `dithered` flag and palette index are equal, regardless of camera. Where the memory is carried from one render to the next through the stored `ArtPixel.band` of the same `SurfaceAnchor`, a sample that does not lie within `H` of an adjacent threshold keeps its band across the motion. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_fixture("camera_a"), scene_fixture("camera_b"), temporal_memory("carried")].
do := [render(scene_fixture("camera_a"), carried_memory), render(scene_fixture("camera_b"), carried_memory)].
expect := [all(S, matched_covered_sample,
        (holds(\+ near_adjacent_threshold(S, pixel.hysteresis_q16()))
            => holds(band_a(S) == band_b(S) and band_a(S) == temporal_band_before(S)))),
    all(S, matched_covered_sample,
        holds(band_a(S) == band_b(S) and dithered_a(S) == dithered_b(S) and palette_index_a(S) == palette_index_b(S)))].
```

#### AC-ART-019.4 — One surface lattice for dither and patterns

- **Criterion:** The only surface quantity that dither and pattern sampling read is `surface_metric_q = metric_fixed(qry:geometry.surface_metric, pixels_per_metre)` (GEO query, `geometry/queries.md`), passed unchanged by REN as `ShadeInput::surface_metric_q`. The dither anchor is `surface_metric_q >> 8`, and no rest-pose texel index (`rendering/rasterization.md` section 4.4) enters a dither or pattern decision. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_fixture("lattice"), scene_fixture("lattice_texel_changed")].
do := [render(scene_fixture("lattice")), render(scene_fixture("lattice_texel_changed"))].
expect := [all(S, covered_sample,
        holds(surface_metric_q(S) == metric_fixed(qry:geometry.surface_metric(S), pixels_per_metre(S))
              and dither_anchor(S) == surface_metric_q(S) >> 8)),
    all(S, covered_sample,
        holds(dither_and_pattern_decision(S) == dither_and_pattern_decision_texel_changed(S)))].
```

### REQ-ART-033 — Integer canonical pixel rules

- **Statement:** After the quantization boundary, the per-pixel rules of the art direction are 32-bit integer arithmetic with stated widths and a constant encoding table, so that the CPU, the emitted WGSL and Noema's reference machine agree bit for bit (ADR-0016, ADR-0426).
- **Priority:** must

#### AC-ART-033.1 — No floating point after the boundary

- **Criterion:** The functions `shade_pixel`, `quantize`, `atmosphere_level` and `outline_pixel` and the constant `SRGB_ENCODE_Q16` take no `f64` argument and compute no `f64` value; their only inputs are `ShadeInput`, `ArtDirection` values already validated, `Material`, `PatternSample` and the integer constants of `pixel-rules.md`. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, post_boundary_pixel_function,
        holds(takes_no_f64_argument(F) and computes_no_f64_value(F))).
evidence := static("signature and body inspection of shade_pixel, quantize, atmosphere_level, outline_pixel and SRGB_ENCODE_Q16").
```

#### AC-ART-033.2 — Encoding table generated from the reference

- **Criterion:** `SRGB_ENCODE_Q16` has 4097 entries, and entry `i` equals `min(65535, round_half_even(65536 * srgb_encode(i / 4096)))`, where `srgb_encode` is evaluated by the `f64` reference of `model.md`. Entry 0 is 0, and entry 4096 is 65535. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, u16,
        (holds(0 =< I and I =< 4096)
            => holds(pixel.srgb_encode_q16(I) == int.min(65535, f64.to_i32(f64.round_half_even(65536.0 * f64.srgb_encode(f64.of_int(I) / 4096.0)))))))
    & holds(array.len(pixel.srgb_encode_q16_table()) == 4097 and pixel.srgb_encode_q16(0) == 0 and pixel.srgb_encode_q16(4096) == 65535).
evidence := [exhaustive, concrete].
```

#### AC-ART-033.3 — Intermediates fit in 32 bits

- **Criterion:** For every `ShadeInput` whose fields lie in the ranges of `pixel-rules.md` (normal components with squared length within `NORMAL_TOL_Q28`, `surface_metric_q` components within `(-2^30, 2^30)`, `view_distance_q` below 2^24, `depth` below 2^30) and every validated art direction, the intermediates `dot`, `(32768 - a) * d`, `x2 * k * k`, `(2 * d + 1) * w`, `(d_q - near_q) * (levels + 1)`, `255 * x2` (AC-ART-009.6) and the depth differences lie in `[-2^31, 2^31)`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, int_range_case,
        (holds(in_input_ranges(S))
            => holds(in_i32(dot(S)) and in_i32((32768 - a(S)) * d(S)) and in_i32(x2(S) * k(S) * k(S))
                     and in_i32((2 * d(S) + 1) * w(S)) and in_i32((d_q(S) - near_q(S)) * (levels(S) + 1))
                     and in_i32(255 * x2(S)) and in_i32(depth_diff(S))))).
evidence := universal.
```

#### AC-ART-033.4 — Agreement with the emitted code and the reference machine

- **Criterion:** For every `ShadeInput` of the fixtures of TEST-ART-040 and for the reference scenes, the Rust code emitted by Noema and the WGSL code emitted from the same definitions return the same `ArtPixel`, and both equal Noema's reference machine result. Any difference is a failure. Exact.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixtures("TEST-ART-040"), reference_scenes, emit_rust(definitions), emit_wgsl(definitions)].
reference := reference_machine(definitions).
expect := [all(S, fixture_shade_input,
        holds(rust_art_pixel(S) == reference_art_pixel(S) and wgsl_art_pixel(S) == reference_art_pixel(S))),
    all(R, reference_scene,
        holds(rust_art_pixel(R) == wgsl_art_pixel(R) and wgsl_art_pixel(R) == reference_art_pixel(R)))].
tolerance := exact.
```
