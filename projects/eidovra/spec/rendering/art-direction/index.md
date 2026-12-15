# Art direction (ART): index

The art direction is the project-level data that defines the visual language shared by generated
and manually authored assets: the palette and colour ramps, shading bands, light convention, dither
and outline rules, atmosphere, detail density, character scale, procedural materials and patterns,
visual constraints, reference scenes and golden images. It is the input of the canonical renderer's
per-pixel rules, and the target of the constraint checks and of the golden tests. The subsystem follows
the 20-section template of `spec/README.md`, in order. Each section points to the focused documents
that hold its detail.

## Focused documents

| File | Holds |
|---|---|
| `model.md` | `ArtDirection`, its fields, scope, families, the pure functions, `ArtDirError`, the OKLab and sRGB transforms and the gamut bisection |
| `pixel-rules.md` | `ShadeInput`, `ArtPixel`, the shading value and its encoding, band quantization and hysteresis, dither, outline, atmosphere |
| `materials-patterns.md` | `Material`, `Pattern` (with its circumferential period), the lattice conversion, the integer procedural kinds, seeds, domain bound, minimum period, circumferential wrap |
| `fixtures.md` | The complete project and document-override `ArtDirection` fixtures, cited by name by the domain and rendering examples |
| `pattern-tunes.md` | The document-scoped carrier of per-document pattern parameters (`PatternTune`, `cmd:artdir.set_pattern_tune`, `cmd:artdir.clear_pattern_tune`) |
| `preset.md` | The initial preset: palette table, scalar values, encoded thresholds, example patterns |
| `constraints-metrics.md` | `ShadeBuffer`, `CheckContext`, the measures, request checks, `ConstraintReport`, the rubric and the review rule |
| `reference-scenes.md` | Reference scenes REF-01 to REF-03 (exact objects), the reference materials, the setup for the goldens |
| `reference-golden.md` | Golden format, manifest, comparison rule, protocol, regeneration |
| `propagation.md` | Change classes, hashes, pattern validity under change, overrides, manual-edit anchors, undo and its golden exception |
| `commands-artdir.md` | `cmd:artdir.*` and `qry:artdir.*` |
| `commands-material.md` | `cmd:material.*` and `qry:material.*` |
| `errors.md` | Every `err:` code with its `ArtDirError` variant |
| `requirements-model.md` | REQ-ART-001..008, 015, 027, 034; INV-ART-001..004, 011 |
| `requirements-pixels.md` | REQ-ART-009..014, 019, 033 |
| `requirements-materials.md` | REQ-ART-016..018, 028, 032; INV-ART-005..007, 012 |
| `requirements-constraints.md` | REQ-ART-020..025; INV-ART-008..010 |
| `requirements-commands.md` | REQ-ART-026, 029, 030, 031 |
| `testing.md` | TEST-ART-001..047 |
| `_interfaces.md` | Consumes, Provides, contract issues, cross-area requests |
| `../../decisions/ADR-0400.md` to `ADR-0404.md` | The area's first decisions |
| `../../decisions/ADR-0414.md`, `ADR-0415.md`, `ADR-0417.md`, `ADR-0420.md` to `ADR-0422.md` | Decisions of the rendering area that ART implements or that bind it |
| `../../decisions/ADR-0363.md` | Procedural band dither is a RAS function of surface position and level, which ART calls for `DitherKind::Hash` |
| `../../decisions/ADR-0423.md`, `ADR-0424.md` | Density range (contracts 7.1 refinement) and the encoded band scalar (contracts 11) |
| `../../decisions/ADR-0426.md`, `ADR-0427.md` | Integer shading arithmetic (ADR-0016 applied) and palette identity, `ArtDirectionView`, `MaterialRef`, flat colour, VER's record types |
| `../../decisions/ADR-0435.md` | The count of the palette length change of `cmd:artdir.set_palette` (refines ADR-0427 decision 1) |

## 1. Purpose

Define one data model and one set of exact rules for the visual language of every asset and scene in
a project, so that generated and authored content share a palette, shading, dither, outline and
constraint set. The art direction does not fix a visual style: every value is project data, and the
preset is one starting point (brief section 7; ADR-0014).

## 2. Scope

In scope: the `ArtDirection` value and its document override; palette and ramps; shading bands; light
convention; dither, outline and atmosphere rules; detail density; character scale; `Material` and
`Pattern` libraries and the pattern kinds; the visual constraints, the request checks and their report;
reference scenes and golden images; change propagation; the `artdir` and `material` commands and queries.

