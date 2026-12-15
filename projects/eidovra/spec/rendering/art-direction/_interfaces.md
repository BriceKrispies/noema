# Interfaces of the art direction (ART)

This file lists what ART needs from other owners (Consumes), what ART provides (Provides), the contract
questions found while writing the area (Contract issues), and the requests that other areas must act
on (Cross-area requests). Owners named here are the owner directories of contracts.md section 9.
Identifiers of other areas are named as contracts.md or their owner gives them; ART does not define them.
Round-2 integration (rulings-r1 R1 to R8, ADR-0015, ADR-0016) is reflected here: the per-pixel rules are
integer and emitted from Noema definitions (ADR-0426), and the records of goldens and reviews are VER's
(ADR-0427).

## Consumes

### From ARCH (architecture)

- `CommandError` (path, code, message, details) and the envelope `CommandEnvelope` with
  `ExecutionMode::DryRun` (REQ-ART-030).
- The `Command` enum shape: ART's variants are `Command::Artdir(ArtdirCommand)` and
  `Command::Material(MaterialCommand)`, one variant per `cmd:` identifier of `commands-artdir.md` and
  `commands-material.md`.
- `Seed` and `StreamKey` (contracts section 12) for `pattern_seed`.
- `ActorId` for `GoldenRevision::actor`, and `QueryEnvelope` (rulings-r1 R2.2) for `qry:artdir.*`.
- `Effect::Store(StoreRequest)` for golden writes, `Effect::Job(JobRequest)` with `JobKind::CanonicalRender`
  (REN) and with the job kind `ArtConstraintCheck` (ARCH adds it, see Cross-area requests), and
  `Command::EffectResult` for their results.
- `DerivedStore` as the place where REN stores the `RenderRequest` and the `ShadeBuffer` under the render
  hash, and where a `ConstraintReport` is stored under the same hash.
- `Timestamp` and the revision cursor (PER) for golden metadata and undo.

### From DATA (data-model)

- `Id<T>`, and the id prefixes for `Material` and `Pattern` (ART asks for `mat_` and `pat_`).
- `SchemaVersion` (the `schema_version` field of `ArtDirection`, layout version 1), `ContentHash` (BLAKE3
  digests), `Timestamp` (golden revision metadata).
- `Project` (`data-model/project-document.md`) with these fields, which ART reads and writes through its
  commands: `id: Id<Project>` (the `project` of every ART payload), `art_direction: ArtDirection`, and in
  `libraries: Libraries`, `materials: OrdMap<Id<Material>, Material>` and `patterns: OrdMap<Id<Pattern>, Pattern>`.
  ART's `ColorRamp` values are held only in `ArtDirection::ramps`; DATA's `Libraries::colour_ramps` is a second
  store that ART asks DATA to remove (DEF-DATA-R11-770).
- `Document::art_direction: Option<ArtDirection>` (contracts section 3.1), and `Document` as the target of
  `ArtDirScope::Document`.
- `Asset` (the `asset` of `ShadeInput`) with the semantic tags `character` and `landmark`, `Node`, and the
  component `Component::MaterialRef`, whose payload `MaterialRef` ART defines (`materials-patterns.md`).
- `Component::Geometry`, which `cmd:material.assign` checks on the node (`err:material.no_surface_component`).
- The canonical encoding with the schema version prefix and the BLAKE3 derivation of
  `art_direction_hash` (propagation.md).

### From GEO (geometry)

- `Vec3` (`to_light`, normals before quantization), `SurfaceParam`, and `Transform` (object placement for
  scene fixtures).
- `qry:geometry.surface_metric` (`spec/geometry/queries.md`): the metric position in metres of a surface
  sample. REN passes it to `metric_fixed` and then to ART as `ShadeInput::surface_metric_q` (ADR-0422
  decision 4, ADR-0426). ART does not compute a second metric.

### From RAS (raster)

- `Palette` (an ordered list of `Rgba8` entries with a length from 1 to 256), `PaletteIndex`,
  `Rgba8` (alpha 255 for art direction entries; alpha is ignored in `RampDerivation::base`).
- The indexed-colour limit of 256 entries.

