# 01 — Common model for domain generation grammars

This document fixes what every domain grammar in this directory shares: the kinds, the plan header,
the parameter-declaration convention, the stage pipeline, semantic-key rules, the output envelope,
budgets, incremental regeneration, family variation and error codes. Streams, seeds and value noise
are in `01a-streams-and-noise.md` (the former §4). Kind-specific documents (02 to 07) only add their own
plan fields, stages and outputs on top of this model. Output types that the envelope refers to but
does not define are in `14-output-types.md`.

Governing rules, all from `architecture/contracts.md`:

- Grammar evaluation is a pure function of `(plan, seed, grammar_version)`, plus, for a vine only, the
  resolved anchor position of §7.1. No ambient state, no clock, no OS randomness (contracts §2, §12).
- Continuous quantities are `f64`; NaN and infinity are rejected at every boundary (contracts §10.4).
- Derived entities get derived ids from `DerivationKey` (contracts §6.3). This directory defines the
  semantic keys that feed that key.
- Long evaluation runs as a job (contracts §14). The grammar functions here are written as pure
  stage functions so that a job can call them one stage at a time.

## 1. Kinds and library structure

### 1.1 Grammar kinds

The kind enumeration is `type:GrmKind` of `synthesis/grammars/common.md` §1, which is the only definition of it. Its
flora and environment variants are the thirteen kinds below; each names one plan type and one output type:

| Variant | Document | Plan type |
|---|---|---|
| `Tree` | 02 | `TreePlan` |
| `Bush`, `Grass`, `Flower` | 03 | `BushPlan`, `GrassPlan`, `FlowerPlan` |
| `RootSystem`, `Vine`, `Rock` | 04 | `RootPlan`, `VinePlan`, `RockPlan` |
| `TerrainFormation`, `WaterBody` | 05 | `TerrainFormationPlan`, `WaterBodyPlan` |
| `Building`, `Prop` | 06 | `BuildingPlan`, `PropPlan` |
| `FxParticle`, `FxAtmosphere` | 07 | `ParticleEffectPlan`, `AtmosphericEffectPlan` |

The discriminant set is closed. Adding a kind is a grammar change: it requires a new `grammar_version` for the
affected library and a new ADR in the GRM range (0250–0299, shared with SYN), numbered above the ADRs listed in §12.

### 1.2 Library versions

Every library has a `grammar_version`. The constant is `GRM_GRAMMAR_VERSION` of `synthesis/grammars/common.md` §1, fixed at
`1` for all thirteen kinds. A plan whose header carries a version other than that constant is rejected with
`err:grm.unknown_grammar_version` (common.md §4). A library never accepts two versions at once: migration of stored plans is
a PER migration, not a grammar concern.

The stage enumeration of §3 and the diagnostic type of §6 are the types of `synthesis/grammars/common.md` (§2 and §3). This
document names them and does not redefine them.

### 1.3 Plan header and run input

Every plan type of 02 to 07 has two fields. `header` is `type:GrmPlanHeader` of `synthesis/grammars/common.md` §1 (kind and
grammar version only). `run` is the flora-env run input below, which holds the values that common.md §1 excludes from the
header: the seed, the art direction and the ordinal base of one evaluation. Plans are plain serializable data (contracts §3).

```rust
pub struct GrmRunInput {                      // flora-env only; not a header field (common.md §1)
    pub seed: Seed,                           // Seed: contracts §12
    pub art_direction: Option<Id<ArtDirection>>, // ART; None means the project default
    pub ordinal_base: u32,                    // added to family member index; 0 for a single asset
}
```

`ordinal_base` exists so that a family member can be generated with the same plan but a distinct `variant` stream when
SYN's `VariationSet` asks for it. Stream derivation rules are in `01a` §4. A stream derivation reads `run.seed` and
`run.ordinal_base`.

### 1.4 Shipped library entries

Every project carries the flora-env library entries below in its project library (`Libraries::generators`, SYN's
`Generator`). Each entry is one grammar kind of §1.1, so a scene that uses a kind resolves it to exactly one entry. The
entries are fixed by this table; no other rule allocates them.

| Entry name | Grammar kind | Generator id (native, `synthesis/libraries-and-mounts.md` §2) | `grammar_version` | Default overrides |
|---|---|---|---|---|
| `flora.tree` | `Tree` | `gen_00000000000000000000000002` | 1 | empty map |
| `flora.bush` | `Bush` | `gen_00000000000000000000000003` | 1 | empty map |
| `flora.grass` | `Grass` | `gen_00000000000000000000000004` | 1 | empty map |
| `flora.flower` | `Flower` | `gen_00000000000000000000000005` | 1 | empty map |
| `flora.rock` | `Rock` | `gen_00000000000000000000000008` | 1 | empty map |
| `flora.water_body` | `WaterBody` | `gen_0000000000000000000000000A` | 1 | empty map |
| `flora.fog` | `FxAtmosphere` | `gen_0000000000000000000000000E` | 1 | empty map |
| `flora.particles` | `FxParticle` | `gen_0000000000000000000000000D` | 1 | empty map |

