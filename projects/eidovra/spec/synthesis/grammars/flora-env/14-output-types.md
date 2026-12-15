# 14 — Output, state and error types

This file defines the Rust types that the other grammar documents reference by name: the stage plumbing of 01 §3 and §7, the
readability report and removal reason of 09, the footprint reason of 05 and 06, the material enumerations of 04 and 08, and the
typed error union of 01 §10. Every type here is part of the GRM public surface unless stated otherwise. Field names match the
references in 01 to 13 exactly.

## 1. Stage plumbing

### type:StageFingerprint

- **Owner:** GRM

```rust
pub struct StageFingerprint {
    pub stage: GrmStage,                  // which stage of 01 §3 this fingerprint belongs to
    pub hash: ContentHash,                // DATA type; the stage fingerprint of 01 §7.1 (derive_key mode)
    pub skipped: bool,                    // true when the kind does not use the stage; the hash is then of the empty input
}
```

`GrmOutput.fingerprints` holds one `StageFingerprint` per stage in 01 §3 order, skipped stages included (01 §4), so the vector
has length 11 for every kind.

The content hash type is `type:ContentHash`, owned by DATA (`data-model/identity.md` §5; rulings-r1 R8). GRM references it and
does not define it: every `ContentHash` of this document is the DATA type, a BLAKE3-256 digest of 32 bytes.

### type:StageState

- **Owner:** GRM

```rust
pub struct StageState {
    pub stage: GrmStage,                  // the stage this state is the input of
    pub upstream: Vec<StageFingerprint>,  // fingerprints of every earlier stage, in order
    pub values: StageValues,              // the per-kind intermediate values; the variant is fixed by the stage
}
```

`StageState` is the input of the pure stage function of 01 §3. It holds only values produced by earlier stages of the same
evaluation, so a stage cannot read state from outside its arguments (AC-GRM-500.2).

### type:StageOutput

- **Owner:** GRM

```rust
pub struct StageOutput {
    pub stage: GrmStage,
    pub values: StageValues,              // the values this stage contributes to the next stage's StageState
    pub fingerprint: StageFingerprint,    // the fingerprint of this stage (§1, 01 §7.2)
    pub diagnostics: Vec<GrmDiagnostic>,  // structured diagnostics (01 §6); never errors
}
```

A stage that fails returns `Result<StageOutput, GrmDiagnostic>`, the diagnostic having severity `Error`; no `StageOutput` is returned with an error (01 §10).

### type:StageValues

- **Owner:** GRM

```rust
pub enum StageValues {
    Envelope(EnvelopeValues),
    Skeleton(SkeletonValues),
    Radii(RadiiValues),
    Surface(SurfaceValues),
    Emit(EmitValues),
    Atmosphere(AtmosphereValues),
    Foliage(FoliageValues),
    Displace(DisplaceValues),
    Facets(FacetsValues),
    Materials(MaterialsValues),
    Readability(ReadabilityValues),
    Physics(PhysicsValues),
    Colliders(CollidersValues),
    Assemble(GrmOutput),
    None,                                 // a skipped stage contributes no values
}
```

Every payload below is filled by the stage named in its comment, in the order that stage's document states. A payload holds only the
values of its own stage and of earlier stages, so AC-GRM-500.2 holds. Unless a comment says otherwise, a `PendingPart` is a part
before readability: its `parent` indexes the pending list of the same stage, and `GrmOutput.parts` is built from the surviving pending
parts in Assemble (01 §5, §6).

