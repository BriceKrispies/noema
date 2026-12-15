# Pipeline invariants and requirements

This file holds the invariants and requirements of `pipeline.md` (sections 10 and 11 of that file, moved here to keep each file small). Their
identifiers are unchanged. The text they cite (stages, validation, limits, byte plan) is in `pipeline.md`.

## 1. Invariants

#### INV-REN-010 — Stage purity

- **Statement:** For equal `RenderRequest` and `RenderInputs` values, `render_canonical` returns equal `RenderOutput` values,
  with equal `DepthImage`, `ShadingBuffer`, colour and `TemporalState`, on every platform and at every thread count.
- **Verification:** replay

```test
kind := replay.
given := [equal_render_request_and_inputs(), platforms(["x86_64", "aarch64", "wasm32"]), thread_counts_native([1, 2, 8]), thread_counts_wasm32([1])].
do := [render_canonical_repeatedly()].
expect := [render_output_equal == true, depth_image_equal == true, shading_buffer_equal == true, colour_equal == true, temporal_state_equal == true].
```

#### INV-REN-011 — Canonical output is at zoom 1

- **Statement:** `RenderOutput.width` and `height` equal `ViewSpec.width` and `height`. No request field and no stage changes a
  canonical buffer by zoom.
- **Verification:** unit

```formal
statement := all(V, view_spec,
        holds(render.output_width(render.render_canonical(V)) == view.width(V)
              and render.output_height(render.render_canonical(V)) == view.height(V)))
    & all(Q, render_request, all(Z, display_zoom,
        holds(render.render_canonical_at_display_zoom(Q, Z) == render.render_canonical(Q)))).
evidence := [universal, universal].
```

#### INV-REN-012 — Stage order is fixed

- **Statement:** A render enters S0, S1, S2, S3 and S6 once each, enters S4, S5, S7, S8, S9 and S10 once per band step (`NB = ceil(H / 64)`
  entries each, `band-steps.md` section 1), and enters S11 and S12 once each. Entries occur in `RenderStage::ALL` order, and a stage never reads a
  value that a later stage produces.
- **Verification:** static-analysis

```formal
statement := all(H, view_height, all(S, render_stage,
        holds(render.stage_entries(H, S)
              == (array.any(["S0", "S1", "S2", "S3", "S6", "S11", "S12"], Same(S)) -> 1 ; ceil_div(H, 64)))))
    & all(A, stage_entry, all(B, stage_entry,
        holds(render.entry_index(A) < render.entry_index(B))
        => holds(render.stage_rank(render.entry_stage(A)) =< render.stage_rank(render.entry_stage(B)))))
    & all(S, render_stage, all(V, render_value,
        holds(render.reads(S, V)) => holds(render.stage_rank(render.producer_stage(V)) =< render.stage_rank(S)))).
evidence := [static("stage entry counts of the render plan per view height"), static("entry order against RenderStage::ALL"), static("producer and reader stage of every value")].
```

## 2. Requirements

### REQ-REN-010 — Staged pure pipeline

- **Statement:** The canonical renderer SHALL execute stages S0 to S12 in the order of section 1, each as a pure function of its
  declared input, and SHALL return either a complete `RenderOutput` or a typed `RenderError`.
- **Priority:** must

#### AC-REN-010.1 — Stage order is observable

- **Criterion:** `RenderStage::ALL` equals the sequence `[S0, S1, ..., S12]` in that order (13 values), and a render of the reference
  scene `ref-scene-basic` (view height 128, `NB = 2`) records, in the test harness's stage-entry counter, one entry each for S0, S1, S2, S3, S6,
  S11 and S12, and two entries each for S4, S5, S7, S8, S9 and S10, in the order of `RenderStage::ALL` within each band step, on 10 consecutive runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [reference_scene("ref-scene-basic"), view_height(128), band_count(2)].