The entry names are the descriptor names of `synthesis/grammars/common.md` §6. The ids are the native library ids that SYN fixes, one per
`GrmKind` position, in `synthesis/libraries-and-mounts.md` §2; this table repeats them for reading and allocates none (DEF-GRM-R5-360,
DEF-GRM-R5-767). A shipped flora-env library therefore has exactly one id.

Rules for the table:

- **Default overrides are empty.** A shipped entry carries no overrides, so every parameter of an instance takes the
  `ParamRow` default of its kind document (§2 and 02 to 07). A scene's values are instance overrides, set by
  `cmd:generator.instance_create` or `cmd:generator.instance_set_params`, and never by editing the entry.
- **`grammar_version` is `GRM_GRAMMAR_VERSION` (`common.md` §1).** An entry at any other version is rejected before any
  field is read (`err:grm.unknown_grammar_version`).
- **Ids are fixed.** Each id is the native id of its entry, a constant of the build with replica 0, identical in every project (SYN
  N1 to N5). A project never allocates a second entry for the same kind; an instance refers to the entry by its id. A native entry is
  read-only (`err:generator.native_readonly`), so the empty default overrides are never edited.
- **Kinds without a shipped entry.** `RootSystem`, `Vine`, `TerrainFormation`, `Building` and `Prop` have no entry in
  grammar version 1. A scene can use them only after an entry is added by a superseding change in the GRM range (§1.1).
- **Physics switch.** Whether an instance produces physics is its `physics_enabled` field, a `Bool` `ParamRow` (default
  `true`, no range) declared in the parameter table of each kind document whose plan carries it (02 §1.2, 03, 04, 05 and 06;
  DEF-GRM-R3-834). An instance sets it with `cmd:generator.instance_set_params`.

## 2. Parameter declaration

### 2.1 Convention

Every numeric plan field is declared in a constant table. A table row is the single source of truth for the field's
unit, legal range, default and jitter. Field names in the table are the Rust field names exactly. Enum payload fields
and vector components are declared in the rows of the kind document that defines the enum (for example `05 §1.1`).

```rust
pub struct ParamRow {
    pub name: &'static str,   // exact Rust field name
    pub unit: ParamUnit,
    pub min: f64,             // inclusive lower bound; finite
    pub default: f64,         // min <= default <= max
    pub max: f64,             // inclusive upper bound; finite
    pub jitter: f64,          // family variation fraction in [0, 1]; 0 = not varied
}

pub enum ParamUnit {
    Metre,            // world/object length, metre
    MetrePerSecond,
    MetrePerSecondSquared, // acceleration, m/s^2 (gravity)
    Radian,           // angle, radian (plans accept degrees only in the UI, converted by SYN)
    Count,            // integer count, stored as u32; jitter rounds it (§9)
    Ratio,            // dimensionless in [0, 1] unless the row states otherwise
    Kilogram,
    Newton,
    Second,
    Pascal,
    Hertz,
    Pixel,            // raster pixels at the art direction pixels_per_metre
    Fraction,         // dimensionless multiplier, typically (0, 4]
    Degree,           // only in tables that state a degree unit explicitly; the value is degrees (common.md §6.3)
}

/// A `Bool` field (for example `physics_enabled`). It has no unit, no range and no jitter, so it cannot be a `ParamRow`.
pub struct BoolRow {
    pub name: &'static str,   // exact Rust field name
    pub default: bool,
}

/// One row of a kind's table: a numeric field or a `Bool` field, in declaration order.
pub enum ParamDecl { Numeric(ParamRow), Bool(BoolRow) }
```

A parameter with `min == max` is a constant and is listed in the table as such. A table row whose `default` lies outside
`[min, max]` is a specification error, caught by a unit test (REQ-GRM-501). A `Bool` row is written as a `BoolRow` in the
same table; its value is a `bool` and it has no other check. Its SYN mapping is `common.md` §6.2. In the kind tables a `Bool`
row shows `-` for `min` and `max`, and its jitter column reads `0.00` by convention; a `BoolRow` has no jitter field, so that
column is not read.

### 2.2 Validation procedure

Input: `&TreePlan` (or any plan). Output: `Result<ValidatedPlan, GrmDiagnostic>`.

1. For every `ParamRow` row in the kind's table, read the field value `v`. A `BoolRow` needs no check beyond its type.
2. If `v` is not finite, return `err:grm.nonfinite_value` with `path` set to the field name.
3. If `v < min` or `v > max`, return `err:grm.param_out_of_range` with details `{field, value, min, max}`. Values are
   never silently clamped on input; clamping happens only in family jitter (§9).
   The one exception is `count` of a particle emitter and of an atmosphere plan (07 §1.1, §2.1): its table maximum is the budget
   `MAX_PARTICLES_PER_EMITTER` of §8.1, so `v > max` returns `err:grm.budget_exceeded` with `budget = "particles"`, `limit = 4096`
   and `observed = v`, never `err:grm.param_out_of_range`; `v < min` still returns `err:grm.param_out_of_range`.
