# Rendering: interfaces with other areas

This file lists what the rendering area needs from other owners (Consumes), what it provides (Provides), requests it makes of other owners that
their area must answer (Requests), and the contract issues raised while writing this area, with their resolution by the principal's rulings
(Contract issues). Each identifier named here is defined only by its owner. Where a need is not yet met, the owner must add it; the rendering area
does not define it. Names of UI elements that are not `ui:` identifiers of UI's registry are written in plain text.

## Consumes

| Owner | Identifier | What REN needs |
|---|---|---|
| ARCH | `Effect::Gpu`, `GpuRequest` and `GpuOutput` (placed in a core crate, rulings-r1 R1.1), `EffectOutput::Gpu` | Delivery of `GpuRequest` values to the boundary adapter and return of `GpuOutput` as `Command::EffectResult` (`contracts.md` sections 5, 14). |
| ARCH | `JobRequest`, `JobKind::CanonicalRender` | One job kind for the ordered frames of a render chain (`commands.md` `render.canonical`, ADR-0418). Step boundaries at stage edges and 64-row bands (`pipeline.md` section 1, `rasterization.md` section 7). Contract issue 2, resolved by rulings R2.7. |
| ARCH | `JobId`, `EffectId`, `Effect::Job`, `Effect::Log`, `Effect::Notify`, `CommandError`, `ExecutionMode` | Used by `commands.md` section 2 and `gpu-architecture.md` sections 4, 7. |
| ARCH | `Command::EffectResult`, `Command::App(AppCommand::Tick)` | Return path for job and GPU results. |
| ARCH | `JobKind::PixelDiffCount` with the input and output types of REN (`commands.md` section 1: `PixelDiffInput`, `PixelDiffOutput`) | Viewport comparison count (CI-UI-17, DEF-REN-R2-940). |
| ARCH | `SessionState.gpu_timings: Option<PassTimings>` of the last `Gpu` presentation (ADR-0140) | Written by the presentation result (`Command::EffectResult` carrying `GpuOutput::Presented.timings`) and read by `qry:render.pass_timings` from session state (`commands.md` section 3). The request of this area is answered by ADR-0140. |
| DATA | `Id<T>`, `ContentHash`, `SchemaVersion` | Authored ids and content hashes for `RenderRequest`, uploads and pixel queries. |
| DATA | Id prefix `rbd_` (`RenderBinding`) | Prefix table entry for the render binding id type. |
| DATA | `Document.render_bindings: OrdMap<Id<RenderBinding>, RenderBinding>` | A document-level table of render bindings (rulings R4.5). Contract issue 1, resolved. |
| DATA | Reference rules of `RenderBinding` (`data-model/references.md`) | R13: deleting the asset cascades. R14: the sprite is Reject. Camera: inline, no reference row (R15 withdrawn). Clip and scene inside `RenderSource`: Reject, as stated in `camera.md` section 5. The rows R15 and R16 change as requested in the Requests table. |
| DATA | `Component::RenderLayer` payload | Stored per node; the type is `RenderLayer` of `composition.md` section 4. |
| GEO | `Transform`, `Affine3`, `Vec3`, `Aabb3`, `Mesh3`, `SurfaceParam` | Geometry values used by `Projection`, `Camera`, `RenderSource` and the gather stage (`Affine3` per rulings R4.7). |
| GEO | `texel_counts(ppm)` and `extent_m` of a part's surface parameter | The surface texel grid of a part (`rasterization.md` section 4.4, `pipeline.md` section 6); no second count is stored (rulings R5.10). |
| GEO | `mesh_surface_point` of a part | Part surface mode, `composition.md` section 3. |
| RAS | `PixelBuffer`, `ColorMode`, `Rgba8`, `PaletteIndex`, `Palette` (with `transparent` index), `RasterMask` | Output buffers and palette mapping. |
| RAS | `BlendMode::Normal` integer over operator on encoded values | Fragment compositing (`output-outlines-transparency.md` section 4.5). |
| ART | `ArtDirection`, `ShadingBands` (`ambient`, `thresholds`, `band_count`), `LightConvention.to_light`, `ColorRamp`, `DitherPattern`, `Pattern`, `OutlinePolicy`, `Material`, `atmosphere` | Every value the pipeline reads from the art direction, read by content hash (`pipeline.md` section 2). |
| ART | `shading_constants(&ShadingBands, &LightConvention) -> ShadingConstants` (called once in S0, before the boundary), `shade_pixel(art, &ShadingConstants, ShadeInput, Material, PatternSample) -> ArtPixel`, `pattern_lattice`, `sample_pattern(&PatternLattice, [i32; 2])`, `atmosphere_level`, `outline_colour`, `outline_pass(policy, width, height, samples, pixels)` | Per-pixel rules of the art direction, called by REN (ADR-0417, `output-outlines-transparency.md` section 3, `lighting-shadows.md` sections 3.3 and 5). Integer form required; ADR-0428 decisions 2 to 4 (Requests). |
| ART | `ArtPixel` with `index`, `band`, `dithered`, `outlined` | Output of `shade_pixel`, read into `ShadingBuffer` and `RenderOutput`. |
| ASE | `Sprite`, `Id<Sprite>`, frame durations in milliseconds, frame count | Render binding target, frame timing and the frame count of EDIT's `ViewState` (`camera.md` section 5). |
| ANI | `Clip`, `TimeUs`, pose sampling | `RenderSource::Asset.clip` and time sampling (`pipeline.md` section 4). |
| RIG | `Pose`, `SkinWeights`, skinning output with normalised weights, bone frame deltas | Pose evaluation (`pipeline.md` section 4). RIG-1 of EDIT: composition of `frame_deltas[Bone]`. |
| PHY | `SimRecording` indexed by step rate | Recorded deformation (`pipeline.md` section 4). |
| ENV | `Scene`, `SceneObject`, `LayerPartition`, `SpatialIndex` (view slab query), `BandSelectionSet` (`All`, `One(BandSelection)`, `depth-render.md` section 5.4), `Scene::object_order` (draw position, ADR-0716), `SceneObjectKind::Light` (not gathered) | Scene render source, the layer partition for export, the instance cull of `pipeline.md` section 3 step 4, the draw position of the tie-break (`rasterization.md` section 5, ADR-0430), and the band selection of a scene render source (`pipeline.md` section 2). ENV-1 of EDIT: `frame_deltas[SceneObject]`. |
| EDIT | `EffectiveAsset`, `EffectiveNode`, `surface_maps`, `EffectiveHash`, `effective_asset`, `shaded_band`, `view_hash`, `override_hash`, `ViewState`, the Active pixel entries of a binding frame | Tiers 2 to 4 of `composition.md` (sections 2.1 to 2.5). `view_hash` and `ViewState` are EDIT's (`reconciliation.md` section 2); REN supplies their inputs (`camera.md` section 5.3). Requested in `editor/non-destructive/_interfaces.md`, which REN answers in Provides. |
| EXP | Export driver that applies `camera.md` section 3; `RenderMode::PartSurface` for engine export | Integer zoom export of canonical buffers; part surface textures (rulings R5.7). |
| UI | `PanelId`, `ViewportState` with fields `camera: Camera` and `preview: PreviewMode`, `Preferences.viewport` | Viewport camera and preview state (`commands.md` section 1). |
| UI | Viewport panel `ui:panel.viewport` and its controls | The camera fields, zoom control, pan, reset, preview mode and status line named in `commands.md` `Surfaces` are controls of `ui:panel.viewport`; UI defines them as sub-elements of that panel (Requests). The shortcuts of the viewport are UI's. |
| UI | Render menu and render bindings panel | `Surfaces` name the render menu entries and a render bindings panel. UI defines them in its registry (Requests). |
| UI | Display zoom range `[0.0625, 64.0]` and the integer levels `1..=64` (rulings R5.3) | The viewport's zoom control (`camera.md` section 2). |
| PER | Revision and undo mechanism | Undo of document changes (`commands.md` section 2, REQ-REN-061). |
| PER | Derived store and content-addressed render storage | Storage of `RenderOutput` under request hashes (`commands.md` `render.canonical`). |
| PERF | Memory budget check, derived-cache eviction policy, job byte budget, tile atlas for interactive display | `output-outlines-transparency.md` section 12, `gpu-architecture.md` sections 5 and 6, `lighting-shadows.md` section 10. The REN byte plan is `pipeline.md` section 12 (budget 1 073 741 824 bytes, ADR-0418). Rulings R5.8 (ADR-1061). |
| PLAT | Backend selection, the `GpuBackend` negotiation and its `GpuBackendReport`, device creation and recreation, the `GpuLimits` report, presentation through a GPU adapter (software adapters allowed) | `gpu-architecture.md` sections 7 and 9 (`GpuBackend`, `GpuCapability`, `GpuBackendReport`, `GpuLimits`). Rulings R5.2. ADR-1640, ADR-1641. |
| MCP | Tool generation from `cmd:` and `qry:` entries | `camera_set`, `camera_set_zoom`, `camera_pan`, `camera_snap_target`, `camera_reset`, `render_binding_create`, `render_binding_update`, `render_binding_delete`, `render_canonical`, `render_request_preview`, `render_inspect_pixel`, `render_cache_status`, `render_pass_timings`, `camera_get` (`commands.md`). |
| CLI | Command forms `eidovra camera …`, `eidovra render …` | Generated from the same registry (`automation/`). |
| SEC | Capability checks for render output writes | `render.canonical` writes only to the derived store; file writes are EXP and use SEC's grants. |
| VER | Reference machine of Noema (ADR-0015) | The golden digests of `testing.md` section 3 are the reference machine's output; agreement is tested there. |

