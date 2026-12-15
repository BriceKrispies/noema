# GPU renderer: capabilities, exactness and fallbacks

This file states, for the GPU renderer, which backend capabilities it needs, how each feature must agree with the canonical renderer, and what it does
when a capability is missing or a rule of the art direction is outside the GPU's scope. It implements contracts section 13, ADR-0016 (exact
agreement, replacing the tolerances of earlier drafts), ADR-0416 (its compute clause superseded by ADR-0429) and ADR-0419. Limit values are those the backend reports at start-up (`type:GpuLimits`, `gpu-architecture.md` section 9); the WebGPU defaults named in section 3
are the W3C WebGPU specification's (https://www.w3.org/TR/webgpu/); no benchmark result appears here. The renderer has one backend interface,
`type:GpuBackend` (ADR-1641); the WebGPU-only browser build is ADR-1640.

## 1. Capability table

| Capability | Native (wgpu: Vulkan, Metal, DX12) | Browser (WebGPU) | Used by |
|---|---|---|---|
| Fixed-function depth test | yes | yes | none in v1: no canonical feature uses it (ruling R9.4) |
| Integer depth code in an `r32uint` target | yes | yes | G1 to G3 |
| Integer colour targets `r32uint` | yes | yes | G1, G3 |
| `rgba8unorm` colour targets | yes | yes | G6, G7 |
| Float colour targets (`r32float`, `rgba16float`) | yes | yes | not used (ADR-0419) |
| Exact winner by compute and `u32` storage-buffer atomics (`atomicMax`, `atomicMin`) | yes | yes, when the probe of capability-matrix §2.1 passes | G1, G2 (`gpu-shaders.md` section 3, ADR-0429) |
| Storage buffers read by compute for instance offsets (no instanced draw) | yes | yes, when `StorageBuffer` is reported | G1, G2 (`gpu-architecture.md` section 10) |
| Storage buffers | yes | yes, when `StorageBuffer` is reported | G1, G2 (winner buffers) |
| Compute shaders | yes | yes, when `Compute` is reported | G1, G2 (winner passes) |
| 2D texture side | adapter | adapter (`maxTextureDimension2D`; WebGPU default 8192) | `gpu-architecture.md` section 6 |
| Uniform buffer binding size | adapter | adapter (WebGPU default 64 KiB) | `gpu-shaders.md` section 7 |
| Buffer size | adapter (at least 256 MiB required in the browser, browser-host §3.5) | adapter (required at least 256 MiB) | cache budget, `gpu-architecture.md` section 5 |
| Bind groups | 4 or more | 4 (WebGPU default) | `gpu-shaders.md` conventions |

