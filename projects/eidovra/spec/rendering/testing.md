# Rendering: test requirements, reference scenes and golden images

This file names the tests of the rendering area. Each `TEST-REN-NNN` verifies one or more acceptance criteria and states its verification method
(`traceability/identifiers.md` section 5). The reference scenes of section 3 are document values with the exact contents stated there; their golden
digests are recorded by the procedure of ADR-0421 and never traced from external art (ADR-0014).

## 1. Strategy

- Canonical tests (projection, rasterisation, lighting and shading input, outputs, camera) run against the canonical renderer on the reference scenes.
  Golden digests are SHA-256 values of the canonical colour, depth and part buffers (AC-REN-012.1).
- GPU tests (`TEST-REN-070` to `TEST-REN-081`) compare the GPU output with the canonical output of the same scene and camera, measuring the deviations
  of `gpu-capabilities.md` section 2. The comparison is the requirement; no timing result is asserted.
- Tests of the canonical renderer use the `Seed` value named in the test, so they are reproducible. Unless a scene states otherwise, every scene is
  rendered at zoom 1 with `Seed(1)`.
- **The core is emitted from Noema definitions (ADR-0015).** The canonical renderer is a set of Noema definitions emitted as Rust. Its purity,
  totality and absence of hidden state are guaranteed by Noema's kernel and audit, so the tests here do not re-prove them. They check that the
  emitted Rust agrees with Noema's reference machine on every reference scene (the golden digests of section 3 are the reference machine's
  output), and that the subsystem acceptance criteria of this file hold. The Rust-level lints of `architecture/` are a regression check on the
  emitted code and on the trusted runtime, not the primary enforcement.
- **Exact agreement (ADR-0016).** GPU tests compare with 0 differing bytes or 0 differing values. No test in this file uses a tolerance, and
  the only approximate criterion is the normal angle of AC-REN-022.2, which bounds a canonical encoding error, not a GPU deviation.
- A test that depends on the GPU runs only where a GPU adapter is present. A missing adapter is reported as not run, never as passed. The
  exact winner tests of features A and C run only where compute and `u32` storage-buffer atomics exist (ADR-0429); on a host without them the
  test checks the degraded presentation instead (`gpu-capabilities.md` rule 5).
- Shading rules (dither, pattern, outline, haze, hysteresis) are tested in the art direction's own suite (`art-direction/testing.md`). The REN tests here
  check that REN supplies the inputs of those rules and stores their results.

## 2. Tests

### TEST-REN-001 — Projection presets

- **Verifies:** AC-REN-001.1, AC-REN-001.2
- **Method:** unit, property

### TEST-REN-002 — Depth convention and ray consistency

- **Verifies:** AC-REN-002.1, AC-REN-002.2
- **Method:** unit, property

### TEST-REN-003 — Projection validation

- **Verifies:** AC-REN-003.1, AC-REN-003.2
- **Method:** exhaustive

### TEST-REN-004 — Object-origin snapping

- **Verifies:** AC-REN-004.1, AC-REN-004.2, AC-REN-004.3
- **Method:** property, unit

### TEST-REN-005 — Vertices are not snapped

- **Verifies:** AC-REN-005.1
- **Method:** unit

### TEST-REN-010 — Stage order and no partial output

- **Verifies:** AC-REN-010.1, AC-REN-010.2
- **Method:** replay, unit

### TEST-REN-011 — Request validation order and limits

- **Verifies:** AC-REN-011.1, AC-REN-011.2, AC-REN-011.3, AC-REN-011.7, AC-REN-011.8
- **Method:** exhaustive, unit

### TEST-REN-012 — Cross-platform golden equality

- **Verifies:** AC-REN-012.1
- **Method:** golden-image (native x86-64 and native aarch64 at thread counts 1, 2, 8; wasm32 at thread count 1 only)

### TEST-REN-013 — Thread-count invariance of the rasteriser

- **Verifies:** AC-REN-013.1
- **Method:** property (worker counts 1, 2, 3, 8)

### TEST-REN-026 — Band steps equal the whole frame

- **Verifies:** AC-REN-026.1
- **Method:** property (worker counts 1, 2, 3, 8; the reference scenes of section 3 and 50 random views)

