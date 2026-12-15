# Interfaces of the EXP area

Owner: EXP. This file lists what EXP needs from other owners (Consumes), what EXP provides (Provides), and where
`architecture/contracts.md` or another owner's specification disagrees with a decision of this area (Contract issues).
Each identifier named here is defined only by its owner. Where a need is not yet met, the owner adds it; EXP does not
define it.

## Consumes

| Owner | Identifier | What EXP needs |
|---|---|---|
| ARCH | `Effect` enum, `Effect::Job`, `JobRequest`, `JobKind::Compile` (`architecture/effects-jobs.md` §3.2) | Compile job; input and output as canonical bytes |
| ARCH | `JobDef`, `Step`, `Progress`, `JobState`, `JOB_STEP_BUDGET_UNITS` | Step protocol of compile-pipeline.md §4.2 |
| ARCH | `ExecutionMode::DryRun`, `EffectDescription` | Dry-run of `cmd:export.compile` |
| ARCH | `Command::EffectResult` | Records the package hash of a completed compile in the derived store |
| ARCH | `DiagnosticSeverity` (`Error`, `Warning`, `Info`) | `ExportDiagnostic`, `ValidationIssue` |
| ARCH | `CommandError`, `CommandEnvelope`, `Precondition` (contracts §4, §16) | Error and envelope semantics of every EXP command |
| ARCH | `Command::Export(ExportCommand)` routing (`architecture/commands.md` §1) | Command variant for the `export` namespace |
| DATA | `Id<T>`, prefix `exp_` for `ExportProfile` (`data-model/prefixes.md`), `IdKind` | Profile ids |
| DATA | `ContentHash` (BLAKE3-256), `ContentHash::of`, canonical encoding (`data-model/serialization.md` §2, §4, §6) | Request hashes, native object names, JSON form of profiles |
| DATA | `ObjectKind::Document` (3), object kinds `PixelTile` (18), `Sprite` (20) and `CelBuffer` (22) of the DATA object-kind registry (`serialization.md` section 4; kind 4 is never assigned, ADR-0211), `ObjectEnvelope`, `ObjectHeader` | Native package objects |
| DATA | `SchemaVersion`, `CURRENT_SCHEMA` (`data-model/identity.md` §5) | `NativePackageIndex.minimum_schema` |
| DATA | `Asset`, `Document`, `Project`, `Component::ExportMeta` and `ComponentKey::ExportMeta` (`data-model/components.md`) | Sources and the ExportMeta component; the ExportMeta payload type is EXP's (`compile-pipeline.md` §2) |
| DATA | `Document::export_profiles`, `Project::export_profiles`, INV-DATA-013 (disjoint ids) | Profile storage |
| DATA | `DeletionPolicy`, `IdRemap`, `validate.asset`, `err:validate.reference_dangling` (`data-model/errors.md` §2, `references.md`, `validation.md`) | Native package reference rules; profiles referencing deleted sources |
| DATA | `err:validate.decode_failed` and decoder rules | Native package load |
| ASE | `Sprite`, `Frame`, `Layer`, `LayerKind`, `Cel`, `Tag`, `Slice`, `Palette` reference (`editor/pixel-editor/structure/`) | Sprite targets, frame and layer selection, tags and slices |
| ASE | `FrameSelection`, `LayerSelection`, `AnimationDirection`, `ImageExportOptions`, `ScaleFactor` (`editor/pixel-editor/formats/png-gif.md` §6) | Target selections, animation direction |
| ASE | `qry:sprite.encode` with format `Gif` and format `Png`, `err:sprite.export_colour_mode_unsupported`, `gif.loop` sprite property | GIF encoding and colour-mode rule |
| ASE | Filename tokens of `editor/pixel-editor/sheets/` §7 | Sheet frame keys (atlas-sheet.md §5.1). ASE's `sheets/index.md` §2.4 must replace its `Packed` placement by a reference to atlas-sheet.md §2 (ADR-0760, Contract issue 3) |
| ASE | `qry:sprite.encode` with `allow_drop` (ADR-0490) and the `reference` layer flag (ADR-0461) | Compile sets `allow_drop = false` always; reference layers removed from every `LayerSelection` by EXP (compile-pipeline.md §4.1, raster-maps.md §4) |
| ASE | Tag `direction` values `forward`, `reverse`, `pingpong`, `pingpong_reverse` and tag `repeat` (ADR-0463, ADR-0496) | `TagDecl.direction`, `TagDecl.repeat`, frameTags keys (atlas-sheet.md §5.1) |
| ART | `Material` flat colour as RGBA8 (`rendering/art-direction/materials-patterns.md`) | `MaterialRefDecl.colour` (rig-physics-scene.md §3, ADR-0764). ART must state the colour of every material |
| ENV | `Biome` name and index order of a scene (`environments/`) | `SceneDecl.biomes` and `TerrainDecl.biomes` (rig-physics-scene.md §8) |
| ANI | `AnimCurve` Bezier segments with `(time_us, value)` handles (`animation/curves.md` §2); the rule that Bezier is not allowed on quaternions | Export of `Bezier` channels (rig-physics-scene.md §7.2, ADR-0767); the rotation rule of `DEF-ANI-R1-001` must be decided by ANI |
| SEC | Capability `export.unaccepted` (acceptance gate of compile-pipeline.md §2a) | `cmd:export.compile` and `err:export.unaccepted_source` |
| DATA | Project library entries (palette, material, brush, generator definition) and the reference closure of documents (`data-model/references.md`) | Native package closure and `err:export.package_not_self_contained` (runtime-format.md §9, ADR-0766) |
| ASE | Frame durations in milliseconds (`type:Frame`) | `FrameDecl.duration_ms`, APNG delays |
| RAS | `Rgba8`, `Gray8`, `PaletteIndex`, `Palette`, `PixelBuffer`, `RasterRect` (`raster/colour-modes.md`, `pixel-buffer.md`) | Encoder inputs and texture contents |
| RAS | `composite` of visible layers, `BlendMode` names (`raster/compositing.md`, `blend-modes.md`) | Composite frames, layer blend names |
| RAS | `RasterMask::contains` (logical value; RAS defines no byte form, `raster/fill-and-masks.md` §6) | Collision mask packing (raster-maps.md §8); MSB-first bytes are EXP's (Contract issue 5, resolved) |
| RAS | `palette_from_rgba`, `palette_to_rgba` (`raster/palette-formats.md` §8.6) | Palette import and export |
| REN | `RenderBinding`, `RenderBindingValue`, `FrameRange`, `Camera`, `ZoomLevel` (`rendering/camera.md`) | Binding sources and zoom for channel exports |
| REN | `RenderOutput`, `DepthImage` (`u32` depth codes), `NO_DEPTH` = 0, `DEPTH_QUANTUM` (`rendering/pipeline.md` §6; `rasterization.md` §1.2; ADR-0432) | Depth, part, material and normal payloads |
| REN | `ChannelSet`, `RenderOutputSpec.channels` (`rendering/pipeline.md` §2) | Channel availability rule (`err:export.channel_not_rendered`) |
| REN | `render_canonical(&RenderRequest, &RenderInputs)` (`rendering/_interfaces.md`) | Producing outputs for binding inputs |
| REN | `Projection`, `ProjectionFamily`, `pixels_per_metre` (`rendering/projection.md` §1–§2) | `ProjectionDecl` values |
| REN | Winner normal space: world space (REQ-REN-025, ruling R5.6), octahedral code (`rendering/rasterization.md` §4.3) | Normal map encoding (raster-maps.md §6). Confirmed by REN (Contract issue 6, resolved) |
| REN | Surface texture of a part: `RenderMode::PartSurface` (`rendering/composition.md` §3; ruling R5.7) | `MeshDecl.texture` production (engine-interop.md §4.6). Specified by REN (Contract issue 7, resolved) |
| ART | `ArtDirection.pixels_per_metre` (default `16.0`, contracts §7.1), `Material` name and index (`rendering/art-direction/materials-patterns.md`) | ERF units; material tables |
| GEO | `Mesh3` (`parts`, `corner_uv`, counts, winding), `MAX_MESH_VERTICES`, `MAX_MESH_TRIANGLES`, `Transform` (TRS order), `Aabb3`, `SurfaceParam`, `Vec3`, `Quat` (`geometry/mesh3.md`, `vectors-transform.md`, `surface.md`) | Mesh export, transforms, bounds, surfaces |
| RIG | `Skeleton`, `Bone`, `BoneId`, `JointLimit` (radians, R6.8; EXP copies them unchanged, Contract issue 8), `SkinWeights`, `IkChain`, `IkTarget`, `PoleTarget`, `Socket`, `ContactPoint`, `Pose` (`rigging/`, not yet written). The export weight representation is EXP's (ADR-0765), which supersedes the export part of ADR-0558 | rig-physics-scene.md §3–§6 and §4.4 |
| PHY | `PhysicsBody`, `ColliderShape` (kinds `Sphere`, `Capsule`, `Box`, `Cylinder`, `Prism`, `Ellipsoid`, `ConvexHull`, `Plane`, `Heightfield`) with `ColliderRole` (`Solid`, `Trigger`) (`physics/colliders.md` sections 1 and 9; encodings in ADR-0772), `ConstraintKind` (kinds `Distance`, `Spring`, `Ball`, `Hinge`, `ConeTwist`, `Anchor`, `AngularLimit`, `Bending`, `Dihedral`; `physics/constraints.md` section 1), `PhysicalMaterial`, `SimRecording` with step rate (`physics/`, not yet written) | rig-physics-scene.md §9; deform tracks §7.3 |
| ANI | `Clip`, `Channel`, `ChannelTarget`, `Keyframe`, `AnimCurve` with interpolation kinds `Step`, `Linear`, `Bezier`, `AnimEvent`, `TimeUs` (`animation/`, not yet written), loop modes `Once`, `Loop`, `PingPong` | rig-physics-scene.md §7; engine-interop.md §6. ANI must name these exactly (Contract issue 9) |
| ENV | `Scene`, `SceneObject`, `LayerPartition` (`bands`, `DepthBand.name`; EXP derives `depth_order` as the band index), `Terrain` (`cols`, `rows`, `cell`, `origin`, heights), `Biome` index (`environments/`, not yet written) | rig-physics-scene.md §8 |
| ENV | `ScatterRule`, `ScatterPlacement`, `ObjectContent::Generated`, `ExportPlan` flags `composition_exact` and `composition_flattened` (`environments/scatter.md`, `model-scene.md`, `depth-render.md` §5.3) | generated-sources.md §3; compile-pipeline.md §4.1 step 2b; `ExportManifest.scene_targets` |
| SYN | `GeneratorInstance`, `InstanceStatus`, the stored `parts` output (`synthesis/instances-and-versioning.md`, `commands.md`, `generated-parts.md`) | generated-sources.md §2 |
| PER | Revisions, undo of profile commands (`persistence/`) | Undo of `cmd:export.profile_create`, `cmd:export.profile_update` and `cmd:export.profile_delete` |
| PER | `StoreRequest` and the derived store keyed by request hash (`contracts` §3, §15) | Storing `CompiledPackage` values under `request_hash` |
| PLAT | `FileToken` and `FilePickOutput` for destinations (`platforms/types.md`, `FilePickRequest` in effects-jobs §1.1) | `ExportDestination::Directory` (compile-pipeline.md §8) |
| PER | `StoreRequest::WriteFolder` for named browser folders (DEF-PER-R3-480); PLAT: native write adapter; OS error mapping to `err:export.write_failed` | `ExportDestination::BrowserStorage`, write protocol (compile-pipeline.md §8) |
| PLAT | `FileWriteRequest` payload and its adapter (new; see Contract issue 1) | `Effect::WriteFiles` |
| SEC | Capability `export.write` and grant evaluation (`security/`) | `cmd:export.write` gating (compile-pipeline.md §15) |
| VER | Golden image and digest handling, conformance manifest location | `reference-consumer.md` §4 |
| PERF | Budget values for the compile job, derived-store eviction for packages | compile-pipeline.md §7 and §4.2 |
| UI | The export panel's surfaces, `ui:menu.file.export`, `ui:menu.file.export_as`, `ui:menu.file.export_profile_new`, `ui:shortcut.export.compile` | Surfaces named in command definitions |
| MCP | Generated tool names from `cmd:` and `qry:` (ADR-0010) | `export_profile_create`, `export_compile`, `export_write`, and the others |
| AUTO | CLI command forms `eidovra export ...` | Surfaces named in command definitions |