Dithering of shading bands has two kinds, both in scope. The ordered Bayer kinds (`DitherKind::Bayer2`, `Bayer4`,
`Bayer8`) are ART's window rule over the tables of `pixel-rules.md`. The procedural kind (`DitherKind::Hash { seed }`)
calls the RAS primitive `dither_select` with `BandDither::Hash { seed }` (`raster/dithering.md` section 8.6), which
ADR-0363 makes the owner of the integer threshold. ART owns the blend windows, the mapping of a window position to
the level argument, the lattice coordinates passed to RAS, and the choice of kind (`pixel-rules.md`, AC-ART-009.6).
The brief obligation "Ordered and procedural dithering" (`requirements/source-brief.md`, section 7) is therefore met
by ART together with RAS.

## 3. Responsibilities

- Own `ArtDirection`, `Material`, `Pattern` and the constraint, scene and golden data (`contracts.md` 9.2).
- Define the per-pixel rules that turn a `ShadeInput` into an `ArtPixel` (`pixel-rules.md`, ADR-0417).
- Define the constraint measures, the request checks and the report, and the command that stores it.
- Define the golden protocol and the regeneration command.
- Define which derived data a change re-derives (`propagation.md`).

## 4. Explicit non-responsibilities

- Rendering itself, projection, lighting computation and shadows belong to REN. ART defines what the
  shading of one pixel is, given REN's inputs.
- The palette library and sprite palettes belong to RAS and PXL (CI-ART-001 in `_interfaces.md`).
- Overrides, conflicts and bake belong to EDIT. ART never edits override content.
- Scene layout, scatter and the placement of features belong to ENV. ART supplies density and
  admission functions.
- The GPU preview is not an ART output. It never feeds a metric or a golden (contracts section 13).
- No commands for export formats. EXP owns the export encodings.

## 5. Dependencies

ARCH (transition, effects, jobs, seeds), DATA (ids, hashes, project state, asset and node),
GEO (vectors, surface parameters, `surface_metric`), RAS (palette and colour types), REN (projection
presets, render requests, shade inputs and buffers), ENV (scenes for the reference fixtures and
placements), EXP (golden write path), PER (revisions and undo), EDIT (override anchors), MCP and AUTO
(surfaces), UI (panels), PLAT (file access), VER (test conventions). The list and the fields needed are
in `_interfaces.md`.

## 6. Data structures

`model.md`: `ArtDirection`, `ArtDirScope`, `ColorRamp`, `RampDerivation`, `MaterialFamily`,
`ShadingBands`, `LightConvention`, `AtmosphericPerspective`, `DetailDensity`, `CharacterScale`,
`VisualConstraints`, `ArtDirError`. `pixel-rules.md`: `ShadeInput`, `ArtPixel`, `DitherPattern`,
`DitherKind`, `DitherAnchor`, `OutlinePolicy`, `OutlineMode`, `OutlineColour`. `materials-patterns.md`:
`Material`, `MaterialSpec`, `RoughnessBand`, `EmissiveRule`, `Pattern`, `PatternSpec`, `Polarity`,
`StripeAxis`, `PatternKind`, `PatternSample`. `constraints-metrics.md`: `ShadeBuffer`,
`MaterialCheckInfo`, `CheckContext`, `VisualConstraintKind`, `RequestCheckKind`, `ConstraintResult`,
`RequestCheckResult`, `ConstraintReport`. The review record is VER's (`ReviewRecord`, `RubricScore`).
`reference-scenes.md` and `reference-golden.md`: `RefSceneId`, `RefView`, `RefScene`, `GoldenRevision`;
the manifest entry `GoldenManifestEntry` is VER's. `materials-patterns.md` also holds `MaterialRef`, and
`model.md` holds `ArtDirectionView` (ADR-0427).

## 7. Public interfaces

Commands and queries: `commands-artdir.md` and `commands-material.md`, each with its Surfaces field
(MCP tool name, CLI form, UI control). Pure functions: the table in `model.md`. Output of the
renderer: `ShadeBuffer` and `ConstraintReport`.

## 8. Functional transformations

Resolve the effective value (`effective_art_direction`). Validate a value (`validate_art_direction`).
Derive a ramp (`derive_ramp`). Shade one pixel (`shade_pixel`). Sample a pattern (`sample_pattern`).
Check a buffer (`check_constraints`). Hash a value (`art_direction_hash`). Each is pure and total.

## 9. Algorithms

OKLab and sRGB conversion and the gamut bisection (`model.md`); ramp derivation (`model.md`, AC-ART-006.1);
the shading value, its sRGB encoding, the band quantization with surface-anchored Bayer dither and the
band hysteresis (`pixel-rules.md`); the outline pass and the atmosphere level (`pixel-rules.md`); the
procedural pattern kinds with value noise and a jittered lattice (`materials-patterns.md`); the constraint
measures and request checks (`constraints-metrics.md`).

## 10. State transitions

