# Canonical render pipeline

The canonical renderer (`eidovra-render-core`, ADR-0004) is a staged pure function:

```rust
pub fn render_canonical(request: &RenderRequest, inputs: &RenderInputs)
    -> Result<RenderOutput, RenderError>;
```

`RenderInputs` is the explicit, already-loaded data the request refers to. The boundary gathers it through `query`
(`commands.md`). Nothing else is read. The function runs as a job (`JobKind::CanonicalRender`, ARCH), split into
resumable steps at stage boundaries and at the 64-row bands of the rasteriser (`rasterization.md` section 7), so
progress and cancellation happen between steps. Each band step delivers its output rows as a `BandOutput` (`band-steps.md`).

### type:RenderInputs

- **Owner:** REN

```rust
/// Everything a render may read. Values only; every field is resolved by the boundary before the call.
pub struct RenderInputs {
    pub effective: OrdMap<ContentHash, Arc<EffectiveAsset>>, // EDIT value (tiers 0 to 3, composition.md section 2), keyed by EffectiveAsset.hash
    pub scenes: OrdMap<Id<Scene>, Arc<Scene>>,          // ENV; objects, LayerPartition, atmosphere.default_haze
    pub overlays: Arc<[PixelEdit]>,                     // EDIT tier 4: the Active Pixel entries of the binding frame, layer then entry key order (empty when none)
    pub art: Arc<ArtDirection>,                         // ART; effective value of the render's document (ADR-0401)
    pub materials: Arc<[ResolvedMaterial]>,             // index i holds material index i + 1; index 0 is "none"
    pub clips: OrdMap<Id<Clip>, Arc<Clip>>,             // ANI; the clip of RenderSource::Asset.clip (empty when none)
    pub poses: OrdMap<ContentHash, Arc<Pose>>,          // RIG Pose value keyed by its content hash (RenderSource::Asset.pose)
    pub recordings: OrdMap<ContentHash, Arc<SimRecording>>, // PHY recording named by RenderSource::Asset.recording (empty when none)
    pub previous: Option<Arc<RenderOutput>>,            // output of the request named by RenderRequest.temporal
}

/// One entry of the material table: the ART material and its pattern, resolved once per render.
pub struct ResolvedMaterial {
    pub id: Id<Material>,                // ART
    pub material: Material,              // ART value
    pub pattern: Option<Pattern>,        // ART value; None when the material has no pattern
}
```

**Boundary resolution rule.** The boundary builds `RenderInputs` from the request alone, before the job starts. For every asset of the **selected asset set** (defined below) it asks EDIT for `effective_asset` and inserts the
value under its `EffectiveAsset.hash` in `effective`; for the scene it inserts the `Scene` value in `scenes`; for the binding frame being rendered it
inserts the Active `Pixel` entries (`PixelEdit`) of the binding's layers in layer key order then entry key order in `overlays`, and the empty list when
none is Active; it resolves `art` from `RenderRequest.art` and the table `materials` from the art direction. The boundary never inserts a value it
did not compute from the request, and REN never fetches a missing value: S0 compares what it was given with the request (section 3 step 5) and refuses a
mismatch. A referenced `EffectiveAsset`, scene, pixel overlay set or material absent from `RenderInputs`, or stale against its hash, is
`err:render.source_not_found` with `reason` `"asset"`, `"scene"`, `"overlay"`, `"effective"` or `"material"` (section 8). For `RenderSource::Asset` the boundary also inserts the clip, the pose and the recording the request names, under the keys of
the table above. A clip, pose or recording that is absent is `err:render.source_not_found` with `reason` `"clip"`, `"pose"` or `"recording"`; a pose or
recording whose content hash differs from its key is the same error with the same reason.

