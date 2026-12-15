# Common model of the domain generation grammars (GRM)

Owner: GRM. This file is the single definition of the types and error codes that every grammar library of
this owner directory shares: the plan header, the stage identifier, the diagnostic record and the shared
`err:grm.*` codes (ruling R6.7, `architecture/rulings-r1.md`). The fauna grammars (`fauna/`) and the flora and
environment grammars (`flora-env/`) adopt these types and delete their own stage, diagnostic and header types.
Kind-specific documents add only their own plan fields, stages and error codes.

Governing rules, from `architecture/contracts.md` and ADR-0015 and ADR-0016:

- Grammar evaluation is a pure function of its input record. No stage reads the clock, the file system, the
  environment or global state (contracts §2).
- Every grammar library is a Noema definition library and is emitted as Rust (ADR-0015). Its values are `f64`
  domain values before the quantization boundary of ADR-0016. No grammar stage defines post-boundary arithmetic.
- Errors are values. A grammar stage that fails returns a diagnostic and no partial output (contracts §16).

---

## 1. Plan header

### type:GrmKind
- **Owner:** GRM

```rust
/// One variant per grammar library or kind. The fauna grammars are one library (`Fauna`). The flora and
/// environment kinds are listed as in `flora-env/01-common-model.md` §1.1, which owns their meaning.
pub enum GrmKind {
    Fauna,
    Tree, Bush, Grass, Flower, RootSystem, Vine, Rock, TerrainFormation, WaterBody,
    Building, Prop, FxParticle, FxAtmosphere,
}
```

### type:GrmPlanHeader
- **Owner:** GRM

```rust
/// The header that begins every grammar plan. Seeds, art inputs and pixel scales are not header fields: they
/// are inputs of one pipeline run (for fauna, `GrammarInput` in `fauna/01-plan-model.md` §1.4).
pub struct GrmPlanHeader {
    pub kind: GrmKind,
    pub grammar_version: u32,                 // must equal GRM_GRAMMAR_VERSION (err:grm.unknown_grammar_version otherwise)
}

/// The version of every grammar library in this directory. A plan whose header carries another value is
/// rejected before any other field is read.
pub const GRM_GRAMMAR_VERSION: u32 = 1;
```

Rule. A library never accepts two versions at once. Migration of stored plans is a persistence concern (PER), not
a grammar concern. A change to any output of a library requires a new `grammar_version` and a superseding ADR in
the GRM range (ADR-0250 to ADR-0299).

---

## 2. Stage identifiers

### type:GrmStage
- **Owner:** GRM

```rust
/// The stage identifiers of every grammar library. Each library runs its own subset in its own order, stated
/// in its kind documents. A stage that a library does not use is never reported by it.
pub enum GrmStage {
    // Fauna pipeline (fauna/02-pipeline.md §2)
    S0Instantiate, S1Expand, S2Segment, S3Extremity, S4Skeleton, S5Skin,
    S6Sockets, S7Colliders, S8Ik, S9Surface, S10Regions, S11Assemble,
    // Flora and environment pipeline (flora-env/01-common-model.md §3)
    Envelope, Skeleton, Radii, Surface, Emit, Atmosphere, Foliage, Displace, Facets, Materials,
    Readability, Physics, Colliders, Assemble,
}
```

The flora pipeline has fourteen stages (flora-env/01-common-model.md §3); `Emit` and `Atmosphere` belong to the effect kinds and `Facets` to Rock. The two `Skeleton`, `Surface`, `Colliders` and `Assemble` names of the flora pipeline and the `S4Skeleton`,
`S9Surface`, `S7Colliders` and `S11Assemble` names of the fauna pipeline are distinct variants. A diagnostic
carries the variant, so the library that raised it is never in doubt.

---

## 3. Diagnostics

### type:GrmSeverity
- **Owner:** GRM

```rust
pub enum GrmSeverity { Error, Warning }
```

### type:GrmDiagnostic
- **Owner:** GRM