4. For every cross-field relation stated in the kind's document (for example `kill < influence` in 02), evaluate it and
   return `err:grm.param_relation_violated` on failure.
5. Integer fields are read as `u32`; a fractional value cannot occur in the typed field. A wire format value that is not
   integral is rejected at deserialization by DATA's validation, not here.
6. Structured inputs are validated by their kind document: a supplied `HeightGrid` (basin, 05 §2.2: size, array lengths,
   finiteness, region vocabulary, `cell_m > 0`), a building footprint or water outline (05 §2.1, 06 §1.2: vertex count,
   simplicity by the exact predicate, non-zero area) and a vine anchor's finiteness (04 §2.3). Each failure returns its
   `err:grm.*` code of §10 with the details stated there. These steps run after step 5.
7. On success, return `ValidatedPlan`, which wraps the plan and proves steps 1 to 6 passed. Stage functions accept
   `&ValidatedPlan` only, so unvalidated plans cannot reach generation.

```rust
pub struct ValidatedPlan<P> { inner: P }   // constructed only by validate(); no public field
```

Under ADR-0015 this guarantee is a type obligation discharged by Noema's kernel: every stage function takes `ValidatedPlan`, and a call
that passes an unvalidated plan is rejected when the core is authored. The Rust struct above is the shape of the emitted code.

## 3. Stage pipeline

Every library is a sequence of stages. Stages run in the fixed order below. A library declares which stages apply to
it; a stage it does not use is skipped and contributes an empty record to the fingerprint chain (§7).

The stage identifiers are `type:GrmStage` of `synthesis/grammars/common.md` §2, in this order:

| Identifier | Stage | Meaning |
|---|---|---|
| `Envelope` | S0 | derive quantities from parameters (heights, counts, budgets) |
| `Skeleton` | S1 | grow a branch, stem, root, vine or outline topology; or a heightfield base |
| `Radii` | S2 | assign radii or widths along the skeleton (pipe model or profile) |
| `Surface` | S3 | build the display geometry: polylines, polygons, meshes, heightfields |
| `Emit` | S4 | draw the birth samples of an emitter from `S(emit, sample)` (07 §1.2); FxParticle only |
| `Atmosphere` | S5 | draw the sample positions of the wrapped particles from `S(atmosphere, sample)` (07 §2.3); FxAtmosphere only |
| `Foliage` | S6 | scatter leaves, petals, blades, windows, particles inside regions |
| `Displace` | S7 | apply noise displacement to surfaces |
| `Facets` | S8 | cut the displaced rock mesh with the facet planes drawn from `S(facets, normal)` and `S(facets, offset)` (04 §3.3 step 3); Rock only |
| `Materials` | S9 | assign material regions (§8.2) and colour bands |
| `Readability` | S10 | enforce pixel-scale rules (09); prunes parts, never changes geometry |
| `Physics` | S11 | derive physical values (08) from the surviving parts |
| `Colliders` | S12 | derive collision proxies (08) from the surviving parts |
| `Assemble` | S13 | emit semantic keys, ordinals, derived ids and the GrmOutput envelope |

`Facets` follows `Displace` because the facet step of 04 §3.3 cuts the vertices that the noise step 1 and 2 displaced. `Emit` and
`Atmosphere` follow `Surface` because 07 §1 names sample generation as part of `Surface`'s geometry for the effect kinds and `Foliage`
is skipped for them. A kind that does not use a stage skips it (it contributes an empty record to the fingerprint chain, §7.1). The 14
stages are all hashed in that chain.

Stage contract. A stage is a pure function `fn(&Input, &StageState) -> Result<StageOutput, GrmDiagnostic>` where `Input` is
the previous stage's output and the validated plan. It never reads a previous stage's internal state, only its declared
output. The stage order and the output types are the only interface between stages; this is what makes stage
fingerprints (§7) sound. `StageState`, `StageOutput` and `StageFingerprint` are defined in `14-output-types.md`.

Stage ordering rules:

- `Readability` runs after `Materials` (which it needs for colour bands) and before `Physics` and `Colliders`. A part it
  prunes never reaches physics, so pruning never leaves orphan physics.
- `Assemble` runs last and is the only stage that writes semantic keys and ordinals.
- No stage may return a part that a later stage has to mutate in place. Later stages create new parts and mark removed
  parts in the `removed` list of their output.
- A terrain grid uses `Colliders` (05 §1.2); the heightfield collider is derived there, not in `Assemble`.

## 4. Streams, seeds and noise

Moved to `01a-streams-and-noise.md`, sections 4.1 to 4.4. The stream key format, the variant streams, the value noise
primitive and the floating-point rules are defined there. Every kind document refers to them by `01 §4.x`, which
resolves to that file.