### Composition warning key (ENV request DEF-EXP-R2-614, adopted)

EXP reports the `composition_inexact` warning when `ExportPlan.composition_flattened` is `false`, one per scene target, with `keys` equal to
`ExportPlan.straddling` (possibly empty) and `target_index` of the target (compile-pipeline.md section 4 and section 4.1 step 2b; ADR-0775
item 3; AC-EXP-007.2). The warning is never raised when `composition_flattened` is `true`. `ExportManifest.scene_targets` carries
`composition_exact` and `composition_flattened` per scene target. ENV needs no further change.

### Export source reference rows (ADR-0778)

DATA declares rows for `ExportSources.sprites`, `clips`, `generators` and `scatters` in `data-model/references.md` with the policy of
ADR-0778 (project scope, `Reject`, `Keep`, `Keep; must resolve`).

### Undefined identifiers needed from other areas

Referenced by EXP and not yet defined by their owners (`specval --area EXP` reports them; EXP cannot define them):

| Identifier | Used in | Owner to define |
|---|---|---|
| The menu entries File > Export (`ui:menu.file.export`), Export As (`ui:menu.file.export_as`) and New Export Profile (`ui:menu.file.export_profile_new`) and the shortcut `ui:shortcut.export.compile` | compile-pipeline.md section 8 and 16; this file, Consumes | UI: defined in `frontend/application-shell/menus-file-edit-view-image-layer-select.md` (the shell owns those rows; EXP only references them) |
| FileWriteRequest (payload of `Effect::WriteFiles`, PLAT-owned; written without an identifier prefix because PLAT has not defined it) | compile-pipeline.md section 8; this file, Consumes PLAT | PLAT (DEF-PLAT-R1-001 is open; EXP defines nothing for it) |