The **selected asset set** is computed from the request and the `Scene` value only, so the boundary needs no result of S0. For `RenderSource::Asset` it is
the one asset of the source. For `RenderSource::Scene` it is the set of distinct `Id<Asset>` of the objects of `Scene::object_order` that are not of kind
`Light` and whose band is selected by `bands` (every band for `All`, the objects of that band for `One`), taken before the view-slab test of section 3
step 4. It is ordered by ascending asset id; this order is the order of the hash `RenderRequest.effective` (section 2). S0 keeps a subset of these
objects (only `Light` objects are dropped; the view-slab test marks objects `in_view = false` and removes none, `pipeline-gather.md` step 4), so
every asset S0 reads is in the set, and S0 never refuses a render that the request and the `Scene` value describe as renderable. An asset whose
objects are all outside the view is still inserted and still enters the hash, because the boundary does not evaluate the view-slab test.

`ArtDirection` is the effective value of the document that owns the binding (ART `effective_art_direction`). Its hash is
in the request (`RenderRequest.art`), so two renders with equal hashes read equal values.

## 1. Stages

Stages run in the fixed order below. Each stage is a pure function from its declared input to its output. A stage never
reads a previous stage's internal state.

| # | Stage (`RenderStage`) | Input | Output | Defined in |
|---|---|---|---|---|
| S0 | `Gather` | `RenderRequest`, `RenderInputs` | `GatheredScene` | this file, section 3 |
| S1 | `PoseDeform` | `GatheredScene` | `PosedGeometry` | this file, section 4 |
| S2 | `SnapOrigins` | `PosedGeometry`, `ValidProjection` | `PosedGeometry` (render-only translation) | `projection.md` section 6 |
| S3 | `Project` (ends with the quantization boundary) | `PosedGeometry`, `ValidProjection`, `ViewSpec` | `RasterScene` (integer) | `rasterization.md` section 1 |
| S4 | `Rasterize` | `RasterScene` | `GBuffer` | `rasterization.md` sections 2 to 6 |
| S5 | `Fragments` | `RasterScene`, `GBuffer` (S4 of the same band step) | `FragmentLists` (flat, unshaded; entries name their primitive) | `output-outlines-transparency.md` section 4 |
| S6 | `ShadowMap` | `RasterScene`, `ArtDirection` | `Option<ShadowMap>` | `lighting-shadows.md` section 2 |
| S7 | `Shade` | `GBuffer`, `Option<ShadowMap>`, `RenderInputs`, `GatheredScene.lattices`, `GatheredScene.shading`, `TemporalState` (input) | `ShadingBuffer` | `lighting-shadows.md` sections 3 to 5 |
| S8 | `Outline` | `GBuffer`, `ShadingBuffer`, `ArtDirection` | `ShadingBuffer` (outline flags) | `output-outlines-transparency.md` section 3 |
| S9 | `FragmentShade` | `FragmentLists`, `RasterScene`, `GatheredScene.instances`, `RenderInputs`, `Option<ShadowMap>` | `FragmentLists` (shaded) | `output-outlines-transparency.md` section 4 |
| S10 | `Compose` | `ShadingBuffer`, `GBuffer`, `FragmentLists`, `ArtDirection` | colour buffer | `output-outlines-transparency.md` sections 1, 4 |
| S11 | `Temporal` | `ShadingBuffer`, `GBuffer` | `TemporalState` (next frame) | `output-outlines-transparency.md` section 5 |
| S12 | `Assemble` | all of the above | `RenderOutput` | this file, section 6 |

**Quantization boundary (ADR-0016).** S0 to S2 and the projection part of S3 are `f64` domain evaluation on the CPU. The last step of S3
quantises every vertex to the fixed-point formats of `rasterization.md` section 1.2 (raster positions 1/256 pixel, depth `2^-16` metre,
octahedral normals, uv codes) and the shadow-map coefficients of `lighting-shadows.md` section 2.4. From S4 onward every value is an exact
integer, computed with the wide integer operations of ADR-0425, and S4 to S12 are emitted once for the CPU and for the GPU. The rendered
GPU renderer computes the same integer stages, so every feature it presents equals the canonical output (`gpu-capabilities.md`).
No stage after the boundary reads an `f64`.

`ShadingBuffer` (`lighting-shadows.md` section 6) is the per-pixel `ArtPixel` result of `shade_pixel` and of the outline pass.
The shading buffer is the only per-pixel product of S7 and S8 that outlives the render; the shading value is an ART intermediate in
fixed point (`lighting-shadows.md` section 3.2). From S7 onward the values are discrete: palette indices, bands and flags.