## 5. Semantic keys and derived ids

### 5.1 Key vocabulary

Every emitted part has a semantic key of type `SemanticKey`, owned by SYN (rulings-r1 R3.4; `synthesis/semantics/seeds-and-keys.md`
§2.1; its representation is the `SmolStr` of contracts §6.3). The text grammar is the SYN grammar of that §2.1, which GRM restates
here and which must be identical to it: 1 to 64 bytes, first character in `[a-z0-9]`, every other character in `[a-z0-9._-]`.
`data-model/identity.md` §3.2 does not define it (DATA defers to SYN). Each kind document lists its complete key vocabulary in its
stage and layout tables. Every key a grammar emits is checked against this grammar by TEST-GRM-593 (AC-GRM-506.4), and the
restatement is checked against SYN's text by the same test.

Key rule: a key names a structural role, never a parameter value or position in an array that can change. Examples:
`trunk.base`, `branch.primary`, `leaf.cluster`, `root.main`, `rock.body`, `window`, `door`, `emitter.main`.

### 5.2 Ordinals

`DerivationKey.ordinal` (contracts §6.3) is the number of earlier parts in the same output that have the same semantic
key, counted in creation order (ADR-0259 form). Within one output `root` and `node_path` are constant, so
this is the same as the ordinal among parts with the same `(root, node_path, semantic_key)`. Creation
order is deterministic: it is the order in which the stage visits its skeleton nodes (depth first, children in ascending
node index), or, for foliage, row-major over the region.

Stability rule: a part is created in the same order whenever its parent exists, so an ordinal changes only if a sibling
is added or removed earlier in the same key. This is the only situation in which an override can detach from its target,
and EDIT must treat it as a conflict, not a silent move.

Assemble assigns ordinals by counting, so a repeated `(key, ordinal)` pair cannot be produced. ADR-0259 has no
duplicate-identity error; a repeat would be a defect, detected only by TEST-GRM-512.

### 5.3 Derived id input

Each emitted part gives the contracts `DerivationKey`:

```rust
pub struct SemanticKeyRecord {
    pub key: SemanticKey,        // semantic key of §5.1 (SYN type, rulings-r1 R3.4)
    pub ordinal: u32,            // §5.2
    pub stage: GrmStage,         // stage that created the part
    pub parent: Option<PartRef>, // parent part in the same output, by index
}

pub struct PartRef(pub u32);     // index into GrmOutput.parts; stable within one output
```

Derived id = `DerivationKey { root, node_path, semantic_key: key, ordinal }`, where `root` is
`DerivationRoot::GeneratorInstance(id)` (ruling R3.2), `id` is the `GeneratorInstance` that ran the grammar, and `node_path` is a one-element list holding the `GenNodeKey` of the
SYN generator node that invoked the grammar. The stage name is not part of the key; SYN owns the node keys.

## 6. Output envelope

Every kind produces a `GrmOutput` in the same shape. Kind documents fill the optional parts.

```rust
pub struct GrmOutput {
    pub kind: GrmKind,
    pub grammar_version: u32,
    pub fingerprints: Vec<StageFingerprint>,   // one per stage in §3 order, skipped stages included
    pub parts: Vec<GrmPart>,                   // in creation order; PartRef indexes this vector
    pub keys: Vec<SemanticKeyRecord>,          // one per part, same index order as parts
    pub removed: Vec<RemovedPart>,             // every part pruned by Readability (09 §3), for audit; not in parts
    pub bounds: Aabb3,                         // GEO type; object space, metre (rule below)
    pub physics: Vec<PhysicsBody>,             // PHY type (contracts §9.2); 08; empty when physics is off
    pub joints: Vec<ConstraintKind>,           // PHY type; cross-body junction constraints (08 §2.4)
    pub colliders: Vec<Collider>,              // PHY type (contracts §9.2); 08
    pub fluids: Vec<FluidRegion>,              // PHY type (physics/forces-fields.md §7a); water only (05 §2.6); empty otherwise
    pub wind: Option<FoliageWindResponse>,     // 08; None for kinds that do not respond to wind
    pub readability: ReadabilityReport,        // 09; defined in 14-output-types.md
    pub diagnostics: Vec<GrmDiagnostic>,       // non-fatal warnings, ordered by (stage, key bytes, code) (common.md §3)
}

pub struct GrmPart {
    pub geometry: PartGeometry,                // 02 to 07 define which variants each kind emits
    pub transform: Transform,                  // GEO type; part space to object space
    pub material: Option<RegionKind>,          // §8.2; None only for a Heightfield part, whose regions are per cell
    pub colour_band: u8,                       // index into the material's ColorRamp (ART); clamped by 09 R4
}

pub enum PartGeometry {
    Polyline { points: Vec<Vec3>, radii: Vec<f64> },    // Vec3, f64 metre; radii in metre
    Polygon { ring: Vec<Vec2>, holes: Vec<Vec<Vec2>> }, // GEO types; planar, ground or wall outlines
    Ring3 { points: Vec<Vec3> },                        // closed 3D outline, first point not repeated
    Mesh { mesh: Mesh3 },                               // GEO type
    Heightfield { grid: HeightGrid },                   // 05; grid placed by the part transform (rule below)
    Point { position: Vec3, size: f64 },                // leaves, flower centres, collars
    Particle { position: Vec3, velocity: Vec3, phase_s: f64, size: f64 }, // 07 §1.5 and §2.3
    Box { centre: Vec3, half_extents: Vec3 },           // 07 §2.2 slab, 06 §4.2 primitives
}

```

