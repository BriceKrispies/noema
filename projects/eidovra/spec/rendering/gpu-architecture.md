# GPU renderer: boundary architecture, render graph and request types

The GPU renderer is the boundary adapter `eidovra-gpu` (`contracts.md` section 13, ADR-0004, ADR-0416 amended by ADR-0419, and the winner
clause of ADR-0416 superseded by ADR-0429). It shows the
interactive viewport. Exports, golden images and pixel inspection always use the canonical renderer (`pipeline.md`). The adapter contains no
domain logic. It receives `GpuRequest` values from `Effect::Gpu` and returns `GpuOutput` values as `Command::EffectResult`. The render graph is
fixed; it is not generated from document content.

## 1. Boundary rules

1. `eidovra-gpu` depends on `wgpu`, `egui_wgpu` (for presentation inside eframe) and the data types it names in section 4. It does not depend on
   `transition`, `query` or any domain crate beyond those data types.
2. It holds GPU resources in a cache keyed by `ContentHash` (section 5). The cache is adapter state, not `AppState`.
3. Every request is self-contained. A request names its arrays by hash and carries every scalar parameter inline, so replaying the same request on a
   new device produces the same output bit for bit (ADR-0016; `gpu-capabilities.md`).
4. It never writes an exported file, a golden image or a canonical buffer.

## 2. Crate structure

| Module | Responsibility |
|---|---|
| `device` | Creates the `wgpu::Instance` and adapter with backend preference (section 9), records the active limits, owns the device lost callback (section 7). |
| `resources` | Uploads, the hash-keyed cache, release of unreferenced entries (section 5). |
| `passes` | One function per render-graph pass (section 3), each encoding commands into a `wgpu::CommandEncoder`. |
| `shaders` | The five WGSL files of `gpu-shaders.md`, compiled with `include_str!`. No runtime shader source. |
| `present` | Writes the presented image into the egui image of the viewport panel, with the integer downscale of section 6. |
| `features` | Decides per feature whether the GPU or the canonical output is used (`gpu-capabilities.md` section 2). |

## 3. Render graph

The graph has eight pass slots, G0 to G7. Each pass reads and writes named resources and runs only when its condition holds. Passes G4 and G5
are reserved slots for the pattern-dither and outline passes; in v1 their condition is never true (ADR-0419), so they do not run and their
resources are not created.

| # | Pass | Reads | Writes | Shader (`gpu-shaders.md`) | Runs when |
|---|---|---|---|---|---|
| G0 | `upload` | request uploads | cached buffers and textures | none | a request names a hash not in the cache |
| G1 | `gbuffer` (three compute dispatches: depth maximum, ordinal minimum, resolve) | `PartVertices`, `PrimitiveTable`, `Instances`; writes the winner buffers `winner_depth` and `winner_ordinal` (`u32` storage) | `gb_depth`, `gb_part`, `gb_object`, `gb_material`, `gb_normal`, `gb_anchor`, `gb_uv` (`r32uint` storage textures, seven targets) | `raster_gbuffer` (`cs_depth_max`, `cs_ordinal_min`, `cs_resolve`) | in `Gpu` mode on hosts with compute and `u32` atomics (ADR-0429) |
| G2 | `shadow` | `LightVertices`, `CasterTable`, `Instances`, `ShadowUniform` | `shadow_key` (`r32uint`, depth code SC of `lighting-shadows.md` section 2.3) | `shadow_depth` (`cs_shadow_depth_max`) | the request's `shadows` flag is true and the host has compute and `u32` atomics |
| G3 | `shade` | `gb_depth`, `gb_normal`, `gb_part`, `shadow_key`, `srgb_encode`, `ShadeUniform` | `band` (`r32uint`) | `shade_bands` (`fs_shade`) | always |
| G4 | reserved | | | | never in v1 (feature D canonical, `gpu-capabilities.md`) |
| G5 | reserved | | | | never in v1 (feature E canonical) |
| G6 | `colour` | `band`, `gb_part`, `gb_material`, `material_band_table`, `palette_texture`, `canonical_colour` | `view_colour` (`rgba8unorm`, encoded) | `composite_present` | always |
| G7 | `present` | `view_colour` | egui image | `fullscreen` (shared vertex), `composite_present` | always |

Pass order is fixed. There is no runtime reordering and no dependence on device timing; a pass never reads a resource another pass writes in the
same submission.

The graph writes and reads integer resources only (`gpu-shaders.md`, ADR-0016). Whether a request is presented from the GPU or from canonical
output is decided by section 8 of `gpu-capabilities.md`, not by the graph. When a
feature of the shading stage is canonical, the graph is not run for that view at all, and the canonical output of the request is presented
(`PresentedFrom::Canonical`).

## 4. GpuRequest and results

### type:GpuRequest

- **Owner:** REN
- **Placement:** a core crate (rulings-r1 R1.1), because `Effect::Gpu` names it; the adapter depends on the core crate. The payload types
  `UploadRequest`, `UploadKind`, `ShadeParams`, `PreviewRequest` and `ShadingRuleFlags` of this section, and the enums `PresentedFrom`,
  `FeatureModes`, `FeatureMode` and `GpuError` of section 4 that `GpuOutput` names, are placed in that same core crate, with `GpuRequest`.