### type:RenderStage

- **Owner:** REN

```rust
pub enum RenderStage { S0Gather, S1PoseDeform, S2SnapOrigins, S3Project, S4Rasterize, S5Fragments,
    S6ShadowMap, S7Shade, S8Outline, S9FragmentShade, S10Compose, S11Temporal, S12Assemble }

impl RenderStage {
    /// Every stage in execution order. Length 13.
    pub const ALL: [RenderStage; 13] = [
        RenderStage::S0Gather, RenderStage::S1PoseDeform, RenderStage::S2SnapOrigins,
        RenderStage::S3Project, RenderStage::S4Rasterize, RenderStage::S5Fragments,
        RenderStage::S6ShadowMap, RenderStage::S7Shade, RenderStage::S8Outline,
        RenderStage::S9FragmentShade, RenderStage::S10Compose, RenderStage::S11Temporal,
        RenderStage::S12Assemble,
    ];
}
```

## 2. Request types

### type:RenderSource

- **Owner:** REN

```rust
/// What to draw. Resolved to geometry in S0. A stored render binding holds `BindingSource` (camera.md section 5), which is this value
/// without `time`; the `time` of each frame is set from the frame's start time when its request is built.
pub enum RenderSource {
    /// One asset instance at the identity transform, optionally posed and sampled in an animation clip.
    Asset {
        asset: Id<Asset>,               // DATA
        pose: Option<ContentHash>,      // RIG Pose value, by content hash
        clip: Option<Id<Clip>>,         // ANI clip, sampled at `time`
        recording: Option<ContentHash>, // PHY SimRecording value, applied after skinning (pipeline-gather.md section 4)
        time: TimeUs,                   // ANI timeline time
    },
    /// The scene objects of one depth band (or all bands) of a scene, in the scene's object order.
    Scene {
        scene: Id<Scene>,               // ENV
        bands: BandSelectionSet,        // ENV (environments/depth-render.md section 5.4): All, or One(BandSelection)
        time: TimeUs,
    },
}
```

`BandSelectionSet` is owned by ENV (`environments/depth-render.md` section 5.4; `environments/_interfaces.md`), and is defined there as
`pub enum BandSelectionSet { All, One(BandSelection) }`. `BandSelection` is the single-band value, so `One(band)` names one band. Its
`parallax: ParallaxOffset` (whole canonical pixels) and `haze: Option<AtmosphericPerspective>` are the values section 3 step 4 applies. The
`All` variant is the flattened render: every object of the scene in one image, with parallax offset `(0, 0)` for every object and only
`Scene::atmosphere.default_haze` applied, and no band haze (ADR-0711). `One(band)` renders only the objects of that band, with the band's
parallax offset and band haze as ENV assigns them. An unknown band in `One` is `err:render.unknown_band` (section 8). The selection is part
of the request hash, so a render of one band never shares a hash with a render of all bands, or with a render of another band.

### type:ViewSpec

- **Owner:** REN

```rust
/// The view of one canonical render. All integers are exact. Canonical output is always at zoom 1 (camera.md section 2).
pub struct ViewSpec {
    pub projection: Projection,      // projection.md section 1; validated in S0 with the art direction's pixels_per_metre for RenderMode::View; for PartSurface it is DEFAULT_PROJECTION, checked for equality only (check 3)
    pub origin: RasterPos,           // integer raster origin of the view (projection.md section 5)
    pub width: u32,                  // canonical pixels, 1..=4096; for PartSurface, NU in 1..=65535 (section 7, check 1)
    pub height: u32,                 // canonical pixels, 1..=4096; for PartSurface, NV in 1..=65535
    pub target_depth: f64,           // depth in metres of the snapped camera target (camera.md section 4.1); used by `ShadeInput.view_distance_q` (lighting-shadows.md section 3.2)
}
```

The zoom field does not exist on `ViewSpec`. Export zoom is applied by the export path to a stored canonical output
(`camera.md` section 3); it is never a part of a canonical request.

### type:RasterPos

- **Owner:** REN

