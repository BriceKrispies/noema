# Compilation architecture: profiles, targets, pure compile, write

Owner: EXP. Identifiers: REQ-EXP-001..008, INV-EXP-001..002, TEST-EXP-001..006.
Decisions: ADR-0750 (compile is a pure job; writes are a separate effect), ADR-0751 (package and digest rules),
ADR-0762 (target variants, reference layers, animated zoom), ADR-0766 (native package closure), ADR-0769 (ERF names,
integrity and absent optional keys). Unaccepted sources are refused unless the payload sets `include_unaccepted = true` and the actor holds the capability
`export.unaccepted` (section 8, section 4.1 step 2a).

This file defines the path from an authored `ExportProfile` to bytes on disk: the value types, the
pure compile function and its job form, the content-addressed `CompiledPackage`, and the write effect.
The per-format encodings are in `raster-maps.md` (PNG, animated images, depth, normal, masks,
palettes), `atlas-sheet.md` (atlases and sheets) and `runtime-format.md` (ERF). Engine-facing
metadata of rigs, physics and scenes is in `rig-physics-scene.md`.

## 1. Pipeline overview

```
ExportProfile (project value)
   │  cmd:export.compile  (validate profile, resolve sources by id, build ExportRequest)
   ▼
ExportRequest  ──hash──►  request_hash: ContentHash
   │  Effect::Job(JobRequest{kind: Compile, input: CompileInput})
   ▼
compile job (pure steps; ARCH JobDef)   ── no I/O, no clock, no randomness ──
   │  output: CompiledPackage (files as bytes, ExportManifest, diagnostics)
   ▼
DerivedStore[request_hash]   (ARCH; derived layer, never in the project)
   │  cmd:export.write (package hash, destination)
   ▼
Effect::WriteFiles(FileWriteRequest)   (boundary adapter; PLAT executes)
   ▼
files on disk / browser storage
```

Rules:

1. Compilation never performs I/O. The compile function takes resolved values and returns bytes.
2. A profile edit changes no derived output until `cmd:export.compile` is issued again. Compilation
   is never triggered by a document change (domain lifecycle C7).
3. The request hash fixes the output. Equal hashes give byte-identical files (REQ-EXP-002).
4. Writing is the only effect of this area. It is requested by `cmd:export.write`, never by compile.
5. Implementation (ADR-0015). The compile function, the encoders and the job steps are Noema definitions emitted as Rust. Their
   purity and totality are checked by Noema's kernel; the ACs of this area are verified by the agreement of the emitted code with
   Noema's reference machine and by the conformance suite of `reference-consumer.md`. The Rust-level lints of `architecture/` apply
   to the trusted runtime that performs the write effect and to the emitted code as a regression check.

## 2. Value types

### type:ExportName

- **Owner:** EXP

```rust
/// Name of a profile or target output. Regex `[a-z][a-z0-9_-]{0,63}`, validated at construction.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ExportName(SmolStr);

impl ExportName {
    pub fn new(s: &str) -> Result<ExportName, ExportError>; // err:export.name_invalid
}
```

### type:ExportProfile

- **Owner:** EXP

Prefix `exp_` (DATA prefix table). Stored in `Project::export_profiles` or `Document::export_profiles`
(DATA, disjoint ids, INV-DATA-013).

```rust
pub struct ExportProfile {
    pub id: Id<ExportProfile>,
    pub name: ExportName,
    pub sources: ExportSources,
    pub targets: Vec<ExportTarget>,          // 1..=64 entries; order is significant (REQ-EXP-005)
    pub runtime: Option<ErfOptions>,         // required when any target is RuntimePackage or NativePackage
    pub notes: SmolStr,                      // at most 1024 bytes; free text, not encoded into outputs
}
```

Validation (applied by every command that stores a profile, and by compile before it hashes):

