# Art direction model

This file defines the data of the art direction: the `ArtDirection` value, its palette and colour
ramps, shading bands, light convention, atmospheric perspective, detail density, character scale and
visual constraints, together with the family table, the error enumeration and the pure functions
that validate and resolve them.

Companion files: `pixel-rules.md` (per-pixel shading, dither, outline, atmosphere);
`materials-patterns.md` (materials and patterns); `preset.md` (initial numbers);
`constraints-metrics.md` (measures, request checks and the review rule); `reference-scenes.md`
(reference scenes and materials); `reference-golden.md` (golden format and protocol); `propagation.md`
(change propagation); `commands-artdir.md` and `commands-material.md` (commands and queries);
`errors.md` (error codes); `testing.md` (tests); `requirements-*.md` (acceptance criteria).

## Scope of ownership

- ART owns `ArtDirection`, every type it contains, `Material`, `Pattern` and the types of the
  constraint, scene and golden data.
- `Palette`, `PaletteIndex`, `Rgba8` and the colour-mode rules are owned by RAS. ART stores one
  `Palette` value per art direction and refers to its entries by `PaletteIndex`. The palette of an
  art direction is the only palette of the art direction (CI-ART-001, resolved in `_interfaces.md`).
- `Vec3`, `Transform` and `SurfaceParam` are owned by GEO. `Id`, `SchemaVersion`, `ContentHash`,
  `Document`, `Asset`, `Node`, `Component` and `ProjectState` are owned by DATA. `Projection`,
  `Camera`, `RenderRequest`, `ShadeBuffer`'s producer and `DepthImage` are owned by REN. `Seed`,
  `StreamKey`, `ActorId`, `CommandError` and `JobKind` are owned by ARCH.
- The project art direction is `Project::art_direction`, and the materials and patterns are
  `Project::libraries.materials` and `Project::libraries.patterns` (DATA, `project-document.md`). Every
  ART command and query names its `Project` (`project: Id<Project>` in its payload); `_interfaces.md`
  lists the field names that ART requires.

## Data structures

Every type derives `Clone`, `Debug` and `PartialEq`. Types used as keys of an ordered map also
derive `Eq`, `Ord`. Floating-point fields never hold NaN or infinity (contracts section 10 rule 4);
every constructor path validates this (`err:artdir.non_finite`).

### Value scope

`ArtDirection` is one complete value. A project has exactly one. A document has either no override
(`None`, it uses the project value) or a full override (`Some`, it uses its own value) (ADR-0401).
The effective value of a document is `document.art_direction.clone().unwrap_or(project.art_direction.clone())`.

### type:ArtDirScope

- **Owner:** ART

```rust
pub enum ArtDirScope {
    /// The project-level value.
    Project,
    /// The override of one document. Mutating commands with this scope require the override to
    /// exist (`err:artdir.no_override`); `cmd:artdir.override_create` creates it.
    Document(Id<Document>),
}
```

### type:ArtDirection

- **Owner:** ART

```rust
pub struct ArtDirection {
    pub schema_version: SchemaVersion,                 // DATA; layout version, currently 1
    pub pixels_per_metre: f64,                         // finite, 1.0 ..= 256.0 (ADR-0423); preset 16.0
    pub projection: ProjectionPresetKey,               // resolved by REN; preset "dimetric-2-1"
    pub palette: Palette,                              // RAS type; 1 ..= 256 entries, alpha 255
    pub ramps: OrdMap<RampId, ColorRamp>,              // 1 ..= 64 ramps
    pub family_ramps: OrdMap<MaterialFamily, RampId>,  // exactly one entry per family; the only family mapping
    pub shading: ShadingBands,
    pub light: LightConvention,
    pub dither: DitherPattern,
    pub outline: OutlinePolicy,
    pub atmosphere: AtmosphericPerspective,
    pub detail: DetailDensity,
    pub scale: CharacterScale,
    pub pattern_tunes: OrdMap<Id<Pattern>, PatternTune>, // per-value pattern parameters (pattern-tunes.md); empty in the preset
    pub constraints: VisualConstraints,
}
```

The invariants of a valid value are REQ-ART-002 to REQ-ART-008, REQ-ART-015 and INV-ART-001 to
INV-ART-004 (`requirements-model.md`). `validate_art_direction` checks all of them and returns the
first failure in the field order of the struct, so the reported error is deterministic.

`pixels_per_metre` is the only density in the system. `Projection` carries no density (ADR-0420).

### type:ProjectionPresetKey

- **Owner:** ART

