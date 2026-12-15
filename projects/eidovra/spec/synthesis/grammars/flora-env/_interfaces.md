# Interfaces of the flora-env grammars

Owner: GRM. This file lists what this directory consumes from other owners and what it provides, and records contract issues.

## Consumes

| Owner | Identifier (as named by contracts §9.2) | What GRM needs |
|---|---|---|
| contracts | `Seed`, `StreamKey`, `derive`, `draw_u64`, `draw_unit_f64` (§12) | Stream derivation and draws as specified; GRM uses them unchanged (01a §4). |
| contracts | `Id`, `DerivationKey` (§§6.1, 6.3) | Derived id construction from `DerivationKey` (`node_path` from SYN's generator graph). |
| DATA | `ContentHash` (`data-model/identity.md` §5, rulings-r1 R8) | Stage fingerprints (14 §1). GRM references the type and defines none. |
| SYN | `SemanticKey` (rulings-r1 R3.4) | Semantic keys of every part (01 §5.1). The grammar of `data-model/identity.md` §3.2 is the grammar of that type. |
| DATA | canonical encoding (ADR-0006, PER) | Postcard encoding with ordered maps for fingerprints (01 §7.1). |
| GEO | `Vec2`, `Vec3`, `Transform`, `Mesh3`, `Aabb3`, `Polygon` | Types used unchanged in `PartGeometry`, `GrmPart`, `bounds`, footprints (05 §2.1, 06 §1.2). GRM adds no mesh or transform type. |
| ART | `ArtDirection`, `pixels_per_metre` (contracts §7.1, default 16.0) | Scale for readability (09 §1). |
| ART | ramp length per region (`ColorRamp`) | `ramp_len(region)` for colour band clamping (09 R4). Integer `>= 1` per `RegionKind`; `1` when absent. ART also owns the ramps for the terrain strata bands (05 §1.6) and the depth bands (05 §2.5). |
| REN | projection axis scales (`rendering/projection.md`, ADR-0410) | The largest axis scale `s_max` for `ppm_max` (09 §1). |
| PHY | `PhysicsBody` with `BodyKind` (`BeamChain`, `ParticleChain`, `Anchored`, `Rigid`) and `MotionType` (`Static`, `Dynamic`) | Chain bodies, anchored static bodies and dynamic bodies (08 §2 to §5). Names as in `physics/bodies.md`. |
| PHY | per-element compliance arrays on `ChainSpec` | One stretch compliance per edge and one bending compliance per interior particle, emitted explicitly by GRM (08 §2.2, ADR-0289). Needed: `ChainSpec` accepts arrays of length `N` and `N - 1`. The current single scalar compliance of `physics/bodies.md` §2 is insufficient. |
| PHY | per-particle radii on `ChainSpec` | One radius per particle after the base scale (08 §2.2). Needed in addition to the single chain radius of `physics/bodies.md` §6.1. |
| PHY | `ConstraintKind::Distance` with `rest = 0` | Junctions between chains (08 §2.4, ADR-0289). PHY must accept a zero rest length for this kind. |
| PHY | `ConstraintKind::Anchor`, `Bending`, `Distance` | Stretch and bending constraints of chains and the anchor of a pinned root (08 §2.5). |
| PHY | `RootSpec` (`Free`, `Pinned`, `Driven`) | The root rule of each chain (08 §2.5). |
| PHY | `Collider` | Kinds: capsule, box, convex hull (up to 32 vertices), ellipsoid with trigger flag, heightfield (size, cell size, heights), trigger flag on any kind (08 §5). |
| PHY | `PhysicalMaterial` | Value type `{ density, youngs_modulus, damping, static_friction, dynamic_friction, restitution, thickness }` (`physics/forces-fields.md`). PHY has no material library; GRM supplies the values of 08 §6.1 for each `GrmMaterial` (ADR-0291). PHY must provide `PhysicalMaterial::DEFAULT`. |
| PHY | water height-field value (ADR-0606) | The surface grid and the level, with no flow and no wave parameters (05 §2.6, ADR-0290). |
| PHY | `MassSpec::FromDensity` | Mass from density and collider volume (08 §2.3). |
| SYN | `GeneratorInstance`, `GenNodeKey`, `VariationSet` | Grammar output is carried inside a generator instance; plans are changed by SYN commands; family members come from `VariationSet` as `ordinal_base`. `node_path` is the one-element list of the SYN `GenNodeKey` that invoked the grammar (01 §5.3). |
| SYN | fuel and parts limits (`limits-and-fuel.md` §2) | One GRM work unit is one SYN fuel unit, and `MAX_PARTS` equals SYN's default parts limit (01 §8.1). |
| ENV | `resolve_anchor` (`AnchorSpec` to a world position) | Vine anchors (04 §2.3): ENV resolves `(key, ordinal, offset)` against a target output and passes the position. An unresolved anchor is ENV's `err:grm.anchor_unresolved`. |
| ENV | composition of formations onto a base terrain | A formation is a standalone `HeightGrid` (05 §1.8). Sampling a formation onto a base grid and combining heights, regions and bands is ENV's composition (`environments/`). |
| ENV | scatter and placement | Layered forest counts and positions (10 §4). GRM supplies plan values only. |

## Provides

| Identifier | Consumers | Content |
|---|---|---|
| `GrmKind`, `GrmPlanHeader`, plan types of 03 to 07 | SYN, ENV, EDIT | Plan types and validation (01 §1, §2). |
| `GrmOutput`, `GrmPart`, `PartGeometry`, `RegionKind`, `RemovedPart`, `Diagnostic`, `HeightGrid`, `joints` | ENV, REN, EXP, PHY | Output envelope (01 §5, §6; 05 §1.1). `joints` is `Vec<ConstraintKind>` (08 §2.4). |
| `StageFingerprint`, `StageState`, `StageOutput`, `ReadabilityReport`, `RemovalReason`, `FootprintReason` | EDIT, SYN (cache), tests | Stage plumbing and readability report (14-output-types.md §1 to §3). |
| `GrmMaterial`, `RockMaterial` | PHY (values), REN (region colour lookup in ART) | Closed material enumerations (14 §4, 08 §6.1, ADR-0291). |
| `FoliageWindResponse` | PHY, ANI | Wind parameter vector (08 §7.1; ADR-0278). |
| `TerrainFormationPlan.grid_exponent`, `TerrainFormationPlan.extent_m`, `WaterBodyPlan.level_m`, `WaterSource::Basin { grid }` (its `HeightGrid` `size` and `cell_m`), `WaterSource::Outline { ring, floor_m }` | ENV | Declared plan names and grids that ENV reads (05 §1.1, §2.1, §2.3). Accepted by GRM in round 8 (DEF-GRM-R7-842). The object-space origin of the water surface grid, which `HeightGrid` does not carry, is declared in 05 §2.8 as the minimum corner of the grid for an outline and `(0, 0)` with the identity transform for a basin. |
| `GrmDiagnostic` (severity `Error`) and the `err:grm.*` codes | SYN, ENV, EDIT, MCP (through SYN and ENV) | Failure carrier (common.md §3), with its details (14 §5, 01 §10). |

## Contract issues

1. **Overlapping GRM vocabulary with `synthesis/grammars/fauna/` (critical).** The fauna documents define `GrammarStage` (stages
   S0 to S11), `GrammarDiagnostic`, `GrammarErrorCode` and `GrammarJobState`. This directory defines `GrmStage` (Envelope to
   Assemble), `GrmDiagnostic` with `GrmWarningCode` (01 §6), and the error set of 01 §10. Both claim the `grm` error namespace
   (ADR-0277). The two sets of stage and diagnostic types must become one. Proposed resolution: one stage enum and one
   diagnostic type in `synthesis/grammars/` shared by both kinds, with each kind document listing the stages it uses. The
   principal architect decides; this directory does not edit fauna's files.
2. **Physics output types (resolved in this directory).** Contracts §9.2 does not name `PhysDescriptor` or `ColliderProxy`. This
   directory uses PHY's `PhysicsBody` and `Collider` (ADR-0276). PHY's names are used; 08 §1 lists them.
3. **Ownership of `FoliageWindResponse` and `HeightGrid`.** Contracts §9.2 does not name them. This directory defines both
   under GRM as grammar output types. ENV's `Terrain` type is separate and consumes `HeightGrid` as its source.
4. **ADR range.** ADR-0275 to ADR-0279 and ADR-0289 to ADR-0291 are used here. ADR-0286 is cited only for its structural-failure clause (its readability clause, and ADR-0287 and ADR-0288, are fauna's). ADR-0280 to ADR-0285 are fauna's. The range
   0250 to 0299 is shared (identifiers.md §1.1). No further GRM ADR should reuse these numbers. The new ADRs are
   `spec/decisions/ADR-0289.md` (physics emission), `ADR-0290.md` (water height field) and `ADR-0291.md` (material value rows).
   `spec/decisions/README.md` needs rows for these three; that file is not owned by GRM and is reported to the coordinator.
5. **Physical material values (resolved by ADR-0291).** GRM supplies the value rows of 08 §6.1. The earlier material keys
   (`wood.hardwood` and the like) named a PHY library that does not exist and are withdrawn. If PHY's default for a field
   differs, PHY's default is used and only the constants of AC-GRM-553.5 change.
6. **Grammar common model (rulings-r1 R6.7, open).** The ruling makes `synthesis/grammars/common.md` the owner of `GrmPlanHeader`, `GrmStage`
   and `GrmDiagnostic` and of the `err:grm.*` table. That file did not exist at round 2, so this directory writes its parts against the R6.7
   names. The file now exists (`synthesis/grammars/common.md`). Flora defines no local `GrmPlanHeader`, `GrmStage` or `GrmDiagnostic`;
   01 §1.3, §3 and §6 and 14 §1 and §5 reference it by name (deficiency DEF-GRM-R2-223, resolved in round 4).
7. **Type `SemanticKey` (rulings-r1 R3.4).** SYN owns the type. Until SYN defines it (DEF-SYN-R2-221), 01 §5.1 refers to it by that name.
8. **PHY chain shape (open).** `ChainSpec` in `physics/bodies.md` takes one scalar compliance and one radius per chain. GRM
   needs per-element arrays (item 2 of Consumes). Raised to PHY as `DEF-PHY-R7-730` (open), with the shape stated in 08 §2.2. Until PHY states it, the grammar's physics output is not representable and
   TEST-GRM-587 cannot pass.

## Open cross-area needs

- PHY: per-edge compliance arrays and per-particle radii on `ChainSpec` (ADR-0289).
- PHY: `ConstraintKind::Distance` accepts `rest = 0` for junctions (ADR-0289).
- PHY: `PhysicalMaterial` as a value type with `PhysicalMaterial::DEFAULT` (ADR-0291), and the water height-field value (ADR-0606).
- ART: ramp length per region for colour band clamping (09 R4), and the strata and depth ramps (05 §1.6, §2.5).
- REN: the projection axis scales for `ppm_max` (09 §1, ADR-0410).
- SYN: the `node_path` form used by derived ids (contracts §6.3), the family seed convention of 01 §4.2, and the fuel relation of 01 §8.1.
- ENV: `resolve_anchor` for vines (04 §2.3), composition of formations onto a base terrain (05 §1.8), and placement counts (10 §4).
  The unmatched-anchor requirement (`err:grm.anchor_unresolved`) moved from REQ-GRM-534.2 to ENV (DEF-ENV-R2-220).
- SYN: `type:SemanticKey` (DEF-SYN-R2-221). DATA: the grammar statement of `data-model/identity.md` §3.2 names GRM as the owner (DEF-DATA-R2-222).