```rust
pub struct PendingPart {
    pub key: SemanticKey,                 // SYN type, 01 §5.1
    pub geometry: PartGeometry,           // 01 §6
    pub transform: Transform,             // GEO type
    pub material: Option<RegionKind>,     // set by Materials (01 §8.2); None until then
    pub colour_band: u8,                  // set by Materials; clamped by Readability (09 R4)
    pub parent: Option<usize>,            // index into the pending list of the same stage
}

pub struct DerivedQuantity { pub name: &'static str, pub value: f64 }   // finite (contracts §10.4); names are those of the Envelope row

pub struct EnvelopeValues { pub quantities: Vec<DerivedQuantity> }     // Envelope (01 §3): the quantities the kind document's Envelope row lists, in that row's order

pub enum SkeletonValues {                 // Skeleton
    Tree(TreeSkeleton),                   // 02 §3.3 and §3.4, the kernel run of a tree
    Stems(Vec<TreeSkeleton>),             // 03 §1.3, one kernel run per stem root in stem index order (Bush)
    Roots(Vec<TreeSkeleton>),             // 04 §1.3, one kernel run per root set (RootSystem)
    Polyline(Vec<Vec3>),                  // 03 §3.3 flower stem nodes; 04 §2.2 vine rest pose p_0 .. p_N (Flower, Vine)
    Icosphere(Vec<Vec3>),                 // 04 §3.2 vertices before displacement (Rock)
    Grid(HeightGrid),                     // 05 §1.2 and §2.2 (TerrainFormation, WaterBody basin)
    Outline(Vec<Vec2>),                   // 05 §2.1 water outline; 06 §1.2 normalised footprint (WaterBody, Building)
    Primitives(Vec<Primitive>),           // 06 §2 and §4.2 (Building, Prop)
    BladeRoots(Vec<Vec3>),                // 03 §2.2 blade root positions in blade index order (Grass; no kernel)
    None,                                 // a skipped stage (01 §3)
}

pub enum Primitive {                      // 06 §4.2 and 08 §2.3
    Box { centre: Vec3, half_extents: Vec3 },
    OctagonalPrism { base: Vec3, radius: f64, height: f64 },
}

pub struct EmitterSample { pub position: Vec3, pub velocity: Vec3, pub phase_s: f64, pub size: f64 }   // 07 §1.5, as PartGeometry::Particle

pub struct RadiiValues { pub radii: Vec<f64> }        // Radii: one radius per skeleton node in node index order, after the base scale (02 §4)

pub struct SurfaceValues { pub parts: Vec<PendingPart> }    // Surface: polylines, polygons, rings, meshes and heightfields of the kind's Surface row
pub struct EmitValues { pub samples: Vec<EmitterSample> }         // Emit: 07 §1.4 emitter samples (FxParticle)
pub struct AtmosphereValues { pub samples: Vec<EmitterSample> }   // Atmosphere: 07 §2.3 wrapped particle samples (FxAtmosphere)
pub struct FoliageValues { pub parts: Vec<PendingPart> }    // Foliage: leaf clusters of the Foliage row (02 §6 trees and bushes; 04 §2.4 vines)
pub struct DisplaceValues { pub parts: Vec<PendingPart> }   // Displace: the same parts after noise displacement (04 §3.3 for Rock; 01a §4.3 noise)
pub struct FacetsValues { pub parts: Vec<PendingPart> }     // Facets: the displaced rock mesh after the facet planes (04 §3.3 step 3)
pub struct MaterialsValues { pub parts: Vec<PendingPart> }  // Materials: every part carries its RegionKind and colour band (01 §8.2)

pub struct ReadabilityValues {                        // Readability (09 §3): prunes parts, never changes geometry
    pub parts: Vec<PendingPart>,                      // the survivors, in creation order
    pub report: ReadabilityReport,                    // carries the pruned parts (its `removed`), copied to GrmOutput.removed
}

pub struct PhysicsValues {                            // Physics (08 §2 to §4, §7)
    pub bodies: Vec<PhysicsBody>,                     // PHY type
    pub joints: Vec<ConstraintKind>,                  // PHY type; 08 §2.4
    pub fluids: Vec<FluidRegion>,                     // PHY type; 05 §2.6 and 08 §8 (water only)
    pub wind: Option<FoliageWindResponse>,            // 08 §7.1; None when the kind has no wind response
}

pub struct CollidersValues { pub colliders: Vec<Collider> }   // Colliders (08 §5): PHY type
```


`GrmStage` is `type:GrmStage` of `synthesis/grammars/common.md` §2. This file does not define it. The order is the order of 01 §3. `Readability` precedes `Physics` and `Colliders` (08 §1, 09 §4).

## 2. Readability

### type:ReadabilityReport

- **Owner:** GRM

```rust
pub struct ReadabilityReport {
    pub thin_kept: u32,                   // parts with 0.5 <= X_px < 2.0 kept, reported with ThinPartKept (09 R3)
    pub removed: Vec<RemovedPart>,        // one per pruned part (01 §6; 09 R2)
    pub clamped_bands: u32,               // colour bands lowered by R4 (09 R4)
    pub ppm_max: f64,                     // the projected pixels per metre used for every decision (09 §1)
}
```