```rust
/// Integer raster coordinate, `(x, y)` in canonical pixels.
pub struct RasterPos { pub x: i32, pub y: i32 }
```

### type:RenderRequest

- **Owner:** REN

```rust
pub struct RenderRequest {
    pub source: RenderSource,
    pub view: ViewSpec,
    pub art: ContentHash,             // ART ArtDirection value, by content hash; carries the key light (LightConvention)
    pub shadows: bool,                // true runs S6; false leaves every pixel lit by the shading value alone
    pub output: RenderOutputSpec,
    pub temporal: Option<ContentHash>,// request hash of the previous frame of the chain (ADR-0418); None for frame 0 and for single renders
    pub overrides: ContentHash,       // override_hash(binding) of EDIT (model.md section 9.1); changes whenever an Active pixel entry changes
    pub effective: ContentHash,       // BLAKE3 (`blake3::hash`) of the EffectiveAsset.hash values of the selected asset set (the boundary resolution rule after `type:RenderInputs`) in ascending asset-id order, one per asset (a single hash for RenderSource::Asset); changes with tiers 0 to 3 and frame deltas
}
```

The request hash is `blake3::hash` of the canonical encoding of the request (ADR-0103), so `overrides` makes every override change a new
hash (REN-2 of `editor/non-destructive/_interfaces.md`). The composition of the override tiers is specified in `composition.md`, which also
fixes the `effective` field.