```rust
pub struct ProjectionPresetKey(pub SmolStr);   // matches [a-z][a-z0-9-]{0,47}
```

The key names a projection preset that REN defines. The initial preset `dimetric-2-1` must resolve
to a `Projection` whose ground-square image has height 0.5 times its width (AC-ART-002.3). An unknown
key is refused with `err:artdir.unknown_projection`; the known keys are the REN preset table, read at
validation time.

### type:ArtDirPreset

- **Owner:** ART

```rust
pub enum ArtDirPreset {
    /// The initial natural-environment preset of preset.md (ADR-0014).
    Initial,
}
```

### type:RampId

- **Owner:** ART

```rust
pub struct RampId(pub SmolStr);   // matches [a-z][a-z0-9-]{0,47}; unique within one ArtDirection
```

### type:MaterialFamily

- **Owner:** ART

```rust
pub enum MaterialFamily {
    Foliage, Wood, Stone, Earth, Water, Fur, Scale, Skin, Fabric, Metal, Glow, Haze,
}
```

The family of a material is fixed by its definition in `materials-patterns.md`. The family selects,
through `family_ramps` only, the default ramp (`cmd:artdir.set_family_ramp`); it also selects dither
eligibility (`DitherPattern::allowed_families`), outline exclusion (`OutlinePolicy::excluded_families`)
and the atmosphere exemption for `Glow` (`pixel-rules.md`). A family is not stored on a ramp: a ramp
may be the default of one family, of none, or of several, and `family_ramps` is the single record of
that fact (review DEF-ART-R1-017).

### Palette, ramps and families

A colour ramp is an ordered list of palette entries from darkest to lightest. Every colour the
renderer emits is a palette entry (ADR-0400), so ramps carry `PaletteIndex` values, never RGBA.

### type:ColorRamp

- **Owner:** ART

```rust
pub struct ColorRamp {
    pub steps: Vec<PaletteIndex>,             // 2 ..= 8 entries, darkest first; the key of the ramp is its RampId in ArtDirection::ramps
    pub derivation: Option<RampDerivation>,   // Some when the ramp was produced by cmd:artdir.ramp_derive
}
```

Invariant INV-ART-002: the OKLab lightness `L` of `palette[steps[i]]` is strictly increasing in `i`
(AC-ART-003.3). The steps are distinct palette indices.

### type:RampDerivation

- **Owner:** ART

```rust
pub struct RampDerivation {
    pub base: Rgba8,                    // RAS type; colour the ramp is derived from; alpha ignored
    pub lightness_lo: f64,              // OKLab L of the darkest step, in [0.0, 1.0]
    pub lightness_hi: f64,              // OKLab L of the lightest step, in [0.0, 1.0], greater than lightness_lo
    pub shadow_hue_shift_deg: f64,      // hue change at the darkest step, in [-60.0, 60.0]
    pub highlight_hue_shift_deg: f64,   // hue change at the lightest step, in [-60.0, 60.0]
    pub chroma_lo: f64,                 // chroma multiplier at the darkest step, in [0.0, 1.5]
    pub chroma_hi: f64,                 // chroma multiplier at the lightest step, in [0.0, 1.5]
}
```

### Shading

- **Shading band** (`term:shading-band`): one of the discrete tone levels that the encoded shading value `e` is quantized into; band `b` selects ramp step `band_steps[b]`.
- **Colour ramp** (`term:colour-ramp`): an ordered palette-index sequence from shadow to light, used for every tone of one material.

### type:ShadingBands

- **Owner:** ART

```rust
pub struct ShadingBands {
    pub ambient: f64,            // linear light, in [0.0, 1.0); preset 0.25; stored value, never changed by validation (AMBIENT_Q15 is derived by shading_constants)
    pub thresholds: Vec<u16>,    // encoded shading value e in Q16 (ADR-0424, ADR-0426), strictly increasing, each in 1 ..= 65535; len = band count - 1
    pub band_steps: Vec<u8>,     // strictly increasing, each at most 7; len = band count; preset [0, 2, 3, 4]
}
```

The band count `band_steps.len()` is in 2 ..= 6 (AC-ART-005.1). Every ramp that a family default or
a material uses has `steps.len() > max(band_steps)` (AC-ART-005.3, INV-ART-003). The thresholds are
integers in Q16 units of the encoded scalar, so the comparisons of `pixel-rules.md` are exact; the preset
thresholds are 41039, 52278 and 61007 (`preset.md`).

### type:LightConvention

- **Owner:** ART