## Provides

| To | Identifier | What EXP provides |
|---|---|---|
| DATA | `type:ExportMeta` (component payload), `type:ExportProfile` (`exp_`), `type:ExportName`, `type:ExportTag` | Payload and profile types |
| DATA, PER | `type:ExportProfile` canonical form | Stored in `Project::export_profiles` and `Document::export_profiles` |
| ASE | `encode_png`, `decode_png` on `PngImage` (raster-maps.md §2) | PNG byte codec used by `qry:sprite.encode` for Png |
| RAS | `decode_png` output for `palette_from_rgba` | Palette import from PNG |
| ASE, MCP | The profile commands, `cmd:export.compile`, `cmd:export.write`, `qry:export.*` | Command and query definitions with payload schemas |
| ARCH | `JobKind::Compile` job definition (`compile-pipeline.md` §4.2) | Job steps and work-unit rules |
| PLAT | `FileWriteRequest` requirements (every file with path, bytes, SHA-256; staging and rename protocol) | Write protocol (compile-pipeline.md §8) |
| VER | Conformance corpus, atlas traces, pixel editor sheet fixtures, reference crate (`reference-consumer.md`) | Test inputs and oracles |
| Engine teams and tools | ERF 1.0 specification: `runtime-format.md`, `runtime-schema.md`, `engine-interop.md`, `rig-physics-scene.md` | Engine contract |
| SEC | Capability name `export.write` | Name for grant evaluation |
| UI | Panel and surface list of the export panel | Surfaces used in command `Surfaces` fields |
| PERF | Export sizes and limits (compile-pipeline.md §7, atlas-sheet.md §9, rig-physics-scene.md §15) | Budgets for export work |

