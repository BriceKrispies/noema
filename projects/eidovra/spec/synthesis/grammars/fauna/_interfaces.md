# Interfaces of the fauna grammars (GRM)

Owner: GRM. This file lists what the fauna grammars need from other owners (**Consumes**), what they supply
(**Provides**), and the contract issues found while writing them (**Contract issues**). Types named here are
defined by their owner; GRM refers to them by the names the owner gives (`contracts.md` §9.2). Nothing in
this file defines a type, command, query or error code of another owner. The shared grammar types and the
shared `err:grm.*` codes are defined in `../common.md` (ruling R6.7), which this file cites and does not repeat.

---

## Consumes

| Owner | Identifier (owner's name) | What GRM needs from it |
|---|---|---|
| ARCH | `Seed`, `Seed::derive`, `draw_unit_f64` (contracts §12) | Seed derivation by `StreamKey` and the unit draw used by `01` §5 and `04` §4.2. GRM uses the draw indices `ordinal * 16 + k` for `k` in 0..16. |
| ARCH | `Effect::Job`, `JobRequest`, `JobKind`, `JobId`, step/`Continue`/`Done` (contracts §14) | The grammar job of `02` §4.2: resumable steps with `GrammarJobState` as the state. |
| ARCH | `CommandError`, `ErrorCode`, `PathSegment` (contracts §16) | The `path` and `details` payload of every `err:grm.*` code (`common.md` §4, `08` §2). |
| DATA | `Id<T>`, `ContentHash`, canonical encoding (serialization.md, ADR-0006) | Postcard encoding of plan types, BLAKE3 of the encoding, the snapshot of `10` §4. |
| DATA | `DerivationKey`, derived id allocation (identity.md, ADR-0007) | The derived id of every entity of `02` §5, with node paths `grm.<stage>` and the ancestor path. |
| DATA | `SemanticKey` grammar (`identity.md` §3.2) | The grammar every fauna semantic key satisfies (`01` §2.1, ADR-0299). |
| SYN | `SemanticKey` type (ruling R3.4, `synthesis/semantics/seeds-and-keys.md` §2.1, ADR-0274) | The type of every semantic key, constructed through `SemanticKey::new`. GRM does not define it. |
| DATA | `Provenance` | Generator provenance of produced entities (set by SYN from the `GeneratorInstance`). |
| GEO | `Mesh3`, `MeshClass` (`Solid`, `Surface`), `PartId`, `SkinSlot` (4 influences), `MeshReport` | Body parts (`Solid`), extremities (`Surface` with disjoint closed components), the skin copy of `03` §4. |
| GEO | `Shape` tessellation of capsule, sphere, frustum, ellipsoid, tube, and a tessellation with **explicit** `sides` and `rings` | `04` §5.1 fixes the counts. GRM needs an explicit-count mode (contract issue 5). |
| GEO | `Transform` (TRS, composition, inverse), `Vec3`, `Aabb3` | Rest transforms of `01` §3.1 and `03` §2; bounds of `02` §2.5. |
| GEO | Coincident-vertex and orientation checks (REQ-GEO-032, REQ-GEO-033) | `04` §5.3 and §5.4 rely on these checks for extremity meshes. |
| RIG | `SkeletonPlan`, `PlanJoint` (with `contact_radius`, ADR-0566), `PlanLimb`, `BoneRole`, `BoneSide`, `RigName`, `JointLimit` (generation.md §1.1, data-structures.md §2 to §3) | The articulation of `02` §1 and the joint records of `03` §2.1 and §8.1. GRM sets `PlanJoint.contact_radius` to `r_c` on every `Foot` joint and to 0 elsewhere (`03` §2.1). |
| RIG | `build_skeleton(plan, ids)` (generation.md §1.2) | The only constructor of the `Skeleton`, the IK chains, targets and contact points. GRM does not construct them. |
| RIG | Outer chain limit `RIG_MAX_CHAIN_BONES` (32, RIG's bound only), the solver choice `TwoBone` and `Fabrik`, and the socket and contact limits `RIG_MAX_SOCKETS` and `RIG_MAX_CONTACTS` (`rigging/data-structures.md` §1). The grammar's own chain range is 2 to 8 links (`GRM_IK_LINKS_MAX`, `08` §3). | `03` §7.1 and §7.5; `08` §3. |
| RIG | `Skin` values: `SkinWeights` (at most four influences per vertex, weights summing to 1), `Socket` (name, bone index, bone-local position, frame) | `03` §4 and §5 output. |
| PHY | `Collider` with `Capsule { a, b, radius }` and `Sphere { centre, radius }` variants; `PhysicalMaterial` default | `03` §6 output. |
| ART | `Pattern` (`name`, `seed_key`, `polarity`, `kind`), `Polarity` (`Light` = +1, `Dark` = -1), `PatternKind` variants `Stripes`, `Spots`, `Scales`, `Bark`, `FoliageClusters` | `04` §2.3 and the bindings of `01` §1.3. |
| ART | `pattern_lattice(&Pattern, pixels_per_metre) -> Result<PatternLattice, ArtDirError>`, `sample_pattern(&PatternLattice, [i32; 2]) -> Result<PatternSample, ArtDirError>`, `metric_fixed(point, pixels_per_metre) -> Result<[i32; 2], ArtDirError>` (`rendering/art-direction/materials-patterns.md`, `rendering/art-direction/pixel-rules.md`, ADR-0428) | `04` §2.2 and §3: the lattice is made once per binding and copy, and each cell is sampled at `metric_fixed(point, ppm)`. An `Err` from each ART call (`pattern_lattice`, `metric_fixed`, `sample_pattern`) is propagated with `?` and is `err:grm.pattern_sample_failed` at S9 (`08` §2). |
| ART | `pixels_per_metre`, `zoom` (through `GrmArtInputs`), `min_pattern_period_px` (preset 2.0) | `01` §1.4 and `08` §4 and §5. |
| ART | `ColorRamp` and the mapping of `MaterialRole` to ramp entries | `04` §1 (GRM emits roles only). |
| ART | `Pattern.circumferential_period_m` (`materials-patterns.md`, rule R-WRAP) | `04` §2.2 rule R-WRAP; the period `P_v` of the circumferential coordinate. Contract issue 6. |
| SYN | `GeneratorInstance`, the generator-instance creation, parameter-update, seed-update and art-input-update commands (`generator.*`, `synthesis/language/`) | `09` §2: every edit of a fauna plan is a SYN command. |
| SYN | Generator registry accepting a library descriptor (`FaunaLibraryDescriptor`, `09` §1), and per-run lowered budgets (ADR-0296) | Registration of the `fauna` library, and the lowered budgets of `08` §3. |
| SYN | `GenNodeKey`, `ResourceLimits`, `GenError` | Node keys of `02` §5, fuel (ADR-0292) and the error wrapping of `08` §2 at the registry boundary (ADR-0296). |
| SYN | The `ParamRow` form is GRM's own (`flora-env/01-common-model.md` §2.1) | `05`, `06` use it; see contract issue 3. |
| EDIT | Override anchoring by derived id; conflict state when a key is removed | `09` §3. |
| EXP | Export manifest and engine-facing layouts of the skeleton, skin, IK, colliders | `03` §9 states what EXP may rely on; EXP specifies the layouts. |
| MCP | Command registry to MCP tool generation (ADR-0010) and JSON naming rules | `09` §5. |
| UI | Panels that show inspection data (`09` §4) | Consumers only; GRM defines no panel. |
| VER | Test strategy, golden-image process, coverage rules | `10` §1 and §2 refer to VER for the regeneration of golden images. |
| ART | `OutlinePolicy` for silhouette outlines | `04` §2.5 says the silhouette outline is ART's, and GRM emits only rim cells. |
| ART | `GrmArtInputs.patterns` (the pattern table that `01` §1.3 `PatternBinding.pattern` names) | `01` §1.3 name resolution. |

---

## Provides

| To | Identifier (GRM's name) | What it is |
|---|---|---|
| SYN | `CreaturePlan`, `PlanSource`, `FamilyParams`, `BodyPlan`, `SegmentSpec`, `SurfacePlan`, `PatternBinding`, `RegionSelector` (`01` §1) | The plan values held by a fauna generator instance. |
| SYN | `GrammarInput` (`01` §1.4) | The input of one pipeline run. |
| SYN | `FaunaLibraryDescriptor`, `FamilyEntry` (`09` §1) | Registration data, with the family names of `09` §1. |
| SYN | `CreatureArtifacts`, `GrmStage`, `GrmDiagnostic`, `GrammarJobState` (`02` §1, `common.md` §2 and §3) | The output of a run, its diagnostics and the job state. |
| EXP | `CreatureArtifacts.articulation` (the RIG `SkeletonPlan`, and the built skeleton of RIG), `skin`, `sockets`, `colliders`, `parts`, `surface`, `regions` | The values exported to engines. |
| RIG | `ExpandedSegment` (`01` §3.4) and the `RigName` of each segment (`02` §5.1) | Segment records and the names that bones carry. |
| PHY | the capsule and sphere values of `03` §6 | Collision proxy inputs. |
| MCP | `GrmErrorCode` and its `err:grm.*` identifiers (`common.md` §4, `08` §2) | Error codes for tool responses. |
| VER | `10` §2 reference inputs, §2 negative fixtures, §5 rubric | Test inputs. |
| ADR range | ADR-0280 to ADR-0288, ADR-0292 to ADR-0299 (`decisions/`) | The decisions of this area. ADR-0286 is shared: fauna owns its readability clause, and `flora-env` cites only its structural-failure clause. ADR-0287 and ADR-0288 are fauna's. ADR-0289 to ADR-0291 belong to flora-env and are not used here. ADR-0296 to ADR-0299 are recorded with this round. |

---

## Contract issues

These are problems between this area and the sibling documents in the same owner directory, or with
contracts. GRM follows the contract wherever one exists. Each is raised for the coordinator to resolve; none
is resolved by editing another file. The status line of each item is the position after round 2.

1. **Two plan headers in one owner (high). Resolved by ruling R6.7 and ADR-0297.** `common.md` §1 defines
   `GrmPlanHeader` and `GrmKind`. `CreaturePlan` embeds that header (`01` §1), replacing the `schema` field.
   ADR-0297 supersedes the header position of ADR-0295. The flora kind documents adopt the same header and
   keep their own seed, art-direction and ordinal inputs in their input records.
2. **Error namespace (medium). Resolved by `common.md` §4 and ADR-0294.** The shared codes are defined once,
   in `common.md` §4, under `err:grm.*`. The fauna grammars use `err:grm.*` and reuse those codes.
3. **Requirement numbering (medium). Resolved by ruling R6.7.** `REQ-GRM-501` belongs to the flora grammars,
   which are in this area's range; the fauna grammars use the numbers 001 to 499 of the GRM range only.
4. **Decision numbers (low).** `flora-env` cites ADR-0275 to ADR-0279. This area uses ADR-0280 to ADR-0288 and
   ADR-0292 to ADR-0299. `decisions/README.md` needs rows for ADR-0296 to ADR-0299; that file is not edited by GRM.
5. **Explicit tessellation counts (medium, GEO).** `04` §5.1 needs `Shape` tessellation with explicit `sides`
   and `rings`. If GEO only offers chord-error derivation, GEO must add the explicit mode. Open, owned by GEO.
6. **Surface-metric periodicity (medium, ART). Closed by rule R-WRAP of `04` §2.2.** GRM samples each cell at
   a circumferential coordinate of `N · P_v`, where `N = round_half_even(P / P_v)` whole periods wrap the section
   perimeter `P` (Ramanujan's approximation for an ellipse). ART's `materials-patterns.md` declares
   `Pattern.circumferential_period_m` and the periodicity `sample_pattern(lat, (s, t + Q)) = sample_pattern(lat, (s, t))`, with `Q = lat.circumference_q` the lattice circumference and `K` the sides count
   (rule R-WRAP of ART, AC-ART-017.6), which is the property `04` §2.2 relies on. The sampling interface of ART is
   `pattern_lattice(&Pattern, pixels_per_metre)` and `sample_pattern(&PatternLattice, [i32; 2])` (ADR-0428), as `04` §2.2
   now uses it (`DEF-GRM-R3-280`, closed by round 7, with `Q` as the lattice circumference and `K` as the sides count; ART's note in `rendering/art-direction/_interfaces.md` names it).
7. **Fictional and family plans must share the expansion (resolved here).** `07` §2 and `01` §1 state the
   same rules; no conflict remains (INV-GRM-011, TEST-GRM-107).
8. **Jitter (resolved here).** Every `ParamRow` row has jitter 0 (`05` intro, `09` §1 rule 4). Random variation of a creature is a seed-driven choice of family values in `10` §3, not a per-field jitter.
9. **RIG pole direction (resolved). Closed by CI-RIG-03 and `03` §7.5.** RIG takes `PlanLimb.pole` as a
   skeleton-space point and no longer carries a signed offset. GRM supplies the point of `03` §7.4, with the sign
   by role, so a `Hand` chain's pole points backward and the case is no longer open.
10. **RIG contact radius (medium, RIG). Closed by ADR-0566 and `03` §2.1.** RIG's `PlanJoint` carries
    `contact_radius`, and `build_skeleton` copies it to `ContactPoint.radius`. GRM sets `PlanJoint.contact_radius` to
    `r_c(leaf)` (`04` §5.4, ADR-0298) on every `Foot` joint and to 0 on every other joint, so the ground rule and the
    foot sphere use the same radius as the built skeleton (`03` §7.3, AC-GRM-032.1, AC-GRM-038.1; `DEF-GRM-R3-400`).
11. **Lowered budgets (medium, SYN). Raised, `DEF-GRM-R2-192`.** ADR-0296 lets a caller lower a budget of `08` §3
    for one run. SYN's `ResourceLimits` must accept that per-run lowering and check that it never raises a limit
    (ADR-0254). A raised budget is refused with `err:generator.limit_exceeded` (ADR-0021), not with
    `err:grm.param_out_of_range`.
12. **Semantic key type (medium, SYN). Closed.** Ruling R3.4 assigns `SemanticKey` to SYN. SYN defines it at
    `synthesis/semantics/seeds-and-keys.md` §2.1 (ADR-0274, `type:SemanticKey`, constructed only through
    `SemanticKey::new`). GRM references that definition; its own grammar of `01` §2.1 is the identity grammar of ADR-0299.
    `DEF-GRM-R2-193`.
13. **Grammar common model in flora-env (medium, GRM flora). Raised, `DEF-GRM-R2-194`.** `flora-env/01-common-model.md`
    §10 and `14-output-types.md` §2 define `err:grm.param_out_of_range`, `param_relation_violated`,
    `nonfinite_value`, `unknown_grammar_version`, `budget_exceeded` and the stage type `GrmStage`. Under ruling R6.7
    these must be deleted there and referenced from `common.md`.

---

## Consumers of GRM output that must be checked against this file

- The `flora-env` grammars use the same job kind, seed derivation and derived ids (`02` §4.2, §5). Any
  change to the job kind or the derived-id node paths must be made in both areas.
- The scene and environment area (`environments/`) places creatures as scene objects; it reads only
  `CreatureArtifacts.bounds` (`02` §2.5).