### TEST-REN-014 — Unrequested channels are absent

- **Verifies:** AC-REN-014.1
- **Method:** unit

### TEST-REN-020 — Pixel-centre coverage and shared edges

- **Verifies:** AC-REN-020.1, AC-REN-020.2
- **Method:** unit, property

### TEST-REN-021 — Integer depth, depth code and draw-key tie-break

- **Verifies:** AC-REN-021.1, AC-REN-021.2, AC-REN-021.3
- **Method:** unit, exhaustive, property

### TEST-REN-022 — G-buffer encodings

- **Verifies:** AC-REN-022.1, AC-REN-022.2
- **Method:** exhaustive, property

### TEST-REN-023 — Worker-count invariance of the G-buffer

- **Verifies:** AC-REN-023.1
- **Method:** property

### TEST-REN-024 — Limits are refused, not clamped

- **Verifies:** AC-REN-024.1, AC-REN-024.2
- **Method:** unit

### TEST-REN-025 — World-space normal encoding vectors

- **Verifies:** AC-REN-025.1
- **Method:** unit

### TEST-REN-030 — Key light input and basis

- **Verifies:** AC-REN-030.1, AC-REN-030.2
- **Method:** exhaustive, property

### TEST-REN-031 — Shadow maps: self-shadowing, grid limit, empty casting geometry

- **Verifies:** AC-REN-031.1, AC-REN-031.2, AC-REN-031.3, AC-REN-031.4
- **Method:** golden-image, unit

### TEST-REN-032 — Lookups outside the grid are lit

- **Verifies:** AC-REN-032.1
- **Method:** unit

### TEST-REN-033 — ShadeInput built once per covered pixel

- **Verifies:** AC-REN-033.1, AC-REN-033.2, AC-REN-033.3, AC-REN-033.4
- **Method:** unit, exhaustive

### TEST-REN-034 — Pixel-local view distance and haze levels

- **Verifies:** AC-REN-034.1, AC-REN-034.2
- **Method:** unit, golden-image

### TEST-REN-040 — Palette composition from ART indices

- **Verifies:** AC-REN-040.1
- **Method:** unit

### TEST-REN-041 — Surface-anchored dither through ART

- **Verifies:** AC-REN-041.1, AC-REN-041.2
- **Method:** golden-image, replay

### TEST-REN-042 — Outline hand-off keeps coverage

- **Verifies:** AC-REN-042.1, AC-REN-042.2
- **Method:** golden-image

### TEST-REN-043 — Fragment composition, occlusion and pose stability

- **Verifies:** AC-REN-043.1, AC-REN-043.2, AC-REN-043.3, AC-REN-043.4
- **Method:** exhaustive, property, replay

### TEST-REN-044 — Fragment cap and entry budget

- **Verifies:** AC-REN-044.1, AC-REN-044.2
- **Method:** unit

### TEST-REN-045 — Temporal band stability

- **Verifies:** AC-REN-045.1, AC-REN-045.2, AC-REN-045.3
- **Method:** replay, unit

### TEST-REN-046 — Pattern moves with the surface

- **Verifies:** AC-REN-046.1
- **Method:** replay

### TEST-REN-015 — EDIT tiers consumed at the stages of composition.md

- **Verifies:** AC-REN-015.1, AC-REN-015.2, AC-REN-015.3
- **Method:** unit

### TEST-REN-016 — Override hash in the request hash

- **Verifies:** AC-REN-016.1
- **Method:** replay

### TEST-REN-017 — Detached frames are not rendered

- **Verifies:** AC-REN-017.1
- **Method:** unit

### TEST-REN-018 — Part surface texel grid

- **Verifies:** AC-REN-018.1
- **Method:** unit

### TEST-REN-019 — Render layer defaults and refusal

- **Verifies:** AC-REN-019.1
- **Method:** unit

### TEST-REN-050 — Integer export zoom, zoom bounds and export size

- **Verifies:** AC-REN-050.1, AC-REN-050.2, AC-REN-050.3
- **Method:** exhaustive, unit

### TEST-REN-051 — Display zoom range

- **Verifies:** AC-REN-051.1
- **Method:** exhaustive

### TEST-REN-052 — Target snapping, integer pan and odd-width centre