`removed.len()` counts the removed parts, and `thin_kept` counts only the parts kept below `MIN_LEGIBLE_PX`. The two sets are
disjoint.

### type:RemovalReason

- **Owner:** GRM

```rust
pub enum RemovalReason {
    SubPixel,                             // X_px < MIN_VISIBLE_PX (09 R2); the only reason in this revision
}
```

`RemovedPart.reason` (01 §6) is this enumeration. A future reason is a grammar version change, not a new value here.

## 3. Footprints

### type:FootprintReason

- **Owner:** GRM

```rust
pub enum FootprintReason {
    VertexCount,                          // fewer than 3 or more than 32 vertices (06 §1.2)
    SelfIntersection,                     // a non-adjacent edge pair intersects (05 §2.1, 06 §1.2)
    ZeroArea,                             // the signed area is zero (05 §2.1, 06 §1.2)
    RoofNeedsRectangle,                   // a Gable or Hip roof on a Polygon footprint (06 §1.2 step 6)
}
```

`err:grm.footprint_invalid` carries `{reason}` with this enumeration (01 §10).

## 4. Materials

### type:GrmMaterial

- **Owner:** GRM

```rust
pub enum GrmMaterial {
    Hardwood, Root, Leaf, FoliageStem, Metal, Fabric, Masonry, Soil, Sand,
    Granite, Basalt, Limestone,
}
```

Each variant has one value row in 08 §6.1 (density, Young's modulus), with the PHY default damping, friction, restitution and
thickness of `PhysicalMaterial::DEFAULT`. The enumeration is closed: PHY has no material library (ADR-0291), so every value
used by a body is one of these rows.

### type:RockMaterial

- **Owner:** GRM

```rust
pub enum RockMaterial {
    Granite,
    Basalt,
    Limestone,
}
```

`RockPlan.material` (04 §3.1) is this enumeration. Each variant maps to the `GrmMaterial` of the same name (08 §6.1).

## 5. Errors

### Error codes and their details

- **Owner:** GRM

There is no flora-only error enum. The typed error of every `err:grm.*` code, the flora codes included, is
`GrmErrorCode` of `synthesis/grammars/common.md` §3, and its `details` are built by `grm_error_details` of that section.
The flora variants are `AttractorPlacementFailed` through `FamilyMemberInvalid`, with the fields listed in 01 §10 (for
example `FamilyMemberInvalid { kind, member_index, attempts, last_error }`). The failure itself is always the
`GrmDiagnostic`.

Each variant is the `err:grm.<code>` with the fields of 01 §10 and of `common.md` §4. The code
`err:grm.semantic_key_collision` is not a flora code and has no flora variant: ordinals are assigned by creation order
(01 §5.2), so no flora collision can be returned (TEST-GRM-512). Its only variant is `SemanticKeyCollision` of `common.md` §3.

A failure is a `GrmDiagnostic` of severity `Error`, returned by value. No failure carries partial output (AC-GRM-513.1, TEST-GRM-513).

### Diagnostics

The diagnostic type is `type:GrmDiagnostic` of `synthesis/grammars/common.md` §3 (rulings-r1 R6.7 requires one diagnostic type for
the grammar kinds). Its `code` is `GrmCode` of common.md §3 (`Error` for failures, `Warning` for the variants below). The warning variants of this document are listed in 01 §6 and are
written `GrmWarningCode::X` in 02 to 09 (the variant of common.md §3). They are
(`ThinPartKept`, `ThinPartDropped`, `ColliderSimplified`, `BudgetNearLimit`,
`NoPhysicsRequested`, `UnreachedAttractors`, `ResidualRadiusClamped`, `ChainSplit`, `SegmentCountClamped`, `HeroTierLimit`).
Diagnostics are warnings: they never change the output's validity.

## 6. Output

`GrmOutput` is defined in 01 §5 and §6. The types it references are defined here (`ReadabilityReport`, `StageFingerprint`) or in
the kind documents (`GrmPart`, `PhysicsBody`, `Collider` from PHY). `GrmOutput.joints` is `Vec<ConstraintKind>` (01 §6), and each
joint refers to particles by the index rule of 08 §2.4.

## 7. Decision references

- ADR-0277 and ADR-0287: the `grm` error namespace (01 §10).
- ADR-0286: structural failures are errors, not warnings.
- ADR-0291: GRM supplies `PhysicalMaterial` value rows; the enumerations of §4 are closed.