Sources: the WebGPU default limits of the W3C WebGPU specification (https://www.w3.org/TR/webgpu/). The adapter's own values are read at start-up and are the
only values the renderer uses (`type:GpuLimits`).

The row "Exact winner by compute" is the capability of the winner mechanism of `gpu-shaders.md` section 3 (ruling R9.4, ADR-0429). The
fixed-function depth attachment is not used for features A, C and I; the winner comes from `u32` atomics in compute passes. A backend that does not
report `Compute` and `AtomicU32` cannot compute those features and reports them as in rule 5 (ADR-1641, `REQ-REN-1435`). The row is decided by two entries of
the `CapabilityReport` that PLAT produces: `CAP-PLAT-GPU-COMPUTE` (compute shaders) and `CAP-PLAT-GPU-ATOMIC` (`u32` storage-buffer atomics,
which is `Available` only when `CAP-PLAT-GPU-COMPUTE` is `Available`; `platforms/capability-matrix.md` section 2.1). Adapter limits alone do not
decide it, because no adapter limit reports storage-buffer atomics.

## 2. Features, exactness and mode

Every feature has an exactness class (contracts section 13). Every class is **exact**: the GPU output of the feature must equal the canonical
output of the same request with 0 differing bytes (ADR-0016). There is no tolerance. Each feature has a mode per request: `Gpu` when the GPU
computes it and the check of rule 4 holds, or when its ART rule is inactive (the rule is then the identity and the GPU result equals canonical),
`Canonical` otherwise. The presentation rule is section 8.

| Feature | Shader | Class | Acceptance | Mode `Canonical` when |
|---|---|---|---|---|
| A. Geometry coverage and winner (part, material, object, depth, normal, uv, anchor) | `raster_gbuffer` | exact | 0 differing bytes of the G-buffer channels on every reference scene of section 4 | the exact check fails on a reference scene (rule 4), or `CAP-PLAT-GPU-COMPUTE` or `CAP-PLAT-GPU-ATOMIC` is `Degraded` in the `CapabilityReport` (rule 5) |
| B. Shading band (base band, no hysteresis) | `shade_bands` | exact | 0 differing bands on every reference scene | the request has a temporal input (`ShadingRuleFlags.temporal_input`), because hysteresis is ART's rule and is not on the GPU |
| C. Shadow visibility (key light) | `shadow_depth`, `shade_bands` | exact | 0 differing visibility values on every reference scene | `CAP-PLAT-GPU-COMPUTE` or `CAP-PLAT-GPU-ATOMIC` is `Degraded` in the `CapabilityReport` (rule 5), or the shadow map fails the exact check; feature A's winner mechanism applies to the shadow map too (`gpu-shaders.md` section 4); `shadows = false` makes the feature the identity |
| D. Dither and surface pattern | none in v1 | not applicable | none | `dither_or_pattern` is set |
| E. Outline pass | none in v1 | not applicable | none | `outline` is set |
| F. Blend (non-opaque) materials and fragments | none in v1 | not applicable | none | `blend_material` is set |
| G. Palette lookup and colour composition | `composite_present` | exact | 0 differing bytes, given identical band inputs | never by rule; a measured difference is a defect |
| H. Atmospheric haze | none in v1 | not applicable | none | `haze` is set |
| I. Instancing (offsets read by the winner passes) | `raster_gbuffer` | exact | Shared-vertex and unrolled uploads differ by 0 pixels in coverage and part (`REQ-REN-076`) | `CAP-PLAT-GPU-COMPUTE` or `CAP-PLAT-GPU-ATOMIC` is `Degraded`, because no winner pass runs and no GPU instancing exists without it (a backend without compute); otherwise never by rule; a measured difference is a defect |
| J. Surface edits (tier 3) and pixel overlay (tier 4) | none in v1 | not applicable | `AC-REN-080.2` | `surface_edit` or `pixel_overlay` is set: the GPU has no pass for these edits, and the overlay is written after S10 (`composition.md` sections 2.3 and 2.4) |

Rules for applying the table:

1. **Per feature.** The adapter computes the mode of each feature for each request (`FeatureModes`, `gpu-architecture.md` section 4). Feature modes are
   reported exactly.
2. **Presentation is whole-view** (section 8). A view is presented from the canonical output when any feature that changes the image is `Canonical`, so
   that the image never mixes GPU and canonical pixels that were not computed for the same request.
3. **Exactness is checked on the reference scenes only** (section 4). The mode of a feature is a function of the request, never of a run-time
   measurement on the user's scene.
4. **A measured difference** of a GPU feature on a reference scene is a defect of the adapter. It is recorded as a task against the adapter, and
   until it is fixed the feature's mode for that backend is `Canonical`.
5. **Degraded hosts.** The mode of features A, C and I is read from the `CapabilityReport` entries, not from adapter limits: when
   `CAP-PLAT-GPU-COMPUTE` or `CAP-PLAT-GPU-ATOMIC` is `Degraded` (both are `Degraded` on a backend that reports neither capability, `platforms/capability-matrix.md` section 2.1), the
   GPU does not compute features A, C and I. Their modes are `Canonical`, the presentation sets `GpuOutput::Presented.degraded = true`, and the status
   line names the state of section 8. `CAP-PLAT-GPU-ATOMIC` can be `Degraded` while `CAP-PLAT-GPU-COMPUTE` is `Available` (its probe module fails on that adapter), and
   `CAP-PLAT-GPU-COMPUTE` `Degraded` always makes `CAP-PLAT-GPU-ATOMIC` `Degraded`; either entry alone sets the mode of A and C to `Canonical`. The shading of features B and G and the other features are unaffected where they do not need the winner. Features are never
   removed; only the speed of the presentation changes (contracts section 13, ruling R9.4).

## 3. Limits and fallbacks

| Limit | Native | WebGPU | Effect on the GPU renderer |
|---|---|---|---|
| Preview side length | adapter, at least 4096 | adapter `maxTextureDimension2D` (WebGPU default 8192; required at least 2048, browser-host §3.5) | a larger view is presented from canonical output, integer-downscaled, `degraded = true` (`gpu-architecture.md` section 6) |
| Uniform binding size | adapter | adapter (WebGPU default 64 KiB) | the largest uniform (`ShadeUniform`, 192 bytes, `gpu-shaders.md` section 5) fits |
| Storage buffers | adapter | adapter, when `StorageBuffer` is reported | none used where it is not reported |
| Compute | adapter | adapter, when `Compute` is reported | none used where it is not reported |
| Cache budget | 256 MiB | 256 MiB | `gpu-architecture.md` section 5 |
| Instances per render | 100 000 | 100 000 | core limit (`pipeline.md` section 7) |

A limit the table does not state is not used by the GPU renderer. The adapter reads the real adapter limits at start-up (`GpuLimits`,
`gpu-architecture.md` section 9) and applies the fallbacks above when the adapter reports a smaller value.

## 4. Reference scenes for exactness

The exact checks of section 2 are made on the reference scenes of `testing.md` section 3. Each scene is rendered canonically and on the GPU on each
backend under test. The measurement is the count of differing bytes of section 2, not a timing result.

| Scene | Exercises features |
|---|---|
| `ref-scene-basic` | A, B, C, G, I |
| `ref-scene-cube-shadow` | C |
| `ref-scene-dither-ramp` | D (canonical presentation; the GPU result is not compared) |
| `ref-scene-outline` | E (canonical presentation) |
| `ref-scene-thin-silhouette` | A |
| `ref-scene-transparent` | F (canonical presentation; feature modes checked) |
| `ref-scene-forest` | I, A |
| `ref-scene-walk` | pose stability of the canonical shading; the GPU result is not compared |

## 5. Requirements

### REQ-REN-078 — Capability table is the only source of backend assumptions

- **Statement:** The GPU renderer SHALL use only the capabilities marked in section 1 as available on a backend, and SHALL apply the fallbacks of section 3
  when the adapter reports smaller limits.
- **Priority:** must

#### AC-REN-078.2 — Degraded atomics select canonical features A and C

- **Criterion:** With a `CapabilityReport` whose entry `CAP-PLAT-GPU-ATOMIC` is `Degraded` and whose entry `CAP-PLAT-GPU-COMPUTE` is `Available` (a
  simulated host), features A and C of every request have mode `Canonical` (100% of requests, exact), the presentation sets
  `GpuOutput::Presented.degraded` to `true` (100% of requests, exact), and the adapter creates no compute pipeline for feature A or C. The same
  requests with both entries `Available` and every reference-scene check passing have mode `Gpu` for A and C.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [capability_report([entry("CAP-PLAT-GPU-ATOMIC", "Degraded"), entry("CAP-PLAT-GPU-COMPUTE", "Available")]), simulated_host(), all_requests()].
do := [render_requests_feature_A_and_C(), render_same_requests_with_both_entries_available_and_every_reference_scene_check_passing()].
expect := [feature_A_mode_every_request == Canonical(), feature_C_mode_every_request == Canonical(), presented_degraded_every_request == true, compute_pipelines_created_for_A_or_C == 0, feature_A_mode_both_entries_available == Gpu(), feature_C_mode_both_entries_available == Gpu()].
```

#### AC-REN-078.1 — Withdrawn backend limits criterion

- **Withdrawn:** superseded by AC-REN-1434.1 and AC-REN-1435.1 (ADR-1640, ADR-1641).
- **Criterion:** Withdrawn; see the Withdrawn line.
- **Verification:** integration
- **Class:** exact

### REQ-REN-079 — Exact feature agreement

- **Statement:** Each feature computed on the GPU SHALL equal the canonical output on every reference scene of section 4, and SHALL be presented
  from canonical output otherwise (rule 4 of section 2).
- **Priority:** must

#### AC-REN-079.1 — Geometry agreement

- **Criterion:** On each reference scene of section 4, the G-buffer channels (part, material, object, depth, normal, uv, anchor) computed on the GPU
  have 0 differing values from the canonical G-buffer, or feature A has mode `Canonical` (exact).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scenes_of_section_4(), gbuffer_channels(["part", "material", "object", "depth", "normal", "uv", "anchor"])].
do := [compute_gbuffer_on_gpu()].
golden := canonical_gbuffer().
tolerance := exact.
expect := [differing_values == 0 or feature_A_mode == Canonical()].
```

#### AC-REN-079.2 — Band agreement

- **Criterion:** On `ref-scene-basic`, the base bands computed on the GPU have 0 differing values from the canonical base bands, or feature B has mode
  `Canonical` (exact).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scene("ref-scene-basic")].