Art direction and the libraries are value state. Every command replaces one value as a whole or adds,
updates or removes one library entry, and is refused without change when validation fails (REQ-ART-030).
The one exception is `cmd:artdir.golden_regenerate`, which writes golden files that undo does not restore
(AC-ART-030.4). The golden manifest changes only through that command (`reference-golden.md`).

## 11. Mathematical semantics

Shading value `s = a + (1 - a) * diffuse` in linear light, encoded `e = srgb_encode(s)`
(`pixel-rules.md`). Band from thresholds on `e` with dither windows and hysteresis. Density
`per_m2_base * 2^(-d / falloff)` (REQ-ART-014). Atmosphere level by a floor of a linear interpolation.
Pattern features by the kind formulas. Constraint measures as ratios of integer counts. Colour
conversions by the OKLab matrices in `model.md`.

## 12. Invariants

INV-ART-001 to INV-ART-012, in `requirements-model.md`, `requirements-materials.md` and
`requirements-constraints.md`.

## 13. Error behaviour

Every error is a code in `errors.md`, with its `ArtDirError` variant. Pure functions never panic and
return the variant. Commands return the code with the path of the offending field. A failing measure is
a result, not an error.

## 14. Edge cases

Listed in each file: `model.md` (empty override reversion, band count of two, the largest pixel density,
the bisection at the gamut edge), `pixel-rules.md` (exact threshold boundaries, hysteresis at exactly the
half-width, outline on dithered pixels, equal-depth neighbours, covered pixel without material),
`materials-patterns.md` (negative coordinates, probability 0 and 1, Stripes with an unused coordinate out of
bound), `constraints-metrics.md` (empty buffers, border components, vacuous character measure),
`reference-golden.md` (zero-coverage views, identical digests).

## 15. Resource constraints

Palette 256 entries, ramps 64, steps 2 to 8, bands 2 to 6, materials 4096, patterns 1024, buffer side
16384 pixels and 4194304 pixels in total, golden views 8 per scene, three reference scenes
(`requirements-model.md`, REQ-ART-027). Per-pixel work is O(1); the constraint check is
O(width * height) and uses 4 bytes of union-find per pixel.

## 16. Platform considerations

Native, wasm32 and the emitted WGSL produce identical bytes for every art direction output. The per-pixel
rules after the quantization boundary are 32-bit integer arithmetic (ADR-0016, ADR-0426); validation and
ramp derivation are `f64` with `libm` transcendentals (contracts section 10), and their results are stored values. Golden files are read through the platform's
file access (PLAT). The constraint check runs as a job so large buffers do not block the UI. The largest
buffer at the pixel limit holds about 532 MiB of per-pixel data, within wasm32's address space.

## 17. Security considerations

Art direction contains no paths, scripts or expressions. Names and seed keys are validated against
character classes and are never used as paths. Golden files are checked for their magic and their
length fields before use. Example locations in reports are numbers. Review records are canonical data
files checked by the record check before use.

## 18. Interaction behaviour

Panels and editors issue commands and read queries; they keep no art direction state. Pixel inspection
and the constraint panel read canonical output only (contracts section 13). The constraint panel shows
"not checked" for a render with no stored report and offers `cmd:artdir.check_render`. The golden viewer
never writes a golden; only `cmd:artdir.golden_regenerate` does.

## 19. Testing requirements

`testing.md`: TEST-ART-001 to TEST-ART-047, each naming the acceptance criteria and invariants it verifies.
Golden images are produced by the canonical renderer from the reference scenes, and are compared byte for
byte on native and on wasm32.

## 20. Acceptance criteria

The acceptance criteria are the AC-ART identifiers in `requirements-*.md`, under REQ-ART-001 to REQ-ART-034. Subjective criteria are AC-ART-025.1 only, which is bounded by the exact
criteria AC-ART-025.2 and AC-ART-025.3 (the review rule and the record check).

## References

- Brief sections 7, 9, 13 and 19: `spec/requirements/source-brief.md`.
- Contracts: `spec/architecture/contracts.md` (sections 3, 7, 9, 10, 11, 12, 13, 14, 16, 17).
- ADR-0004, ADR-0008, ADR-0010, ADR-0012, ADR-0014; ADR-0400 to ADR-0404, ADR-0414, ADR-0415, ADR-0417,
  ADR-0420 to ADR-0424, ADR-0425 (REN word widths), ADR-0426 (integer shading), ADR-0427 (palette identity,
  views, references) in `spec/decisions/`; ADR-0015 and ADR-0016 bind the emitted code and the integer pipeline.
- OKLab: https://bottosson.github.io/posts/oklab/ . Ordered dithering: https://en.wikipedia.org/wiki/Ordered_dithering