```rust
pub struct GrmDiagnostic {
    pub severity: GrmSeverity,
    pub code: GrmCode,                        // Error(GrmErrorCode) when severity is Error; Warning(GrmWarningCode) when Warning
    pub stage: GrmStage,
    pub key: Option<SemanticKey>,             // the copy or entity concerned; None for whole-artifact diagnostics
    pub measured: Option<f64>,                // the value that failed, when numeric
    pub limit: Option<f64>,                   // the bound it was compared with, when numeric
    pub details: ErrorDetails,                // ARCH's type (architecture/commands.md); built by grm_error_details (below)
}

pub enum GrmCode { Error(GrmErrorCode), Warning(GrmWarningCode) }
```

Failure carrier. `GrmDiagnostic` with severity `Error` is the only failure value of every grammar library. A stage that
fails returns it, and no partial output is returned with it. No second failure type exists in this directory, and no
kind document declares its own error enum: `GrmErrorCode` below is the one typed enum of every `err:grm.*` code. Each
warning is a `GrmDiagnostic` with severity `Warning`.

Policy. An `Error` stops the pipeline after the stage that raised it, and no artifact is returned. A `Warning` is
recorded and the pipeline continues. Diagnostics are reported in order `(stage, key bytes, code)`, so two runs of
the same input report the same list. `key bytes` is the UTF-8 byte string of `key`, and a diagnostic with `key = None`
sorts before every keyed one; `code` orders by declaration order, with the `GrmErrorCode` variants before the
`GrmWarningCode` variants. Every list of diagnostics of this directory is ordered so: `GrmOutput.diagnostics`
(`flora-env/01` §6), the fauna `diagnostics` list (`fauna/08` §1) and the list an error returns. `SemanticKey` is not defined by GRM: it is SYN's type (ruling R3.4, owner SYN, the
type and its constructor), and its text grammar is that of `data-model/identity.md` §3.2. GRM builds keys only through
SYN's constructor. The type is not yet headed in SYN's documents (DEF-SYN-R2-130), so this file names it in prose.

### type:GrmErrorCode
- **Owner:** GRM

```rust
// The one typed error enum of the grammars. One variant per err:grm.* identifier: the six codes of §4, the codes of
// fauna/08 §2 and the codes of flora-env/01 §10. The variant is the identifier in CamelCase (err:grm.plan_key_syntax is
// GrmErrorCode::PlanKeySyntax). Its fields are the ErrorDetails keys of the code, in snake_case, and nothing else; the
// key of the copy concerned is GrmDiagnostic.key and is never a field. Warnings are not in this enum.
pub enum GrmErrorCode {
    // Shared codes (§4)
    UnknownGrammarVersion { found: u32, expected: u32 },
    ParamOutOfRange { field: SmolStr, value: f64, min: f64, max: f64 },
    ParamRelationViolated { relation: SmolStr, values: Vec<f64> },
    NonfiniteValue { field: SmolStr },
    BudgetExceeded { budget: SmolStr, limit: u64, observed: u64 },
    NonpositiveValue { field: SmolStr, value: f64 },
    // Fauna codes (fauna/08 §2)
    PlanKeySyntax { measured: u64, limit: u64 },
    PlanMirrorDegenerate,
    PlanChainBranching { measured: u32, limit: u32 },
    RigNameTooLong { measured: u32, limit: u32 },
    PatternSampleFailed { art_error: SmolStr },
    SemanticKeyCollision { ordinal: u32 },
    PlanDuplicateKey,
    PlanChainDetached,
    PlanSymmetryMismatch,
    PlanNoRoot { role: SmolStr, count: u32 },
    PlanProfileInvalid { stations: u32 },
    PlanSpreadInvalid { spread: SmolStr },
    PlanTooManyChildren { measured: u32, limit: u32 },
    PlanDepthExceeded { measured: u32, limit: u32 },
    PlanTooManySegments { measured: u32, limit: u32 },
    PlanTooManyAppendages { measured: u32, limit: u32 },
    PlanExtremityInvalid { variant: SmolStr, measured: Option<u32>, limit: Option<u32> },
    IkChainLength { measured: u32, limit: u32 },
    IkRoleInvalid,
    PlanPatternBindingInvalid { index: u32, period_px: Option<f64> },
    PlanFamilyInvalid { family: SmolStr },
    Internal { stage: GrmStage },
    // Flora and environment codes (flora-env/01 §10)
    AttractorPlacementFailed { attempts: u32, requested: u32 },
    AnchorUnresolved { anchor_key: SmolStr },
    FootprintInvalid { reason: FootprintReason },
    HeightfieldSizeInvalid { size: u32 },
    GridInvalid { reason: SmolStr },
    WaterLevelOutsideBasin { level: f64, min: f64, max: f64 },
    ColliderHullDegenerate { points: u32 },
    ReadabilityUnsatisfiable { rule: SmolStr, part: SmolStr },
    OpeningOutOfBounds { face: u32, opening: u32 },
    PropDimensionInvalid { field: SmolStr, value: f64 },
    EmitterInvalid { field: SmolStr, value: f64 },
    FamilyMemberInvalid { kind: GrmKind, member_index: u32, attempts: u32, last_error: Box<GrmDiagnostic> },
}

/// The one function that builds the `details` of a GrmDiagnostic from its code (architecture/commands.md rule E3).
/// Its keys are exactly the field names of the variant, and it has no other key. The variant of a code is fixed, so
/// two builds of one code give one ErrorDetails.
pub fn grm_error_details(code: &GrmErrorCode) -> ErrorDetails;
```

