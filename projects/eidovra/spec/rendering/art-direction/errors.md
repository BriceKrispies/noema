# Error codes

Every code is defined once here. The second column states the meaning and the path the error
carries in `CommandError::path` (contracts section 16). The third column names the variant of
`ArtDirError` (`model.md`) that the pure functions return and that maps to the code. Codes that
only the command layer produces say `command layer`.

| Code | Meaning | Variant |
|---|---|---|
| `err:artdir.document_not_found` | The document named by a `Document` scope does not exist. Path: `scope`. | `DocumentNotFound` |
| `err:artdir.no_override` | A mutating command with `Document` scope targets a document without an override. Create the override first. Path: `scope`. | `NoOverride` |
| `err:artdir.override_exists` | `override_create` on a document that already has an override. Path: `scope`. | `OverrideExists` |
| `err:artdir.field_out_of_range` | A scalar or enum field is outside its range or set. Path: the field name (for `pixels_per_metre`, a finite value outside [1.0, 256.0]; for `check_render`, a request zoom other than 1 with path `zoom`; for `shade_pixel`, a `depth` at or above 2^30 with path `depth`). This is the only code for a refused pixels_per_metre value. | `FieldOutOfRange` |
| `err:artdir.unknown_projection` | The projection key is not in the REN preset table. Path: `projection`. | `UnknownProjection` |
| `err:artdir.palette_invalid` | The palette has 0 or more than 256 entries, an entry has alpha other than 255, or a `set_palette` replacement has neither the current length nor one less (ADR-0435). Path: `palette`. | `PaletteInvalid` |
| `err:artdir.palette_full` | Appending derived entries would exceed 256 palette entries. Path: `palette`. | `PaletteFull` |
| `err:artdir.ramp_not_found` | A ramp name is referenced but not present: a family default, the haze ramp, a material ramp or an emissive rule. Path: the referencing field. | `RampNotFound` |
| `err:artdir.ramp_invalid` | A ramp id is malformed or duplicated, has fewer than 2 or more than 8 steps, has an index outside the palette, or repeats a palette index. Path: `ramps.<id>`. | `RampInvalid` |
| `err:artdir.ramp_not_monotonic` | The OKLab lightness of a ramp's steps is not strictly increasing. Path: `ramps.<id>.steps`. | `RampNotMonotonic` |
| `err:artdir.ramp_derivation_invalid` | A `RampDerivation` parameter is outside its range (AC-ART-006.2). Path: the parameter. | `RampDerivationInvalid` |
| `err:artdir.ramp_in_use` | Removing a ramp that a family default, the haze ramp, an emissive rule or a material refers to. Path: `ramps.<id>`. | `RampInUse` |
| `err:artdir.family_unmapped` | A `MaterialFamily` variant has no default ramp. Path: `family_ramps`. | `FamilyUnmapped` |
| `err:artdir.bands_invalid` | Band count, threshold count, threshold order or band step order is invalid. Path: `shading`. | `BandsInvalid` |
| `err:artdir.band_ramp_too_short` | A ramp used with the band steps has no more than `max(band_steps)` steps. Path: the ramp. | `BandRampTooShort` |
| `err:artdir.light_invalid` | `to_light` is not unit length within 1e-9 or does not point upward. Path: `light.to_light`. | `LightInvalid` |
| `err:artdir.atmosphere_invalid` | `near_m` or `far_m` is out of `[0.0, 65536.0]`, `far_q` is not greater than `near_q` (AC-ART-008.1), or `levels` is out of range. Path: `atmosphere`. | `AtmosphereInvalid` |
| `err:artdir.detail_invalid` | A `DetailDensity` field is out of range. Path: `detail`. | `DetailInvalid` |
| `err:artdir.scale_invalid` | A `CharacterScale` field is out of range. Path: `scale`. | `ScaleInvalid` |
| `err:artdir.landmark_too_small` | `landmark_admitted` returns it for a `landmark` object shorter than `min_environment_ratio * reference_height_m` (AC-ART-015.3); ENV's placement command propagates it (DEF-ENV-R7-770). Path: `scene.objects.<id>`. | `LandmarkTooSmall` |
| `err:artdir.constraints_invalid` | A `VisualConstraints` field is out of range. Path: `constraints`. | `ConstraintsInvalid` |
| `err:artdir.dither_invalid` | A `DitherPattern` field is out of range, or the threshold spacing rule of INV-ART-004 fails. Path: `dither`. | `DitherInvalid` |
| `err:artdir.outline_invalid` | An `OutlinePolicy` field is out of range, or a fixed outline index is not less than the palette length. Path: `outline`. | `OutlineInvalid` |
| `err:artdir.limit_reached` | A ramp count limit would be exceeded (REQ-ART-027). Path: `ramps`. | `LimitReached` |
| `err:artdir.non_finite` | A numeric input of a command payload or of validation is NaN or infinite. `shade_pixel` takes no `f64` input (AC-ART-033.1). Path: the input. | `NonFiniteInput` |
| `err:artdir.normal_invalid` | A `ShadeInput` normal in Q14 has a squared length differing from 2^28 by more than 65536 (`NORMAL_TOL_Q28`, AC-ART-009.4). Path: `normal`. | `NormalInvalid` |
| `err:artdir.scope_mismatch` | `check_render` with a `scope` whose effective art direction hash differs from the `art_direction_hash` of the stored request, so the `CheckContext` would not match the buffer (`commands-artdir.md`, `cmd:artdir.check_render`). Path: `scope`. | `ScopeMismatch` |
| `err:artdir.buffer_mismatch` | A `ShadeBuffer` has inconsistent lengths or a side outside 1 to 16384 (checked first, before the pixel total; AC-ART-022.3), or a material of the buffer is missing from the context. Path: `buffer`. | `BufferMismatch` |
| `err:artdir.buffer_too_large` | A render request has a side above 16384 pixels, or a render request or a buffer with sides inside 1 to 16384 has more than 4194304 pixels in total (AC-ART-027.3; a buffer side above 16384 is `buffer_mismatch`). Path: `width` or `height`. | `BufferTooLarge` |
| `err:artdir.buffer_not_found` | No `RenderRequest` is stored for the render hash named by `check_render`, so no buffer can be rendered or checked (`commands-artdir.md`, Behaviour). Path: `render_hash`. | `BufferNotFound` |
| `err:artdir.golden_reason_missing` | The reason of `golden_regenerate` is empty after trimming, or longer than 500 characters. Path: `reason`. | `GoldenReasonMissing` |
| `err:artdir.golden_not_found` | The scene or view named by a golden command is not in the reference scene table. Path: `scene`, `view`. | `GoldenNotFound` |
| `err:artdir.report_not_found` | No `ConstraintReport` is stored for the requested render hash. Path: `render_hash`. | `ReportNotFound` |
| `err:material.pattern_invalid` | A pattern parameter is out of range, or its repeat length times `pixels_per_metre` is below `min_pattern_period_px` for the value it is used with, or its circumferential period does not give a whole lattice count `K` that every `t` length divides (AC-ART-016.4), or a lattice rule of `materials-patterns.md` fails (AC-ART-016.1). Path: the parameter (`circumferential_period_m` for the last case), or `patterns.<id>` for a value change that would violate a stored pattern. | `PatternInvalid` |
| `err:material.emissive_invalid` | An emissive material has a pattern or `dither_allowed == true`. Path: `emissive`. | `EmissiveInvalid` |
| `err:material.pattern_domain` | A component of the surface metric lattice value is at least 2^30 in absolute value (AC-ART-017.4). Path: `metric`. | `PatternDomain` |
| `err:material.grid_invalid` | A sampling grid has a non-finite origin, a non-finite or zero step component, or a width or height outside 1 to 1024 (AC-ART-017.5). Path: `origin`, `step`, `width` or `height`. | `GridInvalid` |
| `err:material.not_found` | No material has the given id. Path: `id`. | command layer |
| `err:material.name_invalid` | A material or pattern name or seed key does not match its character class. Path: `name`. | command layer |
| `err:material.name_taken` | A material or pattern name is already used in its library. Path: `name`. | command layer |
| `err:material.in_use` | A material is referenced by a node of any document of the project and cannot be removed. Path: `id`. | command layer |
| `err:material.pattern_not_found` | No pattern has the given id, or a material names a missing pattern. Path: `pattern`. | command layer |
| `err:material.pattern_in_use` | A pattern is referenced by a material of the project, or by a `pattern_tunes` entry of the project art direction or of a document override, and cannot be removed. Path: `id`. | command layer |
| `err:artdir.tune_not_found` | `cmd:artdir.clear_pattern_tune` names a pattern that has no tune in the override of the document. Path: `pattern`. | command layer |
| `err:material.limit_reached` | Creating a material would exceed 4096, or a pattern would exceed 1024. Path: `id`. | command layer |
| `err:material.node_not_found` | `material.assign` names a node that does not exist. Path: `node`. | command layer |
| `err:material.no_surface_component` | `material.assign` names a node that has no `Geometry` component, so no pixel surface exists to carry a material (ADR-0427). Path: `node`. | command layer |