## Contract issues

Contract issue 1 status: EXP side specified (compile-pipeline.md §8, per-host write protocol); ARCH's `Effect::WriteFiles` is
ruling R2.6 and ADR-0126, and PLAT's `FileWriteRequest` definition is open (DEF-PLAT-R1-001). Contract issue 3 status: resolved in EXP by ADR-0760 (ASE side open).
Contract issue 4 status: EXP side resolved (raster-maps.md §10, compile-pipeline.md §2), ASE confirmation open.

1. **File writes have no effect in `contracts.md` §5.** EXP writes packages to disk and browser storage, and the domain lifecycle (C7,
   `domain/lifecycle.md`) says the export effect writes them. `Effect` has `Store` (PER, project store only) and `PickFile` (PLAT,
   dialogs), but no variant that writes files outside the project store. Requested: ARCH adds `Effect::WriteFiles(FileWriteRequest)`
   with PLAT owning the FileWriteRequest type (path, bytes, SHA-256 per file, destination token). Until then EXP names the effect
   `Effect::WriteFiles` and the write protocol of compile-pipeline.md §8 is conditional on it. Severity: high.
2. **Two owners specify PNG bytes.** `editor/pixel-editor/formats/png-gif.md` §3 (ASE part D) and `raster-maps.md` §2 (EXP) define
   the same encoder rules, and RAS `palette-formats.md` and ADR-0355 name EXP as the PNG codec owner. Resolution proposed: EXP owns the
   codec; ASE §3.1 and §3.2 become references to `raster-maps.md` §2 with the identical rules. EXP follows the rules as stated, so the
   outputs agree. ASE owner to confirm. Severity: medium.