The keys of each code are listed in the tables of §4, `fauna/08` §2 and `flora-env/01` §10. A table that gives no key for
a code means the variant has no fields. `FootprintReason` is defined in `flora-env/14-output-types.md` §3.

### type:GrmWarningCode
- **Owner:** GRM

```rust
// Warnings carry no err:grm.* identifier (they are not failures). Each is defined once, here, and is referenced by
// its variant name. Its meaning and rule are in the kind document named beside it.
pub enum GrmWarningCode {
    BlendBelowPixel, PartBelowReadable,                                   // fauna/08 §4
    ThinPartKept, ThinPartDropped, ColliderSimplified, BudgetNearLimit,   // flora-env/01 §6
    NoPhysicsRequested, UnreachedAttractors, ResidualRadiusClamped, ChainSplit, SegmentCountClamped, HeroTierLimit,
}
```

---

## 4. Shared error codes

The codes below are defined here and are reused, not redefined, by every grammar library of this directory. Each
kind document lists its own codes, and it must not define any code of this table.

| Code | Severity | Meaning | `GrmErrorCode` variant and ErrorDetails keys |
|---|---|---|---|
| `err:grm.unknown_grammar_version` | error | A plan header's `grammar_version` differs from `GRM_GRAMMAR_VERSION`, or the schema prefix of a serialized plan differs | `UnknownGrammarVersion`: `found`, `expected` |
| `err:grm.param_out_of_range` | error | A numeric field lies outside its declared range | `ParamOutOfRange`: `field`, `value`, `min`, `max` |
| `err:grm.param_relation_violated` | error | A cross-field rule of a family or kind document fails | `ParamRelationViolated`: `relation`, `values` |
| `err:grm.nonfinite_value` | error | A field or intermediate value is NaN or infinite; the intermediate is named by `field` and the stage by `GrmDiagnostic.stage` | `NonfiniteValue`: `field` |
| `err:grm.budget_exceeded` | error | A resource budget of the library is exceeded | `BudgetExceeded`: `budget`, `limit`, `observed` |
| `err:grm.nonpositive_value` | error | A field that the declaration requires to be strictly positive is zero or negative | `NonpositiveValue`: `field`, `value` |

Lowering of budgets. A library's budgets are upper bounds. A caller may pass a lower budget for one run, under the
rule of ADR-0296; a run never raises one. A run that exceeds a lowered budget fails with `err:grm.budget_exceeded`
and the lowered value as `limit`.

---

## 5. Artifact record

### type:GrmArtifacts
- **Owner:** GRM