Diagnostics. `GrmDiagnostic` is not defined here: it is `type:GrmDiagnostic` of `synthesis/grammars/common.md` §3 (severity,
code, stage, key, measured, limit). A flora diagnostic is a `GrmDiagnostic` whose severity is `Warning` and whose `key` is the
`SemanticKey` of the part concerned, or `None` for a whole-output diagnostic.

The warning codes of this document are variants of `type:GrmWarningCode` (common.md §3, with no `err:` identifier), listed here because this kind
document raises them. Each is a diagnostic with severity `Warning`, and no warning changes the validity of an output:

- `ThinPartKept`: 09 §3 rule R3, a part of 0.5 to 2 px is kept and reported (name fixed by this file).
- `ThinPartDropped`: 09 §3 rule R2, a non-mandatory part below 0.5 px is pruned, one per removed subtree root.
- `ColliderSimplified`: 08 §5.1, trunk capsules group more than one edge each.
- `BudgetNearLimit`: §8.1, emitted at 80 percent of a budget.
- `NoPhysicsRequested`: plan has `physics_enabled == false`, emitted once per output.
- `UnreachedAttractors`: 02 §3.5 and §9, a space-colonization run stalled.
- `ResidualRadiusClamped`: 02 §4, a radius was raised to `tip_radius_m`.
- `ChainSplit`: 02 §5.1, a chain longer than `MAX_CHAIN_SEGMENTS` was split.
- `SegmentCountClamped`: 04 §2.1, a vine segment count was clamped to 2 or to `MAX_CHAIN_SEGMENTS`.
- `HeroTierLimit`: 03 §2.4, blades beyond `MAX_HERO_BLADES` carry no physics (ADR-0605).

Wherever this document and 02 to 09 write `GrmWarningCode::X`, the meaning is that variant of common.md.

Rules on `GrmOutput`:

- `parts`, `keys`, `physics`, `joints` and `colliders` are ordered. The same plan and seed produce the same vectors in
  the same order (REQ-GRM-512).
- Every `PartRef` in `keys[i].parent` must index a part of the same output. `removed` holds no `PartRef`: a removed part
  is not in `parts`, so it has no index in the output. A dangling `PartRef` is a defect (INV-GRM-502).
- `removed` holds one `RemovedPart` for every removed part: every removed chain and every removed foliage cluster. A
  removed chain's subtree and the clusters attached to its nodes are all recorded. `GrmWarningCode::ThinPartDropped` is
  emitted once per removed subtree root (09 §3), not once per record.
- `bounds` is computed last, from the final parts, as the axis-aligned box that contains every point of every part, using
  the rule for each variant: `Polyline` points expanded by their radii; `Polygon` ring and hole points; `Ring3` and `Mesh`
  vertices; `Point` position expanded by `size`; `Particle` the box of the sample's law (07 §1.5) expanded by `size`; `Box`
  centre plus or minus half extents; `Heightfield` the box of its sample positions (below) and its heights.
- A `Heightfield` grid has its sample `(i, j)` at part-space position `(i * cell_m, heights[j * size + i], j * cell_m)`.
  The part `transform` places that origin. For terrain the transform is the translation `(-extent_m / 2, 0, -extent_m / 2)`.
- Float values in `GrmOutput` are finite (contracts §10.4).
- `physics`, `joints` and `colliders` hold PHY-owned values only. GRM has no physics representation of its own (ADR-0276,
  08 §1).
- Bodies: every grammar-emitted body is static and anchored, except the portable props Crate, Barrel and Sack, which are
  dynamic (06 §5). ENV decides placement; a grammar never releases a fixed object to motion (DEF resolution in 06 §5).

```rust
pub struct RemovedPart {
    pub key: SemanticKey,        // semantic key the part had before pruning
    pub ordinal: u32,            // ordinal among the candidate parts with that key, before pruning
    pub stage: GrmStage,         // always GrmStage::Readability
    pub reason: RemovalReason,   // type in 14-output-types.md
}
```

## 7. Incremental regeneration

### 7.1 Stage fingerprints

Stage `s` has a fingerprint:

```
fp(s) = BLAKE3(derive_key("eidovra.grm.stage.v1"),
               canonical(kind, grammar_version, s, in(s), fp(prev(s))))
```