```rust
pub struct LightConvention {
    pub to_light: Vec3,                     // GEO Vec3; unit length within 1e-9; points FROM the surface TOWARD the key light; y > 0
    pub cast_shadow_zeroes_diffuse: bool,   // true in every preset; see pixel-rules.md
}
```

World axes are those of contracts section 7.2 (+X right, +Y up, +Z toward the viewer). The key light
is above the scene: the preset sets `to_light = (-1, 1, 1) / sqrt(3)`, which comes from the upper left
on the viewer's side. It is the only light of the art direction (ADR-0417). Other light sources enter
shading only as the `in_shadow` mask of the shadow pass (REN) and through the diffuse term of
`pixel-rules.md`.

### type:ShadingConstants

- **Owner:** ART

```rust
pub struct ShadingConstants {
    pub ambient_q15: i32,      // AMBIENT_Q15 = round_half_even(ShadingBands::ambient * 32768), in [0, 32768]
    pub light_q14: [i32; 3],   // LIGHT_Q14 = round_half_even(LightConvention::to_light * 16384), per component
}
```

`ShadingConstants` is the only place where the quantized shading inputs live. It is derived, never stored: it is
not a field of `ArtDirection`, it is not part of `art_direction_hash` (which hashes the stored `f64` fields), and
`validate_art_direction` neither computes nor stores it. The render request calls `shading_constants` once per art
direction, before the quantization boundary, and passes the result to `shade_pixel`, so no `f64` is read after the
boundary (ADR-0016, DEF-ART-R7-242).

### type:AtmosphericPerspective

- **Owner:** ART

```rust
pub struct AtmosphericPerspective {
    pub near_m: f64,          // view distance in metres where the ramp shift starts; 0.0 ..= 65536.0
    pub far_m: f64,           // view distance where the last level is reached; 0.0 ..= 65536.0; far_q > near_q (AC-ART-008.1)
    pub levels: u8,           // ramp-shift levels, 0 ..= 4; 0 disables the effect
    pub haze_ramp: RampId,    // ramp that receives distant pixels; must exist in ramps
}
```

The level rule and the ramp shift are in `pixel-rules.md` (REQ-ART-013).

- **Atmospheric ramp shift** (`term:atmospheric-ramp-shift`): the replacement of a material's ramp by the haze ramp, with the step index raised, as a pixel's view distance grows.

### type:DetailDensity

- **Owner:** ART

```rust
pub struct DetailDensity {
    pub per_m2_base: f64,    // features per square metre at view distance 0; 0.0 ..= 400.0; preset 6.0
    pub falloff_m: f64,      // view distance over which the density halves; > 0.0; preset 40.0
    pub min_feature_px: u8,  // minimum feature diameter in output pixels at zoom 1; 1 ..= 8; preset 2
}
```

The density function and the admission predicate are REQ-ART-014.

### type:CharacterScale

- **Owner:** ART

```rust
pub struct CharacterScale {
    pub reference_height_m: f64,      // height of the reference character; 0.5 ..= 3.0; preset 1.6
    pub min_environment_ratio: f64,   // landmark objects are at least this multiple of the reference height; 1.0 ..= 50.0; preset 8.0
}
```

The landmark rule is REQ-ART-015 (`landmark_admitted`, a placement rule for ENV) and the buffer
measure `CharacterToLandmark` (`constraints-metrics.md`).

### type:VisualConstraints

- **Owner:** ART

```rust
pub struct VisualConstraints {
    pub max_colours_per_asset: u16,          // 1 ..= 256; preset 32
    pub min_feature_area_px: u16,            // 2 ..= 64; preset 3
    pub max_small_feature_fraction: f64,     // 0.0 ..= 0.05; preset 0.0
    pub max_orphan_fraction: f64,            // 0.0 ..= 0.05; preset 0.002
    pub min_outline_continuity: f64,         // 0.5 ..= 1.0; preset 0.98
    pub max_banding_fraction: f64,           // 0.0 ..= 0.05; preset 0.005
    pub max_global_dither_fraction: f64,     // 0.0 ..= 0.5; preset 0.25
    pub min_readability_half: f64,           // 0.0 ..= 1.0; preset 0.80
    pub min_readability_quarter: f64,        // 0.0 ..= 1.0; preset 0.60
    pub min_character_px: u16,               // 1 ..= 512; preset 16 at zoom 1
    pub min_pattern_period_px: f64,          // 1.0 ..= 64.0; preset 2.0 at zoom 1
}
```