do := [render_stage_entry_counter(), repeat_consecutive_runs(10)].
expect := [render_stage_all_length == 13, stage_entries_once(["S0", "S1", "S2", "S3", "S6", "S11", "S12"]) == true, stage_entries_twice(["S4", "S5", "S7", "S8", "S9", "S10"]) == true, stage_order_within_band_step == true, consecutive_runs == 10].
```

#### AC-REN-010.2 — No partial output

- **Criterion:** For each `RenderError` code in section 8 that a stage can raise, injecting that failure into the reference scene
  returns `Err`, and a counter in the test harness that counts `RenderOutput` constructions is zero. The injected failures include
  `err:render.nonfinite` at S3 and at S9, and `err:render.unknown_band` at S0 (`BandSelectionSet::One` with an absent band).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, render_error_code_of_section_8_raised_by_a_stage,
        holds(render.is_err(render.render_with_injected_failure("ref-scene-basic", C))
              and render.output_constructions(render.render_with_injected_failure("ref-scene-basic", C)) == 0))
    & holds(render.render_with_injected_failure_at("ref-scene-basic", "S3") == Err("render.nonfinite"))
    & holds(render.render_with_injected_failure_at("ref-scene-basic", "S9") == Err("render.nonfinite"))
    & holds(render.render_with_band_selection_one_absent_band("ref-scene-basic") == Err("render.unknown_band")).
evidence := [exhaustive, concrete, concrete, concrete].
```

### REQ-REN-011 — Request validation and limits

- **Statement:** Every render request SHALL be validated by section 7 before any stage runs, and each limit in section 7 SHALL be
  enforced with its typed error.
- **Priority:** must

#### AC-REN-011.1 — Validation order

- **Criterion:** A request that violates checks 1 and 3 at once returns the error for check 1.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, render_request,
        holds(render.violates_check(R, 1) and render.violates_check(R, 3))
        => holds(render.validate_request(R) == render.check_error(R, 1))).
evidence := universal.
```

#### AC-REN-011.2 — Limits are exact

- **Criterion:** A render of exactly 2 000 000 triangles succeeds and 2 000 001 triangles returns `err:render.limit_exceeded` with
  `limit = "triangles"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_triangle_count(2000000) == Ok())
    & holds(render.validate_triangle_count(2000001) == Err("render.limit_exceeded"))
    & holds(render.error_limit(render.validate_triangle_count(2000001)) == "triangles").