## Requests

Requests are changes this area needs in another owner's specification. The owner decides; until the owner answers, the cited section of this area
states the assumption it makes.

| Owner | Request | Why |
|---|---|---|
| ART | The shading inputs of `ShadeInput` are integers: `surface_metric_q` (the winner's metric channel), `view_distance_q` and `depth` in the units of `lighting-shadows.md` section 3.2, and `normal` as the integer vector of scale 32767. ART's `shade_pixel` computes the shading value, the hysteresis and the atmosphere in the fixed-point widths it states (ADR-0016: linear-light shading in fixed point, tables generated once from `f64`). ART confirms the field types and the rule. | `lighting-shadows.md` sections 3.2 and 3.3, `pixel-rules.md`, ADR-0016. |
| ART | `ShadeInput.temporal_band: Option<u8>` is supplied by REN from the temporal band memory, and ART's hysteresis rule uses it. ART confirms the field and the rule. | `lighting-shadows.md` section 4, ADR-0417 decision 4. |
| ART | `sample_pattern(&PatternLattice, surface_metric_q)` takes the integer metric of section 3.2 and the lattice of `pattern_lattice(pat, ppm)`, called once per pattern before the boundary. ART confirms. | `lighting-shadows.md` section 3.3, ADR-0428 decisions 2 and 3. |
| ART | The outline pass `outline_pass(policy, width, height, samples, pixels)` takes one `OutlineSample` per pixel (covered, family, asset, depth, colour), which REN builds from the G-buffer. ART confirms the signature of `pixel-rules.md`. | `output-outlines-transparency.md` section 3. |
| ART | `ShadingBands` shares its `band_count` range `2..=6` and its threshold range with REN's `ShadeParams` (`gpu-architecture.md` section 4), in the same fixed-point width. ART confirms. | `gpu-shaders.md` section 5. |
| ART | Material classes refuse cutouts in v1 (ADR-0422 decision 2). ART's validation returns the refusal. | `rasterization.md` section 6. |
| ART | The key light `LightConvention.to_light` is supplied as its fixed-point integer form (`ShadeParams.to_light_q`). | `gpu-architecture.md` section 4. |
| ARCH | Add the session field of `PassTimings` (Consumes), and `JobKind::CanonicalRender` if not yet present. | `commands.md` section 3, `contracts.md` section 14. |
| GEO | Publish `texel_counts(ppm)`, `extent_m` and `mesh_surface_point` for surface parameters, with the rounding rule of `rasterization.md` section 4.4. | Anchor texels in REN, part surface mode. |
| ENV | Publish `BandSelectionSet` as the scene render source's band selection (`pipeline.md` section 2). Answered: `environments/depth-render.md` section 5.4 defines `BandSelectionSet { All, One(BandSelection) }`. Remove `cmd:light.*` references from the scene workflow: the light is ART's (ADR-0417). | `RenderSource::Scene`; `frontend/workspaces/scene-composition.md`. |
| UI | Define the viewport controls and render elements named in `commands.md` `Surfaces` as `ui:` identifiers of the panel that hosts them, or drop the names. Never define `ui:panel.lights.*` (ADR-0417). | Validator errors of `rendering/` (round 2). |
| UI | Display zoom is `[0.0625, 64.0]` with pixel-perfect integer levels `1..=64` (rulings R5.3). | `camera.md` section 2. |
| DATA | Remove `Document::cameras` and `Document::lights` and the reference rows R15 (camera) and R24 (lights). Add reference rows for the clip and scene inside `RenderSource` with the policy of `camera.md` section 5 (Reject). Declare `RenderLayer` (`composition.md` section 4) in `components.md` section 2 with its validation. | Contract §3.1 has no camera or light table (rulings R4.5, ADR-0417); `camera.md` section 5 and `composition.md` section 4. |
| PLAT | `browser-host.md` section 3 states the oversize rule of `gpu-architecture.md` section 6: the canonical output is presented integer-downscaled and the viewport status line names the state. Define `GpuLimits` consumption through `GpuLimits` (`gpu-architecture.md` section 9). | DEF-REN-R1-055 and DEF-REN-R1-001. |
| EXP | Read normals as world space with the code of `rasterization.md` section 4.3 (rulings R5.6). | EXP contract issue 6. |
| VER | Agreement with Noema's reference machine (ADR-0015) and exact GPU comparison (ADR-0016) replace tolerance-based tests. | `testing.md` section 1. |
| EDIT | Record `RenderBinding::detached_frames`, `RenderRequest.overrides`, `camera.md` section 5.3 and `composition.md` sections 2.3 and 2.5 as the satisfaction of REN-1 to REN-3 in `editor/non-destructive/_interfaces.md`; state whether the scene identity of a `Scene` source is part of `view_hash`. | DEF-EDIT-R3-260. |
| ARCH | Remove `Light(LightReceipt)` from `architecture/commands.md` section 4.2: no `light.*` command exists (ADR-0417, ruling R9.1). | DEF-ARCH-R3-261. |
| EXP | Write the depth channel of `export/raster-maps.md` as the depth code of `rasterization.md` section 1.2 (`u32`, `NO_DEPTH` = 0), ADR-0432. | DEF-EXP-R3-262. |
| PLAT | Report compute shaders and `u32` storage-buffer atomics as capabilities, and state the degraded presentation of features A and C on a backend that reports neither (ADR-0429, ADR-1641, `gpu-capabilities.md` rule 5). | DEF-PLAT-R3-263. |
| PERF | Count the three G1 dispatches and the G2 pass in the per-pass counters, and budget the two `u32` winner buffers (ADR-0429). | DEF-PERF-R3-264. |
| ENV | Scene objects of kind `Light` carry no geometry and are never gathered; scatter members are ordered in `Scene::object_order` by member key (ADR-0430, `pipeline.md` section 3). | DEF-ENV-R3-265. |
| UI | Cite `qry:render.source_bounds`, `type:PixelDiffInput` and the `u32` depth of `PixelInspection` by identifier in `viewport/state.md` section 3.5 and `viewport/manipulation.md` section 6.2. | DEF-UI-R3-266. |

## Provides

| Identifier | Consumers |
|---|---|
| `type:Projection`, `type:ProjectionFamily`, `DEFAULT_PROJECTION`, `validate_projection`, `ValidProjection`, `ProjectionError` | ART, EXP, UI, ENV |
| `type:Camera`, `type:ZoomLevel`, `type:DisplayZoom`, `type:FrameRange`, `type:RenderBinding`, `type:CameraTarget`, `type:ZoomValue`, `type:RenderBindingValue`, `type:PixelInspection`, `type:PreviewMode`, `type:CanonicalRenderPlan`, `validate_camera`, `ValidCamera`, `CameraError` | UI, EXP, MCP, DATA, EDIT |
| `type:RenderLayer` (`composition.md` section 4) | DATA (component payload), EXP, ENV |
| `type:RenderReceipt`, `type:CameraReceipt` (`commands.md` section 1) | ARCH (`CommandReceipt::Render`, `CommandReceipt::Camera`) |
| `type:PixelDiffInput`, `type:PixelDiffOutput`, `type:SourceBounds`, `qry:render.source_bounds` (`commands.md` sections 1 and 3) | UI (viewport fit and compare), ARCH (`JobKind::PixelDiffCount`) |
| `type:RenderMode` (`pipeline.md` section 2), `PartSurface` rendering (`composition.md` section 3) | EXP |
| `type:ValidKeyLight` (the REN view of `LightConvention`: `to_light` and basis), `validate_key_light`, `ShadowMap` (lighting-shadows.md section 2) | ART (`LightConvention`), EXP, UI (status display only) |
| `type:RenderRequest`, `type:RenderInputs`, `type:RenderSource`, `type:ViewSpec`, `type:RenderOutputSpec`, `type:RenderOutput`, `type:DepthImage`, `type:RenderDiagnostics`, `type:TemporalState`, `SurfaceAnchor` and `ChannelSet` (defined in `pipeline.md` sections 2 and 6), `type:ValidRequest`, `type:ValidView`, `type:RenderError` | EXP, UI, performance (`PERF`), VER |
| `type:GpuRequest`, `type:GpuOutput`, `type:GpuLimits`, `type:PassTimings`, `PresentedFrom`, `FeatureModes` and `GpuError` (`gpu-architecture.md` sections 4 and 9) | ARCH (`Effect::Gpu`), UI, PLAT |
| `ShadeInput` (an ART type; REN fills the fields of `lighting-shadows.md` section 3.2) and `type:ShadingBuffer` | ART (receives `ShadeInput`; the buffer is REN-internal) |
| `cmd:camera.set`, `cmd:camera.set_zoom`, `cmd:camera.pan`, `cmd:camera.snap_target`, `cmd:camera.reset`, `cmd:render.binding_create`, `cmd:render.binding_update`, `cmd:render.binding_delete`, `cmd:render.canonical`, `cmd:render.request_preview`, `qry:camera.get`, `qry:render.inspect_pixel`, `qry:render.cache_status`, `qry:render.pass_timings` | MCP, UI, automation |
| `err:camera.*` and `err:render.*` codes of `commands.md` section 4, `pipeline.md` section 8, `gpu-architecture.md` section 8 and `composition.md` section 5 | MCP (error mapping), UI |
| Golden scene list (`testing.md` section 3) | VER, PERF |
| Canonical render entry point `render_canonical(&RenderRequest, &RenderInputs) -> Result<RenderOutput, RenderError>` | EXP, VER |
| EDIT answers: `RenderBinding::detached_frames` (REN-1), `override_hash` in the request (REN-2), the `view_hash` inputs and the `ViewState` fields REN supplies (REN-3: `camera.md` section 5.3), and the `shaded_band` rule of tier 3 (REN-4) | EDIT (satisfied by identifier: `RenderBinding::detached_frames` in `camera.md` section 5, `RenderRequest.overrides` in `pipeline.md` section 2, `composition.md` sections 2.3 and 2.5, `camera.md` section 5.3; the record in EDIT's `_interfaces.md` is requested as DEF-EDIT-R3-260) |
| `qry:render.source_bounds`, `type:PixelInspection` with `depth: u32` (depth code), `type:PixelDiffInput` | UI (CI-UI-10, CI-UI-17; `viewport/state.md` section 3.5, `viewport/manipulation.md` section 6.2 must cite these by identifier) |

## Contract issues

1. **`contracts.md` section 3.1 has no field for render bindings.** Resolved by rulings R4.5: `Document.render_bindings` is added. REN owns
   `RenderBinding` and `FrameRange`. The camera is inline in the binding (`camera.md` section 5); no camera or light table exists in `Document`.

2. **`contracts.md` section 14 does not name `JobKind::CanonicalRender`.** Resolved by rulings R2.7, which names the kind.

3. **DEF-REN-R0-001, tolerance-based GPU output (`contracts.md` section 13).** Resolved by ADR-0016 and rulings R5.1: the canonical pixel
   pipeline is integer after a quantization boundary. Every GPU acceptance criterion is exact. The exact wide integer representation is ADR-0425.
   The exact GPU winner mechanism is still open (`gpu-shaders.md` section 3, `gpu-capabilities.md` section 1).

4. **Presentation needs a GPU adapter (rulings R5.2).** Stated in `gpu-architecture.md` section 9; `contracts.md` section 13 is amended by the
   rulings. A software adapter is acceptable.

5. **Depth representation (ADR-0016, DEF-REN-R2-645).** The depth code `DC = D + 2^31` is the unsigned 32-bit depth of ADR-0016; `NO_DEPTH` is 0
   (`rasterization.md` section 1.2). The shadow map stores its light depth in the same unsigned form, `SC = sd_q + 2^31`, with
   `SHADOW_NO_DEPTH = 0` (`lighting-shadows.md` section 2.3). Both are recorded in ADR-0432, which is the decision of this area.

6. **Exact GPU winner (ruling R9.4, DEF-REN-R2-311 answered by the ruling).** The winner of features A and C is computed in three compute
   dispatches with `u32` atomics (`gpu-shaders.md` section 3, ADR-0429). It supersedes the compute clause of ADR-0416. A backend that reports neither compute nor atomics is degraded
   (`gpu-capabilities.md` rule 5).

7. **Draw order in ties (ADR-0716, DEF-REN-R2-613).** An exact depth tie is won by the object later in `Scene::object_order`
   (`rasterization.md` section 5, ADR-0430).

## Interface notes for implementers

- The core passes `ContentHash` values, not bytes, through `RenderRequest`. Bytes travel only in `GpuRequest::Upload` and the render output store.
- Viewport state is `ui` state. Only binding cameras are document values, so only they are undoable (`camera.md` section 6).
- The light panel identifiers and the `cmd:light.*` commands of older drafts are withdrawn (ADR-0417) and must not be implemented. REN
  defines no light command; `commands.md` section 1 (Lights) gives the owner of each light kind (DEF-REN-R3-121).
- A render binding's sprite follows the sprite contract of `camera.md` section 5.4 for both source kinds; its derived layer is an ASE image
  layer with the derived flag (ASE REQ-ASE-213). ASE creates it with `cmd:image.create_derived_layer` (REQ-ASE-262,
  `editor/pixel-editor/selection/derived-layers.md`), which runs before `cmd:render.binding_create`; the render bindings panel runs both in the same history entry.
- The round-1 deficiency identifiers `DEF-REN-R1-003`, `DEF-REN-R1-004` and `DEF-REN-R1-005` appear in `spec/reviews/deficiencies/r1-data.yaml` as well as
  in the rendering entries; the coordinator merges them (`spec/reviews/resolutions/r2-ren.yaml`).
