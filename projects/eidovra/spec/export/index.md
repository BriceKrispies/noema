# Export, asset compilation and engine interoperability (EXP)

Owner: EXP. Identifier range: REQ-EXP-001..999. Command and query namespace: `export`. ADR range: 0750–0799.
Files: `compile-pipeline.md` (profiles, targets, pure compile, write), `compile-requirements.md` (compile requirements, tests), `raster-maps.md` (PNG, layered PNG, animated images,
depth, normal, index buffers, masks, palettes), `atlas-sheet.md` (MaxRects atlases, sheets, metadata), `runtime-format.md`
(Eidovra Runtime Format: layout, coordinates, units, colour, sampling, versioning, native package), `runtime-schema.md`
(JSON Schema of `erf.json`), `rig-physics-scene.md` (sprites, skeletons, skins, meshes, clips, physics, scenes),
`generated-sources.md` (generator instances and scatter rules as runtime sources), `engine-interop.md` (how an engine uses a package), `reference-consumer.md` (reference crate and conformance suite),
`_interfaces.md` (consumes, provides, contract issues).

## 1. Purpose

EXP turns authored values into files. It defines the export profile (what to export and how), the pure compile
function that produces the bytes and a manifest, the write effect that stores them, every output format, and the
Eidovra Runtime Format (ERF) that an independent engine reads. An engine never needs the synthesis application.

## 2. Scope

In scope: export profiles and their commands; the compile job; PNG (first format), layered PNG, GIF and APNG, atlases
and sprite sheets, depth, normal, material index and collision mask buffers, palette files; ERF manifest, payloads and
schema; native editable packages; the engine behaviour for sprites, layers, skeletons, skinning, IK, clips, physics and
scenes; the reference consumer and its conformance suite.

Out of scope: the sprite and palette models (PXL, RAS); rendering of the canonical images (REN); rig, physics, clip and
scene models and their solvers (RIG, PHY, ANI, ENV); persistence of the project (PER); the file dialog and browser storage
adapters (PLAT); MCP and CLI generation (MCP, AUTO).

## 3. Responsibilities

- Validate export profiles and resolve their sources by id.
- Produce `ExportRequest` values whose hash names the output.
- Compile outputs deterministically: same request hash, same bytes.
- Encode PNG and APNG; encode depth, normal, index and mask payloads; pack atlases; write sheet metadata.
- Encode rig, physics and scene metadata from owner values without recomputing them.
- Write packages atomically through `cmd:export.write`.
- Define and check the ERF layout, coordinate conventions, sampling and versioning.

## 4. Explicit non-responsibilities

- EXP does not render canonical images, solve IK or simulate physics. It encodes the owners' values.
- EXP does not change project state. Compilation is a derived computation.
- EXP does not choose engine names or game logic; it exports semantic names as they are.
- EXP does not convert colour spaces of pixels; colour values are exported as stored.
- EXP does not write GIF bytes itself (PXL encodes GIF).

## 5. Dependencies

Consumes (detail in `_interfaces.md`): DATA (identity, canonical encoding, object envelope, references), PXL (sprites, layers,
tags, slices, `FrameSelection`, `LayerSelection`, sprite encoder), RAS (pixel values, compositing, palettes), REN (render
bindings and outputs, projection, `DepthImage`), RIG, PHY, ANI, ENV, GEO, ART, ARCH (jobs, effects), PER (history, store),
PLAT (file dialog, storage), SEC (capabilities), VER (golden corpus), PERF (budgets).

## 6. Data structures

Defined in the files named in the header: `ExportProfile`, `ExportSources`, `ExportTarget`, `AtlasInput`, `ErfOptions`,
`ExportRequest`, `ResolvedSource`, `CompileInput`, `CompiledPackage`, `CompiledFile`, `PackagePath`, `ExportManifest`,
`ManifestEntry`, `ExportDiagnostic`, `PngImage`, `LayersDocument`, `LayerRecord`, `DepthSpec`, `MaskSpec`, `PaletteFormat`,
`AtlasLayout`, `AtlasKind`, `SheetArrangement`, `Placement`, `AtlasEntry`, `AtlasOutput`, `ErfManifest`, `ErfVersion`,
`Conventions`, `Units`, `Integrity`, `BufferDecl`, `TextureDecl`, `SamplingDecl`, `PaletteDecl`, `ProjectionDecl`, `SpriteDecl`,
`FrameDecl`, `LayerRecordDecl`, `SkeletonDecl`, `BoneDecl`, `JointLimitDecl`, `SocketDecl`, `IkChainDecl`, `SkinDecl`,
`MeshDecl`, `ClipDecl`, `ChannelDecl`, `PhysicsDecl`, `BodyDecl`, `ColliderDecl`, `ConstraintDecl`, `SceneDecl`, `TerrainDecl`, `ScatterDecl`, `ScatterMemberDecl`, `GeneratedSourceValue`, `ScatterSourceValue`, `SceneTargetEntry`,
`ValidationReport`, `ValidationIssue`, `NativePackageIndex`, `NativeObjectRef`.