A request has no seed and no light list. The only randomness of the art direction is the pattern seed of ART
(`pattern_seed`, `Seed(0)` derived by the pattern's `seed_key`, ADR-0404). The key light is `ArtDirection.light`.

### type:ValidView

- **Owner:** REN

```rust
/// A view whose fields passed check 7 and check 9 of section 7. Only this form reaches S3.
pub struct ValidView {
    pub width: u32,
    pub height: u32,
    pub origin: RasterPos,           // |origin| bounded by 2^30
    pub target_depth: f64,
}
```

### type:RenderOutputSpec

- **Owner:** REN

```rust
pub struct RenderOutputSpec {
    pub colour: ColorMode,            // RAS; Rgba or Indexed. Grayscale is refused (section 7)
    pub channels: ChannelSet,         // opt-in buffers of RenderOutput (section 6)
    pub mode: RenderMode,             // View for the ordinary render; PartSurface for engine export (composition.md section 3)
}
```

### type:RenderMode

- **Owner:** REN

```rust
/// What the canonical render projects. `View` is the projected view of `ViewSpec`; `PartSurface` renders one part's surface texels.
pub enum RenderMode {
    View,
    PartSurface { part: u16 },        // composition.md section 3; ViewSpec width and height equal the part's NU and NV
}

/// Bit set of output channels. COLOUR is always required. The shading buffer and the temporal state are always stored (section 6).
pub struct ChannelSet(pub u16);

impl ChannelSet {
    pub const COLOUR: u16 = 1 << 0;
    pub const DEPTH: u16 = 1 << 1;
    pub const PART: u16 = 1 << 2;
    pub const MATERIAL: u16 = 1 << 3;
    pub const NORMAL: u16 = 1 << 4;
    pub const UV: u16 = 1 << 5;
    pub const COVERAGE: u16 = 1 << 6;
    pub const ANCHOR: u16 = 1 << 7;   // per-pixel SurfaceAnchor of the winner (section 6); the anchor and instance of inspect_pixel
    pub const ALL: u16 = 0xFF;        // bits 0..=7; higher bits are invalid (err:render.invalid_channels)
}
```

The palette of an `Indexed` or `Rgba` output is the `ArtDirection.palette` (ADR-0400); no output names a palette separately.

## 3. S0 Gather

Stage S0 (gather, with its algorithm steps 1 to 9 and the types `GatheredScene`, `GatheredInstance` and `GatheredPart`) is specified in `pipeline-gather.md` section 3.
The boundary resolution rule above and the validation of section 7 are the inputs it reads.

## 4. S1 PoseDeform

A node with a `Component::SpriteMesh` (rigging/mesh2d.md, WG-6849 animation request R-3, applied 2026-12-12) is deformed and drawn through `rig.rasterize_sprite_mesh` (`rigging/mesh2d.md` §4) instead of the triangle path of S2; the draw order of the slots of an asset with `Component::Slots` is the resolved order of `qry:rig.outfit_resolve` for the binding's outfit (`BindingSource::Asset.outfit`, `SceneObject.outfit`, ADR-1516), and a slot with no resolved attachment draws nothing.

Stage S1 (skinning, clip sampling, physics recordings, and the types `PosedGeometry`, `PosedPart` and `PosedVertex`) is specified in `pipeline-gather.md` section 4.

## 5. Ordering and determinism

- Every collection in the pipeline is ordered: instances in `Scene::object_order` (for a scene) or in the asset's single instance; parts by
  `(instance_index, part)`; triangles by index in the part. Iteration order is a function of the inputs only (contracts.md section 2 rule 7).
- The **draw key** of a triangle is `(draw_position, part, triangle_index)`, where `draw_position` is the `GatheredInstance` value of section 3.
  The winner rule of `rasterization.md` section 5 compares it with `draw_position` descending, so a later object wins an exact depth tie
  (ADR-0430). It is the only tie-breaker in depth comparisons.
- Parallel work (row bands in S4, S5 counting, S7, S9 and S10) produces identical output regardless of thread count
  (contracts.md section 10 rule 5). Bands are fixed-height: 64 rows (`rasterization.md` section 7).

## 6. S12 Assemble

Assembly builds `RenderOutput` and is the only constructor of it. Export scaling is not applied here (`camera.md` section 3).

### type:RenderOutput

- **Owner:** REN

```rust
pub struct RenderOutput {
    pub width: u32,
    pub height: u32,
    pub colour: PixelBuffer,                // RAS PixelBuffer, always present (ChannelSet::COLOUR)
    pub shading: ShadingBuffer,             // always present; band, shading value, ArtPixel flags (lighting-shadows.md section 6)
    pub depth: Option<DepthImage>,
    pub part: Option<Arc<[u16]>>,
    pub material: Option<Arc<[u16]>>,
    pub normal: Option<Arc<[[i16; 2]]>>,    // world-space octahedral code, rasterization.md section 4.3
    pub uv: Option<Arc<[[u16; 2]]>>,        // surface uv, 0..=65535 maps to 0..=1
    pub coverage: Option<RasterMask>,       // RAS RasterMask, one bit per pixel
    pub anchor: Option<Arc<[SurfaceAnchor]>>, // ANCHOR channel: winner anchor per pixel; uncovered pixels hold SurfaceAnchor { instance: u32::MAX, part: 0, texel: 0 }
    pub temporal: TemporalState,            // state of this frame, the input of the next frame (output-outlines-transparency.md section 5)
    pub diagnostics: RenderDiagnostics,
}
```

`colour` is a `PixelBuffer` of `ColorMode::Indexed` (one `u8` palette index per pixel, `transparent` index for uncovered
pixels) or `ColorMode::Rgba` (`Rgba8`, straight alpha). `PixelBuffer`, `ColorMode` and `RasterMask` are RAS types.

### type:DepthImage

- **Owner:** REN

```rust
pub struct DepthImage {
    pub width: u32,
    pub height: u32,
    pub data: Arc<[u32]>,                   // row-major depth codes DC (rasterization.md section 1.2); NO_DEPTH where uncovered
}

/// The depth code of an uncovered pixel. Every covered depth code is at least 65 (rasterization.md section 1.2), so the sentinel is below
/// every valid depth and the greatest-depth rule never selects it (ADR-0432).
pub const NO_DEPTH: u32 = 0;
```

### type:RenderDiagnostics

- **Owner:** REN

```rust
pub struct RenderDiagnostics {
    pub triangles_in: u64,
    pub triangles_culled: u64,
    pub triangles_outside: u64,
    pub fragments_stored: u64,              // fragment entries kept (section 4 of output-outlines-transparency.md)
    pub fragments_dropped: u64,             // visible fragments beyond MAX_FRAGMENTS_PER_PIXEL
    pub shadow_texels: u64,
    pub planned_bytes: u64,                 // the byte plan of section 12, computed before allocation
}
```

### type:TemporalState

- **Owner:** REN

```rust
pub struct TemporalState {
    pub frame_index: u64,                   // 0 for the first frame of a chain
    pub band_map: OrdMap<SurfaceAnchor, u8>,// band of the hysteresis rule per anchor; holds only anchors visible in this frame
}

/// Identity of a rest-pose surface texel across frames. Two instances of one asset never share a key.
pub struct SurfaceAnchor {
    pub instance: u32,                      // GatheredInstance.instance_index
    pub part: u16,
    pub texel: u32,                         // (v_texel << 16) | u_texel of the rest pose (rasterization.md section 4.4)
}
```

`OrdMap` is `imbl::OrdMap` (ADR-0009). Arc-shared buffers follow ADR-0009.

## 7. Request validation

`fn validate_request(r: &RenderRequest, inputs: &RenderInputs) -> Result<ValidRequest, RenderError>` applies these checks
in order; the first failure is returned.

| Order | Check | Error |
|---|---|---|
| 1 | `RenderMode::View`: `width` and `height` each in `1..=4096`; `RenderMode::PartSurface`: `width` (NU) and `height` (NV) each in `1..=65535`. Zero is refused in both modes | `err:render.invalid_view`; a PartSurface count above 65535 is `err:render.limit_exceeded` (`limit = "surface_texels"`) |
| 2 | `width * height <= 16_777_216` | `err:render.too_large` |
| 3 | `RenderMode::View`: `projection` validates with `pixels_per_metre` of `art` (`projection.md` section 4). `RenderMode::PartSurface`: `projection` equals `DEFAULT_PROJECTION`, `origin` is `(0, 0)` and `target_depth` is `0.0` (the fixed values of `composition.md` section 3; the projection is never read) | `err:camera.projection_degenerate` or `err:camera.invalid_projection` for `View`; `err:render.invalid_view` (`reason = "part_surface_view"`) for `PartSurface` |
| 4 | `target_depth` is finite and `|target_depth| <= 32767.0` | `err:render.invalid_view` (`reason = "target_depth"`) |
| 5 | `output.channels` contains `COLOUR`; no bits above `ALL` | `err:render.invalid_channels` |
| 6 | `output.colour` is `Rgba` or `Indexed` | `err:render.unsupported_colour_mode` |
| 7 | `origin` components are `i32` (type guarantee) and `\|origin.x\|, \|origin.y\| <= 2^30` | `err:render.invalid_view` |
| 8 | The `time` of `RenderSource` (scene or clip) is finite and `time >= 0`; a request built for a binding frame takes the frame's start time (camera.md section 5.1) | `err:render.invalid_time` |
| 9 | Raster position of the snapped target lies inside the origin bound: `\|r.x\| + 4096 <= 2^30` and `\|r.y\| + 4096 <= 2^30`, with `r` from `projection.md` section 2 at `target` | `err:render.invalid_view` (`reason = "origin"`) |
| 10 | `temporal`, when present, names a request hash that is in the derived store | `err:render.cache_miss` |

Check 10 runs in the job before S0 (the boundary passes `RenderInputs.previous`); a missing hash is a value error, never
a silent first frame.

Limits enforced during the stages (exceeding any is `err:render.limit_exceeded` with `limit` and `value` in its payload):

| Limit | Value | `limit` payload |
|---|---|---|
| Triangles per render (after S1, all instances) | 2 000 000 | `triangles` |
| Parts per render (`GatheredScene.parts`) | 4 096 | `parts` |
| Instances per render | 100 000 | `instances` |
| Shadow map side | 4 096 texels | `shadow_map` (`rasterization.md` and `lighting-shadows.md` section 2.2) |
| Fragment entries stored | 16 777 216 | `fragments` |
| Planned bytes (section 12) | 1 073 741 824 (`RENDER_BYTE_BUDGET`); 268 435 456 (`JOB_BYTE_BUDGET_BROWSER`) on the browser profile | `memory` |
| Depth range and raster extent | `rasterization.md` section 1.2 | `depth_range`, `raster_extent` |
| Surface texels per part (`NU`, `NV`) | 65 535 | `surface_texels` |

Check 9 bounds the origin for every valid projection and camera, so no valid camera fails `validate_request` for the origin.

### type:ValidRequest

- **Owner:** REN

```rust
/// A request that passed section 7. Produced only by `validate_request`; `render_canonical` takes this form internally.
pub struct ValidRequest {
    pub request: RenderRequest,
    pub projection: Option<ValidProjection>, // projection.md section 4; None for RenderMode::PartSurface: only the projection validation of projection.md section 4 is skipped; the equality test of check 3 still runs on the request values
    pub view: ValidView,
    pub planned_bytes: u64,              // section 12, computed in S0 from the gathered counts before S1 allocates
}
```

### type:RenderError

- **Owner:** REN

```rust
/// Every failure of the canonical renderer. Each variant maps to exactly one `err:render.*` or `err:camera.*` code of this area.
pub enum RenderError {
    InvalidView { reason: SmolStr },                 // err:render.invalid_view
    TooLarge { pixels: u64 },                        // err:render.too_large
    InvalidChannels { reason: SmolStr },             // err:render.invalid_channels
    UnsupportedColourMode,                           // err:render.unsupported_colour_mode
    InvalidTime { time_us: i64 },                    // err:render.invalid_time
    SourceNotFound { reason: SmolStr },              // err:render.source_not_found
    UnknownBand { band: u32 },                       // err:render.unknown_band
    CacheMiss { request: ContentHash },               // err:render.cache_miss
    NonFinite { stage: RenderStage },                // err:render.nonfinite
    LimitExceeded { limit: SmolStr, value: u64 },    // err:render.limit_exceeded
    InvalidLightDirection,                           // err:render.invalid_light_direction
    Projection(ProjectionError),                      // err:camera.projection_degenerate or err:camera.invalid_projection
}
```

## 8. Errors

| Error | Stage | Meaning |
|---|---|---|
| see `err:render.invalid_view` | S0 | A view dimension, origin or target depth is out of range (section 7). Payload `reason`. |
| `err:render.too_large` | S0 | Pixel count exceeds 16 777 216. |
| `err:render.invalid_channels` | S0 | The channel set is invalid (reason in payload). |
| `err:render.unsupported_colour_mode` | S0 | Grayscale output requested. |
| `err:render.invalid_time` | S0 | Negative or non-finite time. |
| `err:render.source_not_found` | S0 | A referenced asset, scene, overlay, effective value, material, clip, pose or recording is not in `RenderInputs`, or is stale. Payload `reason`. |
| `err:render.unknown_band` | S0 | A `BandSelectionSet::One` names a band the scene does not have. Payload `band`. |
| `err:render.cache_miss` | job start | A `temporal` request hash is not in the derived store (check 10). |
| see `err:render.nonfinite` | S0 to S3 | A computed `f64` value before the quantization boundary is NaN or infinite; the stage aborts with no partial output. After the boundary no value can be non-finite. |
| see `err:render.limit_exceeded` | S1 to S10 | A limit of section 7 was reached. Payload `limit`, `value`. |
| `err:render.invalid_light_direction` | S0, S6 | The art direction's key light `to_light` is not unit length within `1e-9` or has `y <= 0` (`shading_constants` in S0 returns `LightInvalid`, and S6 repeats the check; ART refuses it first). |

Every render error is a value. A failing stage never returns partial output; `RenderOutput` is only constructed by S12.

## 9. Edge cases

- **Empty source.** A scene with no visible object, or an asset with no triangles, renders a fully uncovered output:
  `coverage` all zero, `depth` all `NO_DEPTH`, colour is the palette `transparent` index for `Indexed` and `(0, 0, 0, 0)`
  for `Rgba`. This is not an error.
- **Zero-area triangles** are culled in S3 (`rasterization.md` section 1.3) and counted.
- **Coincident geometry.** Ties in depth are resolved by the draw key (section 5).
- **No shadows.** With `shadows = false`, S6 returns `None` and every pixel's `in_shadow` is `false`.
- **Key light facing away.** A surface whose normal has `N . L <= 0` takes the ART shading value `a` (ambient); no error.

## 10. Invariants

`INV-REN-010`, `INV-REN-011` and `INV-REN-012` are defined in `pipeline-requirements.md` section 1.

## 11. Requirements

`REQ-REN-010` to `REQ-REN-014` and their criteria (including `AC-REN-011.3`) are defined in `pipeline-requirements.md` section 2.

## 12. Platform and resource notes

- **Byte plan.** The plan `P` is computed in S0 from the gathered counts, before S1 allocates any array, and is an upper bound of every allocation
  of the render. Let `V` be the base vertices and `T` the triangles of the gathered parts, `I` the gathered instances and `Pa` the gathered parts
  (`pipeline-gather.md` section 3). Then `P = W*H*(B_pix + B_shade + B_col) + Ch + F*B_frag + SH + G + R + Q`, where `B_pix = 29` (G-buffer record
  of `rasterization.md` section 4.1), `B_shade = 4` (`lighting-shadows.md` section 6), `B_col` is `1` for `Indexed` and `4` for `Rgba`, `Ch` is the
  channels other than `COLOUR` per pixel (`DEPTH` 4, `PART` 2, `MATERIAL` 2, `NORMAL` 2, `UV` 4, `COVERAGE` 1 bit, `ANCHOR` 12), `F` is the
  fragment entry count `min(W*H*MAX_FRAGMENTS_PER_PIXEL, MAX_FRAGMENT_ENTRIES)`, `B_frag = 16` (`output-outlines-transparency.md` section 4.1),
  `SH = 4 * 4096 * 4096` when `shadows` is true and `0` otherwise (the bound of the shadow map of `lighting-shadows.md` section 10), `G = 80 V + 12 T`
  (posed vertices of section 4 with `rest_uv`, and the triangle indices), `R = 40 V + 32 T + 16 T + 24 I` (`rasterization.md` section 1.4, with
  `P` and `C` bounded by `T`), and `Q = 160 I + 16 Pa` (the S0 gather lists). A render whose `P` exceeds the threshold of the host profile is refused
  with `err:render.limit_exceeded` (`limit = "memory"`, `value = P`) before S1 allocates (ADR-0418, ADR-1079). The threshold is
  `RENDER_BYTE_BUDGET = 1 073 741 824` (1 GiB) on the native profile and `JOB_BYTE_BUDGET_BROWSER = 268 435 456` (256 MiB, PERF
  `performance/budgets.md`) on the browser profile. The profile is a property of the host that runs the job; the check is made by the job, once, as a
  function of `P` and the profile, and a render that passes it has the same output on every profile (INV-REN-010).
- **Largest view.** For a render with no triangles (`R = G = Q = 0`), the `Rgba` colour and `COLOUR` only, at `W*H = 16 777 216` with `F = 16 777 216`,
  the G-buffer is 464 MiB, the fragment entries 256 MiB, the shading buffer 64 MiB and the colour buffer 64 MiB, so `P = 889 192 448` bytes
  (848 MiB) without shadows and `P = 956 301 312` bytes with `shadows = true` (`SH` adds 64 MiB). Both fit `RENDER_BYTE_BUDGET` on the native profile
  (AC-REN-011.7). On the browser profile both exceed `JOB_BYTE_BUDGET_BROWSER` and are refused with `limit = "memory"`; wasm32 linear memory is at
  most 4 GiB (`platforms/browser-host.md`), which holds every render that passes the browser threshold.
- **Platforms.** The pipeline is identical on native and wasm32. Only the job pool differs (ADR-0005); wasm32 runs the job pool on one thread.

## 13. Security considerations

Render inputs are data values; a malformed asset cannot cause code execution. Limits in section 7 bound all allocation before it
happens: counts are checked against limits when a stage starts, and the byte plan of section 12 is checked before S0 allocates.

## 14. References

- contracts.md sections 3, 4, 10, 12, 13, 14.
- ADR-0004, ADR-0005, ADR-0009, ADR-0400, ADR-0401, ADR-0404, ADR-0412, ADR-0413, ADR-0417, ADR-0418, ADR-0420.