```rust
/// Request sent from the core through Effect::Gpu. Everything the adapter needs is in the value.
pub enum GpuRequest {
    Upload(UploadRequest),
    Preview(PreviewRequest),
    Release(Vec<ContentHash>),
}

/// Bytes of one cached resource, identified by content hash.
pub struct UploadRequest {
    pub hash: ContentHash,
    pub kind: UploadKind,
    pub bytes: Arc<[u8]>,          // canonical bytes, little-endian, exactly as `kind` describes
}

pub enum UploadKind {
    /// One `RasterVertex` per record, 28 bytes (`rasterization.md` section 1.4): X, Y (i32, 1/256 pixel, relative to the view origin),
    /// DC (u32), normal code (two i16 in one u32), uv code (two u16 in one u32), metric (two i32). Base vertices, shared by instances.
    PartVertices { vertex_count: u32 },
    /// One `LightVertex` per PartVertices record, 12 bytes: lx, ly (i32, 1/256 shadow texel from `shadow_origin`) and ld (i32, DEPTH_QUANTUM).
    /// Present only when the request has shadows.
    LightVertices { vertex_count: u32 },
    /// One `Primitive` per record, 24 bytes: three vertex indices (u32), part | material << 16 (u32), instance index (u32), nu | nv << 16
    /// (u32). The record index is the primitive ordinal (`rasterization.md` section 5).
    PrimitiveTable { primitive_count: u32 },
    /// One `Caster` per record, 16 bytes: three vertex indices (u32), instance index (u32). Every triangle, no culling. Only with shadows.
    CasterTable { caster_count: u32 },
    /// One `InstanceOffset` per instance, 24 bytes: x, y, d, lx, ly, ld (i32), zero for an instance that is not translation-only. The
    /// record index is the instance index; the G-buffer object value is that index plus one.
    Instances { instance_count: u32 },
    /// Palette entries, Rgba8, 4 bytes each, up to 256 entries (ART `ArtDirection.palette`).
    PaletteRgba { entries: u16 },
    /// Material-band table: `materials` rows of `bands` palette indices (u8 each), entry (m, b) being ART's base palette index of
    /// material m at band b (`gpu-shaders.md` section 6). Built by the core with the ART rule at zero pattern delta, without haze.
    MaterialBandTable { materials: u16, bands: u8 },
    /// Canonical colour of the fallback output: width * height Rgba8 values, row-major, encoded. Sizes must equal the view.
    CanonicalColour { width: u32, height: u32 },
    /// `SRGB_ENCODE_Q16[i]` of `rendering/art-direction/pixel-rules.md` for i in 0..=4096, 4 bytes each (u32), 4097 values. Uploaded once; the
    /// shader reads entry i at texel (i mod 64, i div 64) of a 64 by 65 `r32uint` texture.
    SrgbEncodeQ16,
}

/// Scalars the shading pass needs. Carried inline, not uploaded (`ambient_q15` and `to_light_q14` are the `ShadingConstants` of `GatheredScene.shading`, `pipeline.md` section 3 step 9; the rest come from the validated ArtDirection), with the widths of
/// `rendering/art-direction/pixel-rules.md`, constants table.
pub struct ShadeParams {
    pub ambient_q15: u32,             // ShadingConstants.ambient_q15 (AMBIENT_Q15)
    pub thresholds_q16: [u32; 5],     // ShadingBands::thresholds in Q16 (band quantization), unused entries u32::MAX
    pub band_count: u32,              // 2..=6
    pub to_light_q14: [i32; 3],       // ShadingConstants.light_q14 (LIGHT_Q14)
    pub cast_shadow_zeroes_diffuse: bool,
}

/// Preview of one view. The view is always canonical zoom 1 (ADR-0414); display zoom scales the presented image.
pub struct PreviewRequest {
    pub request_id: EffectId,                 // ARCH; correlates GpuOutput
    pub view: ViewSpec,                       // pipeline.md section 2
    pub display_zoom: DisplayZoom,            // camera.md section 1
    pub vertices: ContentHash,                // PartVertices upload
    pub light_vertices: Option<ContentHash>,  // LightVertices upload; Some when shadows
    pub primitives: ContentHash,              // PrimitiveTable upload
    pub casters: Option<ContentHash>,         // CasterTable upload; Some when shadows
    pub instances: ContentHash,               // Instances upload
    pub shade: ShadeParams,
    pub shadows: bool,                        // true runs G2
    pub art: ContentHash,                     // ArtDirection hash; identifies the art direction the parameters came from
    pub material_bands: ContentHash,          // MaterialBandTable upload
    pub palette: ContentHash,                 // PaletteRgba upload
    pub srgb: ContentHash,                    // SrgbEncodeQ16 upload
    pub shading_rules: ShadingRuleFlags,      // which ART rules are active (gpu-capabilities.md section 2)
    pub fallback: Option<ContentHash>,        // CanonicalColour upload of the same request's canonical output
    pub mode: PreviewMode,                    // commands.md section 1
}

/// Which ART rules and stages of the request are active. Each flag, when set, makes its feature canonical on the GPU.
pub struct ShadingRuleFlags {
    pub temporal_input: bool,         // a previous frame's band memory exists (feature B hysteresis)
    pub dither_or_pattern: bool,      // DitherPattern kind other than None, or any material with a Pattern (feature D)
    pub outline: bool,                // OutlinePolicy mode other than Off (feature E)
    pub haze: bool,                   // AtmosphericPerspective levels greater than 0 (feature H)
    pub blend_material: bool,         // any gathered part has a non-opaque material (feature F)
    pub surface_edit: bool,           // a tier 3 surface edit is active in the request (feature J)
    pub pixel_overlay: bool,          // a tier 4 pixel entry is active in the request (feature J)
}
```