3. **Sprite sheets are split between ASE and EXP.** `contracts.md` §9.1 gives the `sheet` namespace to ASE; the brief (§16) and the
   export brief put sprite sheets under export. Decided in EXP by ADR-0760: EXP owns the packing, the sheet arrangements and the
   pixel editor-compatible metadata (`AtlasLayout`, `atlas-sheet.md`); ASE's `cmd:sheet.*` commands, if any, build an
   `ExportTarget::Atlas` and call `cmd:export.compile`, and ASE's `sheets/` keeps the editor dialog and the filename tokens. ASE
   owner must replace the `Packed` placement of `editor/pixel-editor/sheets/index.md` §2.4 and ADR-0495 by a reference to
   atlas-sheet.md §2 (ADR-0760 supersedes ADR-0495 for `Packed`). Severity: high.
4. **Two scale representations for sprite export.** ASE's `ImageExportOptions.scale` takes `ScaleFactor(f64)`; REN's `ZoomLevel(u8)`
   (`1..=8`) is the export zoom of canonical output (camera.md §2). EXP's `Png` and `LayeredPng` targets use `ZoomLevel`. Resolution: EXP
   passes `ScaleFactor(z as f64)` to ASE's encoder for GIF and PNG, and both are nearest-neighbour integer copies (exact for integers).
   ASE owner to confirm that integer `ScaleFactor` values are copy-exact. Severity: low.
5. **Collision mask bit order (resolved).** RAS confirms that `RasterMask` has no byte form and that its logical bit order is least
   significant bit first per row word (`raster/fill-and-masks.md` §6; `raster/_interfaces.md` item 8). The MSB-first bytes of
   raster-maps.md §8 are packed by EXP from `RasterMask::contains`. No EXP field depends on the RAS word layout.
6. **Normal space (resolved).** REN states the winner normal in world space (`rendering/rasterization.md` §4.3 and REQ-REN-025;
   ruling R5.6). raster-maps.md §6 decodes to world space; EXP reads no view-space normal. No conversion is made.
7. **Surface textures for articulated parts (resolved).** REN provides `RenderMode::PartSurface` (`rendering/composition.md` §3;
   ruling R5.7). engine-interop.md §4.6 uses it for each textured part; the export driver sets the view's texel counts from the part.
8. **Joint limit units (resolved).** RIG's `JointLimit` is in radians (`rigging/data-structures.md` §3.2; ruling R6.8). EXP copies
   radians unchanged (rig-physics-scene.md §4.1, AC-EXP-041.1); no degree conversion is made.