do := [compute_base_bands_on_gpu()].
golden := canonical_base_bands().
tolerance := exact.
expect := [differing_values == 0 or feature_B_mode == Canonical()].
```

#### AC-REN-079.3 — Palette lookup is exact

- **Criterion:** Given identical band inputs, feature G produces 0 differing bytes on every reference scene of section 4.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [identical_band_inputs(), reference_scenes_of_section_4()].
do := [feature_G_produce_bands()].
golden := canonical_band_bytes().
tolerance := exact.
expect := [differing_bytes == 0].
```

### REQ-REN-080 — Feature modes are reported exactly

- **Statement:** `FeatureModes` SHALL report, for every request, the mode of each feature of section 2 by its rule, and SHALL report `presented_from` by
  section 8.
- **Priority:** must

#### AC-REN-080.1 — Blend material falls back, other features unchanged

- **Criterion:** For `ref-scene-transparent` and the same scene with its blend material removed, the feature modes differ only in `transparency`, which is
  `Canonical` in the first and `Gpu` in the second, and `presented_from` is `Canonical` in the first (100% of runs, exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, render_feature,
        holds(F \== Transparency())
        => holds(render.feature_mode(render.scene_run("ref-scene-transparent"), F) == render.feature_mode(render.scene_run_without_blend("ref-scene-transparent"), F)))
    & holds(render.feature_mode(render.scene_run("ref-scene-transparent"), Transparency()) == Canonical()
            and render.feature_mode(render.scene_run_without_blend("ref-scene-transparent"), Transparency()) == Gpu()
            and render.presented_from(render.scene_run("ref-scene-transparent")) == Canonical()).