- **Verifies:** AC-REN-052.1, AC-REN-052.2, AC-REN-052.3, AC-REN-052.4
- **Method:** property, unit

### TEST-REN-053 — Binding frame range

- **Verifies:** AC-REN-053.1, AC-REN-053.2
- **Method:** unit

### TEST-REN-054 — Camera validation with the art direction density

- **Verifies:** AC-REN-054.1
- **Method:** property

### TEST-REN-060 — Command surfaces complete

- **Verifies:** AC-REN-060.1, AC-REN-060.2
- **Method:** inspection (checked by `tools/specval.py`, a document check); unit for AC-REN-060.2

### TEST-REN-061 — Exact undo of document changes

- **Verifies:** AC-REN-061.1
- **Method:** replay

### TEST-REN-062 — Canonical render is a job with known hashes

- **Verifies:** AC-REN-062.1, AC-REN-062.2
- **Method:** unit, replay

### TEST-REN-063 — Content-addressed derived renders

- **Verifies:** AC-REN-063.1
- **Method:** replay

### TEST-REN-064 — Cascade of deleted sources

- **Verifies:** AC-REN-064.1, AC-REN-064.2
- **Method:** unit

### TEST-REN-065 — Pass timings list follows the graph

- **Verifies:** AC-REN-065.1
- **Method:** replay (native adapter; a backend without `TimestampQuery` reports `supported = false`)

### TEST-REN-070 — Boundary-only GPU adapter

- **Verifies:** AC-REN-070.1, AC-REN-070.2
- **Method:** golden-image, static-analysis

### TEST-REN-071 — Fixed render graph order

- **Verifies:** AC-REN-071.1
- **Method:** replay

### TEST-REN-072 — Per-feature exact agreement on the reference scenes

- **Verifies:** AC-REN-072.1
- **Method:** golden-image (every backend under test; 0 differing bytes)

### TEST-REN-073 — Blend-material fallback reported

- **Verifies:** AC-REN-073.1
- **Method:** unit

### TEST-REN-074 — Device-loss attempt limit

- **Verifies:** AC-REN-074.1
- **Method:** integration (simulated lost device)

### TEST-REN-075 — Oversize preview is canonical and degraded

- **Verifies:** AC-REN-075.1, AC-REN-075.2
- **Method:** unit

### TEST-REN-076 — Instanced draw equals unrolled draw

- **Verifies:** AC-REN-076.1
- **Method:** golden-image

### TEST-REN-077 — Fixed shader inventory and validation

- **Verifies:** AC-REN-077.1, AC-REN-077.2
- **Method:** static-analysis, unit

### TEST-REN-078 — Degraded atomics select canonical features A and C

- **Verifies:** AC-REN-078.2
- **Method:** integration

### TEST-REN-1434 — The adapter's limits decide the presentation

- **Verifies:** AC-REN-1434.1
- **Method:** integration (simulated backends with the texture side limits of the case)

### TEST-REN-1435 — Declared capabilities gate features; shader entry points declare theirs