`PreviewMode::Canonical` requests carry `mode = Canonical` and no geometry; they present the `fallback` image only.

### type:GpuOutput

- **Owner:** REN
- **Placement:** a core crate, because `Effect::Gpu` and `EffectOutput::Gpu` name it (rulings-r1 R1.1); the adapter depends on the core crate.

This type was called `GpuResult` in earlier drafts.

```rust
/// Result sent back as Command::EffectResult. `timings` is present only for a Gpu presentation on a device with timers (qry:render.pass_timings).
pub enum GpuOutput {
    Presented { request_id: EffectId, presented_from: PresentedFrom, feature_modes: FeatureModes, degraded: bool, shader_failed: Option<SmolStr>, timings: Option<PassTimings> },
    Uploaded { hash: ContentHash },
    Failed { request_id: Option<EffectId>, error: GpuError },
}
```

### type:PassTimings

- **Owner:** REN
- **Placement:** a core crate (rulings-r1 R1.1), because `GpuOutput` names it.

```rust
/// Per-pass and per-dispatch timings of one presentation, in graph order. `supported` is false where the backend does not report `TimestampQuery` (section 9).
pub struct PassTimings {
    pub supported: bool,
    pub passes: Vec<(SmolStr, u64)>,      // graph pass name (G0 to G7 subset) and elapsed microseconds
    pub dispatches: Vec<(SmolStr, u64)>,  // visibility-path dispatch name and elapsed microseconds (see below)
}

/// Where the presented image came from.
pub enum PresentedFrom { Gpu, Canonical }

/// Per-feature mode, computed for every request (gpu-capabilities.md section 2). A feature is `Canonical` when its rule of section 8 holds,
/// its shader failed, or the host lacks compute and `u32` storage-buffer atomics for features A, C and I (gpu-capabilities.md rule 5).
pub struct FeatureModes {
    pub geometry: FeatureMode,      // A
    pub shadows: FeatureMode,       // C
    pub shading: FeatureMode,       // B
    pub dither_pattern: FeatureMode,// D
    pub outline: FeatureMode,       // E
    pub transparency: FeatureMode,  // F
    pub palette: FeatureMode,       // G
    pub haze: FeatureMode,          // H
    pub instancing: FeatureMode,    // I
    pub edits: FeatureMode,         // J: tier 3 surface edits and tier 4 overlay
}

pub enum FeatureMode { Gpu, Canonical }

/// Adapter error values, mapped to the GPU error codes of section 8.
pub enum GpuError {
    DeviceLost,
    OutOfMemory,
    LimitExceeded { limit: SmolStr, value: u64 },
    UploadMismatch { kind: SmolStr, expected: u64, actual: u64 },
}
```