where `in(s)` is the canonical encoding of exactly the plan fields and parent outputs that the stage document lists as
inputs, and `prev(s)` is the previous stage in §3 order (for `Envelope`, `prev` is the 32-byte zero digest). For a vine
the resolved anchor position (04 §2.3) is an input of `Skeleton` and of every later stage; it is not a plan field, and it
is part of `in(Skeleton)`. Canonical encoding uses the postcard rules of PER/ADR-0006 with ordered maps only. Skipped
stages hash `in(s) = ∅`.

### 7.2 Recomputation boundary

When a plan changes, the library recomputes from the earliest stage whose fingerprint changed and reuses every cached
output of earlier stages. The mapping from parameter groups to first affected stage is in this table; each kind document
refines it for its own fields.

| Parameter group | First affected stage |
|---|---|
| Header seed, `ordinal_base` | `Envelope` |
| Skeleton topology fields (attractor count, influence, kill, segment length, iterations, branch angles) | `Skeleton` |
| Radius and taper fields | `Radii` |
| Surface and displacement amplitude fields | `Surface` for geometry, `Displace` for noise |
| Facet plane count (Rock `facet_planes`) | `Facets` |
| Emitter fields (FxParticle `count`, `shape`, speed, spread, lifetime) | `Emit` |
| Atmosphere sample fields (FxAtmosphere `count`, box extent and layer) | `Atmosphere` |
| Foliage density, leaf size, petal count | `Foliage` |
| Material palette fields, colour band fields | `Materials` |
| Physical material fields (density, modulus scale) | `Physics` |
| Collider simplification fields | `Colliders` |
| Readability thresholds, target pixels per metre | `Readability` |

Cache reuse is a performance property, not a correctness property. A cache hit must produce output identical to a full
recomputation (REQ-GRM-505).

### 7.3 Stream isolation

Because part streams are keyed by semantic key and ordinal (`01a` §4.1), changing a parameter of one part changes only
that part's draws. A stage is recomputed as a whole when its fingerprint changes, but a part whose inputs did not change
produces the same geometry bit for bit. Parts are compared across two outputs by `(key, ordinal, content hash)`. A part
whose triple is unchanged keeps its derived id (§5.3) and its overrides; a part whose ordinal shifted is reported as a
conflict by EDIT.

## 8. Shared budgets and material regions

### 8.1 Budget constants

All budgets are constants. A budget is checked before the work it guards begins, and again when the work counter passes
it (the counter is incremented per unit listed below). Exceeding a budget returns `err:grm.budget_exceeded` with details
`{budget, limit, observed}`.

