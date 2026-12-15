# Rendering: pixel art rendering pipeline and GPU renderer (index)

This is the index of the REN area (`rendering/`, excluding `rendering/art-direction/`, which is owned by ART). It covers the 20 sections of the
subsystem template in `spec/README.md`, in order, and links the documents that hold each section's detail.

| Document | Contents |
|---|---|
| `pipeline.md` | Stage order S0 to S12, request and output types, gather, pose deformation, byte plan, validation, errors |
| `pipeline-requirements.md` | Invariants INV-REN-010 to 012 and requirements REQ-REN-010 to 014 of the pipeline |
| `pipeline-gather.md` | Sections 3 and 4 of the pipeline: S0 Gather and S1 PoseDeform |
| `projection.md` | `Projection`, the affine map, default projection, validation by condition number, object-origin snapping, sub-pixel policy |
| `rasterization.md` | Triangle setup, pixel-centre coverage, depth and attributes, G-buffer layout, surface texels, winner rule, bands |
| `lighting-shadows.md` | Key light (`LightConvention`), shadow maps, shading value, `ShadeInput`, band memory, the `ShadingBuffer` |
| `output-outlines-transparency.md` | Palette composition, delegation of per-pixel rules to ART, outline hand-off, fragments and transparency, temporal state, fragment cap |
| `camera.md` | `Camera`, zoom model, export scaling, target snapping and pan, render binding, chains and derived layers |
| `commands.md` | Ten commands, five queries, the data values they use, error codes, undo and surfaces |
| `gpu-architecture.md` | Boundary crate, render graph G0 to G7, `GpuRequest` and `GpuOutput`, `GpuLimits`, cache, device loss, instancing |
| `band-steps.md` | Steps of the `CanonicalRender` job, what a band step computes and delivers (`BandOutput`) |
| `composition.md` | EDIT tiers 2 to 4 consumed by REN, detached frames, override hash, part surface texels for export, `RenderLayer` |
| `gpu-shaders.md` | The five WGSL shaders with bindings, inputs, outputs and exactness (integer only) |
| `gpu-capabilities.md` | Capability table, per-feature exact agreement, limits, presentation rule |
| `testing.md` | `TEST-REN-NNN`, reference scenes as document values, golden images |
| `_interfaces.md` | Consumes, Requests to other owners, Provides, contract issues |
| `../decisions/ADR-0004`, `ADR-0410` to `ADR-0422`, `ADR-0425` | Decisions of this area; ADR-0417 to ADR-0422 were added by the review round 1 rewrite; ADR-0425 (wide exact integers) by round 2 |

## 1. Purpose

REN specifies how an Eidovra project's assets, sprites and scenes become pixel art. It defines the canonical CPU renderer (ADR-0004), which produces
every export, golden image and pixel inspection value, and the GPU renderer, which shows the interactive viewport. It defines the projection, the
pixel-grid alignment, rasterisation, the key-light input to shading, shadows, output composition, cameras, and the commands that drive them. The per-pixel
rules of shading (palette band, dither, pattern, outline, haze, hysteresis) belong to ART (ADR-0417).

## 2. Scope

In scope: the stages of `pipeline.md`; projection and camera; the key light's geometry and shadow maps; the output composition of
`output-outlines-transparency.md`; the render binding; the GPU adapter, its shaders and its capability fallbacks; the `render.*` and `camera.*`
commands and queries.

Out of scope: art direction values and their per-pixel rules (ART); the palette and colour formulas (RAS); the file formats of exports (EXP); the UI
layout of the viewport (UI); job scheduling and budgets (ARCH, PERF). The former `light.*` commands are withdrawn (ADR-0417).

## 3. Responsibilities

- Define a deterministic pure function from `RenderRequest` and `RenderInputs` to `RenderOutput` (`pipeline.md` section 1).
- Define the integer and fixed-point rules that make the output bit-identical on every platform (`rasterization.md`, `contracts.md` section 10).
- Define the GPU adapter's render graph and its exactness per feature (`gpu-*.md`, ADR-0419).
- Define the cameras, zoom rules and render binding (`camera.md`).

## 4. Explicit non-responsibilities

- REN does not define art direction values, materials, patterns, dither, outline rules or haze. It consumes them through `shade_pixel` and the other
  calls listed in `_interfaces.md` (ADR-0417).
- It does not write files. Export is EXP.
- It does not decide job scheduling, memory budgets or frame budgets (ARCH, PERF). The byte plan of `pipeline.md` section 10 is REN's own bound on what
  it allocates.