### From REN (rendering)

- The projection preset table. The key `dimetric-2-1` must resolve to a projection whose ground unit
  square has image height 0.5 times its width (AC-ART-002.3). The table is read by
  `validate_art_direction` through a query.
- `Projection` and a view specification for the reference scenes whose view direction is world `-Z`.
- `RenderRequest` with the target point, `art_direction_hash`, the list of materials it draws, and zoom
  (ART requires zoom 1 for `check_render`; REN's other zoom values are not ART's concern, ADR-0422).
- The construction of `ShadeInput` for each output pixel with the integer fields of `pixel-rules.md`:
  `normal` (Q14 components of the world unit normal), `surface_metric_q` (`metric_fixed` of the GEO query),
  `view_distance_q` (1/256 metre, saturated at 2^24 - 1), `depth` (1/256 metre, saturated to `[0, 2^30)`),
  coverage, nearest material and asset, `in_shadow` and `temporal_band` (the band stored for the pixel's
  `SurfaceAnchor` in the previous frame, ADR-0417 decision 4).
- The shadow pass that sets `in_shadow` (single key light, ADR-0417).
- Storage of `ArtPixel` in an auxiliary buffer so that the metrics read it, and of `ArtPixel.band` as the
  band memory of the next frame.
- Camera snapping such that output pixels map to whole output pixels at the chosen zoom.
- Enforcement of the buffer limits of REQ-ART-027 before allocation (`err:artdir.buffer_too_large`).
- The canonical renderer is the only producer of `ShadeBuffer` for checks and goldens (ADR-0004).

### From ENV (environments)

- `Scene` and `SceneObject` for the reference scenes (`reference-scenes.md`), and the `landmark` and
  `character` tags.
- Scatter of ground and vegetation detail, which calls `detail_density` and `feature_admitted` (provided
  by ART, see Provides) for each candidate feature.
- ENV's placement of `landmark` objects calls `landmark_admitted` (provided by ART).

### From EXP (export)

- The canonical write path for golden files (the golden byte format of `reference-golden.md`).
- The RGBA export form of an indexed pixel, used by the palette-conformance rule (AC-ART-020.1).

### From PER (persistence)

- `StoreRequest`, revisions and the revision cursor used for undo of every ART command (REQ-ART-030),
  with the explicit exception of `cmd:artdir.golden_regenerate` (AC-ART-030.4).
- The derived store cache policy: entries keyed by a request hash that no longer matches are
  unreachable and may be collected (`propagation.md`).

### From EDIT (non-destructive editing)

- The anchor spaces of override layers (pixel, surface, bone-local, object, world) and the rule that
  override layer content is not changed by an art direction command (AC-ART-026.3).
- The rule that a material or ramp still in use cannot be removed (ART refuses the removal, so EDIT never
  sees a node without a material because of ART).
- Conflict creation and resolution. ART raises no conflicts itself.

### From MCP and AUTO (agent surfaces and automation)

- MCP tool generation from the command and query registry (ADR-0010), using the payload fields of
  each `cmd:` and `qry:` definition as the input schema (AC-ART-031.1).
- CLI forms for each command, named in each command's Surfaces field.

### From UI (frontend)

- The art direction panel, the palette editor, the material and pattern editors, the golden viewer
  and the constraint panel are UI concerns. They issue ART commands and read ART queries; they hold no
  art direction state.

### From PLAT (platforms)

- File access for golden files on native and wasm32 (`reference-golden.md`, platform considerations).

### From VER (verification)

- `GoldenKey`, `GoldenManifestEntry`, `ReviewRecord` and `RubricScore` (`verification/types.md`), which
  ART references for the golden manifest and the subjective review (ADR-0427).
- The test runner conventions and the directory of golden files; TEST ids are defined in `testing.md`.

## Provides

### To REN (rendering)