The thresholds are project data, so they can differ per project; they are part of the hash of the
art direction (`propagation.md`). Their measures are in `constraints-metrics.md`. `min_pattern_period_px`
is an acceptance rule for patterns (REQ-ART-016, AC-ART-016.3), not only a measure.

### type:ArtDirectionView

- **Owner:** ART

```rust
pub struct ArtDirectionView {
    pub palette: Palette,                          // RAS type; the palette of the art direction, entries as stored
    pub ramps: OrdMap<RampId, Vec<PaletteIndex>>,  // every ramp's steps, darkest first
    pub band_count: u8,                            // band_steps.len(), 2 ..= 6
    pub materials: OrdMap<Id<Material>, RampId>,   // ramp of every material of the project library
}
```

`ArtDirectionView` is the input of the pure functions of EDIT (`effective_asset` and
`reconcile_document`, `editor/non-destructive/`). It is derived, never stored, and carries no field
that is not a field of the art direction or of the material library. `art_direction_view` is total
(REQ-ART-034). Palette indices in it are the indices of the art direction palette and are stable under
`cmd:artdir.set_palette` (ADR-0427).

## Public interfaces

The public interfaces are the commands and queries of `commands-artdir.md` and
`commands-material.md`. The pure functions below are the Rust-level API used by the canonical
renderer, the constraint checker, ENV and the tests. Each is total: it returns a value or an
`ArtDirError`, and it never panics.

| Function | Signature | Purpose |
|---|---|---|
| `effective_art_direction` | `fn(&ProjectState, Option<&Document>) -> ArtDirection` | Override resolution (REQ-ART-001) |
| `validate_art_direction` | `fn(&ArtDirection) -> Result<(), ArtDirError>` | Invariants (REQ-ART-002 to REQ-ART-008, REQ-ART-015, INV-ART-001 to INV-ART-004) |
| `ramp_lightness` | `fn(&Palette, &ColorRamp) -> Result<Vec<f64>, ArtDirError>` | OKLab L of each step |
| `derive_ramp` | `fn(&RampDerivation, u8) -> Result<(Vec<Rgba8>, Vec<f64>), ArtDirError>` | Ramp derivation (REQ-ART-006); returns RGBA values and their L, the caller appends them to the palette |
| `shading_constants` | `fn(&ShadingBands, &LightConvention) -> Result<ShadingConstants, ArtDirError>` | Quantized shading inputs before the boundary: `AMBIENT_Q15` and `LIGHT_Q14`; `BandsInvalid` when the ambient is outside [0.0, 1.0), `LightInvalid` when `to_light` is not unit length within 1e-9 (`pixel-rules.md`, Shading value) |
| `shade_pixel` | `fn(&ArtDirection, &ShadingConstants, &ShadeInput, &Material, PatternSample) -> Result<ArtPixel, ArtDirError>` | Per-pixel shading (`pixel-rules.md`); takes no `f64`; the caller samples the pattern of the material first, or passes `PatternSample { delta: 0 }` when the material has no pattern |
| `art_direction_hash` | `fn(&ArtDirection) -> ContentHash` | Hash of the canonical encoding (`propagation.md`) |
| `metric_fixed` | `fn([f64; 2], f64) -> Result<[i32; 2], ArtDirError>` | Boundary conversion of a surface metric and the density to the Q8 surface lattice (`pixel-rules.md`, Boundary values) |
| `atmosphere_level` | `fn(u32, &AtmosphericPerspective) -> u8` | Ramp-shift level of a view distance in 1/256 metre, on the integer rule of `pixel-rules.md` (REQ-ART-013) |
| `art_direction_view` | `fn(&ArtDirection, &OrdMap<Id<Material>, Material>) -> ArtDirectionView` | The editor's read-only view of the art direction (REQ-ART-034) |
| `flat_colour` | `fn(&Material, &ArtDirection) -> Result<Rgba8, ArtDirError>` | Flat colour of a material, the palette entry of its middle band (REQ-ART-032) |
| `detail_density` | `fn(f64, &DetailDensity) -> f64` | Features per square metre at a view distance (REQ-ART-014) |
| `feature_admitted` | `fn(f64, f64, &DetailDensity) -> bool` | Diameter in metres and pixels per metre, evaluated at zoom 1 only; true when the feature is at least `min_feature_px` pixels (REQ-ART-014) |
| `landmark_admitted` | `fn(f64, &CharacterScale) -> Result<(), ArtDirError>` | Height in metres of a `landmark` object against `min_environment_ratio * reference_height_m`; `Err(LandmarkTooSmall)` when it is below (AC-ART-015.3) |
| `pattern_seed` | `fn(&Pattern) -> Seed` | Seed of a pattern (`materials-patterns.md`) |
| `pattern_repeat_m` | `fn(&PatternKind) -> f64` | Repeat length in metres of a kind: `period_m`, `cell_m`, `row_height_m` or `streak_period_m` (`materials-patterns.md`) |
| `pattern_admitted` | `fn(&Pattern, f64, f64) -> Result<(), ArtDirError>` | Parameter ranges, then the `pattern_lattice` conversion at the density (AC-ART-016.4), then `pattern_repeat_m * pixels_per_metre >= min_pattern_period_px` at zoom 1 (AC-ART-016.2). Every create, update and density or period change of a pattern calls it (AC-ART-016.1, AC-ART-016.3) |
| `pattern_lattice` | `fn(&Pattern, f64) -> Result<PatternLattice, ArtDirError>` | Boundary conversion of a pattern to lattice integers at a density; before the boundary, once per pattern and density (`materials-patterns.md`, ADR-0428) |
| `sample_pattern` | `fn(&PatternLattice, [i32; 2]) -> Result<PatternSample, ArtDirError>` | Tone offset at a surface-metric lattice point; integer only (`materials-patterns.md`, ADR-0428) |
| `outline_colour` | `fn(&OutlinePolicy, &ArtDirection, &Material) -> Result<PaletteIndex, ArtDirError>` | The outline colour of a material (`pixel-rules.md`, Outline pass) |
| `outline_pass` | `fn(&OutlinePolicy, u32, u32, &[OutlineSample], &[ArtPixel]) -> Result<Vec<ArtPixel>, ArtDirError>` | Whole-buffer outline pass over the covered pixels (`pixel-rules.md`, Outline pass; REN S8) |
| `check_constraints` | `fn(&VisualConstraints, &ShadeBuffer, &CheckContext) -> Result<ConstraintReport, ArtDirError>` | Measures and request checks (`constraints-metrics.md`) |