- It does not define the viewport layout, panels or shortcuts. It names their identifiers only (`_interfaces.md`).

## 5. Dependencies

Depends on contracts sections 2, 4, 5, 7, 9, 10, 11, 12, 13, 14; on GEO (transforms, vectors, texel counts); on RAS (palette, colours, blend); on ART
(art direction values and the per-pixel rules); on PXL, ANI, RIG, PHY and ENV (sprites, clips, poses, recordings, scenes, bands); on DATA (ids, hashes);
on ARCH (effects, jobs); on UI (`PanelId`, viewport state). See `_interfaces.md`.

## 6. Data structures

The types of this area are defined in `pipeline.md` (stage values, request, output, byte plan), `projection.md` (`Projection`), `camera.md` (`Camera`,
`ZoomLevel`, `DisplayZoom`, `RenderBinding`), `lighting-shadows.md` (`KeyLight`, `ShadowMap`, `ShadeInput`, `ShadingBuffer`),
`output-outlines-transparency.md` (`Fragment`, `FragmentLists`), `commands.md` (command payloads and data values) and `gpu-architecture.md`
(`GpuRequest`, `GpuOutput`). Each type is listed in `_interfaces.md` under Provides.

## 7. Public interfaces

- `render_canonical(&RenderRequest, &RenderInputs) -> Result<RenderOutput, RenderError>` (`pipeline.md` section 1).
- `validate_projection`, `validate_camera`, `validate_key_light`, `validate_request` (`projection.md` section 4, `camera.md` section 1.1,
  `lighting-shadows.md` section 1.1, `pipeline.md` section 7).
- Commands and queries of `commands.md`.
- `GpuRequest` and `GpuOutput` for the adapter (`gpu-architecture.md` section 4).

## 8. Functional transformations

The canonical transformation is the staged map S0 to S12 (`pipeline.md` section 1). Each stage is a pure function of its declared input. The GPU
transformation is the graph G0 to G7 with G4 and G5 reserved (`gpu-architecture.md` section 3). The camera transformations are target snapping and pan
(`camera.md` section 4).

## 9. Algorithms

- Affine projection and its inverse: `projection.md` section 2.
- Object-origin snapping: `projection.md` section 6.
- Edge-function coverage with the top-left predicate in `i128`: `rasterization.md` section 2.
- Depth and attribute interpolation in integers: `rasterization.md` section 3.
- Octahedral normal coding and surface texels: `rasterization.md` sections 4.3 and 4.4.
- Shadow-map construction and bias lookup: `lighting-shadows.md` sections 2.1 to 2.4.
- Shading value and `ShadeInput`: `lighting-shadows.md` sections 3 and 4.
- Per-pixel rules (palette band, dither, pattern, outline, haze, hysteresis): `art-direction/pixel-rules.md`, called from `output-outlines-transparency.md` section 3.
- Fragment composition and cap: `output-outlines-transparency.md` sections 5 and 8.

## 10. State transitions

- Document: `render.binding_*` and binding camera commands change the document, undoable.
- Session: `render.request_preview` changes the preview state; viewport cameras change `ui` state; neither is undoable.
- Derived store: `render.canonical` stores outputs under request hashes after a job result (ADR-0418).
- Temporal state: each render takes the hash of the previous request as its input and returns a `TemporalState` for the next frame
  (`pipeline.md` section 6, `output-outlines-transparency.md` section 7).
- GPU device: `Ready` → `Lost` → recreated (at most 3 times), `gpu-architecture.md` section 7.

## 11. Mathematical semantics

- Projection maps world metres to raster pixels by the matrix of `projection.md` section 2; depth is the component along `wn`.
- Coverage is decided on pixel centres with integer edge functions; depth is quantised to `2^-16` metre.
- Shading value: `s = ambient + (1 - ambient) * max(0, n · to_light)`, zeroed diffuse in shadow; the band is the count of thresholds `t <= s`
  (`lighting-shadows.md` section 3).
- Zoom: canonical is zoom 1; export replicates pixels by an integer factor (`camera.md` section 3); the viewport display scale is fractional
  and never changes a canonical buffer.
- Colour: OKLab distance in `f64`, ties to the lowest index (ART, `pixel-rules.md`).

## 12. Invariants