9. **Owner variant names (resolved by ruling R6.9).** EXP maps the owners' variants and does not dictate them:
   - ANI: the table "Export variant names" of `animation/model.md` is one-to-one and total over ANI's variants
     (`AnimCurve::Constant` to `Step`, `AnimCurve::Linear` to `Linear`, `AnimCurve::Bezier` to `Bezier`; `LoopMode::Once`, `Loop` and
     `PingPong` to the same names). EXP cites that table and renames nothing (rig-physics-scene.md section 7.2).
   - PHY: rig-physics-scene.md section 9 rule 3 gives, for every `ColliderShape` and `ConstraintKind` variant of `physics/colliders.md`
     section 1 and `physics/constraints.md` section 1, either its encoding or the refusal code and `kind` (ADR-0770, ADR-0771, ADR-0772).
   - ENV: the scene object kinds and the biome table are mapped in rig-physics-scene.md section 8.
   - RIG: `JointLimit` is copied in radians (Contract issue 8).
   No owner is asked to define any particular variant name. Severity: resolved.
10. **Derived packages and eviction.** compile-pipeline.md §4 stores packages in the derived store keyed by request hash; PER's
    cache policy and PERF's budget must allow packages up to 256 MiB. PERF to confirm the derived budget covers that
    (`DERIVED_BUDGET_NATIVE` 1 GiB, `DERIVED_BUDGET_BROWSER` 256 MiB in ARCH's list; browser budget equals the package limit). Severity: medium.

11. **Skin weight representation (ADR-0558 in RIG).** ADR-0558 fixes export weights as `u16` summing to 65535 with `u8` bone
    indices, which EXP adopts (ADR-0765). RIG's `rigging/skinning.md` §6 must reference ADR-0765 for the export form. Severity: high.
12. **Joint limit swing range.** EXP restricts swing limits to `[-pi/2, pi/2]` (rig-physics-scene.md §4.1). RIG's `JointLimit` must
    state the same range or EXP's validation rejects it. Severity: medium.
13. **Bezier on rotation (ANI).** EXP rejects `Bezier` on `BoneRotation` channels (ADR-0767), following `animation/curves.md`.
    ANI must confirm that rule or permit it with an export rule for the quaternion keys. Severity: high (DEF-ANI-R1-001).
14. **Material colour (ART).** EXP needs the flat colour of each material as RGBA8 (ADR-0764). If ART does not define one, the
    mesh material rule of rig-physics-scene.md §6 has no source. Severity: high.

## Verification gap (not a contract issue)

The pixel editor CLI documentation confirms the option names (`--data`, `--format json-hash|json-array`, `frameTags`, `slices`) but not
the per-frame keys of the JSON data. atlas-sheet.md §5.1 states the key set as read from the pixel editor writer (`createDataFile` in
`src/app/doc_exporter.cpp`, ADR-0773). Conformance fixture AC-EXP-023.1, generated from captured pixel editor output, is the regression
check against a pinned pixel editor version and gates the release of REQ-EXP-023.

## Additions of the scene slice

**Provides (new).** The loss report and policy (`loss-reports.md`), pipelines and naming conventions (`pipelines.md`), atlas sets with synchronized channels (`multi-atlas.md`), engine sync (`engine-sync.md`), and the scene targets and `scene.json` (`scene-export.md`).

**Consumes (new).** ENV: the resolved scene, tile layers, kit data and the pose function (`environments/`); PER: `NamingConvention`, the dependency graph for affected-stage computation (`persistence/dependency-graph.md`), `ExternalLocation` and the hash job (`persistence/external-changes.md`); ASE: the `ase.` loss categories replacing the `allow_drop` report.

**Contract issues (new).** CI-EXP-S1: appended `ExportTarget` variants `AtlasSet`, `SceneImage`, `SceneSequence`, `SceneSheet`, `SceneData`; `ExportRequest.loss`; `ExportManifest.loss` (ledger Q-EXP-1). CI-EXP-S2: `Project::export_pipelines`, `atlas_sets`, `engine_sync_targets` and the id prefixes `epl`, `ats`, `syn` (CR-EXP-2).