```rust
/// The record of one run of a native library, returned unchanged by SYN's `qry:generator.artifacts`
/// (`synthesis/libraries-and-mounts.md` §4) and held in `GenerationOutput.artifacts`. One variant per `GrmKind`,
/// in the order of `GrmKind`. The variant is the kind of the library that ran, so a consumer never guesses it.
pub enum GrmArtifacts {
    Fauna(CreatureArtifacts),                 // fauna/02-pipeline.md §1; the only variant with a skeleton
    Tree(GrmOutput), Bush(GrmOutput), Grass(GrmOutput), Flower(GrmOutput), RootSystem(GrmOutput), Vine(GrmOutput),
    Rock(GrmOutput), TerrainFormation(GrmOutput), WaterBody(GrmOutput), Building(GrmOutput), Prop(GrmOutput),
    FxParticle(GrmOutput), FxAtmosphere(GrmOutput),   // GrmOutput: flora-env/01-common-model.md §6
}
```

Rules.

1. The `kind` of `GrmOutput` (and the `header.kind` of `CreatureArtifacts`) equals the variant. A record whose variant
   and kind differ is a defect of the library, not an input error.
2. The record holds no built RIG skeleton and no list of IK chains or contact points as separate fields. `CreatureArtifacts`
   carries the articulation as a RIG `SkeletonPlan`, and RIG derives the chains and contact points from that plan in
   `build_skeleton` (`rigging/generation.md` §1.2). Two readings of the record give the counts that a consumer needs, both
   computed from `CreatureArtifacts.articulation.joints` and nowhere else:
   - **IK chains.** One chain per joint whose `limb` is `Some`. The number of links of the chain is `limb.links`, and its
     pole target is `limb.pole`.
   - **Contact points.** One contact point per joint whose `role` is `BoneRole::Foot`, with the radius `contact_radius`
     of that joint.
   The bone count is `articulation.joints.len()`, and the segment count is `segments.len()`.
3. The counts of `reference-scenarios/SCN-01-creature-synthesis.md` step 9 (18 segments, 18 bones, 4 IK chains of 3
   links with pole targets, 4 contact points) are these readings of the `Fauna` variant. A consumer that needs the
   built chains and contacts with their ids reads them from the skeleton that RIG builds from `articulation`
   (`rigging/generation.md` §1.2); the two agree because RIG creates exactly one chain per `Some` limb and one contact
   point per `Foot` joint (AC-RIG-040.2).

---

## 6. Library names, versions and outputs

SYN's native library table (`synthesis/libraries-and-mounts.md` §2) fixes one library id per `GrmKind`. The library name
is the name of the descriptor of that kind, in the table below. Each name matches `[a-z0-9][a-z0-9._-]*`, is 1 to 64 bytes
and is unique among the fourteen (`synthesis/instances-and-versioning.md` §2). Every library has `grammar_version` equal
to `GRM_GRAMMAR_VERSION` (§1), which is 1, and one declared output.