Defined in the documents: `INV-REN-001`, `INV-REN-002` (`projection.md`); `INV-REN-010` to `INV-REN-012` (`pipeline-requirements.md`); `INV-REN-020`,
`INV-REN-021` (`rasterization.md`); `INV-REN-030`, `INV-REN-031` (`lighting-shadows.md`); `INV-REN-040` to `INV-REN-042`
(`output-outlines-transparency.md`); `INV-REN-050`, `INV-REN-051` (`camera.md`); `INV-REN-060` (`commands.md`); `INV-REN-070`, `INV-REN-071`
(`gpu-architecture.md`); `INV-REN-072` (`gpu-capabilities.md`); `INV-REN-090` (`testing.md`).

## 13. Error behaviour

Every error is a value with a stable code. Canonical errors are in `pipeline.md` section 8 and `commands.md` section 4. A failing stage never returns
partial output (`pipeline.md` section 8). GPU errors (`gpu-architecture.md` section 8) never change canonical output; the viewport presents the
canonical output and reports the code and the feature responsible (`gpu-capabilities.md` section 8).

## 14. Edge cases

Empty sources, zero-area triangles, coincident geometry, a degenerate key light, shadow grids of zero size, equal-depth fragments, the oversize preview
and the device loss are specified where they arise: `pipeline.md` section 9, `rasterization.md` section 10, `lighting-shadows.md` section 9,
`output-outlines-transparency.md` section 8, `gpu-architecture.md` sections 6, 7 and 13.

## 15. Resource constraints

Pixel count `16 777 216`, view side `4096`, triangles `2 000 000`, parts `4 096`, instances `100 000`, shadow grid `4096` texels per side, fragments
`8` per pixel, fragment entries `16 777 216`, render byte budget `1 GiB` (`pipeline.md` sections 7 and 10), GPU cache `256 MiB`, instance record `16`
bytes (`gpu-architecture.md` section 10), bands `B` per art direction (`pipeline.md` section 7, `lighting-shadows.md` section 10, `output-outlines-transparency.md` section 9,
`gpu-architecture.md` section 5).

## 16. Platform considerations

Native backends Vulkan, Metal, DX12 and GL through wgpu; the browser build uses WebGPU only (ADR-1640). Every backend is reached through `type:GpuBackend` (ADR-1641). Backends that report compute and `u32` storage-buffer atomics compute the exact winner with compute passes (ADR-0429). A backend that reports neither uses render passes only, with integer and `rgba8unorm` targets (ADR-0419), and features A and C are presented from canonical output and reported as degraded. Canonical output is identical on all platforms
(`pipeline.md` section 12, `rasterization.md` section 13).

## 17. Security considerations

The canonical renderer reads only validated values and refuses out-of-range input (`pipeline.md` section 13). GPU shaders are built in and take no
document code (`gpu-shaders.md` section 9). The GPU adapter performs no file or network access (`gpu-architecture.md` section 11).

## 18. Interaction behaviour

- The viewport pans and zooms through `camera.pan` and `camera.set_zoom` (display zoom, fractional, `camera.md` sections 2 and 4.3).
- Export zoom is an integer step (`camera.md` section 2).
- Preview mode chooses GPU or canonical output and shows the feature modes and the presentation source in the viewport status line
  (`gpu-capabilities.md` section 8).
- Pixel inspection (`qry:render.inspect_pixel`) reads the canonical output of a derived render, never the GPU output (`commands.md` section 3).

## 19. Testing requirements

`testing.md` names `TEST-REN-001` to `TEST-REN-081` with their verification methods, the reference scenes, and the rule that every acceptance
criterion has a test (`REQ-REN-090`). No test asserts a timing value (`INV-REN-090`).

## 20. Acceptance criteria

Each requirement of this area carries acceptance criteria in its document. The requirements are `REQ-REN-001` to `REQ-REN-005` (`projection.md`),
`REQ-REN-010` to `REQ-REN-014` (`pipeline.md`), `REQ-REN-020` to `REQ-REN-024` (`rasterization.md`), `REQ-REN-030` to `REQ-REN-034`
(`lighting-shadows.md`), `REQ-REN-040` to `REQ-REN-046` (`output-outlines-transparency.md`), `REQ-REN-050` to `REQ-REN-054` (`camera.md`),
`REQ-REN-060` to `REQ-REN-064` (`commands.md`), `REQ-REN-070` to `REQ-REN-077` (`gpu-architecture.md`), `REQ-REN-078` to `REQ-REN-080` (`gpu-capabilities.md`), `REQ-REN-081`
(`gpu-shaders.md`), and `REQ-REN-090` (`testing.md`).

## References

Listed per document. Decisions: ADR-0004, ADR-0410 to ADR-0422 (`decisions/`). Contracts: `architecture/contracts.md` sections 7, 10, 11, 13, 14.