### type:ArtDirError

- **Owner:** ART

```rust
pub enum ArtDirError {
    // command-level state conditions
    DocumentNotFound,                       // err:artdir.document_not_found
    NoOverride,                             // err:artdir.no_override
    OverrideExists,                         // err:artdir.override_exists
    ReportNotFound,                         // err:artdir.report_not_found
    BufferNotFound,                         // err:artdir.buffer_not_found
    GoldenNotFound,                         // err:artdir.golden_not_found
    GoldenReasonMissing,                    // err:artdir.golden_reason_missing
    // field validation
    FieldOutOfRange { path: SmolStr },      // err:artdir.field_out_of_range
    UnknownProjection,                      // err:artdir.unknown_projection
    PaletteInvalid,                         // err:artdir.palette_invalid
    PaletteFull,                            // err:artdir.palette_full
    RampNotFound,                           // err:artdir.ramp_not_found
    RampInvalid,                            // err:artdir.ramp_invalid
    RampNotMonotonic,                       // err:artdir.ramp_not_monotonic
    RampDerivationInvalid,                  // err:artdir.ramp_derivation_invalid
    RampInUse,                              // err:artdir.ramp_in_use
    FamilyUnmapped,                         // err:artdir.family_unmapped
    BandsInvalid,                           // err:artdir.bands_invalid
    BandRampTooShort,                       // err:artdir.band_ramp_too_short
    LightInvalid,                           // err:artdir.light_invalid
    AtmosphereInvalid,                      // err:artdir.atmosphere_invalid
    DetailInvalid,                          // err:artdir.detail_invalid
    ScaleInvalid,                           // err:artdir.scale_invalid
    LandmarkTooSmall,                       // err:artdir.landmark_too_small
    ConstraintsInvalid,                     // err:artdir.constraints_invalid
    DitherInvalid,                          // err:artdir.dither_invalid
    OutlineInvalid,                         // err:artdir.outline_invalid
    LimitReached,                           // err:artdir.limit_reached
    NonFiniteInput,                         // err:artdir.non_finite
    NormalInvalid,                          // err:artdir.normal_invalid
    ScopeMismatch,                          // err:artdir.scope_mismatch
    BufferMismatch,                         // err:artdir.buffer_mismatch
    BufferTooLarge,                         // err:artdir.buffer_too_large
    // pattern and material
    PatternInvalid,                         // err:material.pattern_invalid
    EmissiveInvalid,                        // err:material.emissive_invalid
    PatternDomain,                          // err:material.pattern_domain
    GridInvalid,                            // err:material.grid_invalid
}
```