`PassTimings.dispatches` holds one timed entry per dispatch of the visibility path, in microseconds, in graph order: `cs_depth_max`,
`cs_ordinal_min` and `cs_resolve` (G1, in that order), then `cs_shadow_depth_max` (G2, `gpu-shaders.md` sections 3 and 4). The G2 entry is
present only when G2 ran in the presentation (the request's shadows flag is true and the host has compute and `u32` atomics). The G1 entries
are present only when G1 ran (`PresentedFrom::Gpu` with feature A in `Gpu` mode). When `supported` is true, every dispatch that ran in the
presentation has exactly one entry; a dispatch that did not run has none, and the entries are never estimated or derived from the pass
entries. When `supported` is false, `passes` and `dispatches` are both empty. The `passes` list keeps the graph pass entries of section 3
(G0, G1, G2, G3, G6, G7 subset) unchanged; the dispatch entries are additional and never replace a pass entry. The number of dispatch
entries per frame is the dispatch count checked by AC-PERF-054.6 (`performance/techniques-gpu.md`).

`GpuRequest` values carry no `AppState`. Hashes are `ContentHash` values (DATA). The `Arc<[u8]>` bytes are canonical bytes produced by the core; the
adapter converts them to GPU layout only inside `upload`.

## 5. Resource cache

- Keys: `ContentHash`. A hash already present is not uploaded again; an `Upload` with a present hash returns `Uploaded` without a copy.
- Eviction: a resource not referenced by the last `K` preview requests is released. `K = 8`.
- Budget: the sum of GPU bytes of cached resources is capped at `268 435 456` bytes (256 MiB), equal to the downlevel `max_buffer_size`. When the cap
  would be exceeded, the least recently used unreferenced resource is released first. If the request still does not fit, the result is
  `GpuError::OutOfMemory`.
- `Release` removes the named hashes immediately; a hash used by the current preview is released after that preview completes.
- The upload length check of `UploadKind` runs before any GPU call: a byte count that does not equal the size the kind defines is
  `GpuError::UploadMismatch` (section 11).

## 6. Preview size, presentation and texture limits

- The preview size is the canonical view size `view.width x view.height` (at most 4096 by 4096, `pipeline.md` section 7).
- The adapter reads `max_texture_dimension_2d` at start-up (`GpuLimits`, section 9). If `max(view.width, view.height)` exceeds it, the view is
  not drawn on the GPU at all: the canonical output of the request is presented, downscaled by the integer factor
  `k = ceil(max(width, height) / max_texture_dimension_2d)` with nearest-neighbour sampling, and `degraded = true` is reported. The canonical
  output itself is unchanged; only the presented image is reduced. The viewport status line (`gpu-capabilities.md` section 8) names this
  presentation source and rule P2. No tiling is used. `browser-host.md` (PLAT) must state the same rule (deficiency raised to PLAT).
- The minimum adapter value is 2048 (`platforms/browser-host.md` section 3.5, a required limit). The value the adapter reports is the one used (`gpu-capabilities.md` section 3).
- **Surface presentation.** The interactive surface is configured with `present_mode` `Fifo`, `desired_maximum_frame_latency` 1, and the surface texture is acquired once per frame inside stage S4 of `performance/input-to-photon.md` section 1 (a stage of the input-to-photon budget, not a REN stage), exactly as `platforms/native-host.md` section 3.1 fixes (ADR-0921, ADR-1064). This section adds no presentation setting of its own; the preview size and downscale rules above apply to the image that is presented through that configuration.
- The viewport's presentation tiles follow PERF's tile atlas for interactive display (ADR-1061, rulings R5.8); the atlas is a cache of
  presentation tiles only and holds no value that the canonical renderer does not produce.

## 7. Device loss

1. The device lost callback (`wgpu` device lost callback; WebGPU `GPUDevice.lost`) sets the device state to `Lost`.
2. Every cached resource is dropped and the cache is emptied. Requests in flight receive `GpuOutput::Failed` with `GpuError::DeviceLost`.
3. The adapter emits `Command::EffectResult` carrying `err:render.gpu_device_lost`. The core sets the viewport preview mode to `Canonical`
   (session state) and keeps the last canonical output on screen.
4. Recreation. The state machine has the states `Lost(n)`, where `n` is the number of recreation attempts made so far in the session (0 to 3),
   and `Ready`. An attempt starts only when the core sends a `GpuRequest::Preview` with `mode = Gpu` while the state is `Lost(n)` with `n < 3`;
   the adapter first requests a new adapter and device, increments `n` and then renders the request. Each attempt and its result are logged through
   `Effect::Log`.
   - On success the state is `Ready`. The result is `Presented` with the requested mode, and the core sets the preview mode back to `Gpu`.
   - On failure the state stays `Lost(n)`. After the third failure (`n = 3`) the state is `Lost(3)`, and every later `Gpu` preview request is
     presented from canonical output without an attempt, until the application restarts.
5. A recreated device starts with an empty cache. The core re-sends `Upload` requests for the hashes it still needs, from its own list of
   hashes of the current preview (`PreviewRequest` lists them); the core never assumes that the adapter kept anything.

WebGPU does not allow recovering the same device object: a lost device is invalid and all objects created from it become unusable
(`GPUDevice.lost`, W3C WebGPU specification). Recovery therefore always means a new adapter and device.

## 8. Errors

| Code | Meaning |
|---|---|
| `err:render.gpu_device_lost` | The device was lost; the preview falls back to canonical output until a device is recreated (section 7). |
| `err:render.gpu_out_of_memory` | A resource does not fit the 256 MiB cache budget after eviction. |
| `err:render.gpu_limit_exceeded` | A resource exceeds an adapter limit that cannot fall back, or an upload length does not match its kind (`limit`, `value` in the payload). |
| `err:render.gpu_shader_failed` | A built-in shader failed to compile on the active backend (`name` in the payload). The feature's mode is `Canonical` and the code is recorded in `shader_failed`. |

A `GpuError` never changes the canonical output. A failed preview presents canonical output and reports the code.

## 9. Backends and adapter selection

- **The interface.** The renderer reaches the GPU only through `type:GpuBackend` (ADR-1641). Each operation of the interface names the capability of `type:GpuCapability` it needs, and a backend that does not report that capability refuses the operation with `err:render.gpu_limit_exceeded` before any resource is created. The core calls no backend operation itself: it sends requests and receives results (section 4, `Effect::Gpu`).
- **Presentation needs a GPU adapter.** The interface is drawn through `wgpu` (`contracts.md` section 13, rulings R5.2). A software adapter (WARP on Windows, llvmpipe on Linux) is an acceptable adapter. The canonical fallback of `gpu-capabilities.md` section 8 covers feature paths only, never the presentation of the interface.
- **Native:** Vulkan, Metal and DX12, and the GL backend of `wgpu` where the native host selects it (ADR-0906), the backends of `wgpu` on desktop platforms (`contracts.md` section 1). The adapter prefers the high-performance adapter and falls back to any adapter that meets the required limits of the host.
- **Browser:** the WebGPU API through `wgpu`, the only browser backend (ADR-1640 decision 1). The required limits are those of `platforms/browser-host.md` section 3.5. A browser without WebGPU is not supported and is shown the unsupported page; no WebGL backend exists.
- The adapter records the backend, the adapter name and the limits in `Effect::Log` at start-up. The host passes the limits once, as `RuntimeStartup.gpu_limits` (`architecture/runtime.md` section 1.3); the core reads them only from that value.

### type:GpuBackend

- **Owner:** REN
- **Placement:** the trait is implemented by the boundary crate `eidovra-gpu`; the types it names are core types of `eidovra-render-core` (rulings-r1 R1.1), so the core can name them in `Effect::Gpu`.

```rust
/// The one interface through which the renderer reaches a GPU (ADR-1641). `eidovra-gpu` implements it with wgpu. A second implementation
/// would implement the same trait and report the same capability set (`type:GpuCapability`). No method names a backend API.
pub trait GpuBackend {
    /// Requests an adapter and a device that meet the required limits, and returns what the backend provides. Refuses with a typed error
    /// when a required limit is not met.
    fn negotiate(&mut self, required: &GpuRequiredLimits) -> Result<GpuBackendReport, GpuError>;
    /// Creates a resource of `len` bytes, named by its content hash. Refused when the backend lacks the storage the resource needs.
    fn create_resource(&mut self, hash: ContentHash, len: u64) -> Result<(), GpuError>;
    /// Copies bytes into a resource after the length check of `UploadKind`.
    fn upload(&mut self, hash: ContentHash, bytes: &[u8]) -> Result<(), GpuError>;
    /// Submits the draw pass `pass`. A pass that needs a capability the backend does not report is not submitted.
    fn submit_draw(&mut self, pass: DrawPassId) -> Result<(), GpuError>;
    /// Submits the compute pass `pass`. Requires `GpuCapability::Compute`.
    fn submit_compute(&mut self, pass: ComputePassId) -> Result<(), GpuError>;
    /// Starts an asynchronous readback of a resource. The result settles once, as an effect result carrying `token`; the call does not block.
    fn request_read_back(&mut self, hash: ContentHash, token: EffectId) -> Result<(), GpuError>;
    /// The loss reason once the device is lost; `None` while the device is usable. The caller recreates the device through `negotiate`.
    fn device_lost(&self) -> Option<GpuError>;
}
```

The required limits of `negotiate` are the values of the host's required set (`platforms/browser-host.md` section 3.5 for the browser). `DrawPassId` and `ComputePassId` are the pass names of section 3.

### type:GpuCapability

- **Owner:** REN
- **Placement:** core type of `eidovra-render-core`; the probes that set the matching `CapabilityReport` entries are those of `platforms/capability-matrix.md` section 2.1.

```rust
/// A GPU facility a feature may need (ADR-1641). A backend reports the set it provides in `GpuBackendReport.capabilities`.
pub enum GpuCapability {
    /// Compute shader dispatch (`CAP-PLAT-GPU-COMPUTE`).
    Compute,
    /// Storage buffers readable in shaders (`CAP-PLAT-LINEAR-SHADER`).
    StorageBuffer,
    /// `u32` atomics on storage buffers (`CAP-PLAT-GPU-ATOMIC`); requires `Compute` and `StorageBuffer`.
    AtomicU32,
    /// Hardware linear interpolation of vertex attributes (`CAP-PLAT-GPU-LINEAR`). Not used by the canonical pipeline.
    LinearInterpolation,
    /// Timestamp queries for per-pass timings (`qry:render.pass_timings`).
    TimestampQuery,
}
```

### type:GpuBackendReport

- **Owner:** REN
- **Placement:** core type of `eidovra-render-core`; it reaches the core in `RuntimeStartup` together with `GpuLimits` (ADR-0094).

```rust
/// What a backend provides after `GpuBackend::negotiate` (ADR-1641). The renderer reads the capabilities and the limits from it and from nothing else.
pub struct GpuBackendReport {
    /// The backend the report describes (`GpuBackendName`, platforms/types.md).
    pub backend: GpuBackendName,
    /// The adapter name the backend reports; a diagnostic value, never an input to a rendered value.
    pub adapter_name: String,
    /// The adapter limits (`type:GpuLimits`).
    pub limits: GpuLimits,
    /// The capabilities the backend provides.
    pub capabilities: Vec<GpuCapability>,
}
```

### type:GpuLimits

- **Owner:** REN
- **Placement:** a core crate (rulings-r1 R1.1), because the adapter limits reach the core as data, in `RuntimeStartup.gpu_limits` (`architecture/runtime.md` section 1.3, ADR-0094), which carries them together with the `CapabilityReport`.

```rust
/// Adapter limits the GPU renderer reads at start-up (WebGPU limit names). Each value is the adapter's own; the renderer uses it as reported.
/// The required minimums of the browser host are in platforms/browser-host.md section 3.5, and the fallbacks of gpu-capabilities.md section 3 apply
/// when a value is smaller than the feature needs.
pub struct GpuLimits {
    pub max_texture_dimension_2d: u32,               // at least 2048 required in the browser; WebGPU default 8192
    pub max_buffer_size: u64,                        // at least 256 MiB required in the browser
    pub max_uniform_buffer_binding_size: u32,        // WebGPU default 64 KiB
    pub max_storage_buffers_per_shader_stage: u32,   // 0 where StorageBuffer is not reported
    pub max_compute_workgroups_per_dimension: u32,   // 0 where Compute is not reported
}
```

The limits of the desktop start-up value. The adapter's own limits are not known to a pure function; the value restates the default comments of the block above (8192, 256 MiB, 64 KiB) and, for the two counts whose default is nonzero, the default values of wgpu's limits (8 storage buffers per shader stage, 65535 workgroups per dimension). Those wgpu defaults are **not verified** for the pinned wgpu 30.0.2 (ADR-1642), and the value is a fixed fixture of the pure core: the adapter's real values replace it at run time. Both counts are at least 1, as the probe of `platforms/capability-matrix.md` section 2.1 requires.

```noema gpu_limits.desktop
def gpu_limits.desktop :: gpu_limits.
gpu_limits.desktop := GpuLimits(8192, 268435456, 65536, 8, 65535).
```

## 10. Instancing

Repeated vegetation (brief section 13) uses instancing for **translation-only** instances (`rasterization.md` section 1.4). A translation-only
instance has no vertices of its own: its primitives are rows of `PrimitiveTable` that index the part's shared `PartVertices` records and name its
`Instances` record, which holds the integer offsets of section 1.4. The winner passes read those offsets from storage buffers
(`gpu-shaders.md` section 3), so no vertex is copied per instance and no draw call is issued per instance. Instances that are not
translation-only have their own vertex records and the zero offset. The instance count is at most `100 000` (`pipeline.md` section 7).
Instance culling uses the same view-slab test as the canonical gather (`pipeline.md` section 3 step 4), computed on the CPU in the core before
the request is built. The GPU never culls instances itself. Instancing is part of feature I, which is computed by the winner passes only
(`gpu-capabilities.md` section 2): on a host without compute and `u32` atomics, no winner pass runs and feature I is `Canonical`.

## 11. Security considerations

- Shaders are built-in and fixed. No user or document-provided WGSL is compiled, so document content cannot run GPU code.
- Upload bytes are length-checked against `UploadKind` before a buffer is created; a mismatch is `GpuError::UploadMismatch`.
- The adapter does not read or write files and makes no network calls.

## 12. Platform considerations

- Presentation goes through egui's wgpu integration on native and browser builds, the same UI implementation on both (brief section 2; ADR-0001).
- Colour targets use `rgba8unorm` with encoded values (`contracts.md` section 11), not `rgba8unorm-srgb`.
- The adapter uses only these target formats, which the WebGPU backend and the native backends render to: `rgba8unorm`
  (the presented colour), `r32uint` (identifiers, the band, packed codes, the depth code and the shadow depth code, ADR-0432). The seven G1 targets and
  the shadow target are `r32uint` storage textures written by compute (ADR-0429). No `r32sint` target exists. No float colour target
  is used on any backend, and no `depth32float` is used for a value that must be exact (ADR-0016, ADR-0419).

## 13. Edge cases

- An empty view (no visible instances) presents a fully transparent preview, matching `pipeline.md` section 9, with `presented_from = Gpu`.
- A `Release` of a hash that is not cached is a no-op and produces no error.
- A preview whose shading-stage features are all canonical presents the canonical output (`PresentedFrom::Canonical`), byte for byte.

## 14. Invariants

#### INV-REN-070 — The adapter has no domain state

- **Statement:** Given the same `GpuRequest` and the same cache contents, `eidovra-gpu` produces the same `GpuOutput`; no request depends on an earlier
  request except through the cache keys and the device state of section 7.
- **Verification:** property

```formal
statement := all(A, gpu_run, all(B, gpu_run, holds(gpu.request(A) == gpu.request(B) and gpu.cache(A) == gpu.cache(B)
        and gpu.device_state(A) == gpu.device_state(B)) => holds(gpu.output(A) == gpu.output(B))))
    & all(R, gpu_request, all(E, earlier_request_of(R), holds(gpu.depends_on(R, E))
        => holds(gpu.shares_cache_key(R, E) or gpu.shares_device_state(R, E)))).
evidence := [universal, universal].
```

#### INV-REN-071 — Fixed pass order

- **Statement:** The render graph executes the passes that run, in the order G0, G1, G2, G3, G6, G7 (G4 and G5 are reserved), within one submission, and no
  pass runs before the passes that write its inputs.
- **Verification:** unit

```formal
statement := all(P, render_pass, all(Q, render_pass,
        holds(gpu.pass_executed(P) and gpu.pass_executed(Q) and gpu.executed_before(P, Q))
        => holds(gpu.pass_rank(P) < gpu.pass_rank(Q))))
    & all(P, render_pass, all(Q, render_pass,
        holds(gpu.writes_input_of(Q, P) and gpu.pass_executed(P))
        => holds(gpu.executed_before(Q, P)))).
evidence := [exhaustive, exhaustive].
```

## 15. Requirements

### REQ-REN-070 — Boundary-only GPU

- **Statement:** The GPU renderer SHALL be a boundary adapter that receives `GpuRequest` values, holds only hash-keyed caches, and SHALL never write
  exports, golden images or canonical buffers.
- **Priority:** must

#### AC-REN-070.1 — No canonical writes

- **Criterion:** A test that runs the golden suite with the GPU adapter active and then compares the canonical output bytes to the CPU-only run finds 0
  differing bytes (all reference scenes).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scenes(), gpu_adapter_active()].