| Order | Check | Error |
|---|---|---|
| 1 | `name` valid | `err:export.name_invalid` |
| 2 | `1 <= targets.len() <= 64` | `err:export.target_invalid` (details: `count`) |
| 3 | every `ExportTarget` passes its own rules (below) | `err:export.target_invalid` (details: `index`) |
| 4 | `sources.total() <= 1024` | `err:export.resource_limit` (details: `limit = "sources"`) |
| 5 | every source id resolves in the document or project | `err:export.source_not_found` |
| 6 | `runtime` is `Some` when a runtime or native target exists | `err:export.profile_invalid` |
| 7 | `notes.len() <= 1024` | `err:export.profile_invalid` |
| 8 | no two targets of the profile are equal values (equal values would write the same output paths; section 5 derives `{t}` from the target's position, so only equal values can collide) | `err:export.target_invalid` (reason `duplicate_name`) |
| 9 | `Palette.formats` is non-empty and has no repeated format | `err:export.target_invalid` (reason `palette_formats`) |
| 10 | every id of `assets`, `scenes`, `clips`, `generators` and `scatters` of every `RuntimePackage` and `NativePackage` target is a member of the same-named list of `sources` (`target.assets` is a subset of `sources.assets`, and so for the other lists; the generated content that a scene source implies is exempt, generated-sources.md section 1) | `err:export.profile_invalid` (rule `target_not_in_sources`; details `index` of the target, `list` one of `assets`, `scenes`, `clips`, `generators`, `scatters`, and `id`) |
| 11 | no id repeats inside one list of one `RuntimePackage` or `NativePackage` target | `err:export.profile_invalid` (rule `target_duplicate_id`; details `index`, `list`, `id`) |

Relation of the source lists to the package targets (decided). `ExportSources` is the closed set of sources the profile may
read, and the lists of a `RuntimePackage` or `NativePackage` target select from it; the two never differ in meaning. A target
list may be shorter than the matching source list. A source that no package target names (and that no `Png`, `LayeredPng`,
`Gif`, `Apng`, `Atlas`, `Palette` or channel target reads) is not exported, and compile adds the warning `source_unused`
(section 4) for it. Rule 10 is checked after rule 5, so an id that does not resolve is `err:export.source_not_found`
first. Equal lists, as in `SCN-05` step 19, satisfy rules 10 and 11 and produce no `source_unused` warning.

### type:ExportMeta

- **Owner:** EXP

The payload of `Component::ExportMeta` (DATA component table; key `ExportMeta`). Stored on a node. It carries export hints
only; it never changes geometry, pixels or simulation.

```rust
pub struct ExportMeta {
    pub export_name: Option<ExportName>,     // name of the node in outputs; absent: the node's own name is used
    pub tags: Vec<ExportTag>,                // at most 16 tags per node
    pub skip: bool,                          // true: the node is omitted from runtime packages (not from native packages)
    pub acceptance: AcceptanceState,         // read by the acceptance gate (section 4.1 step 2a); the root node's value counts
}

/// Acceptance state of an asset source. `Draft` is the default; an absent `ExportMeta` component means `Draft`.
/// Only `Accepted` passes the gate of section 4.1 step 2a without `include_unaccepted`.
pub enum AcceptanceState { Draft, Accepted }

/// Export tag. Regex `[a-z][a-z0-9_-]{0,31}`.
pub struct ExportTag(SmolStr);
```

### type:ExportTag

- **Owner:** EXP

The tag value used by `ExportMeta.tags`. Syntax as in the `ExportMeta` definition above (regex `[a-z][a-z0-9_-]{0,31}`).

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ExportTag(SmolStr);   // validated at construction: regex [a-z][a-z0-9_-]{0,31}
```

Validation: `tags.len() <= 16`, no duplicate tags (`err:export.profile_invalid`, rule `meta_tags`), tag syntax
(`err:export.name_invalid`). Two nodes of one asset with the same effective export name are `err:export.name_collision`
at compile time. The effective name of a node is `export_name` when present, else its authored name.

### type:ExportSources

- **Owner:** EXP

```rust
pub struct ExportSources {
    pub assets: Vec<Id<Asset>>,              // DATA; at most 1024 total across all six lists
    pub sprites: Vec<Id<Sprite>>,            // ASE
    pub scenes: Vec<Id<Scene>>,              // ENV
    pub clips: Vec<Id<Clip>>,                // ANI
    pub generators: Vec<Id<GeneratorInstance>>,   // SYN; generated-sources.md section 2
    pub scatters: Vec<Id<ScatterRule>>,      // ENV; generated-sources.md section 3
}

impl ExportSources {
    pub fn total(&self) -> usize; // sum of the six lengths
}
```

Duplicate ids in one list are rejected with `err:export.profile_invalid`.

Reference policy of the lists (ADR-0778). A profile is a project-level record, so every id of the six lists is a project-scoped reference to an
object of any document. Deleting a sprite, clip, generator instance or scatter rule that a profile names is rejected with the target's
`in_use` error listing the profile as a referrer (policy `Reject`, as row R21 of `data-model/references.md` for `assets` and `scenes`);
duplicating a document copies no profile; importing a profile requires every id to resolve in the destination project. The lists add nothing
to the outgoing-document set of ADR-0220, because a profile is not document content.

### type:ExportTarget

- **Owner:** EXP

```rust
pub enum ExportTarget {
    /// One PNG per selected frame. Composite of the selected layers (RAS compositing, sprite mode).
    Png { sprite: Id<Sprite>, frames: FrameSelection, layers: LayerSelection, zoom: ZoomLevel },
    /// One PNG per selected layer, each the full sprite canvas, plus `layers.json` (ERF-independent,
    /// see raster-maps.md section 4).
    LayeredPng { sprite: Id<Sprite>, frames: FrameSelection, layers: LayerSelection, zoom: ZoomLevel },
    /// Animated GIF, encoded by ASE's sprite encoder (`qry:sprite.encode`, format Gif), scaled by `zoom`.
    Gif { sprite: Id<Sprite>, frames: FrameSelection, layers: LayerSelection, loop_count: Option<u16>, zoom: ZoomLevel },
    /// Animated PNG (APNG), encoded by EXP (raster-maps.md section 3), scaled by `zoom`.
    Apng { sprite: Id<Sprite>, frames: FrameSelection, layers: LayerSelection, loop_count: Option<u16>, zoom: ZoomLevel },
    /// Atlas or sprite sheet over several sprites or render outputs (atlas-sheet.md).
    Atlas { inputs: Vec<AtlasInput>, layout: AtlasLayout },
    /// Depth channel of a render binding, as u32 little-endian depth codes (raster-maps.md section 5).
    Depth { binding: Id<RenderBinding> },
    /// Normal channel of a render binding, as RGBA8 PNG, colour type 6 (raster-maps.md section 6).
    Normal { binding: Id<RenderBinding> },
    /// Part and material index channels of a render binding, as u16 little-endian (raster-maps.md section 7).
    MaterialIndex { binding: Id<RenderBinding> },
    /// One 1-bit mask per frame for one material index (raster-maps.md section 8.1).
    MaterialMask { binding: Id<RenderBinding>, material: u16 },
    /// Collision mask per frame, as packed 1-bit rows (raster-maps.md section 8).
    CollisionMask { sprite: Id<Sprite>, frames: FrameSelection, source: MaskSource, threshold: u8 },
    /// Palette files in the formats of ADR-0355 (raster-maps.md section 9).
    Palette { sprite: Id<Sprite>, formats: Vec<PaletteFormat> },
    /// Engine package: ERF manifest, buffers and PNG payloads (runtime-format.md).
    RuntimePackage { assets: Vec<Id<Asset>>, scenes: Vec<Id<Scene>>, clips: Vec<Id<Clip>>,
                     generators: Vec<Id<GeneratorInstance>>, scatters: Vec<Id<ScatterRule>> },
    /// Native editable package: canonical object envelopes of the assets (runtime-format.md section 9).
    NativePackage { assets: Vec<Id<Asset>> },
    // Appended by WG-6849 (ADR-1512), defined in their own files: `AtlasSet { set: Id<AtlasSet> }` (multi-atlas.md),
    // `SceneImage`, `SceneSequence`, `SceneSheet`, `SceneData` (scene-export.md §1). Channels of a material group are
    // written by `cmd:channel.export` of REN with the encoders of raster-maps.md and the layout of the colour sheet
    // (rendering/material-lighting.md §6.2); they are not a target variant.
}
```

`FrameSelection` and `LayerSelection` are ASE types (`editor/pixel-editor`), used unchanged. `zoom` is
REN's `ZoomLevel` (1..=8). `RenderBinding`, `Scene`, `Clip`, `Asset`, `Sprite` are owned by REN, ENV,
ANI, DATA and ASE respectively.

Target rules:

- A `Png`, `Gif`, `Apng` or `LayeredPng` target whose selection is empty is `err:export.frames_empty`.
- A `Gif` target whose sprite is not Indexed fails with `err:sprite.export_colour_mode_unsupported`
  (raised by ASE; EXP does not convert the sprite silently). This is the only colour-mode error of the export area; EXP
  defines no code of its own for a colour mode.
- Every `Png`, `LayeredPng`, `Gif`, `Apng`, `Atlas` and `Palette` source whose sprite holds Eidovra-only data is passed to ASE
  with `allow_drop = false` (ADR-0490). ASE's `err:sprite.export_would_drop_data` therefore propagates as the compile error;
  EXP never drops data.
- `Depth`, `Normal`, `MaterialIndex` and `MaterialMask` require the binding's `output.channels` to contain the channel
  (`ChannelSet::DEPTH`, `NORMAL`, `PART|MATERIAL`); else `err:export.channel_not_rendered`.
- `MaterialMask.material` is in `1..=4095`; any other value is `err:export.target_invalid` (reason `material_index`).
- `Gif` and `Apng` `zoom` is `ZoomLevel` (1..=8). Output is scaled as raster-maps.md section 10 states.
- A `Png` target of an Indexed sprite is composed in RGBA8 (raster-maps.md section 2.0). `LayeredPng` keeps `Indexed8`.
- Reference layers (ASE `reference` flag) are removed from every `LayerSelection` resolved by EXP (raster-maps.md section 4).
- A `CollisionMask` source `MaskSource::Layer { index }` must name an existing, non-reference layer.
- A binding id that does not resolve is `err:export.binding_not_found`.
- `Apng.loop_count` and `Gif.loop_count`: `None` uses the sprite's `gif.loop` property (ASE);
  `Some(n)` writes NETSCAPE/acTL loop count `n`, where `0` means infinite.
- `Gif` and `Apng` `zoom` is the export zoom of the animation; `Gif` passes `ScaleFactor(zoom as f64)` to ASE (_interfaces.md
  Contract issue 4).

### type:AtlasInput

- **Owner:** EXP

```rust
pub enum AtlasInput {
    Sprite { sprite: Id<Sprite>, frames: FrameSelection, layers: LayerSelection },
    Binding { binding: Id<RenderBinding>, channel: DataChannel },
}
```

Atlas inputs are rasters; the packer treats every input as an opaque rectangle of pixels plus its trimmed bounds
(atlas-sheet.md). `AtlasInput::Binding` requires `channel = DataChannel::Colour` (atlas-sheet.md section 1).

### type:DataChannel

- **Owner:** EXP

The channels of a render binding that a target can read. Each variant maps to the REN channel of `pipeline.md` section 2
and to one encoding of raster-maps.md.

```rust
pub enum DataChannel {
    Colour,         // RenderOutput colour, PNG RGBA8 (raster-maps.md section 2)
    Depth,          // REN DepthImage depth codes, u32 little-endian (raster-maps.md section 5)
    Normal,         // REN normal code, RGBA8 PNG data form (raster-maps.md section 6)
    MaterialIndex,  // REN part and material indices, u16 little-endian (raster-maps.md section 7)
}
```

### type:MaskSource

- **Owner:** EXP

```rust
pub enum MaskSource {
    /// Alpha of the cel of the layer with this ASE layer index at the frame (index, not name, identifies the layer).
    Layer { index: u32 },
    /// Alpha of the RAS composite of the visible, non-reference layers.
    Composite,
}
```

### type:SourceKind

- **Owner:** EXP

```rust
pub enum SourceKind { Asset, Sprite, Scene, Clip, Binding, Palette, Generator, Scatter, ScenePlan }   // the kinds of ResolvedSource (section 3)
```

Kinds are ordered as written (the sort of `ExportRequest.sources`). Every kind has exactly one `ResolvedValue` variant:

| `SourceKind` | `ResolvedValue` | Content of the source |
|---|---|---|
| `Asset` | `Asset` | the DATA asset value |
| `Sprite` | `Sprite` | the ASE sprite value |
| `Scene` | `Scene` | the ENV scene value |
| `Clip` | `Clip` | the ANI clip value |
| `Binding` | `Render` | the `RenderOutputSet` of the render binding (every `Render` value carries kind `Binding`; the id is the binding id text) |
| `Palette` | `Palette` | the RAS palette value |
| `Generator` | `Generator` | `GeneratedSourceValue` (generated-sources.md section 5) |
| `Scatter` | `Scatter` | `ScatterSourceValue` (generated-sources.md section 5) |
| `ScenePlan` | `ScenePlan` | the ENV `ExportPlan` of one scene for the integer camera delta of the profile (section 4.1 step 2b) |

`SourceNotFound`, `UnacceptedSource` and `PackageNotSelfContained` name a source by one of these kinds, so a generator or scatter
source is nameable in every error that carries a kind.

### type:ExportError

- **Owner:** EXP

One variant per code of section 10. The variant carries the details named in that table. Every variant maps one-to-one onto
its `err:export.*` code (contracts section 16); `code()` returns that identifier text.

```rust
pub enum ExportError {
    ProfileNotFound { id: Id<ExportProfile> },
    ProfileInvalid { rule: SmolStr },
    NameInvalid { value: SmolStr },
    NameTaken { name: ExportName },
    TargetInvalid { index: u16, reason: SmolStr },
    SourceNotFound { kind: SourceKind, id: SmolStr },
    BindingNotFound { id: SmolStr },
    ChannelNotRendered { binding: SmolStr, channel: DataChannel },
    FramesEmpty { index: u16 },
    AtlasOverflow { max_side: u32, required_area: u64 },
    AtlasInputTooLarge { input: u32, side: u32 },
    AtlasOptionInvalid { option: SmolStr, value: SmolStr },
    EncodeFailed { target: u16, stage: SmolStr },
    NameCollision { path: PackagePath },
    PathInvalid { path: SmolStr, rule: SmolStr },
    ValueNotFinite { field: SmolStr },
    ResourceLimit { limit: SmolStr, value: u64, max: u64 },
    PackageTooLarge { bytes: u64 },
    PackageNotCompiled { request_hash: ContentHash },
    DestinationExists { path: SmolStr },
    WriteFailed { path: SmolStr, os_code: i32 },
    WritePartial { written: Vec<PackagePath>, failed: PackagePath },
    ValidationFailed { issues: u32 },
    DocumentNotFound { id: Id<Document> },
    SkeletonInvalid { rule: SmolStr, bone: u32 },
    SkinInvalid { vertex: u32, reason: SmolStr },
    MeshInvalid { part: SmolStr, reason: SmolStr },
    ClipInvalid { clip: SmolStr, reason: SmolStr },
    SceneInvalid { scene: SmolStr, reason: SmolStr },
    ColliderUnsupported { kind: SmolStr },
    ConstraintUnsupported { kind: SmolStr },
    SchemaUnsupported { requested: u16, supported: u16 },
    UnacceptedSource { kind: SourceKind, id: SmolStr },
    MaterialUnresolved { name: SmolStr, path: PackagePath },
    PackageNotSelfContained { root: SmolStr, reference: SmolStr },
    GeneratedUnavailable { instance: SmolStr, status: SmolStr },
    GeneratedUnsupported { instance: SmolStr, part: SmolStr, kind: SmolStr },
}
```

`UnacceptedSource`, `MaterialUnresolved`, `PackageNotSelfContained`, `GeneratedUnavailable` and `GeneratedUnsupported` are added by
sections 8, 4, ADR-0766 and generated-sources.md section 2 (ADR-0775) and listed in section 10.

### type:ErfOptions

- **Owner:** EXP

```rust
pub struct ErfOptions {
    pub format_version: ErfVersion,          // runtime-format.md section 7; must be a supported version
    pub texture_layout: AtlasLayout,        // how frame images are packed into textures
    pub include_render_outputs: bool,       // default true: include depth, normal and material payloads of bindings
    pub physics: PhysicsExportMode,         // runtime-format.md; rig-physics-scene.md section 6
    pub scene_cam_px: (i32, i32),           // integer camera delta `cam_px` of ENV `export_plan` for every scene of the profile; default (0, 0)
}

pub enum PhysicsExportMode { None, Primitives }
```

## 3. Requests and hashing

### type:ExportRequest

- **Owner:** EXP

The canonical value whose hash names the compiled package. It holds only values, never ids that
could change meaning, so two requests with equal bytes compile identically.

```rust
pub struct ExportRequest {
    pub profile: ExportProfile,                       // canonical encoding (DATA serialization rules)
    pub sources: Vec<ResolvedSource>,                 // sorted by (kind, id)
    pub exporter_version: u32,                        // EXPORTER_VERSION, section 3.2
    pub loss: LossPolicy,                             // appended by WG-6849 (loss-reports.md §2): default `Refuse`; part of the request hash
}

pub struct ResolvedSource {
    pub kind: SourceKind,                             // every SourceKind of section 2
    pub id: SmolStr,                                  // canonical id text (DATA identity §2)
    pub content: ContentHash,                         // canonical encoding hash of the source value
}

pub const EXPORTER_VERSION: u32 = 1;
```

`request_hash = ContentHash::of(canonical_encode(&ExportRequest))`. The render inputs of a binding
(its `RenderRequest` hashes, REN) are part of the source content of that binding, so changing a light
or the art direction changes the request hash.

### 3.2 Exporter version

`EXPORTER_VERSION` changes whenever any encoder output can change for equal input: a format rule, the
deflate implementation version, a packing heuristic. Changing it makes every old request hash stale.
Its change is recorded by ADR; it is a schema-level change for the derived store only.

## 4. Compile function and job

### type:CompileInput

- **Owner:** EXP

```rust
pub struct CompileInput {
    pub request: ExportRequest,
    pub values: Vec<ResolvedValue>,                   // sorted by ResolvedSource order; every source appears once
}

pub enum ResolvedValue {
    Asset(Arc<Asset>),                                // DATA
    Sprite(Arc<Sprite>),                              // ASE
    Scene(Arc<Scene>),                                // ENV
    Clip(Arc<Clip>),                                  // ANI
    Render(Arc<RenderOutputSet>),                     // REN outputs of the binding's frame range, canonical
    Palette(Arc<Palette>),                            // RAS
    Generator(Arc<GeneratedSourceValue>),             // generated-sources.md section 5
    Scatter(Arc<ScatterSourceValue>),                 // generated-sources.md section 5
    ScenePlan(Arc<ExportPlan>),                       // ENV `export_plan(scene, ErfOptions.scene_cam_px)`, section 4.1 step 2b
}
```

`RenderOutputSet` is a pure value: one `RenderOutput` (REN) per frame of the binding, in frame order.

```rust
pub struct RenderOutputSet(pub Vec<RenderOutput>);   // one per frame of the binding, in frame order
```
REN's `render_canonical` produces them in the job that precedes compile when they are not in the
derived store (the job graph is ARCH's; EXP declares the dependency through `Consumes`).

### type:CompiledPackage

- **Owner:** EXP

```rust
pub struct CompiledPackage {
    pub request_hash: ContentHash,
    pub files: Vec<CompiledFile>,                     // sorted by path (byte order of the path)
    pub manifest: ExportManifest,
    pub diagnostics: Vec<ExportDiagnostic>,           // sorted by (severity desc, code, path)
}

pub struct CompiledFile {
    pub path: PackagePath,
    pub media: MediaType,
    pub bytes: Arc<[u8]>,
    pub sha256: [u8; 32],                             // SHA-256 of bytes (ADR-0751)
}

pub enum MediaType { Png, Gif, Apng, Json, Binary, PaletteGpl, PalettePal, PaletteAct, PaletteHex, AsePalette, NativeObject, Mask1Bit }
```

### type:PackagePath

- **Owner:** EXP

```rust
/// Relative path inside a package. Forward slashes; no leading slash; no `.` or `..` segment.
pub struct PackagePath(SmolStr);
```

Path rules (checked at construction, error `err:export.path_invalid`):

1. Total length `<= 1024` bytes; each segment `<= 255` bytes.
2. Each segment matches `[a-z0-9][a-z0-9_.-]*` (lowercase ASCII) and does not end with `.` or space.
3. No segment is a Windows device name (`con`, `prn`, `aux`, `nul`, `com1`..`com9`, `lpt1`..`lpt9`,
   with or without an extension).
4. Two paths in one package are distinct when compared case-insensitively
   (`err:export.name_collision`), so the package extracts identically on case-insensitive file systems.

### type:ExportManifest

- **Owner:** EXP

The manifest of the compile output. It is the EXP envelope; the engine manifest of a runtime
package is a separate file, `erf.json`, described in `runtime-format.md`.

```rust
pub struct ExportManifest {
    pub exporter_version: u32,
    pub request_hash: ContentHash,
    pub entries: Vec<ManifestEntry>,                  // one per CompiledFile, same order
    pub scene_targets: Vec<SceneTargetEntry>,         // one per scene of every RuntimePackage target, in target then scene order
    pub total_bytes: u64,
    pub loss: LossReport,                             // appended by WG-6849 (loss-reports.md §3): empty when nothing is dropped; `loss-report.json` is a fixed file of a package written under `Report`
}

/// The two composition flags of ENV's `ExportPlan` (`environments/depth-render.md` section 5.3) for one scene of one target, so a
/// reader of the package can tell a band composition with parallax or haze from the flattened render (ADR-0775).
pub struct SceneTargetEntry {
    pub target_index: u16,                            // index into profile.targets
    pub scene: u32,                                   // index into ErfManifest.scenes of that package
    pub composition_exact: bool,                      // no straddling object
    pub composition_flattened: bool,                  // composition_exact, every parallax offset (0, 0), no band haze
}

pub struct ManifestEntry {
    pub path: PackagePath,
    pub target_index: u16,                            // index into profile.targets
    pub media: MediaType,
    pub bytes: u64,
    pub sha256_hex: SmolStr,                          // 64 lowercase hex characters
}
```

### type:ExportDiagnostic

- **Owner:** EXP

```rust
pub struct ExportDiagnostic {
    pub severity: DiagnosticSeverity,                 // ARCH DiagnosticSeverity values Error | Warning | Info
    pub code: SmolStr,                                // err:export.* code, or a warning code of section 4
    pub target_index: Option<u16>,
    pub path: Option<PackagePath>,
    pub message: SmolStr,                             // English, at most 512 bytes
    pub keys: Vec<SmolStr>,                           // keys the diagnostic names, in ascending byte order; empty unless the code names keys
}
```

Warnings are non-fatal and are included in the package. The only warning codes of v1 are
`palette_truncated` (reserved: a palette above 256 entries is never produced), `source_unused` (an id of
`ExportSources` that no target uses, section 2 relation; `keys` holds that id in its canonical text form, `target_index` is
absent), `no_collider`
(a runtime package has a body with no collider and `PhysicsExportMode::Primitives`) and `composition_inexact`
(a scene target whose `ExportPlan` has `composition_flattened = false`, step 2b of section 4.1). `composition_inexact` has
severity `Warning`, `target_index` of the scene target, no `path`, and `keys` equal to `ExportPlan.straddling` (the
`ObjectKey` values of `environments/depth-render.md` section 5.3, in their canonical text form, ascending). `keys` is empty when
only parallax or haze differs; the message then states "band composition differs from the flattened render by parallax or haze", and
when `keys` is not empty it states that the composition differs for those objects. The warning is required whenever
`composition_flattened` is `false`, and a scene whose plan has `composition_flattened = true` never carries it. A default
partition (background parallax 0.5, foreground parallax 1.25) therefore produces the warning at every camera delta that gives a band a
non-zero offset, and not at delta `(0, 0)` (ADR-0775 item 4). `channel_dropped` is the warning of an ANI channel whose
`ChannelTarget` variant has no ERF encoding (rig-physics-scene.md section 7.2.2): severity `Warning`, no `path`, no
`target_index`, and `keys` holding the clip's `source_id` in canonical text form; the message names the variant. It is raised once
per dropped channel and a clip with only dropped channels is still written, with an empty channel list. Warning codes
are plain snake_case strings in `ExportDiagnostic.code`; they are not identifiers.

Unresolved names are errors, not warnings. A mesh or part whose `MaterialRef` name does not resolve in the project
library is `err:export.material_unresolved` (details `name`, `path`) with severity `Error`; no package is produced. This
is the diagnostic of ADR-0255 for material references: it is reported, and it never yields material index 0 silently
(ADR-0764). Warning codes are not used for it.

### 4.1 Compile function

```rust
/// Pure. Equal `CompileInput` values (by canonical bytes) give equal `CompiledPackage` values.
pub fn compile(input: &CompileInput) -> Result<CompiledPackage, ExportError>;
```

Algorithm:

1. Re-validate the profile (section 2 table). Failure returns the error with no output.
2. Check `values` against `request.sources`: same count, same order, each value's canonical hash equals
   the declared `content`. A mismatch is `err:export.source_not_found` with details `kind` and `id`.
2a. Acceptance gate: the acceptance state of an asset source is `ExportMeta.acceptance` of the asset's root node (the
   value `Draft` when the component is absent). A source whose state is not `Accepted` is compiled only when the payload sets
   `include_unaccepted = true` and the actor holds the capability `export.unaccepted` (ADR-0804, ADR-1001; section 8,
   SEC `capabilities.md` section 4.2). With `include_unaccepted = false` the command returns `err:export.unaccepted_source`
   (details `kind`, `id` of the first such source in `ExportSources` order) before any encoder runs and before any job is
   requested. With `include_unaccepted = true` and no grant, the request is refused by SEC authorization as
   `err:permission.denied` (ARCH rule R2.3), and no source is read.
   The gate applies to sources of kind `Asset`. Sprite, scene and clip sources carry no acceptance state in v1 and are not
   gated; a sprite or scene that must be held back is left out of `ExportSources`. This is the v1 scope of the gate, stated
   here so that no source kind is gated by accident.
2b. Scene plans: the integer camera delta of `export_plan` is `ErfOptions.scene_cam_px` (hashed with the profile, so a change of
   the delta changes the request hash). For every scene of every `RuntimePackage` target the export driver resolves one source of
   kind `ScenePlan` (id: the scene id text; content: the hash of the canonical encoding of `scene_cam_px` followed by the
   `ExportPlan` returned by `export_plan(scene, scene_cam_px)` of `environments/depth-render.md` section 5.3), carried as
   `ResolvedValue::ScenePlan`. These sources are derived: they are not listed in `ExportSources` and do not count against its limit
   of 1,024. When the plan's `composition_flattened` is `false`, the compile appends the `composition_inexact` warning of section 4
   (`ExportDiagnostic`) with that plan's `straddling` keys (possibly none) and records both flags in `ExportManifest.scene_targets`.
   The export still proceeds with the bands as the plan selects them. Compile reads only the plan value, so it stays pure.
3. Process targets in profile order. For each target `t` at index `i`:
   a. produce its files with the encoder of the target (`raster-maps.md`, `atlas-sheet.md`,
      `runtime-format.md`, `rig-physics-scene.md`);
   b. append them with their `PackagePath`s. Paths are derived from the target's `ExportName` and the
      frame or layer name, following the naming rule of section 5.
4. Sort the complete file list by path bytes. Reject duplicates with `err:export.name_collision`.
5. Compute `sha256` of every file, then the manifest, then `total_bytes`. The manifest file itself is not
   a member of `files`; its hash is the package digest (section 6.2).
6. Check the limits of section 7; any violation returns `err:export.resource_limit`.
7. Return the package. Diagnostics are sorted as stated.

Errors of compile are the union of the errors of each encoder, listed in each file, plus the
section 2 and section 7 errors.

### 4.2 Job form

`JobKind::Compile` (ARCH) runs `compile` as steps:

| Rule | Statement |
|---|---|
| J1 | `start(JobInput) -> JobState` sets the target cursor to 0 and refuses nothing: the command has decided every refusal of its decision table (`cmd:export.compile`, rows 1 to 47) before it requests the job; state holds the canonical bytes of the cursor, the finished files and the pending pixel buffers. |
| J2 | A work unit is one input pixel encoded or one byte of deflate input. A step ends after 4,096 work units or at the end of its target, whichever comes first. Image encoding advances by `max(1, floor(4096 / row_width))` rows per step, where `row_width` is the width in pixels of the image being encoded (so a row wider than 4,096 pixels is encoded in several steps of 4,096 pixels each, the cursor holding the pixel offset inside the row). A file that is not an image encoding (a JSON file, a buffer, a mask, a palette) advances by at most 4,096 bytes of its output per step. |
| J3 | `Progress.total` is the sum over targets of their pre-computed work units (computed in `start`: pixels of every image, bytes of every non-image file), `done` the units completed; every step but the last of a target adds at least 1 and at most 4,096 units, so the number of steps is at least `ceil(total / 4096)` and at most `total`. |
| J4 | Cancellation discards the state; a `Compile` result for a cancelled job is ignored (ARCH rule). |
| J5 | A step that raises an `ExportError` ends the job with `Failed` and the error code. The codes of the command's decision table are not raised by a step, since the command decides them before the job is requested; the code `err:export.encode_failed` of row 36 of the command is an internal-invariant guard. |

## 5. Naming of produced files

Names are derived, never chosen per file by the user, so that the same profile always yields the same
paths.

`{t}` is the target label: `<kind>-<position>`, where `<kind>` is the lower-case variant name of the `ExportTarget`
(`png`, `layeredpng`, `gif`, `apng`, `atlas`, `depth`, `normal`, `materialindex`, `materialmask`, `collisionmask`,
`palette`, `runtimepackage`, `nativepackage`) and `<position>` the zero-based index of the target in `profile.targets`,
two decimal digits (`png-00`). The label is unique by construction.

| Output | Path pattern |
|---|---|
| PNG sequence of sprite `s` | `{t}/{frame:W}.png`, `frame` is the 0-based frame index of the sprite |
| Layered PNG | `{t}/{frame:W}/{layer_index:03}-{layer_slug}.png` |
| GIF, APNG | `{t}.gif`, `{t}.png` |
| Atlas | `{t}.png` (texture), `{t}.json` (metadata) |
| Depth | `{t}/{frame:W}.depth.bin`, sidecar `{t}.json` (`DepthSpec`) |
| Normal | `{t}/{frame:W}.normal.png` |
| Material index | `{t}/{frame:W}.part.bin`, `{t}/{frame:W}.material.bin`, sidecar `{t}.json` (`MaterialTable`) |
| Material mask | `{t}/{frame:W}.material-{material:04}.mask.bin`, sidecar `{t}/material-{material:04}.json` |
| Collision mask | `{t}/{frame:W}.mask.bin`, sidecar `{t}.json` (`MaskSpec`) |
| Palettes | `{t}.gpl`, `{t}.pal`, `{t}.act`, `{t}.hex`, `{t}.ase-palette` |
| Runtime package | `{t}/erf.json`, `{t}/buffers/{index:04}.bin`, `{t}/textures/{index:04}.png` |
| Native package | `{t}.eidpkg/package.json`, `{t}.eidpkg/objects/<hex>.bin` |

`layer_slug` is the ASE layer name lower-cased, with runs of characters outside `[a-z0-9]` replaced
by `-`, truncated to 40 bytes; the layer index guarantees uniqueness.

`W`, the frame digit width of one target, is `max(3, d)` where `d` is the number of decimal digits of the frame count of
the target's selection (1 to 999 frames give `W = 3`; 1,000 to 4,096 frames give `W = 4`). It is the only frame-digit rule;
`layers.json` file patterns use the same `W` (raster-maps.md section 4).

`{index:04}` of a runtime package is the zero-based position of the buffer or texture in its `erf.json` array (ADR-0769).
The manifest name is kept as a string; the file name never depends on it, so every name is portable and injective.

## 6. Determinism and digests

1. Equal `request_hash` gives equal `files` bytes, on native and wasm32 (contracts §10; DOM REQ-DOM-006).
2. Deflate output is produced by the pure-Rust `miniz_oxide` crate at compression level 6 with the
   default strategy, pinned by version in `platforms/technology-baseline.md` (PLAT). A version change
   of that crate requires an `EXPORTER_VERSION` bump.
3. Floating-point values in packages are written as IEEE 754 binary32 or binary64 little-endian bytes,
   or as JSON numbers in shortest round-trip form (serialization rules of DATA §6). NaN and infinity are
   errors (`err:export.value_not_finite`).
4. SHA-256 (FIPS 180-4) is the file digest in manifests and runtime packages (ADR-0751). It is not the
   `ContentHash` (BLAKE3) of the object store; the two never substitute for each other.

### 6.2 Package digest

`package_digest = ContentHash::of(canonical bytes of ExportManifest)`. Two packages with equal digests
are byte-identical as sets of files.

## 7. Resource limits

| Limit | Value | Error on violation |
|---|---|---|
| Targets per profile | 64 | `err:export.target_invalid` |
| Sources per profile | 1,024 | `err:export.resource_limit` (`limit = "sources"`) |
| Files per package | 4,096 | `err:export.resource_limit` (`limit = "files"`) |
| Bytes of one file | 64 MiB | `err:export.resource_limit` (`limit = "file_bytes"`) |
| Bytes of one package | 256 MiB | `err:export.package_too_large` |
| Bytes of `erf.json` | 16 MiB | `err:export.resource_limit` (`limit = "manifest_bytes"`) |
| Frames per target | 4,096 | `err:export.resource_limit` (`limit = "frames"`) |
| Path length | 1,024 bytes total, 255 per segment | `err:export.path_invalid` |
| Canonical pixels per image (every PNG, atlas textures included) | 16,777,216 (4,096 x 4,096) | `err:export.resource_limit` (`limit = "image_pixels"`); an atlas whose packed texture exceeds it is refused at the packer (atlas-sheet.md section 2.8) |
| Placements of one scatter rule | 1,048,576 | `err:export.resource_limit` (`limit = "scatter_placements"`) |
| Scatter members after override contents | 4,096 | `err:export.resource_limit` (`limit = "scatter_members"`) |

The 256 MiB package limit is the total of `CompiledPackage.files`. Limits are counted before encoding
where possible, so a violating request fails without allocating the output.

## 8. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.exp_targets_max` | `64` | targets per profile (1 to this value) | `REQ-EXP-004` |
| `limit.exp_sources_max` | `1024` | sources per profile, the six lists together | `REQ-EXP-006` |
| `limit.exp_notes_max` | `1024` | bytes of `ExportProfile.notes` | `REQ-EXP-004` |
| `limit.exp_files_max` | `4096` | files per package | `REQ-EXP-006` |
| `limit.exp_file_bytes_max` | `67108864` | bytes of one file (64 MiB) | `REQ-EXP-006` |
| `limit.exp_package_bytes_max` | `268435456` | bytes of one package, the total of `CompiledPackage.files` (256 MiB) | `REQ-EXP-006` |
| `limit.exp_manifest_bytes_max` | `16777216` | bytes of `erf.json` (16 MiB) | `REQ-EXP-006` |
| `limit.exp_frames_max` | `4096` | frames per target | `REQ-EXP-006` |
| `limit.exp_path_bytes_max` | `1024` | bytes of one output path, total | `REQ-EXP-005` |
| `limit.exp_path_segment_max` | `255` | bytes of one path segment | `REQ-EXP-005` |
| `limit.exp_image_pixels_max` | `16777216` | canonical pixels per image, atlas textures included (4,096 x 4,096) | `REQ-EXP-006` |
| `limit.exp_scatter_placements_max` | `1048576` | placements of one scatter rule | `REQ-EXP-006` |
| `limit.exp_scatter_members_max` | `4096` | scatter members after override contents | `REQ-EXP-006` |
| `limit.exp_material_index_max` | `4095` | `MaterialMask.material` (the range is `1..=4095`) | `REQ-EXP-004` |
| `limit.exp_meta_bytes_max` | `4096` | bytes of one encoded `ExportMeta` payload (`asset.set_export_metadata`) | `REQ-DATA-016` |
| `limit.exp_meta_tags_max` | `16` | tags of one `ExportMeta` (`type:ExportMeta`) | `REQ-DATA-016` |
| `limit.exp_pack_work_budget` | `1000000000` | free-rectangle comparisons of one atlas (`PACK_WORK_BUDGET`, `atlas-sheet.md` section 2.7) | `REQ-EXP-022` |

### type:ExportCommand — Payload enum of the `export` namespace

- **Owner:** EXP

One variant per `cmd:export.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ExportCommand {
    ProfileCreate { project: Id<Project>, profile: ExportProfile },
    ProfileUpdate { project: Id<Project>, id: Id<ExportProfile>, expected_revision: Option<RevisionId>, profile: ExportProfile },
    ProfileDelete { project: Id<Project>, id: Id<ExportProfile> },
    Compile { profile: Id<ExportProfile>, include_unaccepted: bool },
    Write { request_hash: ContentHash, destination: ExportDestination, overwrite: bool },
}
```

### cmd:export.profile_create — Create an export profile

- **Satisfies:** REQ-EXP-004, REQ-EXP-008
- **Gating:** REQ-EXP-004, REQ-EXP-006, REQ-EXP-008
- **Effects:** none
- **Limits:** limit.exp_targets_max, limit.exp_sources_max, limit.exp_notes_max
- **Payload:** `{ project: Id<Project>, profile: ExportProfile }`, the profile with a new authored id (`exp_`), validated by section 2. The project is a field of the payload (OQ-6707-2).
- **Result:** `Id<ExportProfile>`.
- **Errors:** `err:export.profile_invalid`, `err:export.name_invalid`, `err:export.name_taken`,
  `err:export.target_invalid`, `err:export.source_not_found`, `err:export.resource_limit`, `err:export.frames_empty`,
  `err:export.binding_not_found`, `err:export.channel_not_rendered`, `err:sprite.export_colour_mode_unsupported` (the target rules of section 2 apply to every stored profile).
- **Undo:** one history entry; undo removes the profile (PER revision).
- **Surfaces:** `ui:menu.file.export_profile_new`, `ui:control.export_settings.add_profile` (the add-profile control), MCP `export_profile_create`,
  CLI `eidovra export profile create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `profile.name_invalid(Profile)` | `err:export.name_invalid` | `REQ-EXP-004` |
| 2 | `profile.name_taken(State, Profile)` | `err:export.name_taken` | `REQ-EXP-004` |
| 3 | `array.len(targets(Profile)) < 1 or array.len(targets(Profile)) > limit.exp_targets_max` | `err:export.target_invalid` | `REQ-EXP-004` |
| 4 | `profile.target_rule_failed(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 5 | `profile.target_selection_empty(Profile)` | `err:export.frames_empty` | `REQ-EXP-004` |
| 6 | `profile.binding_unresolved(Profile)` | `err:export.binding_not_found` | `REQ-EXP-004` |
| 7 | `profile.channel_missing(Profile)` | `err:export.channel_not_rendered` | `REQ-EXP-004` |
| 8 | `profile.gif_sprite_not_indexed(State, Profile)` | `err:sprite.export_colour_mode_unsupported` | `REQ-EXP-004` |
| 9 | `profile.sources_total(Profile) > limit.exp_sources_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 10 | `\+ profile.sources_resolve(State, Profile)` | `err:export.source_not_found` | `REQ-EXP-004` |
| 11 | `profile.runtime_missing(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 12 | `str.byte_len(notes(Profile)) > limit.exp_notes_max` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 13 | `profile.duplicate_target(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 14 | `profile.palette_formats_invalid(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 15 | `profile.package_list_outside_sources(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 16 | `profile.source_list_duplicate(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 17 | `profile.package_list_duplicate_id(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 18 | `true` | `ok(profile.stored_state(State, Profile), profile.id_of(Profile), [])` | `REQ-EXP-008` |

The rows follow the rules of the validation table of `type:ExportProfile` (section 2) in that order: rule 1 is row 1, rule 2 is row 3, rule 3 is rows 4 to 8, rule 4 is row 9, rule 5 is row 10, rule 6 is row 11, rule 7 is row 12, rule 8 is row 13, rule 9 is row 14, rule 10 is row 15, the duplicate-id check of `ExportSources` follows rule 10 as row 16, and rule 11 is row 17. The `Profile` variable is the payload value.

Helper atoms of the table, each a predicate of the cited text. `profile.name_taken(S, P)`: another profile of the project has the name of `P` (an export profile is a project-level record, ADR-0778). `profile.target_rule_failed(P)`: a target of `P` fails a rule of its own in section 2 whose error is `err:export.target_invalid` (the `index` detail names it). `profile.target_selection_empty(P)`: a `Png`, `Gif`, `Apng` or `LayeredPng` target of `P` has an empty frame or layer selection. `profile.binding_unresolved(P)`: a `RenderBinding` id of a target of `P` does not resolve. `profile.channel_missing(P)`: a `Depth`, `Normal`, `MaterialIndex` or `MaterialMask` target of `P` names a binding whose `output.channels` lacks the channel. `profile.gif_sprite_not_indexed(S, P)`: a `Gif` target of `P` names a sprite that is not `Indexed` (ASE raises the code). `profile.sources_total(P)`: the sum of the six lists of `ExportSources`. `profile.sources_resolve(S, P)`: every source id of `P` resolves in the document or project. `profile.source_list_duplicate(P)`: an id repeats inside one list of `ExportSources`. `profile.runtime_missing(P)`: `runtime` is `None` while a `RuntimePackage` or `NativePackage` target exists. `profile.duplicate_target(P)`: two targets of `P` are equal values. `profile.palette_formats_invalid(P)`: the `formats` of a `Palette` target are empty or repeated. `profile.package_list_outside_sources(P)`: an id of a package target list is not a member of the same-named list of `sources` (rule 10). `profile.package_list_duplicate_id(P)`: an id repeats inside one list of one package target (rule 11). `profile.stored_state(S, P)`: the state with `P` stored under its id in the profile collection of the project. `profile.id_of(P)`: the id of `P`.

### cmd:export.profile_update — Replace an export profile

- **Satisfies:** REQ-EXP-004, REQ-EXP-008
- **Gating:** REQ-EXP-004, REQ-EXP-006, REQ-EXP-008
- **Effects:** none
- **Limits:** limit.exp_targets_max, limit.exp_sources_max, limit.exp_notes_max

- **Payload:** `{ project: Id<Project>, id: Id<ExportProfile>, expected_revision: Option<RevisionId>, profile: ExportProfile }` (the field `project` is OQ-6707-2).
  The `id` in `profile` must equal `id`. The whole value is replaced; there is no field patch.
- **Result:** `{ id, changed: bool }`. `changed` is false when the new value equals the stored value
  (no history entry is written).
- **Errors:** `err:export.profile_not_found`, `err:app.precondition_failed` (`expected_revision` given and not the head), `err:export.profile_invalid`, `err:export.name_invalid`, `err:export.name_taken`,
  `err:export.target_invalid`, `err:export.source_not_found`, `err:export.resource_limit`, `err:export.frames_empty`,
  `err:export.binding_not_found`, `err:export.channel_not_rendered`, `err:sprite.export_colour_mode_unsupported` (the rules of the profile validation table apply to every stored profile).
- **Undo:** one history entry restoring the previous value.
- **Surfaces:** `ui:control.export_settings.targets` and `ui:control.export_settings.sources` (the targets and sources sections), MCP `export_profile_update`,
  CLI `eidovra export profile update`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ profile.exists(State, Id)` | `err:export.profile_not_found` | `REQ-EXP-008` |
| 2 | `profile.revision_stale(State, ExpectedRevision)` | `err:app.precondition_failed` | `REQ-EXP-008` |
| 3 | `profile.id_of(Profile) \== Id` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 4 | `profile.name_invalid(Profile)` | `err:export.name_invalid` | `REQ-EXP-004` |
| 5 | `profile.name_taken(State, Profile)` | `err:export.name_taken` | `REQ-EXP-004` |
| 6 | `array.len(targets(Profile)) < 1 or array.len(targets(Profile)) > limit.exp_targets_max` | `err:export.target_invalid` | `REQ-EXP-004` |
| 7 | `profile.target_rule_failed(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 8 | `profile.target_selection_empty(Profile)` | `err:export.frames_empty` | `REQ-EXP-004` |
| 9 | `profile.binding_unresolved(Profile)` | `err:export.binding_not_found` | `REQ-EXP-004` |
| 10 | `profile.channel_missing(Profile)` | `err:export.channel_not_rendered` | `REQ-EXP-004` |
| 11 | `profile.gif_sprite_not_indexed(State, Profile)` | `err:sprite.export_colour_mode_unsupported` | `REQ-EXP-004` |
| 12 | `profile.sources_total(Profile) > limit.exp_sources_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 13 | `\+ profile.sources_resolve(State, Profile)` | `err:export.source_not_found` | `REQ-EXP-004` |
| 14 | `profile.runtime_missing(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 15 | `str.byte_len(notes(Profile)) > limit.exp_notes_max` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 16 | `profile.duplicate_target(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 17 | `profile.palette_formats_invalid(Profile)` | `err:export.target_invalid` | `REQ-EXP-004` |
| 18 | `profile.package_list_outside_sources(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 19 | `profile.source_list_duplicate(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 20 | `profile.package_list_duplicate_id(Profile)` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 21 | `profile.equals_stored(State, Id, Profile)` | `ok(State, update.result(Id, false), [])` | `REQ-EXP-008` |
| 22 | `true` | `ok(profile.replaced_state(State, Id, Profile), update.result(Id, true), [])` | `REQ-EXP-008` |

The rows follow the validation table of `type:ExportProfile` as the create command does (its helper atoms apply here unchanged), with row 20 as the no-op of `changed = false`: the state is unchanged and no history entry is written. The `Profile` variable is the payload `profile` and `Id` the payload `id`. The payload field `expected_revision` is checked by row 2: `profile.revision_stale(S, R)` holds when `R` is given and is not the head revision of the project, and the command then changes nothing (`err:app.precondition_failed`, the precondition convention of REQ-MCP-028). `profile.equals_stored(S, Id, P)` is true when `P` equals the stored value of `Id`. `profile.replaced_state(S, Id, P)` is the state with the stored value of `Id` replaced by `P` (no field patch). `update.result(Id, C)` is `{ id, changed: C }`.

### cmd:export.profile_delete — Delete an export profile

- **Satisfies:** REQ-EXP-004, REQ-EXP-008
- **Gating:** REQ-EXP-004, REQ-EXP-008
- **Effects:** none
- **Limits:** none

- **Payload:** `{ project: Id<Project>, id: Id<ExportProfile> }` (the field `project` is OQ-6707-2).
- **Result:** `{ id }`.
- **Errors:** `err:export.profile_not_found`.
- **Undo:** one history entry restoring the profile. Derived packages of the profile remain in the
  derived store until evicted (they are content-addressed and unreferenced).
- **Surfaces:** `ui:control.export_settings.delete_profile` (the delete-profile control), MCP `export_profile_delete`, CLI `eidovra export profile delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ profile.exists(State, Id)` | `err:export.profile_not_found` | `REQ-EXP-008` |
| 2 | `true` | `ok(profile.removed_state(State, Id), profile.delete_result(Id), [])` | `REQ-EXP-008` |

`profile.removed_state(S, Id)` is the state without the profile `Id`. `profile.delete_result(Id)` is `{ id }`. `Project` in the outcomes is the project that holds the profile collection, whose history entry is written (ADR-0778: an export profile is a project-level record). Derived packages of the profile stay in the derived store (Undo).

### cmd:export.compile — Compile an export profile

- **Satisfies:** REQ-EXP-001, REQ-EXP-002
- **Gating:** REQ-EXP-001, REQ-EXP-002, REQ-EXP-004, REQ-EXP-005, REQ-EXP-006, REQ-EXP-007
- **Limits:** limit.exp_targets_max, limit.exp_sources_max, limit.exp_notes_max, limit.exp_files_max, limit.exp_file_bytes_max, limit.exp_package_bytes_max, limit.exp_manifest_bytes_max, limit.exp_frames_max, limit.exp_path_bytes_max, limit.exp_path_segment_max, limit.exp_image_pixels_max, limit.exp_scatter_placements_max, limit.exp_scatter_members_max
- **Payload:** `{ profile: Id<ExportProfile>, include_unaccepted: bool }`. `include_unaccepted` defaults to `false`
  (MCP `generic-tools.md`, ADR-0804). A `true` value is the only way to include an unaccepted source.
- **Result:** `{ request_hash: ContentHash }`. The compiled package is available through
  `qry:export.package` when the job completes (the `Command::EffectResult` path of ARCH records it).
- **Effects:** eff:Job (`Effect::Job(JobRequest { kind: JobKind::Compile, input: CompileInput })`).
  Under `ExecutionMode::DryRun` the effect is returned as `EffectDescription`, with the resolved source
  count, target count and the predicted path list of section 5 (no encoding performed).
- **Capability:** `include_unaccepted = true` requires the SEC capability `export.unaccepted` in addition to `export.write`
  scope (section 4.1 step 2a; SEC `capabilities.md` section 4.2). The acceptance check is part of the command's validation,
  before the job is requested. The `export.unaccepted` grant is checked by the envelope authorization (ARCH R2.3) before the rows of this table; it is not a row of the table.
- **Errors:** `err:export.profile_not_found`, `err:export.profile_invalid`, `err:export.target_invalid`,
  `err:export.unaccepted_source` (`include_unaccepted = false` and an unaccepted source),
  `err:export.source_not_found`, `err:export.binding_not_found`, `err:export.channel_not_rendered`,
  `err:export.frames_empty`, `err:export.atlas_overflow`, `err:export.atlas_input_too_large`,
  `err:export.atlas_option_invalid`, `err:export.resource_limit`, `err:export.encode_failed`,
  `err:export.name_collision`, `err:export.path_invalid`, `err:export.value_not_finite`,
  `err:export.skeleton_invalid`, `err:export.skin_invalid`, `err:export.mesh_invalid`,
  `err:export.clip_invalid`, `err:export.scene_invalid`, `err:export.collider_unsupported`,
  `err:export.constraint_unsupported`, `err:export.schema_unsupported` (`ErfOptions.format_version` is not `{1, 0}`, the only
  version the exporter writes, runtime-format.md section 7.1; checked in the command's validation before the job is
  requested, details `requested` and `supported`), `err:export.package_too_large`,
  `err:export.material_unresolved`, `err:export.package_not_self_contained`, `err:export.generated_unavailable`,
  `err:export.generated_unsupported`, and the sprite error
  `err:sprite.export_colour_mode_unsupported` and `err:sprite.export_would_drop_data` of ASE (section 4.1).
- **Undo:** none. Compilation changes no project state (DOM C7). Recorded in the job log only.
- **Surfaces:** `ui:menu.file.export`, `ui:shortcut.export.compile`, `ui:control.export_settings.compile` (the Compile control),
  MCP `export_compile`, CLI `eidovra export compile`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ profile.exists(State, Profile)` | `err:export.profile_not_found` | `REQ-EXP-004` |
| 2 | `array.len(targets(stored_profile(State, Profile))) < 1 or array.len(targets(stored_profile(State, Profile))) > limit.exp_targets_max` | `err:export.target_invalid` | `REQ-EXP-004` |
| 3 | `profile.target_rule_failed(stored_profile(State, Profile))` | `err:export.target_invalid` | `REQ-EXP-004` |
| 4 | `profile.target_selection_empty(stored_profile(State, Profile))` | `err:export.frames_empty` | `REQ-EXP-004` |
| 5 | `profile.binding_unresolved(stored_profile(State, Profile))` | `err:export.binding_not_found` | `REQ-EXP-004` |
| 6 | `profile.channel_missing(stored_profile(State, Profile))` | `err:export.channel_not_rendered` | `REQ-EXP-004` |
| 7 | `profile.sources_total(stored_profile(State, Profile)) > limit.exp_sources_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 8 | `\+ profile.sources_resolve(State, stored_profile(State, Profile))` | `err:export.source_not_found` | `REQ-EXP-004` |
| 9 | `profile.source_list_duplicate(stored_profile(State, Profile))` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 10 | `profile.runtime_missing(stored_profile(State, Profile))` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 11 | `str.byte_len(notes(stored_profile(State, Profile))) > limit.exp_notes_max` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 12 | `profile.duplicate_target(stored_profile(State, Profile))` | `err:export.target_invalid` | `REQ-EXP-004` |
| 13 | `profile.palette_formats_invalid(stored_profile(State, Profile))` | `err:export.target_invalid` | `REQ-EXP-004` |
| 14 | `profile.package_list_outside_sources(stored_profile(State, Profile))` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 15 | `profile.package_list_duplicate_id(stored_profile(State, Profile))` | `err:export.profile_invalid` | `REQ-EXP-004` |
| 16 | `request.values_mismatch(stored_profile(State, Profile))` | `err:export.source_not_found` | `REQ-EXP-001` |
| 17 | `IncludeUnaccepted == false and profile.has_unaccepted_asset(State, stored_profile(State, Profile))` | `err:export.unaccepted_source` | `AC-EXP-001.3` |
| 18 | `profile.schema_unsupported(stored_profile(State, Profile))` | `err:export.schema_unsupported` | `AC-EXP-036.2` |
| 19 | `atlas.overflow(stored_profile(State, Profile))` | `err:export.atlas_overflow` | `REQ-EXP-001` |
| 20 | `atlas.input_side_exceeds(stored_profile(State, Profile))` | `err:export.atlas_input_too_large` | `REQ-EXP-001` |
| 21 | `atlas.option_out_of_range(stored_profile(State, Profile))` | `err:export.atlas_option_invalid` | `REQ-EXP-001` |
| 22 | `profile.gif_sprite_not_indexed(State, stored_profile(State, Profile))` | `err:sprite.export_colour_mode_unsupported` | `REQ-EXP-001` |
| 23 | `sprite.would_drop_data(State, stored_profile(State, Profile))` | `err:sprite.export_would_drop_data` | `REQ-EXP-001` |
| 24 | `rig.skeleton_violation(stored_profile(State, Profile))` | `err:export.skeleton_invalid` | `REQ-EXP-001` |
| 25 | `rig.skin_violation(stored_profile(State, Profile))` | `err:export.skin_invalid` | `REQ-EXP-001` |
| 26 | `rig.mesh_violation(stored_profile(State, Profile))` | `err:export.mesh_invalid` | `REQ-EXP-001` |
| 27 | `rig.clip_violation(stored_profile(State, Profile))` | `err:export.clip_invalid` | `REQ-EXP-001` |
| 28 | `rig.scene_violation(stored_profile(State, Profile))` | `err:export.scene_invalid` | `REQ-EXP-001` |
| 29 | `rig.collider_unencodable(stored_profile(State, Profile))` | `err:export.collider_unsupported` | `REQ-EXP-001` |
| 30 | `rig.constraint_unencodable(stored_profile(State, Profile))` | `err:export.constraint_unsupported` | `REQ-EXP-001` |
| 31 | `package.value_not_finite(stored_profile(State, Profile))` | `err:export.value_not_finite` | `REQ-EXP-002` |
| 32 | `profile.material_unresolved(State, stored_profile(State, Profile))` | `err:export.material_unresolved` | `REQ-EXP-001` |
| 33 | `package.not_self_contained(stored_profile(State, Profile))` | `err:export.package_not_self_contained` | `REQ-EXP-001` |
| 34 | `generated.unavailable(State, stored_profile(State, Profile))` | `err:export.generated_unavailable` | `REQ-EXP-001` |
| 35 | `generated.unsupported(State, stored_profile(State, Profile))` | `err:export.generated_unsupported` | `REQ-EXP-001` |
| 36 | `encode.internal_failure(stored_profile(State, Profile))` | `err:export.encode_failed` | `REQ-EXP-001` |
| 37 | `output.path_rule_failed(stored_profile(State, Profile)) or output.path_bytes(stored_profile(State, Profile)) > limit.exp_path_bytes_max or output.max_segment_bytes(stored_profile(State, Profile)) > limit.exp_path_segment_max` | `err:export.path_invalid` | `REQ-EXP-005` |
| 38 | `output.names_collide(stored_profile(State, Profile))` | `err:export.name_collision` | `REQ-EXP-005` |
| 39 | `output.file_count(stored_profile(State, Profile)) > limit.exp_files_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 40 | `output.max_file_bytes(stored_profile(State, Profile)) > limit.exp_file_bytes_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 41 | `output.manifest_bytes(stored_profile(State, Profile)) > limit.exp_manifest_bytes_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 42 | `output.max_frames(stored_profile(State, Profile)) > limit.exp_frames_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 43 | `output.max_image_pixels(stored_profile(State, Profile)) > limit.exp_image_pixels_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 44 | `scatter.max_placements(stored_profile(State, Profile)) > limit.exp_scatter_placements_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 45 | `scatter.max_members(stored_profile(State, Profile)) > limit.exp_scatter_members_max` | `err:export.resource_limit` | `REQ-EXP-006` |
| 46 | `output.total_bytes(stored_profile(State, Profile)) > limit.exp_package_bytes_max` | `err:export.package_too_large` | `REQ-EXP-006` |
| 47 | `true` | `ok(State, compile.result(export.request_hash(State, Profile)), [Job(compile, export.request_hash(State, Profile), IncludeUnaccepted)])` | `REQ-EXP-001`, `REQ-EXP-002` |

Every `stored_profile(State, Profile)` of the table is the stored profile, which the compile re-validates (step 1); `Profile` and `IncludeUnaccepted` are the payload fields. Rows 2 to 15 are the rules of the validation table of `type:ExportProfile`, row 16 is step 2, rows 17 and 18 are steps 2a and of the command validation, rows 19 to 46 are the steps 3 to 6 of section 4.1 that the Errors field lists, and row 47 is the request of step 7 of the job form. Row 1 of the validation table (`name`) is not a row: `err:export.name_invalid` is not in the Errors field of this command, and a stored name is not re-checked, because a stored name is valid by `REQ-EXP-004`. Each limit of rows 39 to 46 is checked as soon as its measure is known (`REQ-EXP-006`): the measures are known after the assembly of step 6 and before the encoding of the file they bound, so no file is encoded past a limit that its measure already exceeds.

Helper atoms of the table (each a predicate of the cited text; the profile helpers of `cmd:export.profile_create` apply here unchanged). `profile.target_rule_failed(V)` includes the material index check `1..=limit.exp_material_index_max` of a `MaterialMask` target, whose error is `err:export.target_invalid` with reason `material_index`. `request.values_mismatch(V)`: the resolved values differ from `request.sources` in count, order or canonical hash (step 2). `profile.has_unaccepted_asset(S, V)`: an asset source of `V` whose root node has an acceptance state other than `Accepted`, `Draft` when the component is absent (step 2a). `profile.schema_unsupported(V)`: `runtime` is `Some` and its `format_version` is not `{1, 0}`, the only version the exporter writes (runtime-format.md section 7.1). `atlas.overflow(V)`, `atlas.input_side_exceeds(V)` and `atlas.option_out_of_range(V)` are the conditions of atlas-sheet.md section 2.8 and its option rules. `sprite.would_drop_data(S, V)`: an ASE sprite of a `Png`, `LayeredPng`, `Gif`, `Apng`, `Atlas` or `Palette` source holds Eidovra-only data and ASE refuses it with `allow_drop = false` (ADR-0490). `rig.skeleton_violation(V)`, `rig.clip_violation(V)` and `rig.scene_violation(V)` are the rules of rig-physics-scene.md sections 2, 7 and 8; `rig.skin_violation(V)` is INV-EXP-003; `rig.mesh_violation(V)` is the GEO bounds and deformable rules. `rig.collider_unencodable(V)` and `rig.constraint_unencodable(V)`: a PHY collider or constraint kind has no ERF encoding. `package.value_not_finite(V)`: a NaN or infinite value is written (section 6.1, rule 3). `profile.material_unresolved(S, V)`: a material name does not resolve in the project library (section 4). `package.not_self_contained(V)`, `generated.unavailable(S, V)` and `generated.unsupported(S, V)`: the conditions of runtime-format.md and generated-sources.md named by their codes. `encode.internal_failure(V)`: an encoder returns an internal failure; row 36 is an internal-invariant guard that valid input does not reach (the Rust encoders return the code for such a failure). `output.path_rule_failed(V)` is a path rule of sections 4 and 5; `output.path_bytes(V)` and `output.max_segment_bytes(V)` are the byte lengths of section 7. `output.names_collide(V)`: two outputs share a path case-insensitively (step 4). `output.file_count(V)`, `output.max_file_bytes(V)`, `output.manifest_bytes(V)`, `output.max_frames(V)`, `output.max_image_pixels(V)` and `output.total_bytes(V)` are the measures of section 7, counted before encoding where possible. `scatter.max_placements(V)` and `scatter.max_members(V)` are the measures of section 7 for scatter rules. `compile.result(H)` is `{ request_hash: H }`. `export.request_hash(S, P)` is the `ContentHash` of the `ExportRequest` of section 3. The head `Job(compile, H, I)` is the flattened `JobRequest` of `JobKind::Compile` (section 4.2): `H` is the request hash, which names the `CompileInput` value of the profile, and `I` is `IncludeUnaccepted` (flattening of D12).

### cmd:export.write — Write a compiled package to a destination

- **Satisfies:** REQ-EXP-003, REQ-EXP-006
- **Gating:** REQ-EXP-003, REQ-EXP-006, REQ-EXP-007, REQ-EXP-008
- **Limits:** none
- **Payload:** `{ request_hash: ContentHash, destination: ExportDestination, overwrite: bool }`. There is no `document` field
  (ruling R3.6): the command addresses a compiled package by its content hash, and the package is output outside the project
  store (see Undo). It addresses no document content, so R3.6 does not apply.

```rust
pub enum ExportDestination {
    /// A directory chosen through PLAT's file dialog; the token is PLAT's `FileToken` (platforms/types.md).
    Directory { pick: FileToken },
    /// A named folder in the browser's origin-private storage. Storage is PER's (`persistence/store-api.md`); the request is
    /// `Effect::Store` (section 8, browser route).
    BrowserStorage { folder: StoreFolderName },
}
```

  `StoreFolderName` is a `SmolStr` that matches the store name rule `[a-z0-9._-]{1,128}` (`persistence/store-requests-io.md`
  section 1). The rule is a property of the value, so the image of the type is its text:

  ```rust
  pub struct StoreFolderName(SmolStr);   // matches [a-z0-9._-]{1,128}
  ```

  A `folder` outside the rule is `err:export.path_invalid`  section 1). A `folder` outside the rule is `err:export.path_invalid` (details `path` = the folder, `rule` = `folder_name`) before any
  effect is requested, so `err:store.location_invalid` never reaches the caller.

- **Result:** `{ request_hash, files_written: u32, bytes_written: u64, atomic: bool }` after the effect result. `atomic` is
  `true` for the native host and `false` for the browser (write protocol below).
- **Effects:** eff:WriteFiles, eff:Store (one of two routes, chosen by the destination variant).
  - `Directory`: `Effect::WriteFiles(FileWriteRequest)` (ADR-0126 and rulings R2.6; `FileWriteRequest` is PLAT's type,
    DEF-PLAT-R1-001). The payload carries the `FileToken` of the destination, `overwrite`, and every file of the package with
    its relative path, bytes and SHA-256. `FileWriteRequest` carries a directory `FileToken` only, so it never carries a
    `BrowserStorage` write.
  - `BrowserStorage`: `Effect::Store(StoreRequest::WriteFolder { folder, files, overwrite, purpose })` (PER's storage path, the
    `store-api.md` `StoreRequest` family; PER type `WriteFolder`, `persistence/store-api.md` section 3). The payload is exactly the PER
    `WriteFolder` fields: `folder`, `files` (the package files as PER `StoreFile`: relative path, bytes, SHA-256), `overwrite` and
    `purpose`. `purpose` is `StorePurpose::FolderWrite { folder }` with the same `folder` value (PER `StorePurpose`, `store-api.md`);
    EXP uses no other purpose for export writes. The payload holds no `FileToken`. PER defines that variant (`persistence/store-requests-io.md` section 1).
  Mapping of store results on the `BrowserStorage` route (`persistence/store-requests-io.md` section 1): `err:store.target_exists` is
  `err:export.destination_exists` (details `path` = the folder); `err:store.write_failed` is `err:export.write_failed` (details `path`
  from the store details, `os_code` = 0 because the browser reports no OS code); `err:store.write_partial` is
  `err:export.write_partial` (details `written` and `failed` unchanged); `err:store.corrupt` is `err:export.encode_failed` (details
  `target` = the package, `stage` = `write_verify`). `FolderWritten` gives `{ files_written, bytes_written, atomic: false }`.
  The destination is checked against the SEC filesystem scope before either effect is requested; a refused destination fails
  with `err:permission.path_refused` and no effect is requested (ruling R7.3).
- **Write protocol, native host (atomic).** The adapter writes into a staging folder named `.<leaf>.eidtmp-<request_hash_prefix>`
  inside the destination, verifies every file's SHA-256 after writing, then renames the staging folder to the final name. If the
  final name exists and `overwrite` is false, the command fails before any write. If `overwrite` is true, the existing folder is
  renamed aside, then removed after the rename succeeds. On any failure the staging folder is removed and the destination is left
  as it was.
- **Write protocol, browser (per file, not set-atomic).** The browser has no directory rename: the Origin Private File System and
  the File System Access API move single files only, and `createWritable()` commits each file on `close()` (so one file is never
  half-written). The adapter therefore writes into the final folder, in the order of the package's sorted `files`:
  1. if the folder exists and `overwrite` is false, fail with `err:export.destination_exists` before any write;
  2. create the folder if absent; for each file, write it through `createWritable()`, `close()`, read it back and verify its
     SHA-256 before the next file;
  3. on the first failure, remove the entries this command created (files and a folder it created) and report the outcome:
     if every removal succeeds the destination is unchanged and the error is the file's code (`err:export.write_failed`);
     if any removal fails, the adapter returns `err:export.write_partial` (details `written`, the paths that remain, and
     `failed`, the path that failed) and the result is not atomic.
  With `overwrite` true, a file that was replaced before the failure is not restored; that case is always reported as
  `err:export.write_partial` with the replaced paths in `written`.
  The UI reports the `atomic` flag and any `write_partial` state to the user (frontend/workspaces, REQ-UI-764 on the browser host).
- **Errors:** `err:export.package_not_compiled`, `err:export.path_invalid` (a `BrowserStorage` folder outside the store name rule), `err:export.encode_failed` (a store `corrupt` result), `err:export.destination_exists`, `err:permission.path_refused` (the
  destination is refused by the SEC filesystem scope; SEC `capabilities.md`, ruling R7.3), `err:export.write_failed`
  (details: `path`, `os_code`), `err:export.write_partial` (details: `written`, `failed`), `err:export.validation_failed`
  (the package does not pass its validator, runtime-format.md section 10).
- **Undo:** none. Files written outside the project are not part of history; the command result says so.
- **Surfaces:** `ui:menu.file.export_as`, `ui:control.export_settings.write` (the Write control), MCP `export_write`, CLI `eidovra export write`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ package.compiled(State, RequestHash)` | `err:export.package_not_compiled` | `REQ-EXP-007` |
| 2 | `folder_route(Destination) and \+ store_folder_name_ok(Destination)` | `err:export.path_invalid` | `REQ-EXP-003` |
| 3 | `\+ destination_in_scope(State, Destination)` | `err:permission.path_refused` | `REQ-MCP-030` |
| 4 | `\+ package.validates(State, RequestHash)` | `err:export.validation_failed` | `REQ-EXP-007` |
| 5 | `Overwrite == false and destination_exists(State, Destination)` | `err:export.destination_exists` | `REQ-EXP-003` |
| 6 | `effect.result(write.effect_of(State, RequestHash, Destination)) == write_failed` | `err:export.write_failed` | `REQ-EXP-003` |
| 7 | `effect.result(write.effect_of(State, RequestHash, Destination)) == write_partial` | `err:export.write_partial` | `REQ-EXP-003` |
| 8 | `effect.result(write.effect_of(State, RequestHash, Destination)) == store_target_exists` | `err:export.destination_exists` | `REQ-EXP-003` |
| 9 | `effect.result(write.effect_of(State, RequestHash, Destination)) == store_corrupt` | `err:export.encode_failed` | `REQ-EXP-007` |
| 10 | `destination_is_directory(Destination)` | `ok(State, write.result(RequestHash, write.effect_of(State, RequestHash, Destination)), [WriteFiles(RequestHash, Destination, Overwrite)])` | `REQ-EXP-003` |
| 11 | `true` | `ok(State, write.result(RequestHash, write.effect_of(State, RequestHash, Destination)), [Store(write_folder, RequestHash, Destination, Overwrite)])` | `REQ-EXP-003`, `REQ-EXP-008` |

`RequestHash`, `Destination` and `Overwrite` are the payload fields, and `write.effect_of(State, RequestHash, Destination)` is the effect that row 10 or row 11 issues for that write. Rows 1 to 5 are the checks before any effect, in the order the text states them: the folder name of the browser route before the scope check, and the destination check before either effect. Rows 6 to 9 read the result of the effect of row 10 or row 11, which exists only after that effect has run; the handler of the effect result (`cmd:effect.result`) evaluates them when the write completes, and they are listed here so that each code of `Errors` has a row. The success rows return `write.result(RequestHash, Effect)` as the `{ request_hash, files_written, bytes_written, atomic }` of the effect result, and the undo of the write is none (the files are outside the project).

Helper atoms of the table. `package.compiled(S, H)`: a package exists for the request hash `H` (`qry:export.package`). `folder_route(D)`: `D` is the `BrowserStorage` variant. `store_folder_name_ok(D)`: the folder of `D` matches `[a-z0-9._-]{1,128}` (persistence/store-requests-io.md section 1). `destination_in_scope(S, D)`: `D` is inside the SEC filesystem scope (ruling R7.3; the export directory of REQ-MCP-030 for agent sessions). `package.validates(S, H)`: the package of `H` passes its validator (runtime-format.md section 10). `destination_exists(S, D)`: the final folder of `D` exists. `destination_is_directory(D)`: `D` is the `Directory` variant. `effect.result(E)`: the result of the effect `E`, with the mapping of section 8 (`store.target_exists` gives `err:export.destination_exists`, `store.write_failed` gives `err:export.write_failed`, `store.write_partial` gives `err:export.write_partial`, `store.corrupt` gives `err:export.encode_failed`). The heads `WriteFiles(H, D, O)` and `Store(write_folder, H, D, O)` are the flattened requests of section 8: the bytes and files of the package of `H` are the value that the effect carries, and `D` is the `FileToken` or the folder name, `O` is `overwrite` (flattening of D12).

## 9. Queries

### type:ExportQuery — Payload enum of the `export` namespace

- **Owner:** EXP

One variant per `qry:export.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ExportQuery {
    ProfileList { document: Option<Id<Document>> },
    ProfileGet { id: Id<ExportProfile> },
    Package { request_hash: ContentHash },
    ValidatePackage { request_hash: ContentHash },
}
```

### qry:export.profile_list — List export profiles

- **Satisfies:** REQ-EXP-004
- **Gating:** REQ-EXP-004
- **Limits:** none
- **Parameters:** `{ document: Option<Id<Document>> }`. `None` lists project-level profiles only.
- **Result:** `Vec<ExportProfileSummary { id, name, target_count, source_count }>`, sorted by `name`.
- **Errors:** `err:export.document_not_found`.
- **Surfaces:** `ui:control.export_settings.profiles` (the profiles list), MCP `export_profile_list`, CLI `eidovra export profile list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `document_given(Document) and \+ document.exists(State, option.value(Document))` | `err:export.document_not_found` | `REQ-EXP-004` |
| 2 | `true` | `ok(profile.summaries(State, Document))` | `REQ-EXP-004` |

`document_given(D)` is true when the payload field `document` is `Some`. `profile.summaries(S, D)` is the list of `ExportProfileSummary` of the project-level profiles when `D` is `None()`, and of the profiles of document `D` otherwise, sorted by `name`.

### qry:export.profile_get — Read one export profile

- **Satisfies:** REQ-EXP-004
- **Gating:** REQ-EXP-004
- **Limits:** none
- **Parameters:** `{ id: Id<ExportProfile> }`.
- **Result:** `ExportProfile`.
- **Errors:** `err:export.profile_not_found`.
- **Surfaces:** `ui:control.export_settings.targets` (the targets section), MCP `export_profile_get`, CLI `eidovra export profile get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ profile.exists(State, Id)` | `err:export.profile_not_found` | `REQ-EXP-004` |
| 2 | `true` | `ok(stored_profile(State, Id))` | `REQ-EXP-004` |

### qry:export.package — Read a compiled package's manifest

- **Satisfies:** REQ-EXP-002, REQ-EXP-007
- **Gating:** REQ-EXP-002, REQ-EXP-007
- **Limits:** none
- **Parameters:** `{ request_hash: ContentHash }`.
- **Result:** `{ manifest: ExportManifest, diagnostics: Vec<ExportDiagnostic> }`. File bytes are not returned;
  they are read through the derived store by the boundary when writing.
- **Errors:** `err:export.package_not_compiled`.
- **Surfaces:** `ui:control.export_settings.package` (the package section), MCP `export_package`, CLI `eidovra export package show`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ package.compiled(State, RequestHash)` | `err:export.package_not_compiled` | `REQ-EXP-002` |
| 2 | `true` | `ok(package.manifest_view(State, RequestHash))` | `REQ-EXP-007` |

`package.manifest_view(S, H)` is the `ExportManifest` of the package of `H` with its `diagnostics` (an empty vector when there are none); the file bytes are not part of it.

### qry:export.validate_package — Validate a compiled package

- **Satisfies:** REQ-EXP-007
- **Gating:** REQ-EXP-007
- **Limits:** none
- **Parameters:** `{ request_hash: ContentHash }`.
- **Result:** `ValidationReport` (runtime-format.md section 10) for runtime packages; for other packages, the
  byte-level checks of section 6 (`sha256` and length of every file).
- **Errors:** `err:export.package_not_compiled`.
- **Surfaces:** `ui:control.export_settings.validate` (the validate control), MCP `export_validate_package`, CLI `eidovra export validate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ package.compiled(State, RequestHash)` | `err:export.package_not_compiled` | `REQ-EXP-007` |
| 2 | `true` | `ok(package.validation_report(State, RequestHash))` | `REQ-EXP-007` |

`package.validation_report(S, H)` is the `ValidationReport` of runtime-format.md section 10 for a runtime package, and for any other package the byte-level checks of section 6 (`sha256` and length of every file). A failing check is a fact of the report, not an error of the command.

## 10. Errors

Every code below is defined here, in the `export` namespace (contracts §16). Encoders add the codes of
their own sections (listed there). `ExportError` is a typed enum with one variant per code; each variant
carries the details named in the code table.

| Code | Meaning | Details |
|---|---|---|
| `err:export.profile_not_found` | No profile with the id | `id` |
| `err:export.profile_invalid` | A profile rule of section 2 failed | `rule` |
| `err:export.name_invalid` | `ExportName` regex failed | `value` |
| `err:export.name_taken` | Another profile in scope has the name | `name` |
| `err:export.target_invalid` | A target rule failed | `index`, `reason` |
| `err:export.source_not_found` | A source id does not resolve | `kind`, `id` |
| `err:export.binding_not_found` | A render binding id does not resolve | `id` |
| `err:export.channel_not_rendered` | Binding output lacks the channel | `binding`, `channel` |
| `err:export.frames_empty` | Frame selection is empty | `index` |
| `err:export.atlas_overflow` | No candidate of the first 4,096 in the size search packs (atlas-sheet.md section 2.8) | `max_side`, `required_area` |
| `err:export.atlas_input_too_large` | One input exceeds the maximum side | `input`, `side` |
| `err:export.atlas_option_invalid` | Packer option outside its range | `option`, `value` |
| `err:export.encode_failed` | An encoder returned an internal failure | `target`, `stage` |
| `err:export.name_collision` | Two outputs share a path (case-insensitively) | `path` |
| `err:export.path_invalid` | Path rule of section 4 failed | `path`, `rule` |
| `err:export.value_not_finite` | NaN or infinity in an exported value | `field` |
| `err:export.resource_limit` | A limit of section 7 was exceeded | `limit`, `value`, `max` |
| `err:export.package_too_large` | Package bytes exceed 256 MiB | `bytes` |
| `err:export.package_not_compiled` | No package for the request hash | `request_hash` |
| `err:export.destination_exists` | Final folder exists and `overwrite` is false | `path` |
| `err:export.write_failed` | Adapter reported a write error | `path`, `os_code` |
| `err:export.write_partial` | Browser write failed and some written files could not be removed, or an overwrite replaced files that cannot be restored (section 8, browser protocol) | `written`, `failed` |
| `err:export.validation_failed` | Package failed runtime validation before write | `issues` |
| `err:export.document_not_found` | Document id for a profile list does not resolve | `id` |
| `err:export.skeleton_invalid` | Skeleton violates a rule of rig-physics-scene.md section 2 | `rule`, `bone` |
| `err:export.skin_invalid` | Skin weights violate INV-EXP-003 | `vertex`, `reason` |
| `err:export.mesh_invalid` | Mesh violates GEO bounds or deformable rules | `part`, `reason` |
| `err:export.clip_invalid` | Clip violates rig-physics-scene.md section 7 | `clip`, `reason` |
| `err:export.scene_invalid` | Scene violates rig-physics-scene.md section 8 | `scene`, `reason` |
| `err:export.collider_unsupported` | A PHY collider kind has no ERF encoding | `kind` |
| `err:export.constraint_unsupported` | A PHY constraint kind has no ERF encoding | `kind` |
| `err:export.schema_unsupported` | `ErfOptions.format_version` is not a version this exporter writes (`cmd:export.compile` validation; AC-EXP-036.2) | `requested`, `supported` |
| `err:export.unaccepted_source` | A source is not accepted and the request lacks `export.unaccepted` | `kind`, `id` |
| `err:export.material_unresolved` | A material name does not resolve in the project library (section 4) | `name`, `path` |
| `err:export.package_not_self_contained` | A native package root references a project library entry, which a native package does not carry (ADR-0766) | `root`, `reference` |
| `err:export.generated_unavailable` | A generator source has no stored output (`NotRun`, `Pending` or `Failed`; generated-sources.md section 2) | `instance`, `status` |
| `err:export.generated_unsupported` | A generated part body has no ERF representation (`Curve`, `Raster`; generated-sources.md section 2) | `instance`, `part`, `kind` |

## 11. Edge cases, invariants, requirements and tests

Sections 11 to 17 (edge cases, invariants, requirements with acceptance criteria, testing requirements,
platform and security notes, criteria summary and references) are in `compile-requirements.md`.