Each variant maps to exactly one code in `errors.md`. The mapping is the variant name in the table of
that file. Command-layer codes that no pure function produces (`err:material.not_found` and the
others marked "command layer" in `errors.md`) are produced by the material command handlers.

## Functional transformations

- `effective_art_direction` returns the override when present and the project value otherwise. It
  never merges fields (AC-ART-001.2).
- `derive_ramp` builds the steps by the algorithm of AC-ART-006.1. It returns the RGBA values and
  their lightness; `cmd:artdir.ramp_derive` appends the values to the palette and creates the ramp.
- `art_direction_hash` is a pure function of the value. Equal hashes mean equal values (AC-ART-026.1).
- `landmark_admitted(h, scale)` returns `Ok(())` when `h >= scale.min_environment_ratio * scale.reference_height_m`,
  and `Err(ArtDirError::LandmarkTooSmall)` otherwise. The comparison is evaluated in `f64` with both sides computed
  by the same operations for every caller. The error is produced by this function, which is the only producer of
  `err:artdir.landmark_too_small` (DEF-ART-R7-247).
- `shading_constants(bands, light)` returns `AMBIENT_Q15 = round_half_even(bands.ambient * 32768)` and
  `LIGHT_Q14[i] = round_half_even(light.to_light[i] * 16384)`, using the rounding of `pixel-rules.md`.
  `validate_art_direction` does not call it and changes no stored field.

## Algorithms

### OKLab and sRGB