- `ArtDirection` and its validation: `validate_art_direction`, `effective_art_direction`.
- `derive_ramp` (ramp derivation, AC-ART-006.1).
- `metric_fixed` (the surface lattice of the boundary, `pixel-rules.md`) and `shading_constants` (`model.md`), which
  REN calls once per art direction before the boundary to obtain `ShadingConstants` (`AMBIENT_Q15`, `LIGHT_Q14`).
  `shade_pixel` (per-pixel shading, `pixel-rules.md`) takes `&ShadingConstants` with `ShadeInput`, `ArtPixel`,
  `PatternSample`, the Q16 band hysteresis (`HYSTERESIS_Q16 = 1311`, ADR-0417, ADR-0426) and the constant table
  `SRGB_ENCODE_Q16`.
- `atmosphere_level(d_q: u32, cfg: &AtmosphericPerspective) -> u8` (AC-ART-013.1).
- `pattern_lattice(&Pattern, pixels_per_metre)` (`materials-patterns.md`, Lattice conversion), called by REN before the
  boundary once per pattern and density; `sample_pattern(&PatternLattice, surface_metric_q)` (integer, after the boundary,
  ADR-0428); `pattern_seed`.
- `outline_pass(&OutlinePolicy, width, height, &[OutlineSample], &[ArtPixel])` and `outline_colour` (`pixel-rules.md`,
  Outline pass), called once by S8; the signature is ADR-0428 decision 4 as amended by ADR-0433.
- `art_direction_hash` (`propagation.md`).
- `check_constraints` and the types `ShadeBuffer`, `CheckContext`, `ConstraintReport`.

### To ENV (environments)

- `detail_density(d: f64, cfg: &DetailDensity) -> f64` (AC-ART-014.1; features per square metre).
- `feature_admitted(diameter_m: f64, ppm: f64, cfg: &DetailDensity) -> bool` (AC-ART-014.2). It has no zoom
  parameter: it is evaluated at zoom 1 (ADR-0421), so a scene scatters the same features at every zoom.
- `landmark_admitted(height_m: f64, cfg: &CharacterScale) -> Result<(), ArtDirError>`, which returns
  `ArtDirError::LandmarkTooSmall` (`err:artdir.landmark_too_small`) when the height is below the ratio (AC-ART-015.3).
  ENV's placement command calls it and refuses a `landmark` object that fails it (DEF-ENV-R7-770).

### To EDIT (non-destructive editing)

- The propagation classes A to F of `propagation.md`, with the statement that content of override
  layers is never changed by an art direction change, and the request hash that keys derived data.
- Palette index stability (INV-ART-011, REQ-ART-034, ADR-0427): `cmd:artdir.set_palette` returns no index
  map, and slot `i` keeps its index. This is the answer to `editor/non-destructive/_interfaces.md` row
  ART-1 and to `DEF-EDIT-R1-033`.
- `ArtDirectionView` and `art_direction_view` (`model.md`), the input type of `effective_asset` and
  `reconcile_document`.
- `OverrideRef` is not defined by ART; EDIT owns it.

### To EXP (export)

- The golden byte format (AC-ART-023.1), the `ConstraintReport` for export gating, `flat_colour` (AC-ART-032.2)
  and `MaterialRef` (`materials-patterns.md`). The export's `MaterialRefDecl` is derived from them
  (ADR-0427).
- The golden manifest entry is VER's `GoldenManifestEntry`; ART provides the key and the revision history
  (`reference-golden.md`).

### To DATA (data-model)

- The types `ArtDirection`, `Material`, `MaterialSpec`, `MaterialRef`, `Pattern`, `PatternSpec`, and the ramp,
  band, light, atmosphere, detail, scale and constraint types of `model.md`.

### To UI (frontend)

- `qry:artdir.key_light` (the key light of `LightConvention`, rulings-r1 R5.9, ADR-0417), which the viewport's
  light overlay reads, and `qry:artdir.report` with its `ReportNotFound` state for the constraint panel, and `qry:artdir.golden_status` (`GoldenStatus` rows) for the golden line of the art direction panel.

### To MCP and AUTO

- The `cmd:artdir.*`, `cmd:material.*`, `qry:artdir.*` and `qry:material.*` definitions with their
  Surfaces fields.

### To VER

- TEST-ART-001 to TEST-ART-045 (`testing.md`), the golden protocol (`reference-golden.md`), and the
  reference scenes (`reference-scenes.md`). The rubric items R1 to R5 are the questions of
  `constraints-metrics.md`.