## 7. Public interfaces

| Kind | Identifiers | Defined in |
|---|---|---|
| Commands | `cmd:export.profile_create`, `cmd:export.profile_update`, `cmd:export.profile_delete`, `cmd:export.compile`, `cmd:export.write` | `compile-pipeline.md` section 8 |
| Queries | `qry:export.profile_list`, `qry:export.profile_get`, `qry:export.package`, `qry:export.validate_package` | `compile-pipeline.md` section 9 |
| Pure functions | `compile(&CompileInput) -> Result<CompiledPackage, ExportError>`; `encode_png`, `decode_png`; `pack_atlas`; ERF `load`, `validate` (reference crate) | `compile-pipeline.md` 4.1; `raster-maps.md` 2; `atlas-sheet.md` 2; `reference-consumer.md` 2 |
| Errors | `err:export.*` | `compile-pipeline.md` section 10 |
| Formats | ERF 1.0 manifest, payloads, native package | `runtime-format.md`, `runtime-schema.md` |

MCP tools and CLI forms are generated from the commands and queries (ADR-0010): `export_profile_create`, `export_compile`,
`export_write`, `export_package` and the others; `eidovra export ...` for the CLI. Their names appear in each `Surfaces` field.

## 8. Functional transformations

1. Profile → request: validate, resolve sources, hash (`compile-pipeline.md` section 3).
2. Request → package: the pure compile of section 4 (`compile-pipeline.md`), with per-target encoders.
3. Package → disk: the write protocol (`compile-pipeline.md` section 8).
4. Package → engine state: the load and sampling rules of `reference-consumer.md` and `engine-interop.md`.

## 9. Algorithms

- MaxRects with BSSF placement, fixed split and prune rules, size search over a fixed candidate order (`atlas-sheet.md` section 2).
- PNG filtering by minimum sum of absolute differences with lowest-type tie rule; zlib level 6 (`raster-maps.md` section 2.2).
- Octahedral normal decoding, clamp-to-edge extrusion, nearest-neighbour zoom (`raster-maps.md`, `atlas-sheet.md`).
- Skinning, FABRIK and two-link analytic IK, joint-limit decomposition, clip sampling with Hermite tangents, inertia
  from primitive colliders (`engine-interop.md` sections 4 to 7).

## 10. State transitions

The only state changes of EXP are profile commands (`ExportProfile` value replaced or removed in project state). Compile and write
change derived and external state, not project state. The job lifecycle is ARCH's (`effects-jobs.md`).

| From | Command | To |
|---|---|---|
| no profile | `cmd:export.profile_create` | profile present |
| profile | `cmd:export.profile_update` | profile replaced (or unchanged when equal) |
| profile | `cmd:export.profile_delete` | no profile |
| request | `cmd:export.compile` | `Compile` job; package in derived store on completion |
| package | `cmd:export.write` | files written to destination; project unchanged |

## 11. Mathematical semantics

- Units and spaces: `runtime-format.md` sections 3 and 4 (metres, radians, microseconds; Eidovra convention and the four conversion
  matrices; `metres = pixels / ppm`).
- Projection on the ground plane and its inverse (`runtime-format.md` section 4.2).
- Skinning with inverse bind matrices and normalised weights (`engine-interop.md` section 4).
- Clip sampling and Hermite interpolation (`engine-interop.md` section 6).
- Inertia of primitive colliders and parallel-axis composition (`engine-interop.md` section 7.2).

## 12. Invariants

INV-EXP-001 (compile total and pure), INV-EXP-002 (package paths unique and portable), INV-EXP-003 (skin weights normalised and
bounded), INV-EXP-004 (encoders preserve pixel values), INV-EXP-005 (digests match payloads), INV-EXP-006 (atlas slots disjoint and
inside), INV-EXP-007 (references in range), INV-EXP-008 (bones form a rooted forest with ordered parents).

## 13. Error behaviour