evidence := [concrete, concrete, concrete].
```

#### AC-REN-011.3 — Memory threshold of each profile

- **Criterion:** A request whose planned bytes are `P = 268 435 457` is refused with `err:render.limit_exceeded` (`limit = "memory"`, `value = 268 435 457`)
  before any allocation on the browser profile and is rendered on the native profile; a request with `P = 268 435 456` is rendered on both
  profiles; a request with `P = 1 073 741 825` is refused on both; and a render that passes returns equal `RenderOutput` values on both profiles
  (exact, 4 requests).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_planned_bytes(268435457, browser_profile()) == Err("render.limit_exceeded"))
    & holds(render.error_limit(render.validate_planned_bytes(268435457, browser_profile())) == "memory"
            and render.error_value(render.validate_planned_bytes(268435457, browser_profile())) == 268435457)
    & holds(render.validate_planned_bytes(268435457, native_profile()) == Ok())
    & holds(render.validate_planned_bytes(268435456, browser_profile()) == Ok())
    & holds(render.validate_planned_bytes(268435456, native_profile()) == Ok())
    & holds(render.validate_planned_bytes(1073741825, browser_profile()) == Err("render.limit_exceeded"))
    & holds(render.validate_planned_bytes(1073741825, native_profile()) == Err("render.limit_exceeded"))
    & holds(render.render_on_profile(render.passing_request(), browser_profile()) == render.render_on_profile(render.passing_request(), native_profile())).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-011.4 — Byte plan coefficients follow the record sizes

- **Criterion:** `size_of` of `RasterVertex`, `Primitive`, `Caster` and `InstanceOffset` equals 40, 32, 16 and 24 bytes, and `size_of` of `Fragment` equals 16 bytes; for a render of `V = 3`, `T = 1`, `I = 1` the `R` term of `planned_bytes` (pipeline.md section 12, `P` and `C` bounded by `T`) is `40*3 + 32*1 + 16*1 + 24*1 = 192` bytes (exact, 1 request).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(mem.size_of(raster_vertex_type()) == 40)
    & holds(mem.size_of(primitive_type()) == 32)
    & holds(mem.size_of(caster_type()) == 16)
    & holds(mem.size_of(instance_offset_type()) == 24)
    & holds(mem.size_of(fragment_type()) == 16)
    & holds(render.planned_bytes_r_term(3, 1, 1) == 40 * 3 + 32 * 1 + 16 * 1 + 24 * 1)
    & holds(render.planned_bytes_r_term(3, 1, 1) == 192).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-011.5 — Selected asset set is fixed before S0

- **Criterion:** For a scene of four objects (assets `a1` in band 1, `a2` in band 2, `a3` of kind `Light` in band 1, `a4` in band 1 entirely outside the view slab), a render with `BandSelectionSet::One(band 1)` has the selected asset set `{a1, a4}`: `RenderInputs.effective` holds exactly the `EffectiveAsset` of `a1` and `a4`, `RenderRequest.effective` is the BLAKE3 hash of those two hashes in ascending asset-id order, and S0 succeeds. With `a4` omitted from `RenderInputs.effective`, S0 returns `err:render.source_not_found` with `reason = "asset"` (exact, 2 requests).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.selected_assets(scene_four_objects(), band_selection_one(1)) == set(["a1", "a4"]))
    & holds(render.effective_inputs(scene_four_objects(), band_selection_one(1)) == [render.effective_asset("a1"), render.effective_asset("a4")])
    & holds(render.request_effective_hash(scene_four_objects(), band_selection_one(1))
            == hash.blake3(array.concat(render.effective_asset_hash("a1"), render.effective_asset_hash("a4"))))
    & holds(render.s0_result(scene_four_objects(), band_selection_one(1)) == Ok())
    & holds(render.s0_result(scene_four_objects_without("a4"), band_selection_one(1)) == Err("render.source_not_found"))
    & holds(render.error_reason(render.s0_result(scene_four_objects_without("a4"), band_selection_one(1))) == "asset").
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-011.6 — Part-surface view values

- **Criterion:** Four `RenderMode::PartSurface` requests of one part are validated. Request P0 has `projection = DEFAULT_PROJECTION`, `origin = (0, 0)` and `target_depth = 0.0` and is accepted. Request P1 equals P0 except `target_depth = 1.0`, request P2 equals P0 except `origin = (1, 0)`, and request P3 equals P0 except that its projection is not `DEFAULT_PROJECTION`; each of P1, P2 and P3 returns `err:render.invalid_view` with `reason = "part_surface_view"` from check 3. The request hashes of P0 and P3 differ, because the projection is a field of the canonical request encoding (exact, 4 requests).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_part_surface(p0()) == Ok())
    & holds(render.validate_part_surface(p1()) == Err("render.invalid_view"))
    & holds(render.invalid_view_reason(p1()) == "part_surface_view")
    & holds(render.validate_part_surface(p2()) == Err("render.invalid_view"))
    & holds(render.invalid_view_reason(p2()) == "part_surface_view")
    & holds(render.validate_part_surface(p3()) == Err("render.invalid_view"))
    & holds(render.invalid_view_reason(p3()) == "part_surface_view")
    & holds(render.request_hash(p0()) \== render.request_hash(p3())).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-011.7 — Largest view with and without shadows

- **Criterion:** A `RenderMode::View` render of 4096 by 4096 pixels with `ColorMode::Rgba`, `channels = COLOUR`, no triangle and `F = 16 777 216`
  has planned bytes `889 192 448` with `shadows = false` and `956 301 312` with `shadows = true`; both pass on the native profile, and both are
  refused with `err:render.limit_exceeded` (`limit = "memory"`) on the browser profile. The same view with `ColorMode::Indexed` and `shadows = true`
  has planned bytes `905 969 664` and passes on the native profile (exact, 3 requests).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.planned_bytes(view_rgba_4096_no_triangle(shadows(false))) == 889192448)
    & holds(render.planned_bytes(view_rgba_4096_no_triangle(shadows(true))) == 956301312)
    & holds(render.validate_on_native(view_rgba_4096_no_triangle(shadows(false))) == Ok())
    & holds(render.validate_on_native(view_rgba_4096_no_triangle(shadows(true))) == Ok())
    & holds(render.validate_on_browser(view_rgba_4096_no_triangle(shadows(false))) == Err("render.limit_exceeded")
            and render.error_limit(render.validate_on_browser(view_rgba_4096_no_triangle(shadows(false)))) == "memory")
    & holds(render.validate_on_browser(view_rgba_4096_no_triangle(shadows(true))) == Err("render.limit_exceeded")
            and render.error_limit(render.validate_on_browser(view_rgba_4096_no_triangle(shadows(true)))) == "memory")
    & holds(render.planned_bytes(view_indexed_4096_shadows(true)) == 905969664)
    & holds(render.validate_on_native(view_indexed_4096_shadows(true)) == Ok()).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-011.8 — PartSurface texel count bounds

- **Criterion:** A `RenderMode::PartSurface` request with `(NU, NV) = (4097, 1)` and with `(65 535, 1)` passes check 1; with `(65 536, 1)` it returns
  `err:render.limit_exceeded` (`limit = "surface_texels"`); with `(4097, 4097)` it returns `err:render.too_large` (`16 785 409 > 16 777 216`); a `View`
  request with `width = 4097` returns `err:render.invalid_view` (exact, 5 requests).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_part_surface_texels(4097, 1) == Ok())
    & holds(render.validate_part_surface_texels(65535, 1) == Ok())
    & holds(render.validate_part_surface_texels(65536, 1) == Err("render.limit_exceeded"))
    & holds(render.error_limit(render.validate_part_surface_texels(65536, 1)) == "surface_texels")
    & holds(render.validate_part_surface_texels(4097, 4097) == Err("render.too_large"))
    & holds(render.error_value(render.validate_part_surface_texels(4097, 4097)) == 16785409)
    & holds(render.validate_view_width(4097) == Err("render.invalid_view")).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

### REQ-REN-012 — Bit-identical canonical output

- **Statement:** The canonical output SHALL be bit-identical across the supported platforms (native x86-64, native aarch64, wasm32)
  and across thread counts, as contracts.md section 10 requires.
- **Priority:** must

#### AC-REN-012.1 — Cross-platform golden equality

- **Criterion:** For every reference scene of `testing.md` section 3, the SHA-256 of the canonical colour, depth and part buffers is
  identical on the three platforms and at thread counts 1, 2 and 8 on the native platforms. wasm32 runs with one thread only (the job
  pool has no Web Workers in the v1 baseline, DEF-REN-R1-047), so its digests are compared at thread count 1 against the native
  digests at thread count 1.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scenes_of_testing_section_3(), platforms(["x86_64", "aarch64", "wasm32"]), thread_counts_native([1, 2, 8]), thread_counts_wasm32([1])].
do := [render_canonical_each_scene_each_platform_and_thread_count()].
golden := native_digests_at_thread_count_1().
tolerance := exact.
expect := [sha256_colour_equal_all_runs == true, sha256_depth_equal_all_runs == true, sha256_part_equal_all_runs == true, wasm32_digests_compared_at_thread_count == 1].
```