do := [run_golden_suite()].
golden := cpu_only_canonical_output().
tolerance := exact.
expect := [differing_bytes == 0].
```

#### AC-REN-070.2 — No domain dependency

- **Criterion:** The dependency graph of `eidovra-gpu` contains no crate of the functional core except the data crates named in section 4 (checked by
  the architecture lint of `architecture/`).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, dependency_crate_of_eidovra_gpu, holds(arch.is_functional_core_crate(C)) => holds(arch.is_named_data_crate_of_section_4(C) == true)).
evidence := static("architecture lint of architecture/").
```

### REQ-REN-071 — Fixed render graph

- **Statement:** The GPU renderer SHALL run the passes of section 3 in the stated order, skipping every pass whose condition is false, and SHALL never run
  G4 or G5 in v1.
- **Priority:** must

#### AC-REN-071.1 — Pass sequence of the basic scene

- **Criterion:** For `ref-scene-basic` (casting key light, no blend material, no pattern, no dither, outline off, haze level 0, no temporal input), the
  recorded pass sequence is `[G0, G1, G2, G3, G6, G7]` on the first request and `[G1, G2, G3, G6, G7]` on the following identical requests, on 10 consecutive
  runs (exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [reference_scene("ref-scene-basic"), casting_key_light(), no_blend_material(), no_pattern(), no_dither(), outline_off(), haze_level(0), no_temporal_input()].
do := [render_identical_request(first), render_identical_request(following), repeat_runs(10)].
expect := [recorded_pass_sequence_first == ["G0", "G1", "G2", "G3", "G6", "G7"], recorded_pass_sequence_following == ["G1", "G2", "G3", "G6", "G7"], consecutive_runs == 10].
```

### REQ-REN-072 — Per-feature exactness

- **Statement:** Each feature computed on the GPU SHALL equal the canonical output of the same request bit for bit on every reference scene, or be
  presented from canonical output (ADR-0016; `gpu-capabilities.md` section 2).
- **Priority:** must

#### AC-REN-072.1 — Exact agreement on every reference scene

- **Criterion:** For each reference scene of `gpu-capabilities.md` section 4, every feature computed on the GPU has 0 differing bytes against the
  canonical output of the same request, on every backend under test; a feature with any difference has the mode `Canonical` in `FeatureModes`.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scenes("gpu-capabilities.md section 4"), backends_under_test()].
do := [compute_each_feature_on_gpu()].
golden := canonical_output_of_same_request().
tolerance := exact.
expect := [differing_bytes_per_feature == 0 or feature_mode(feature) == Canonical()].
```

### REQ-REN-073 — Capability fallback

- **Statement:** When a required capability is missing, or a feature rule of `gpu-capabilities.md` section 8 holds, the adapter SHALL present the canonical
  output and SHALL report the affected feature in `FeatureModes`; no feature SHALL be removed.
- **Priority:** must

#### AC-REN-073.1 — Fallback is reported

- **Criterion:** On a simulated backend that reports no capability (`simulated_backend(capabilities([]))`), a view containing a blend material reports `transparency = Canonical` and `presented_from = Canonical` in
  100% of runs (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, render_request_with_blend_material_on_no_capability_backend, holds(render.transparency_mode(R) == Canonical()
        and render.presented_from(R) == Canonical())).
evidence := universal.
```

### REQ-REN-074 — Device loss recovery

- **Statement:** On device loss the adapter SHALL report `err:render.gpu_device_lost`, drop its cache, present canonical output, and attempt recreation at
  most 3 times per session, each attempt only when a `Gpu` preview is requested.
- **Priority:** must

#### AC-REN-074.1 — Attempt limit

- **Criterion:** With a simulated device that is lost on every creation, exactly 3 recreation attempts occur for 3 `Gpu` preview requests, the fourth request
  presents canonical output with `presented_from = Canonical` and makes no further attempt (count exact). Each lost request reports
  `err:render.gpu_device_lost`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [simulated_device_lost_on_every_creation(), gpu_preview_requests(3)].
do := [submit_gpu_preview_request(1), submit_gpu_preview_request(2), submit_gpu_preview_request(3), submit_gpu_preview_request(4)].
expect := [recreation_attempts == 3, fourth_request_presented_from == Canonical(), fourth_request_further_attempts == 0, each_lost_request_error == "render.gpu_device_lost"].
```

### REQ-REN-075 — Limits and fallbacks

- **Statement:** A view larger than the adapter's `max_texture_dimension_2d` SHALL be presented from the canonical output, integer-downscaled for
  presentation, with `degraded = true`, and SHALL NOT be tiled.
- **Priority:** must

#### AC-REN-075.2 — Resource budget and upload length are refused

- **Criterion:** A preview whose resources do not fit the 256 MiB cache budget after eviction reports `err:render.gpu_out_of_memory` and presents
  canonical output (exact). An `UploadRequest` whose byte count differs from its `UploadKind` size reports `err:render.gpu_limit_exceeded` before any
  GPU call (count of GPU calls zero, exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, gpu_preview_over_budget, holds(render.result(P) == Err("render.gpu_out_of_memory"))
        & holds(render.presented_from(P) == Canonical()))
    & all(U, upload_request_byte_mismatch, holds(render.validate_upload(U) == Err("render.gpu_limit_exceeded"))
        & holds(render.gpu_calls_before_validation(U) == 0)).
evidence := [universal, universal].
```

#### AC-REN-075.1 — Oversize view is canonical and degraded

- **Criterion:** A 2049 by 2049 preview on a backend whose `maxTextureDimension2D` is 2048 (the required minimum, browser-host section 3.5) reports `presented_from = Canonical`, `degraded = true`, presentation factor
  `k = 2`, and the canonical output bytes are unchanged (exact). The same view on a 4096 limit reports `geometry = Gpu` and `degraded = false`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.presented_from(render.preview(2049, 2049, limit(2048))) == Canonical())
    & holds(render.degraded(render.preview(2049, 2049, limit(2048))) == true)
    & holds(render.presentation_factor(render.preview(2049, 2049, limit(2048))) == 2)
    & holds(render.canonical_bytes(render.preview(2049, 2049, limit(2048))) == render.canonical_bytes(render.preview_without_gpu(2049, 2049)))
    & holds(render.geometry_mode(render.preview(2049, 2049, limit(4096))) == Gpu()
            and render.degraded(render.preview(2049, 2049, limit(4096))) == false).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

### REQ-REN-076 — Instancing through shared vertices and offsets

- **Statement:** Repeated vegetation SHALL be drawn from the shared `PartVertices` of its part and one `InstanceOffset` record per instance
  (`rasterization.md` section 1.4), with at most 100 000 instances per render and no per-instance vertex copy or draw call, and the instanced
  output SHALL equal the output of the same instances uploaded as separate vertex records.
- **Priority:** must

#### AC-REN-076.1 — Instanced output equals unrolled output

- **Criterion:** For `ref-scene-forest` (2 000 instances), the GPU geometry feature drawn with shared vertices and offsets and the same scene
  uploaded with each instance as separate vertex records differ by 0 pixels in the coverage and part channels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-forest"), instances(2000)].
do := [render_gpu_geometry_shared_vertices_and_offsets(), render_gpu_geometry_separate_vertex_records()].
golden := separate_vertex_records_render().
tolerance := exact.
expect := [pixels_differing_in_coverage == 0, pixels_differing_in_part == 0].
```

### REQ-REN-077 — Fixed shader inventory

- **Statement:** The GPU renderer SHALL use only the five shaders of `gpu-shaders.md` section 1 and SHALL NOT compile any shader from document content.
- **Priority:** must

#### AC-REN-077.1 — Inventory is complete

- **Criterion:** The shader directory of `eidovra-gpu` contains exactly the five files of `gpu-shaders.md` section 1 and no other `.wgsl`, checked by a
  build-time test.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(gpu.shader_files() == gpu_shader_files_section_1())
    & holds(array.len(gpu.shader_files()) == 5)
    & holds(gpu.wgsl_files_outside_section_1() == []).
evidence := [static("build-time test of the shader directory of eidovra-gpu"), static("build-time test of the shader directory of eidovra-gpu"), static("build-time test of the shader directory of eidovra-gpu")].
```

#### AC-REN-077.2 — Shaders validate on every backend

- **Criterion:** A built-in shader that fails to compile on a backend reports `err:render.gpu_shader_failed`, and its feature is `Canonical`. All five shaders pass `naga` validation for the WGSL, SPIR-V and MSL back ends. The compute entry points of `raster_gbuffer.wgsl`
  and `shadow_depth.wgsl` (ADR-0429) are validated for WGSL, SPIR-V and MSL. Neither file has a vertex or fragment entry point.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Sh, builtin_shader, all(B, shader_backend, holds(\+ naga.compiles(Sh, B))
        => holds(render.shader_result(Sh, B) == Err("render.gpu_shader_failed") and render.shader_feature_mode(Sh, B) == Canonical())))
    & all(Sh, builtin_shader, all(B, naga_backend_wgsl_spirv_msl, holds(naga.validates(Sh, B))))
    & all(E, compute_entry_point_of_raster_gbuffer_and_shadow_depth, all(B, naga_backend_wgsl_spirv_msl, holds(naga.validates(E, B))))
    & all(Sh, shader_of_raster_gbuffer_and_shadow_depth, holds((\+ naga.has_vertex_or_fragment_entry(Sh)))).
evidence := [exhaustive, exhaustive, exhaustive, exhaustive].
```

#### AC-REN-077.3 — Uniform layouts follow the WGSL rules

- **Criterion:** The `naga` layout of `ShadeUniform` has the field offsets 0, 96, 104, 112, 116, 128, 140, 144, 148 and 160 and the size 192 bytes, and the layout of `ShadowUniform` has offsets 0 and 4 and size 8 bytes, as the table of `gpu-shaders.md` section 5 states; a host-side `ShadeUniform` filled with the twelve receiver-map coefficients of `ref-scene-basic` round-trips each coefficient from its two words at byte offset `8k` (exact, 12 coefficients).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(naga.shade_uniform_field_offsets() == [0, 96, 104, 112, 116, 128, 140, 144, 148, 160])
    & holds(naga.shade_uniform_size() == 192)
    & holds(naga.shadow_uniform_field_offsets() == [0, 4])
    & holds(naga.shadow_uniform_size() == 8)
    & all(K, receiver_map_coefficient_index_of_12,
        holds(host.coefficient_from_words(host.shade_uniform_bytes(render.receiver_map_coefficients("ref-scene-basic")), 8 * K)
              == array.at(render.receiver_map_coefficients("ref-scene-basic"), K))).
evidence := [concrete, concrete, concrete, concrete, exhaustive].
```

## 16. Platform and resource notes

- The 256 MiB cache cap is a value of this specification. It equals the downlevel `max_buffer_size`.
- Frame budgets are owned by `performance/`. This file states no benchmark result.

## 17. Testing

Testing requirements for this file are in `testing.md`.

## 18. References

- `wgpu` `Limits` documentation, the limits a backend reports: https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
- W3C WebGPU, device lost (`GPUDevice.lost`): https://www.w3.org/TR/webgpu/#device-lost
- ADR-0004, ADR-0005, ADR-0015 (Noema definitions printed as WGSL), ADR-0016 (integer pipeline), ADR-0416, ADR-0419 (GPU v1 scope), ADR-0425
  (wide exact integers), ADR-0432 (depth code), ADR-0429 (exact winner by compute atomics), `contracts.md` sections 1, 10, 11, 13, 14;
  rulings-r1 R1.1, R5.2, R5.8.