| `GrmKind` variant | Descriptor name | `grammar_version` | Declared outputs (`OutputSpec` name, type) | Artifact variant |
|---|---|---|---|---|
| `Fauna` | `fauna` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Fauna` |
| `Tree` | `flora.tree` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Tree` |
| `Bush` | `flora.bush` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Bush` |
| `Grass` | `flora.grass` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Grass` |
| `Flower` | `flora.flower` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Flower` |
| `RootSystem` | `flora.root_system` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::RootSystem` |
| `Vine` | `flora.vine` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Vine` |
| `Rock` | `flora.rock` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Rock` |
| `TerrainFormation` | `flora.terrain_formation` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::TerrainFormation` |
| `WaterBody` | `flora.water_body` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::WaterBody` |
| `Building` | `flora.building` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Building` |
| `Prop` | `flora.prop` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::Prop` |
| `FxParticle` | `flora.particles` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::FxParticle` |
| `FxAtmosphere` | `flora.fog` | 1 | `parts`, `GenType::Parts` | `GrmArtifacts::FxAtmosphere` |

Rules.

1. The names `flora.tree`, `flora.water_body`, `flora.fog` and `flora.particles` of SCN-02 and SCN-03 are confirmed
   unchanged, as are `flora.bush`, `flora.grass`, `flora.flower` and `flora.rock` of `flora-env/01-common-model.md` §1.4.
   The five kinds without a shipped flora-env entry (`RootSystem`, `Vine`, `TerrainFormation`, `Building`, `Prop`) are
   named here, because the native table of SYN has a library for every kind.
2. The single output `parts` is the part list of the run (`GrmOutput.parts` for flora and environment kinds, the
   `PartMesh` list for `Fauna`). The structured record is not a named output: it is `GenerationOutput.artifacts`,
   read by `qry:generator.artifacts` (§5).
3. The descriptor of the fauna library is `FaunaLibraryDescriptor` (`fauna/09-library-exposure.md` §1), whose `library`
   field is `fauna`. The flora and environment descriptors take their name from this table.
4. A name is changed only by a new `grammar_version` and a superseding ADR in the GRM range (§1).

---

## 7. Requirements

No requirement is defined in this file. Its definitions are types and codes. Each kind document's test document
verifies the use of these types and codes by its library.

## 8. Decisions

- ADR-0277 — the grammar error namespace is `grm`, and GRM defines no commands or queries.
- ADR-0294 — the error namespace of the fauna grammars is `err:grm.*`.
- ADR-0296 — the fauna library is a native Noema definition library; fuel, limit lowering, node keys, diagnostics
  and versioning of native libraries.
- ADR-0297 — the fauna `CreaturePlan` embeds `GrmPlanHeader` of this file; it supersedes the header position of
  ADR-0295.

### 6.1 Mapping of fauna `PartMesh` values to `GenPart` (rule PM-MAP)

The single output `parts` of the `fauna` library is the list of `PartMesh` values of `CreatureArtifacts.parts`
(`fauna/02-pipeline.md` §1), one per (copy, kind). SYN's native library boundary turns each `PartMesh` into one `GenPart`
(`synthesis/language/types.md` §3.1), in the order of `CreatureArtifacts.parts`, by this table:

| `GenPart` field | Value |
|---|---|
| `key` | `PartMesh.key`, the semantic key of the segment copy |
| `emitter` | the node path of `fauna/02-pipeline.md` §5 for the stage that made the part: `grm.segment` (S2) for kind `Body`, `grm.extremity` (S3) for kind `Extremity`, followed by one element `"<ancestor key>#<ancestor ordinal>"` per ancestor of the copy |
| `ordinal` | `PartMesh.ordinal`, the ordinal of the copy (`fauna/01-plan-model.md` §3.5) |
| `body` | `PartBody::Mesh(PartMesh.mesh)` |
| `transform` | the rest transform `T_child` of the copy (`fauna/03-articulation.md` §2.1), after the ground shift |
| `tags` | the single tag `body` for kind `Body` and the single tag `extremity` for kind `Extremity` |
| `material` | `None` |

The Body part and the Extremity part of one segment copy have the same `key` and the same `ordinal`, and are told apart by
the `emitter` (`grm.segment` against `grm.extremity`), so the identity `(emitter, key, ordinal)` of each is unique and a
Surface anchor (EDIT) names exactly one of them. The Body part of the copy with ordinal 0 of a key has `ordinal` 0 of that key
under the emitter `grm.segment`; this is the row that `SCN-01` step 9 selects for `trunk.leg_hind.right.shin.foot`, and
`qry:generator.parts` lists the Extremity row of the same copy under `grm.extremity` with `ordinal` 0. A copy that has no extremity
produces no `grm.extremity` row. The `fingerprint` is computed by SYN (`semantics/seeds-and-keys.md` §5.1) and is not a GRM value.

### 6.2 Parameter rows and SYN's `ParamSpec` (rule PR-MAP)

GRM declares each numeric field as a row of a constant table, of type `ParamRow`, and each `Bool` field as a `BoolRow`
(`flora-env/01` §2.1). GRM has no parameter
type that SYN reads. A library descriptor maps every row to SYN's `ParamSpec` (`synthesis/instances-and-versioning.md` §2:
`name: SmolStr`, `ty: GenType`, `default: GenValue`, `range: Option<(GenValue, GenValue)>`) by this table, row for row:

| SYN `ParamSpec` field | Value taken from the `ParamRow` |
|---|---|
| `name` | `name`, as `SmolStr` |
| `ty` | `GenType::Int` when `unit` is `Count`; otherwise `GenType::Scalar(d)`, where `d` is the `Dim` of the unit by §6.3 |
| `default` | `GenValue::Int(default)` for `Count`; for `Degree`, `GenValue::Scalar { value: default · pi / 180, dim: Dim::ANGLE, unit: None }`; otherwise `GenValue::Scalar { value: default, dim: d, unit: None }` |
| `range` | `Some((min, max))` in the same `GenValue` form, with the same conversion for `Degree`; present for every `ParamRow`, because every `ParamRow` has finite bounds |
| `jitter` | not carried, because SYN's `ParamSpec` has no jitter field. The variation rule of `flora-env/01` §9 reads the jitter from GRM's own table. Every fauna row has jitter 0 (`fauna/09` rule 4), so no fauna descriptor carries one |

Rule. A descriptor's `params` are the mapped rows of its family, in table order. A `BoolRow` maps to `ty = GenType::Bool`,
`default = GenValue::Bool(default)` and `range = None`; it has no jitter and no bounds. The mapping is the only path from a
GRM row to SYN; no GRM type is read by SYN directly.

### 6.3 Dimension of each `ParamUnit` (rule PU-DIM)

SYN's `Dim` is an integer exponent vector over the five base dimensions in the fixed index order of
`synthesis/language/types.md` §1: 0 Length, 1 Angle, 2 Time, 3 Pixel, 4 Mass. Every `ParamUnit` of `flora-env/01` §2.1 has
the vector below, and no other. The exponents of every entry lie in `-4..=4` (`types.md` §1).

| `ParamUnit` | `Dim.exp` (Length, Angle, Time, Pixel, Mass) | `Dim` form | Stored `f64` value |
|---|---|---|---|
| `Metre` | `[1, 0, 0, 0, 0]` | `Dim::LENGTH` | metres |
| `MetrePerSecond` | `[1, 0, -1, 0, 0]` | Length · Time⁻¹ | metres per second |
| `MetrePerSecondSquared` | `[1, 0, -2, 0, 0]` | Length · Time⁻² | metres per second squared |
| `Radian` | `[0, 1, 0, 0, 0]` | `Dim::ANGLE` | radians |
| `Degree` | `[0, 1, 0, 0, 0]` | `Dim::ANGLE` | degrees in the table; radians in SYN (rule above) |
| `Count` | none | `GenType::Int` | integer, no dimension |
| `Ratio` | `[0, 0, 0, 0, 0]` | `Dim::DIMENSIONLESS` | ratio |
| `Fraction` | `[0, 0, 0, 0, 0]` | `Dim::DIMENSIONLESS` | multiplier |
| `Kilogram` | `[0, 0, 0, 0, 1]` | `Dim::MASS` | kilograms |
| `Newton` | `[1, 0, -2, 0, 1]` | kg · m · s⁻² | newtons |
| `Second` | `[0, 0, 1, 0, 0]` | `Dim::TIME` | seconds |
| `Pascal` | `[-1, 0, -2, 0, 1]` | kg · m⁻¹ · s⁻² | pascals |
| `Hertz` | `[0, 0, -1, 0, 0]` | s⁻¹ | hertz |
| `Pixel` | `[0, 0, 0, 1, 0]` | `Dim::PIXEL` | raster pixels |

`Ratio` and `Fraction` are dimensionless. `Pixel` is the base dimension `Dim::PIXEL`, not dimensionless. A `Degree` row is
authored and validated in degrees, and the descriptor converts each of its values once by `value · pi / 180`, the rule of
`fauna/01` §5.2, so a SYN value with dimension `Dim::ANGLE` is always in radians (`contracts.md` §7.1).