### REQ-REN-013 — Sampled-output determinism under parallelism

- **Statement:** Parallel work in S4, S5, S7, S9 and S10 SHALL be split into fixed-height bands, and the result SHALL NOT depend on the
  number of worker threads.
- **Priority:** must

#### AC-REN-013.1 — Thread-count invariance

- **Criterion:** The rasteriser output for the reference scene `ref-scene-basic` is byte-equal for band execution with 1, 2, 3 and 8
  workers.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, worker_count,
        holds(render.rasteriser_output("ref-scene-basic", W) == render.rasteriser_output("ref-scene-basic", 1))).
evidence := exhaustive.
```

### REQ-REN-014 — Output channels are opt-in

- **Statement:** A `RenderOutput` SHALL carry the optional channels only when `RenderOutputSpec.channels` names them; the colour, shading
  and temporal state are always carried.
- **Priority:** must

#### AC-REN-014.1 — Unrequested channels are absent

- **Criterion:** A request with `channels = COLOUR` returns `depth`, `part`, `material`, `normal`, `uv` and `coverage` all `None`, and
  `shading` and `temporal` present.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.output_depth(render.render(render.request_with_channels("COLOUR"))) == None()
                  and render.output_part(render.render(render.request_with_channels("COLOUR"))) == None()
                  and render.output_material(render.render(render.request_with_channels("COLOUR"))) == None()
                  and render.output_normal(render.render(render.request_with_channels("COLOUR"))) == None()
                  and render.output_uv(render.render(render.request_with_channels("COLOUR"))) == None()
                  and render.output_coverage(render.render(render.request_with_channels("COLOUR"))) == None())
    & holds(render.output_shading_present(render.render(render.request_with_channels("COLOUR")))
            and render.output_temporal_present(render.render(render.request_with_channels("COLOUR")))).
evidence := [concrete, concrete].
```