Ramp derivation and palette ordering use OKLab (B. Ottosson, "A perceptual color space for image
processing", https://bottosson.github.io/posts/oklab/). These transforms run before the quantization boundary
only: at validation, at ramp derivation and in the generation of constant tables. No per-pixel rule reads an OKLab
value, so ART has no second nearest-colour metric (`pixel-rules.md`, Colour metric; ADR-0428). The forward transform is:

```text
l = 0.4122214708 R + 0.5363325363 G + 0.0514459929 B      (R, G, B linear sRGB in [0,1])
m = 0.2119034982 R + 0.6806995451 G + 0.1073969566 B
s = 0.0883024619 R + 0.2817188376 G + 0.6299787005 B
l' = cbrt(l); m' = cbrt(m); s' = cbrt(s)                    (cbrt from eidovra-math, libm)
L = 0.2104542553 l' + 0.7936177850 m' - 0.0040720468 s'
a = 1.9779984951 l' - 2.4285922050 m' + 0.4505937099 s'
b = 0.0259040371 l' + 0.7827717662 m' - 0.8086757660 s'
```

The inverse transform is:

```text
l' = L + 0.3963377774 a + 0.2158037573 b
m' = L - 0.1055613458 a - 0.0638541728 b
s' = L - 0.0894841775 a - 1.2914855480 b
l = l' * l' * l'; m = m' * m' * m'; s = s' * s' * s'      (cube by two multiplications)
R =  4.0767416621 l - 3.3077115913 m + 0.2309699292 s
G = -1.2684380046 l + 2.6097574011 m - 0.3413193965 s
B = -0.0041960863 l - 0.7034186147 m + 1.7076147010 s
```

```noema oklab.transfer
def math.srgb_decode :: f64 -> f64.
def math.srgb_encode :: f64 -> f64.
def oklab.oklch :: f64 -> f64 -> array(f64).
math.srgb_decode(C) := (C =< 0.04045 -> C / 12.92 ; math.pow((C + 0.055) / 1.055, 2.4)).
math.srgb_encode(X) := (X =< 0.0031308 -> 12.92 * X ; 1.055 * math.pow(X, 1.0 / 2.4) - 0.055).
oklab.oklch(A, B) := [math.sqrt(A * A + B * B), (math.atan2(B, A) * 180.0) / math.pi()].
```

`math.pow`, `math.sqrt` and `math.atan2` are the `eidovra-math` functions; the powers `2.4` and `1.0 / 2.4` are the `f64` constants (the quotient is one rounded division). The hue is `atan2(b, a)` in `f64` radians times `180` divided by `pi`, in degrees, with the range of `atan2`, `(-180, 180]`. The hue is not shifted: it stays in `(-180, 180]` degrees, as `atan2` gives it.

```noema oklab.transform
def oklab.forward :: f64 -> f64 -> f64 -> array(f64).
def oklab.inverse :: f64 -> f64 -> f64 -> array(f64).
oklab.forward(R, G, B) := oklab.forward_lms(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B, 0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B, 0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B).
oklab.forward_lms(L1, M1, S1) := oklab.forward_lab(math.cbrt(L1), math.cbrt(M1), math.cbrt(S1)).
oklab.forward_lab(L, M, S) := [0.2104542553 * L + 0.7936177850 * M - 0.0040720468 * S, 1.9779984951 * L - 2.4285922050 * M + 0.4505937099 * S, 0.0259040371 * L + 0.7827717662 * M - 0.8086757660 * S].
oklab.inverse(L, A, B) := oklab.inverse_lms(L + 0.3963377774 * A + 0.2158037573 * B, L - 0.1055613458 * A - 0.0638541728 * B, L - 0.0894841775 * A - 1.2914855480 * B).
oklab.inverse_lms(L1, M1, S1) := oklab.inverse_rgb((L1 * L1) * L1, (M1 * M1) * M1, (S1 * S1) * S1).
oklab.inverse_rgb(L, M, S) := [4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S, -1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S, -0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S].
```

Every operation of the block is one IEEE-754 binary64 operation rounded to nearest, ties to even, evaluated in the order the parentheses and the left associativity of `+` and `-` give, with no fused multiply-add (`contracts.md` section 10). `math.cbrt` is `cbrt` of `eidovra-math`. The cube is `(x * x) * x`, two multiplications.

The sRGB transfer function (contracts section 11) maps an encoded channel `c` in [0,1] to linear
`c / 12.92` when `c <= 0.04045`, otherwise `((c + 0.055) / 1.055)^2.4`. The inverse maps linear `c`
to `12.92 c` when `c <= 0.0031308`, otherwise `1.055 c^(1/2.4) - 0.055`. The powers `2.4` and `1/2.4`
are evaluated by the `eidovra-math` wrapper (contracts section 10 rule 3). The linear-to-encoded direction of this transfer, `srgb_encode(x)` = `1.055 x^(1/2.4) - 0.055` above `0.0031308` and `12.92 x` at or below it, is the function from which `pixel-rules.md` generates the constant table `SRGB_ENCODE_Q16` once (ADR-0426). The per-pixel rules themselves read only that table and use no power function.

The OKLCH form is `C = sqrt(a^2 + b^2)` and `h = atan2(b, a)` in degrees (`h * 180 / pi`).

### Gamut bisection

Used only by `derive_ramp` (AC-ART-006.1). For a candidate chroma `C` at lightness `L_i` and hue
`h_i`, `in_gamut(C)` is true when the three linear channels `R, G, B` computed from `(L_i, C, h_i)`
by the inverse transform all lie in the closed interval `[0, 1]`, tested before the sRGB transfer.

```text
gamut_chroma(L, C0, h):
  if in_gamut(C0): return C0
  lo = 0.0; hi = C0
  repeat 32 times:
      mid = (lo + hi) / 2                    // f64 addition then division by 2
      if in_gamut(mid): lo = mid            // keep the largest value inside
      else:             hi = mid
  return lo
```

```noema oklab.gamut
def oklab.gamut_chroma :: f64 -> f64 -> f64 -> f64.
def oklab.bisect :: f64 -> f64 -> f64 -> f64 -> u8 -> f64.
oklab.gamut_chroma(L, C0, H) := (oklab.in_gamut(L, C0, H) -> C0 ; oklab.bisect(L, 0.0, C0, H, 32)).
oklab.bisect(L, Lo, Hi, H, 0) := Lo.
oklab.bisect(L, Lo, Hi, H, N) := (oklab.in_gamut(L, (Lo + Hi) / 2.0, H) -> oklab.bisect(L, (Lo + Hi) / 2.0, Hi, H, N - 1) ; oklab.bisect(L, Lo, (Lo + Hi) / 2.0, H, N - 1)).
```

Each step computes `mid = (lo + hi) / 2.0` as an `f64` addition then a division by 2 (exact), 32 times, and returns `lo`. `oklab.in_gamut(L, C, H)` holds when the three linear channels of `oklab.inverse` at `(L, C cos h, C sin h)` all lie in `[0, 1]`; the conversion of `(C, h)` to `(a, b)` is `a = C * cos(h_rad)` and `b = C * sin(h_rad)` with `h_rad = h * pi / 180` in `f64`, `cos` and `sin` being the `math.cos` and `math.sin` of `eidovra-math`.

`lo = 0` is always inside the gamut when `L` is in `[0, 1]` (the colour is grey), so `lo` is a valid
result. The returned value is `lo`, never `hi`.

## State transitions

Art direction is value state, not a state machine. A command replaces the `ArtDirection` or one of its
fields as a whole and records the change in the history (PER). No partially valid state exists: a
command that would produce an invalid value returns its error and leaves the state unchanged
(contracts section 4).

## Mathematical semantics

- Shading value and band quantization: `pixel-rules.md`.
- Pixel density: a world length of `d` metres spans `d * pixels_per_metre` output pixels along the
  projection's horizontal axis at zoom 1 (contracts section 7.1).
- The atmosphere distance mapping is piecewise linear between `near_m` and `far_m` in exact integer form on
  distances in 1/256 metre (`pixel-rules.md`, ADR-0426).
- The pixel density and the surface lattice are one quantity: `metric_fixed` is `floor(256 * metric * pixels_per_metre)`.

## Invariants

- INV-ART-001 to INV-ART-004 and INV-ART-011 (`requirements-model.md`).
- Every stored `ArtDirection` has `pixels_per_metre` finite and in [1, 256] and a finite value of every float field.

## Error behaviour

Errors are the codes of `errors.md`. Validation runs before any state change. Each error carries the
path of the offending field in `CommandError::path` (contracts section 16). A pure function returns
the variant of `ArtDirError` and never panics.

## Edge cases

- A ramp that is not the default of a family, not the haze ramp, not an emissive rule target and not
  used by a material may be removed.
- A document override that is removed reverts the document to the project value; nothing is copied
  back.
- `pixels_per_metre` at 256.0 with `min_feature_px` at 8 is valid.
- A band count of 2 with one threshold is valid; its `band_steps` must still fit the ramps.
- A threshold spacing equal to `transition_width` is refused (INV-ART-004): the windows would touch.

## Resource constraints

| Limit | Value | Enforced by |
|---|---|---|
| Palette entries | 1 to 256 (RAS limit for indexed colour) | `validate_art_direction`, `cmd:artdir.set_palette`, `cmd:artdir.ramp_derive` |
| Ramps per art direction | 1 to 64 | `validate_art_direction`, `cmd:artdir.ramp_create` |
| Steps per ramp | 2 to 8 | `validate_art_direction` |
| Bands | 2 to 6 | `validate_art_direction` |
| Materials per project | 4096 | `cmd:material.create` |
| Patterns per project | 1024 | `cmd:material.pattern_create` |
| Buffer side | 1 to 16384 pixels | `cmd:artdir.check_render`, `check_constraints` |
| Buffer pixels | at most 4194304 (2^22) | `cmd:artdir.check_render`, `check_constraints` (AC-ART-027.3) |

## Platform considerations

Art direction data is plain serializable data and behaves identically on native, wasm32 and in the emitted
WGSL. Validation and ramp derivation follow contracts section 10 (`f64`, with `libm` for `cbrt`, `pow` and
`atan2`), and their results are stored as values. The per-pixel rules after the boundary are integer
(ADR-0426), so no float ever reaches the GPU path through this file.

## Security considerations

Art direction contains no paths, scripts or external references. Its only external reference is the
projection key, which is validated against the REN table.

## Interaction behaviour

The art direction panel and the palette editor are UI concerns. They issue ART commands and show the
text of the error code. They keep no art direction state of their own; the panel reads the value
through `qry:artdir.effective`.

## Testing requirements

`testing.md`: TEST-ART-001 to TEST-ART-008 for this file, and TEST-ART-009 for the derivation.

## Acceptance criteria

`requirements-model.md`: REQ-ART-001 to REQ-ART-008, REQ-ART-015, REQ-ART-027 and REQ-ART-034, with
INV-ART-001 to INV-ART-004 and INV-ART-011. The atmosphere rule of `atmosphere_level` is REQ-ART-013.

## References

- Ottosson, B., "A perceptual color space for image processing" (OKLab), https://bottosson.github.io/posts/oklab/
- Contracts section 7.1 (pixels_per_metre), section 10 (numerics), section 11 (colour): `spec/architecture/contracts.md`
- ADR-0014 (textual initial target), ADR-0400 (palette indices only), ADR-0401 (full-replacement override), ADR-0417 (ART owns the per-pixel rules), ADR-0420 (projection carries no density), ADR-0423 (density range), ADR-0424 (encoded band scalar), ADR-0425 (32-bit word widths), ADR-0426 (integer shading), ADR-0427 (palette identity, views, references): `spec/decisions/`; ADR-0015 and ADR-0016 bind the emitted code and the integer pipeline.