Every error is a typed `ExportError` with a code in the `export` namespace (`compile-pipeline.md` section 10). No path panics on
reachable input. Errors of a command leave project state unchanged (contracts §4). A failed write leaves the destination as it was
(`compile-pipeline.md` section 8).

## 14. Edge cases

Listed in the files: a single-frame `Png` target (`compile-requirements.md` section 11), empty atlas inputs, trimmed-to-empty frames
(`atlas-sheet.md` section 3.1), zero-duration frames (`engine-interop.md` section 2.4), swing at plus or minus 90 degrees
(`engine-interop.md` section 5.3), `d = 0` in the two-link IK (`engine-interop.md` section 5.1), APNG durations above 65535 ms
(`raster-maps.md` section 3).

## 15. Resource constraints

Package, file, manifest, frame, atlas, skeleton, mesh, clip, scene and physics limits are stated where they apply:
`compile-pipeline.md` section 7, `atlas-sheet.md` section 9, `rig-physics-scene.md` section 15. Encoders and loaders check declared
sizes before allocating.

## 16. Platform considerations

- Native and wasm32 produce identical bytes (deterministic deflate at level 6 by a pure-Rust crate; integer packing).
- Writes use the platform adapter (native file system, browser storage) under one write protocol.
- Engines may lack a texture size; they report the limit and do not resample (`atlas-sheet.md` section 10).

## 17. Security considerations

- Destination paths come from PLAT tokens, never raw agent strings.
- Package content is untrusted on load; the loader validates paths, digests, lengths and references first.
- Packages contain no host names, user names or absolute paths.
- Writes require the export capability (SEC).

## 18. Interaction behaviour

The user edits profiles in the export panel, compiles with a menu action or shortcut, and writes with the
export-as dialog. Progress is the job's progress (ARCH). An agent uses the same commands through MCP. Results and errors are shown
as the command results describe them; a compile never writes files behind the user's back.

## 19. Testing requirements

Test identifiers TEST-EXP-001..006 (compile), 010..014 (raster and maps), 020..023 (atlas and sheet), 030..034 (runtime format and
native package), 040..043 (rig, physics, scene), 050..053 (engine behaviour), 060..061 (reference consumer and corpus). Each test
names its ACs and INVs. Verification runs on the coordinator's stack; implementation agents run cheap checks only.

## 20. Acceptance criteria

Each requirement carries its acceptance criteria in its file. The approximate criteria are AC-EXP-014.1, AC-EXP-031.1, AC-EXP-040.1, AC-EXP-042.2,
AC-EXP-052.1 to 052.2, AC-EXP-053.1, AC-EXP-054.1; each states its tolerance. Subjective criteria do not occur in this area.

## Decisions

ADR-0750 to ADR-0759 in `decisions/` record the settled choices of this area before the first revision, and ADR-0760 to
ADR-0769 record the decisions of the first revision: ADR-0760 (sole packer), ADR-0761 (MaxRects window and work budget),
ADR-0762 (reference layers excluded), ADR-0763 (over operator), ADR-0764 (material colour, mesh pixels not conformed),
ADR-0765 (skin weights as u16 and u8, supersedes the export part of ADR-0558), ADR-0766 (native package closure),
ADR-0767 (clip Bezier and sprite clips), ADR-0768 (projection, limits, IK, constraints, mass), ADR-0769 (optional keys,
index-named payloads, integrity always verified).

Sprite-level exports to ICO, BMP, JPEG, TGA, PCX and SVG are outside the profiles of this area. They are single-image
exports of the sprite editor and are not packages, sheets or runtime formats (DEF-EXP-R1-053).

## References

Listed per file: PNG Specification (W3C), APNG Specification (Mozilla), reference editor command-line and sprite sheet documentation (no address kept), FIPS 180-4,
JSON Schema 2020-12, glTF 2.0, Jylänki (MaxRects, 2010), Aristidou and Lasenby (FABRIK, 2011).

## Files added by the scene slice

| File | Content |
|---|---|
| `loss-reports.md` | Loss policy and report for every target; REQ-EXP-150 to 154 |
| `pipelines.md` | Export pipelines, validation stage, naming conventions, atomic output; REQ-EXP-160 to 165 |
| `multi-atlas.md` | Atlas sets across documents with synchronized channel atlases; REQ-EXP-170 to 174 |
| `engine-sync.md` | Live sync, atomic replace, modified output detection; REQ-EXP-180 to 184 |
| `scene-export.md` | Scene image, sequence, sheet and structured scene data; REQ-EXP-190 to 194 |