| Constant | Value | Unit counted | Applies to |
|---|---|---|---|
| `MAX_WORK_UNITS` | 50 000 000 | one distance evaluation of a node registration (02 §3.2), one alive attractor read in association, one node created, one node visit, one heightfield cell update per pass, one stage per-part draw batch of 64 | every library, per plan evaluation |
| `MAX_PARTS` | 4 096 | parts in `GrmOutput.parts` after Readability (R5) | every library |
| `MAX_SKELETON_NODES` | 50 000 (hard) | nodes in one skeleton, the absolute bound | Tree, Bush, RootSystem |
| `KERNEL_NODE_CEILING` | 20 000 | `max_nodes` passed to the kernel of 02 §3 for every kind | Tree, Bush, RootSystem |
| `MAX_ATTRACTORS` | 100 000 | attractors sampled for one space-colonization run | Tree, Bush, RootSystem |
| `MAX_BLADES` | 1 000 | blades in one GrassPlan | Grass |
| `MAX_HERO_BLADES` | 256 | blades that carry physics (03 §2.4, ADR-0605) | Grass |
| `MAX_HEIGHTFIELD_CELLS` | 1 048 576 (1024 × 1024) | heightfield cells per TerrainFormationPlan or basin grid | TerrainFormation, WaterBody |
| `MAX_CHAIN_SEGMENTS` | 256 | segments in one beam chain or vine | Tree, Vine, Flower |
| `MAX_PARTICLES_PER_EMITTER` | 4 096 | particles sampled for one emitter description | FxParticle |
| `MAX_COLLIDER_HULL_VERTICES` | 32 | vertices of one convex hull collider | Rock, Prop |
| `MAX_ITERATIONS` | 2 000 | iterations of any growth loop | Tree, Bush, RootSystem |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.grm_max_work_units` | `50000000` | work units | `REQ-GRM-510` |
| `limit.grm_max_parts` | `4096` | parts | `REQ-GRM-510` |
| `limit.grm_max_skeleton_nodes` | `50000` | nodes | `REQ-GRM-510` |
| `limit.grm_kernel_node_ceiling` | `20000` | nodes | `REQ-GRM-510` |
| `limit.grm_max_attractors` | `100000` | attractors | `REQ-GRM-510` |
| `limit.grm_max_blades` | `1000` | blades | `REQ-GRM-510` |
| `limit.grm_max_hero_blades` | `256` | blades | `REQ-GRM-510` |
| `limit.grm_max_heightfield_cells` | `1048576` | cells | `REQ-GRM-510` |
| `limit.grm_max_chain_segments` | `256` | segments | `REQ-GRM-510` |
| `limit.grm_max_particles_per_emitter` | `4096` | particles | `REQ-GRM-510` |
| `limit.grm_max_collider_hull_vertices` | `32` | vertices | `REQ-GRM-510` |
| `limit.grm_max_iterations` | `2000` | iterations | `REQ-GRM-510` |
| `limit.grm_wind_damping_ratio` | `0.05` | ratio | `REQ-GRM-555` |
| `limit.grm_leaf_area_factor` | `0.5` | factor | `REQ-GRM-555` |
| `limit.grm_branch_area_factor` | `1.0` | factor | `REQ-GRM-555` |

A budget equal to its limit is allowed; exceeding it fails. Budget counters are per plan evaluation, not global, so a
computation's result does not depend on what ran before it.

Relation of budgets to SYN. `MAX_WORK_UNITS` and `MAX_PARTS` are the grammar's own limits. Their values equal SYN's
default fuel (50 000 000) and default parts limit (4 096) (`synthesis/index.md` §15, `limits-and-fuel.md` §2). One GRM work
unit is charged as one SYN fuel unit, so a plan within `MAX_WORK_UNITS` is within SYN's default fuel. Because limits may
only be lowered by SYN, no grammar output can exceed SYN's default parts limit. Raising `MAX_PARTS` needs a superseding ADR
in the SYN range.

### 8.2 Region kinds

Every part is assigned one `RegionKind` (or, for a heightfield, one per cell). A region names what a material means for
the object; ART maps it to a `Material` and a `ColorRamp` (ART owns both). GRM never names a colour.

```rust
pub enum RegionKind {
    BarkTrunk,        // trunk and primary branches of trees
    BarkBranch,       // secondary and terminal woody parts
    Foliage,          // leaves, needles, bush mass, grass blades, stems of vines
    Blossom,          // flower heads and petals
    RootWood,         // roots and collars of woody kind
    RootSoft,         // fine roots, runners
    Rock,             // rock bodies and terrain stone
    Soil,             // terrain surface earth
    Sand,             // dune and beach surface
    WaterSurface,     // water body surface band
    WaterBody,        // water body deep volume colour
    Shoreline,        // water edge band
    Wall,             // building walls
    Roof,             // building roofs
    Glass,            // windows
    Trim,             // doors, frames, rails
    Wood,             // prop wood
    Metal,            // prop metal fittings
    Fabric,           // awnings, sacks
    Glow,             // lanterns, emissive props
    Particle,         // particle emitters and atmospheric layers
}
```

Mapping rule: `RegionKind` is a fixed vocabulary. A kind document may use only the regions its section lists. Adding a
region is a change to this enum and therefore a grammar-version change. The physical material of each region is in
`08 §6.1`.

## 9. Family variation

`VariationSet` is owned by SYN. GRM defines how one plan is jittered for one member.

Jitter rule for a field `p` with `ParamRow { default, min, max, jitter }`:

```
u     = draw_unit_f64(member_seed.derive("grm.variant.param." ++ name), 0)  in [0, 1)
value = clamp(default * (1 + jitter * (2u - 1)), min, max)                  for unit != Count
value = clamp(round_half_even(default * (1 + jitter * (2u - 1))), min, max) for unit == Count
```

- `jitter` in the table is the maximum relative deviation. A field with `jitter == 0` is not varied.
- A `Count` field is rounded with round-half-to-even (contracts §10.7) before the clamp. Its `min` and `max` are integers,
  so the result is an integer in `[min, max]` and is stored as `u32`.
- Jitter is applied before `validate()` (§2), so jittered plans are validated like any other.
- Family retry. If a jittered member fails `validate()`, the member is re-drawn: retry `r` (`r = 1 .. 8`) replaces every
  jittered field's draw by `draw_unit_f64(member_seed.derive("grm.variant.param." ++ name), r)`, and validation runs again.
  After eight retries (nine attempts in all) the member fails with `err:grm.family_member_invalid`. A relation failure is
  never silent.
- A field the user has set explicitly in the plan is not jittered; family members use the plan's value as `default` for
  that field.
- A field that a kind document makes dependent on another field is not jittered independently. Barrel and Sack depth is
  derived from width (06 §4.1).
- Shared artistic characteristics come from the art direction and from the plan fields that are not jittered. A family
  therefore varies proportions while keeping palette, outline and leaf shape rules.

Member plans are derived; they are not stored as separate parameter sets. The family stores the base plan and the
members' ordinals.

## 10. Errors

GRM owns the error namespace `grm` (`err:grm.*`), as ADR-0277 and ADR-0287 both record. These are `err:` identifiers
defined in this table or in a kind document. Each is a variant of `GrmErrorCode` (`common.md` §3), raised as a `GrmDiagnostic` of severity `Error`, whose `details` hold exactly the keys listed below.

The shared codes `err:grm.unknown_grammar_version`, `err:grm.param_out_of_range`, `err:grm.param_relation_violated`,
`err:grm.nonfinite_value`, `err:grm.budget_exceeded` and `err:grm.nonpositive_value` are defined only in
`synthesis/grammars/common.md` §4, with their details (`nonpositive_value` carries `{field, value}`: a value that must be
strictly positive, such as a mass, a volume or a frequency, is zero or negative). This document and 02 to 09 reuse them and
define no other code of that set. The rows below are the flora-env codes.

| Code | Meaning | Details |
|---|---|---|
| `err:grm.attractor_placement_failed` | Bounded placement (attractors of 02 §2.2, stems of 03 §1.3) exhausted its 64 attempts | `{attempts, requested}` |
| `err:grm.anchor_unresolved` | ENV's `resolve_anchor` returned `EnvError::AnchorNotFound` for a vine anchor, so the generator that runs the vine reports this code and generates no vine (04 §2.3, `environments/model-scene.md` §8, REQ-ENV-014) | `{anchor_key}` |
| `err:grm.footprint_invalid` | A building footprint or water outline is not simple, has zero area or has the wrong vertex count | `{reason}`, `reason` in `FootprintReason` |
| `err:grm.heightfield_size_invalid` | Grid size is not `2^k + 1` for `4 <= k <= 9` or exceeds the cell budget | `{size}` |
| `err:grm.grid_invalid` | A supplied basin grid has the wrong array lengths, a region outside the terrain vocabulary, or a non-finite height | `{reason}` |
| `err:grm.water_level_outside_basin` | Water level does not intersect the basin depth range | `{level, min, max}` |
| `err:grm.collider_hull_degenerate` | Convex hull of a collider has fewer than 4 non-coplanar points | `{points}` |
| `err:grm.readability_unsatisfiable` | Structural defect guard: a mandatory set is empty after pruning (09 R6, ADR-0286) | `{rule, part}` |
| `err:grm.opening_out_of_bounds` | A window or door does not lie inside its wall face, or windows on one edge overlap (06 §3) | `{face, opening}` |
| `err:grm.prop_dimension_invalid` | A prop dimension is zero, negative or outside its table range, or breaks a kind relation (06 §4) | `{field, value}` |
| `err:grm.emitter_invalid` | An emitter shape or rate is outside its table range (07 §1) | `{field, value}` |
| `err:grm.family_member_invalid` | A family member failed validation after the retries of §9 | `{kind, member_index, attempts, last_error}` |

Errors are values. A stage that fails returns the error; `GrmOutput` is never partially returned. The job wrapper turns a
stage error into an `EffectResult` failure (contracts §5).

## 11. Undo, MCP and surfaces

GRM defines no command or query identifiers (ADR-0277). Its consequences:

- A grammar plan lives inside a `GeneratorInstance` (SYN). Changing a plan field is a SYN command. Its undo behaviour is
  SYN's: one entry per command, restoring the previous plan.
- Generated output lives in `derived` (contracts §3). Undo never restores derived output, because it is reproducible from
  the plan; undo restores the plan and the cache is recomputed.
- Materialising generated output into `project` is a bake, owned by EDIT (`cmd:bake.*`). GRM names no bake operation.
- Placing grammar output into a scene is an ENV command (`cmd:scene.*`, `cmd:scatter.*`). GRM only supplies `GrmOutput`
  values to ENV.
- MCP exposure is therefore the exposure of SYN's `generator` commands with a `kind` argument whose values are the
  `GrmKind` variants, and of ENV's `scatter` commands for populations. The MCP tool names are generated from those commands
  (ADR-0010). GRM adds no tools.

## 12. Decision references

- ADR-0275: Bounded space colonization for branching structures (02).
- ADR-0276: Grammar physics is a derivation into PHY types, not a second physics representation (08).
- ADR-0277: Error namespace `grm` without a command namespace (§10 and §11).
- ADR-0278: Foliage wind response is a parameter vector, not a simulation (08).
- ADR-0279: Pixel-scale readability is enforced in the output, before rendering (09).
- ADR-0289: Grammar physics is emitted with explicit compliances and junction constraints (08).
- ADR-0290: Grammar water is the ADR-0606 height field; no analytic wave and no flow (05, 08).
- ADR-0291: Grammar physical materials are value rows owned by GRM and typed as PHY `PhysicalMaterial` (08 §6).

## References

- Runions, Lane, Prusinkiewicz, "Modeling Trees with a Space Colonization Algorithm", Eurographics Workshop on Natural
  Phenomena 2007, DOI 10.2312/NPH/NPH07/063-070. Paper page: https://algorithmicbotany.org/papers/colonization.egwnp2007.html
- Contracts and identity rules: `spec/architecture/contracts.md` §§2, 6, 10, 12, 14.
- Semantic key grammar: `spec/data-model/identity.md` §3.2.