evidence := [exhaustive, concrete].
```

#### AC-REN-080.2 — Surface edits and overlay are canonical

- **Criterion:** For `ref-scene-basic` with one `Ramp` surface edit over its covered texels, and separately with one Active pixel entry, the mode of
  feature J is `Canonical`, `presented_from` is `Canonical`, and the presented colour equals the canonical colour byte for byte, in 100% of runs (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.feature_mode_J(render.surface_edit_ramp("ref-scene-basic")) == Canonical())
    & holds(render.presented_from(render.surface_edit_ramp("ref-scene-basic")) == Canonical())
    & holds(render.presented_colour(render.surface_edit_ramp("ref-scene-basic")) == render.canonical_colour(render.surface_edit_ramp("ref-scene-basic")))
    & holds(render.feature_mode_J(render.active_pixel_entry("ref-scene-basic")) == Canonical())
    & holds(render.presented_from(render.active_pixel_entry("ref-scene-basic")) == Canonical())
    & holds(render.presented_colour(render.active_pixel_entry("ref-scene-basic")) == render.canonical_colour(render.active_pixel_entry("ref-scene-basic"))).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

### REQ-REN-1434 — The renderer uses the limits the backend reports

- **Statement:** The renderer uses the value of each limit that the backend reports at start-up (`type:GpuLimits`). It places a view on the GPU only when the reported limits allow it, and presents the canonical output otherwise.
- **Priority:** must

#### AC-REN-1434.1 — The texture side limit decides the presentation

- **Criterion:** On a simulated backend that reports `maxTextureDimension2D` 2048, a view of 2049 by 2049 pixels is presented from its canonical output downscaled by the integer factor 2, with `degraded = true` (100% of requests, exact). On a simulated backend that reports `maxTextureDimension2D` 8192, the same view is presented from the GPU with `degraded = false` (100% of requests, exact).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [simulated_backend(max_texture_2d(2048)), simulated_backend(max_texture_2d(8192)), view(2049, 2049)].
do := [render_view_on_each_backend()].
expect := [small_backend_presented_factor == 2, small_backend_degraded == true, small_backend_presented_from == "Canonical", large_backend_presented_from == "Gpu", large_backend_degraded == false].
```