## Contract issues

- **CI-ART-001** (resolved): `contracts.md` section 9.2 gives RAS the type `Palette`, and the art direction
  needs a palette for shading. The palette of an art direction is the only palette of that art direction,
  `ArtDirection::palette` (review DEF-ART-R1-010).
- **CI-ART-002** (low): the art direction root `Seed(0)` is a constant of this subsystem (ADR-0404). This is
  consistent with contracts section 12, which forbids hidden random state and not constant seeds.
- **CI-ART-003** (resolved, rulings-r1 R6.6, R8): `type:Pattern` is ART's keeper; ASE renames its brush buffer
  to `BrushImage` in its own directory.
- **CI-ART-004** (resolved by ADR-0423): `contracts.md` section 7.1 gives `pixels_per_metre` the constraint
  greater than 0. The art direction accepts 1.0 to 256.0 as an explicit refinement for the art direction
  value.
- **CI-ART-005** (resolved by ADR-0424, amended by ADR-0426): the band scalar is the encoded shading value `e`,
  now a Q16 integer.
- **CI-ART-006** (resolved by ADR-0426, rulings-r1 R5.1): the per-pixel rules after the quantization boundary
  are 32-bit integer arithmetic with stated widths (ADR-0016), and the `f64` steps are confined to
  `metric_fixed`, validation and the generation of `SRGB_ENCODE_Q16`.
- **CI-ART-007** (resolved by ADR-0414, ADR-0421; DEF-ART-R1-001): the canonical output and every golden are at
  zoom 1. No golden, buffer, measure or predicate of ART carries a zoom value, and `feature_admitted` has no
  zoom parameter.
- **CI-ART-008** (resolved by ADR-0427, rulings-r1 R8): the golden manifest entry and the review record are
  VER's `GoldenManifestEntry` and `ReviewRecord`; ART's rubric and review rule are policies over them.
- **CI-ART-009** (resolved by ADR-0427, rulings-r1 R6.10): `Material::flat_colour` is the palette entry of the
  material's middle band (`flat_colour`, `materials-patterns.md`).

## Cross-area requests

These are changes that other owners must make. ART has made its own part; the coordinator routes each
item to its owner, and each one is also a new deficiency in `reviews/resolutions/r2-art.yaml`.

- **UI** (`frontend/panels/art-direction.md`, `frontend/workspaces/art-direction.md`, `frontend/workspaces/_interfaces.md`):
  a pixels_per_metre value in [1.0, 256.0] is accepted, a finite value outside is `err:artdir.field_out_of_range`
  (path `pixels_per_metre`), and a NaN is `err:artdir.non_finite` (ADR-0423). A panel must not name any
  other code for that refusal. The constraint panel reads stored reports only, shows "not checked"
  when `qry:artdir.report` returns `ReportNotFound`, and offers `cmd:artdir.check_render`, which takes the two
  steps of its Behaviour (`commands-artdir.md`). Still open in the UI owner's files: DEF-UI-R2-340 and its restatement
  DEF-UI-R4-435 (no Check render action; metrics read `qry:artdir.report` without the not-checked state).
- **EXP** (`export/runtime-format.md`): the `pixels_per_metre` schema must declare the range of ADR-0423, not
  `exclusiveMinimum 0`. `export/rig-physics-scene.md` derives `MaterialRefDecl` from ART's `MaterialRef` and
  `flat_colour`.
- **REN** (`rendering/lighting-shadows.md` section 3.2 and the `ShadeInput` construction of S7,
  `rendering/gpu-shaders.md`, `rendering/rasterization.md` section 4.4): `ShadeInput` carries the integer fields
  listed under Consumes; `surface_metric_q` is `metric_fixed(qry:geometry.surface_metric, pixels_per_metre)` with
  no other lattice; depth is saturated to `[0, 2^30)` in 1/256 metre; the band memory is keyed by the
  rest-pose anchor and is not a dither anchor; no luminance is used for bands (ADR-0424).