- **Verifies:** AC-REN-1435.1, AC-REN-1435.2
- **Method:** integration (simulated backends with and without the capabilities of the case) and static-analysis (naga validation of the built-in WGSL modules and a check of each entry point's capability declaration)

### TEST-REN-079 — Exact feature agreement on the reference scenes

- **Verifies:** AC-REN-079.1, AC-REN-079.2, AC-REN-079.3
- **Method:** golden-image

### TEST-REN-082 — Shaders make no floating-point decision

- **Verifies:** AC-REN-082.1
- **Method:** static-analysis

### TEST-REN-080 — Feature modes reported exactly

- **Verifies:** AC-REN-080.1, AC-REN-080.2
- **Method:** unit

### TEST-REN-081 — Shader inputs have one producer

- **Verifies:** AC-REN-081.1
- **Method:** inspection

### TEST-REN-083 — Projection and origin invariants

- **Verifies:** INV-REN-001, INV-REN-002
- **Method:** property, static-analysis

### TEST-REN-084 — Pipeline invariants

- **Verifies:** INV-REN-010, INV-REN-011, INV-REN-012
- **Method:** replay, unit, static-analysis

### TEST-REN-085 — Rasteriser invariants

- **Verifies:** INV-REN-020, INV-REN-021
- **Method:** property

### TEST-REN-086 — Lighting invariants

- **Verifies:** INV-REN-030, INV-REN-031
- **Method:** property

### TEST-REN-087 — Output, fragment and temporal invariants

- **Verifies:** INV-REN-040, INV-REN-041, INV-REN-042
- **Method:** property

### TEST-REN-088 — Camera and query invariants

- **Verifies:** INV-REN-050, INV-REN-051, INV-REN-060
- **Method:** static-analysis, property

### TEST-REN-089 — GPU adapter invariants

- **Verifies:** INV-REN-070, INV-REN-071, INV-REN-072
- **Method:** property, unit, static-analysis

### TEST-REN-090 — Test coverage and timing invariants

- **Verifies:** AC-REN-090.1, INV-REN-090
- **Method:** inspection (the validator lists every `AC-REN-` identifier without a test)

### TEST-REN-091 — Byte plan coefficients, selected asset set and part-surface values

- **Verifies:** AC-REN-011.4, AC-REN-011.5, AC-REN-011.6
- **Method:** unit

### TEST-REN-092 — Uniform layouts

- **Verifies:** AC-REN-077.3
- **Method:** unit


## 3. Reference scenes

Each scene is a document value: the assets, the instances with transforms, the art direction (the preset `Initial` of `art-direction/preset.md` unless an
override is stated), the view and the render binding. Every scene is rendered at zoom 1 with `Seed(1)` unless stated. Golden digests follow ADR-0421.
Coordinates are metres; a "unit box" is the closed axis-aligned box `[0,1]^3` with 12 triangles, outward winding.

| Scene | Content | Used by |
|---|---|---|
| `ref-scene-basic` | One asset `ref-asset-block` of 4 parts: unit boxes at `(0,0,0)`, `(1,0,0)`, `(0,0,1)` and `(0,1,0)` with material indices `1, 2, 3, 1`. Default projection, `ppm = 16`, view 128 by 128 with target `(1, 0.5, 1)`. Key light of the preset, casting (`shadows = true`). No pattern, no dither (`DitherKind::None`), outline `Off`, haze levels `0`, no blend material. | TEST-REN-010, 013, 033, 040, 062, 071, 079, 070, 072 |
| `ref-scene-cube-shadow` | One unit box at the origin. Art override: `light.to_light = (0, 1, 0)`. `shadows = true`. View 64 by 64, target `(0.5, 0.5, 0.5)`. | TEST-REN-031, 032 |
| `ref-scene-dither-ramp` | One plane of 4 by 4 m, normal `(0, 1, 0)`, material family `Earth`, at `y = 0`. Art override: `ambient = 0.0`, `thresholds = [0.5]`, `band_steps = [0, 2]`, `transition_width = 0.2`, `kind = Bayer4`, `allowed_families = [Earth]`, `to_light = (0, 0.5, 0.8660254037844386)`, so the shading value of every point is exactly `0.5`, the threshold, and `f = 0.5`. View 16 by 16, target `(2, 0, 2)`. | TEST-REN-041, 033 |
| `ref-scene-outline` | Two unit boxes: `A` at `(0,0,0)` in front (larger depth), `B` at `(0,0,-3)` behind; background uncovered. Outline mode `Selective`, interior `false`, colour `RampStep(offset = 0)`. View 128 by 128. Three reference views: target `(0.5,0.5,0.5)`, `(0.5,0.5,-1.5)`, `(-2,0.5,0.5)`. | TEST-REN-042, 034 |
| `ref-scene-thin-silhouette` | One box `[-1/32, 1/32] x [0, 1] x [0, 1]` metres, with the `Front` projection of `projection.md` section 1.1 at `ppm = 16`: raster x is `16 X`, so the box's raster width is `16 * (1/16) = 1` pixel. (Under `DEFAULT_PROJECTION` the same box is about 17 pixels wide, so the default is not used.) View 32 by 32, target `(0, 0.5, 0.5)`. Outline mode `Full`. | TEST-REN-042 |
| `ref-scene-transparent` | One opaque unit box at `(0,0,0)` (material 1) and one box `[0.25, 1.25] x [0, 1] x [0, 1]` with material 2 whose alpha is 128, in front along the view. View 64 by 64. | TEST-REN-043, 080, 079 |
| `ref-scene-forest` | Asset `ref-asset-tree`: trunk box `[0.4, 0.6] x [0, 1] x [0.4, 0.6]` (material 4) and crown box `[0, 1] x [1, 2] x [0, 1]` (material 5). 2 000 translation-only instances at the cells `(i, j)` with `i, j` in `0..45` (spacing 1 m, instance at `x = i, z = j`) that are not in `i >= 40 and j >= 40`. The cell set is the 45 by 45 grid (2 025 cells) minus the 5 by 5 block `i, j` in `40..45` (25 cells), so its cardinality is 2 000 exactly. Instance order is row-major in `(j, i)`. View 512 by 512. | TEST-REN-076, 070 |
| `ref-scene-walk` | Asset `ref-asset-walker` of 4 parts (boxes of 0.2 by 0.8 m), with the clip `ref-clip-walk` of 4 keyframes at 0, 0.25, 0.5 and 0.75 s; pose A is the clip at 0 s, pose B at 0.5 s. View 64 by 64. | TEST-REN-041, 046, 043 |
| `ref-scene-temporal` | One plane of 10 by 10 texels at `ppm = 16` (a square of 0.625 m, so `NU = NV = 10`, 100 anchors), material family `Earth`. Its base normal is `(0, 0, 1)`. In frame `f` the normal is `n_f = (0, s_f, sqrt(1 - s_f^2))`, the base normal rotated about the `x` axis by `-asin(s_f)`, where the shading value is `s_f = 0.5 + 0.015 * sin(2 pi f / 50)` (ambient `0`, `to_light = (0, 1, 0)`). The diffuse term is `n_f . to_light = s_f`, so the shading value is `s_f`; `s_f` stays in `[0.485, 0.515]` and crosses the threshold `0.5`. The plane lies in the span of `(1, 0, 0)` and `(0, sqrt(1 - s_f^2), -s_f)` and faces the viewer (`n_f . (0, 0, 1) > 0`). Thresholds `[0.5]`, two bands. 1 000 frames, view 16 by 16. | TEST-REN-045 |

Golden digests: SHA-256 of the canonical colour, depth and part buffers of each scene and each reference view, recorded by the procedure of ADR-0421.

## 4. Requirements

### REQ-REN-090 — Every acceptance criterion has a test

- **Statement:** Every acceptance criterion of this area SHALL be named by at least one `TEST-REN-NNN` in this file.
- **Priority:** must

#### AC-REN-090.1 — Coverage of criteria

- **Criterion:** For every `AC-REN-` identifier defined in the area, at least one `TEST-REN-` entry lists it in `Verifies`, checked by `tools/specval.py`
  with zero unlisted criteria.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["list every AC-REN- identifier defined in the rendering area", "list the TEST-REN- entries of rendering/testing.md and their Verifies fields", "run tools/specval.py and read the unlisted criteria count"].
expect := [criteria_without_test_entry == 0].
```

## 5. Invariants

#### INV-REN-090 — Tests do not assert timing

- **Statement:** No test in this file asserts a frame time, a duration or a throughput value.
- **Verification:** inspection

```test
kind := inspection.
procedure := ["read every test entry of rendering/testing.md", "for each, check its procedure does not assert a frame time, a duration or a throughput value"].
expect := [tests_asserting_frame_time_or_duration_or_throughput == 0].
```

## 6. Platform notes

- Golden digests differ between platforms only if the canonical renderer is wrong; AC-REN-012.1 treats any difference as a failure.
- GPU golden comparisons run on the backends named in the test; a backend absent from the machine is reported as not run.

## 7. References

- `pipeline.md` section 11, `rasterization.md` section 12, `lighting-shadows.md` section 7, `output-outlines-transparency.md` section 7, `camera.md`
  section 7, `commands.md` section 5, `gpu-architecture.md` section 15, `gpu-capabilities.md` section 5, `gpu-shaders.md` section 8, `projection.md` section 9.
- ADR-0014 (reference scenes, no traced art), ADR-0421 (scene values and golden procedure).