### REQ-REN-1435 — A feature names the capability it needs and runs only where the backend reports it

- **Statement:** A feature that needs compute, storage buffers or `u32` atomics names that capability. Its mode is `Canonical` on a backend that does not report it, and every built-in shader entry point declares the capabilities it needs.
- **Priority:** must

#### AC-REN-1435.1 — Features A and C are canonical without compute and atomics

- **Criterion:** On a simulated backend that reports neither `Compute` nor `AtomicU32`, features A and C of every request have mode `Canonical` (100% of requests, exact), and the adapter creates no compute pipeline for them (count 0). On a simulated backend that reports both, and whose reference-scene checks pass, features A and C have mode `Gpu` (exact). The presentation sets `degraded` to `true` on the first backend and to `false` on the second.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [simulated_backend(capabilities([])), simulated_backend(capabilities([compute, storage_buffer, atomic_u32])), all_requests()].
do := [render_requests_feature_A_and_C_on_each_backend()].
expect := [no_capability_feature_A_mode == Canonical(), no_capability_feature_C_mode == Canonical(), no_capability_compute_pipelines == 0, full_capability_feature_A_mode == Gpu(), full_capability_feature_C_mode == Gpu(), no_capability_degraded == true, full_capability_degraded == false].
```

#### AC-REN-1435.2 — Each shader entry point declares its capabilities

- **Criterion:** Every compute entry point of the built-in WGSL modules declares `Compute`, every entry point that reads or writes `atomic<u32>` storage declares `AtomicU32` and `StorageBuffer`, and every entry point that uses `@interpolate(linear)` declares `LinearInterpolation`. An entry point without a declaration that uses such a feature is a build error. The count of undeclared uses is 0.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, shader.entry_point_case, holds(shader.undeclared_capability_uses(E) == 0)).
evidence := static("the built-in WGSL modules of gpu-shaders.md section 1, checked by the naga validation of the build (TEST-REN-1435)").
```

## 6. Invariants

#### INV-REN-072 — The GPU never changes an export

- **Statement:** No value produced by the GPU renderer reaches an export, a golden image or a pixel inspection value.
- **Verification:** static-analysis

```formal
statement := all(V, gpu_renderer_value, all(X, export_or_golden_or_inspection_sink, holds((\+ render.reaches_sink(V, X))))).
evidence := static("GPU renderer value flows in rendering/gpu-capabilities.md").
```

## 7. Edge cases

- A device without a usable integer target sample path is a device without the capability of section 1; the adapter reports it as a limit and presents
  canonical output.
- A preview whose every feature is canonical equals the canonical output, byte for byte, because it is presented from that output.
- A request with no visible part presents the transparent view (`gpu-architecture.md` section 13).

## 8. Presentation rule

A request is presented from the canonical output (`presented_from = Canonical`) when any of the following holds; otherwise it is presented from the GPU
(`presented_from = Gpu`):

| Rule | Condition |
|---|---|
| P1 | The mode of feature A, B, C, D, E, F, H or J is `Canonical` (section 2 table). |
| P2 | The view is larger than `max_texture_dimension_2d` (`gpu-architecture.md` section 6). Presented downscaled, `degraded = true`. |
| P3 | The device is lost or not yet recreated, or the state is `Lost(3)` (`gpu-architecture.md` section 7). |
| P4 | A shader failed to compile (`err:render.gpu_shader_failed`). The feature of that shader is `Canonical`. |

`FeatureModes` is reported in every case, so a viewer can see which feature is responsible for a canonical presentation. The viewport status line
shows the presentation source and the first rule that applied (P1 to P4), by its text. The text is part of the viewport panel of UI.

## 9. Security considerations

Capability detection reads the PLAT probes of `platforms/capability-matrix.md` section 2.1 (adapter limits, and the atomic probe module for
`CAP-PLAT-GPU-ATOMIC`). No capability result is trusted for correctness of an export: export is always canonical.

## 10. References

- wgpu `Limits` (the limits a backend reports): https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
- W3C WebGPU specification, default limits and device lost: https://www.w3.org/TR/webgpu/
- ADR-0004, ADR-0016, ADR-0416, ADR-0419, `contracts.md` section 13.