- **REN** (`rendering/lighting-shadows.md` sections 3.3 and 4, `rendering/output-outlines-transparency.md` section 3)
  (DEF-ART-R2-311): REN calls `pattern_lattice` before the boundary and `sample_pattern(&lat, surface_metric_q)` in S7;
  the outline pass is `outline_pass(policy, width, height, samples, pixels)`, not `outline_pass(coverage, band)`, because
  the rule reads asset, family and depth (`OutlineSample`); section 4 names `view_distance_m`, and the field of
  `ShadeInput` is `view_distance_q` (1/256 metre, DEF-ART-R2-310). Raised to REN as DEF-REN-R3-280 and DEF-REN-R3-281.
- **GRM** (`synthesis/grammars/fauna/04-surface.md` section 2.2, DEF-GRM-R2-190): the cell sample is taken at the
  lattice point `metric_fixed(point, pixels_per_metre)` through `pattern_lattice` and `sample_pattern`, not
  `sample_pattern(&P, [f64; 2])`. The circumferential period is `Pattern::circumferential_period_m`, and rule R-WRAP holds
  as the lattice periodicity of AC-ART-017.6. Raised to GRM as DEF-GRM-R3-280.
- **DOM** (`domain/examples.md`, DEF-ART-R2-130): the complete fixtures of `fixtures.md` are cited there by name.
  Raised to DOM as DEF-DOM-R3-280.
- **ARCH** (`architecture/effects-jobs.md` section 3.2, DEF-ARCH-R1-003): `ArtConstraintCheck` is listed in the
  `JobKind` table and the closed list of section 3.2, owned by ART, with its input (a `ShadeBuffer` content hash and a
  `CheckContext`) and output (`ConstraintReport`, handed to ART's owner handler, ADR-0142). Its result path is
  `Command::EffectResult`, which stores the one report under `render_hash` (`commands-artdir.md`,
  `cmd:artdir.check_render`). No further ARCH change is requested by ART. `JobKind::CanonicalRender` is listed (REN).
- **EDIT** (`editor/non-destructive/_interfaces.md` row ART-1 and `reconcile.md`): the row is changed to the
  stability rule of INV-ART-011 and REQ-ART-034 (no index map), and EDIT consumes `ArtDirectionView`.
- **ENV** (`environments/`): `feature_admitted` is called without a zoom parameter; the placement command for
  `landmark` objects calls `landmark_admitted` and returns `err:artdir.landmark_too_small`; that command's `Errors`
  field must list the code (DEF-ENV-R7-770).
- **VER** (`verification/types.md`): add to `GoldenKey`/`GoldenManifestEntry` what the golden history needs (the
  art direction hash of the rendering, the reason and the revision list, or a reference to ART's history store),
  and add the five rubric items R1 to R5 of `constraints-metrics.md` to `RubricItem`.
- **DATA** (`data-model/components.md`): `Component::MaterialRef` takes the payload `MaterialRef` of
  `materials-patterns.md`.
- **DATA** (`data-model/project-document.md`, `Libraries`): remove `colour_ramps: OrdMap<Id<ColorRamp>, ColorRamp>`,
  or make it a reference to `ArtDirection::ramps` keyed by `RampId`, because contracts section 17 rule 2 forbids a
  second representation of a concept with an owner. Raised as DEF-DATA-R11-770.
- **ART-owned ADR** (`decisions/ADR-0427.md`, decision 1): the clause that removes a trailing palette slot states no
  count. ADR-0435 states the count, and the file's owner adds a pointer to it (DEF-ART-R11-771).
- **ASE** (`editor/pixel-editor/brushes.md`): rename `type:Pattern` to `BrushImage` (rulings-r1 R6.6).
- **AUTO** (`automation/headless.md`, TEST-AUTO-009, DEF-AUTO-R1-001): the headless golden corpus must name the
  golden views of `reference-scenes.md` (four views at zoom 1) or define its extra views in ART.

## Consumes list checks

- Every `err:` code used by ART is defined in `errors.md`; `err:render.limit_exceeded` (REN) is not used by ART.
- ART uses no REN light type: the single key light is `LightConvention` (ADR-0417).
