# Domain generation grammars: flora, terrain, water, structures, props and effects

Index for the GRM subsystem's flora-env directory. Identifier block: numbers 500 to 999 under the GRM prefix. Other GRM
work (the fauna grammars) lives in `../fauna/` and uses the block below 500. Interfaces with other owners
are in `_interfaces.md`.

Documents: `01-common-model.md` (model, stages, streams, output, budgets, errors), `02-trees.md` (trees, crown, radii, chains and foliage), `02a-colonization-kernel.md` (the space colonization kernel, section 3 of the tree grammar, cited as 02 §3.x), `03-bushes-grass-flowers.md`, `04-roots-vines-rocks.md`, `05-terrain-water.md`,
`06-buildings-props.md`, `07-effects.md`, `08-physics-wind.md`, `09-readability.md`, `10-worked-parameter-sets.md`,
`11-requirements-core.md`, `12-requirements-kinds.md`, `13-verification.md`, `01a-streams-and-noise.md` (stream keys and value
noise, split from 01 §4), `14-output-types.md` (types and the typed error union), `14-requirements-review-r1.md` and
`15-verification-review-r1.md` (criteria added by review round 1), `16-requirements-r3.md` and `17-verification-r3.md` (criteria
added by convergence round 3: bush, grass and flower edge cases, the v1 physics export status of 08 §9a, and the oak work bound of REQ-GRM-569). `18-part-bodies.md` (rule PF-MAP: the `PartBody` of every `PartGeometry`, REQ-GRM-600). Decisions: ADR-0275 to ADR-0279, ADR-0289 to ADR-0291. ADR-0286 is cited only for its clause that hard budget and structural failures are errors; its readability clause is fauna's (`fauna/index.md`).

## 1. Purpose

Define the thirteen domain grammar kinds that generate flora, terrain, water, buildings, props and effects, so that an
implementer can build each one from the plan types, stages, formulas, outputs and tests here without a further decision.

## 2. Scope

In scope: plan types and parameter tables for the thirteen kinds of 01 §1.1; the stage pipeline; streams, keys and
ordinals; the output envelope; budgets; the readability rules; the physics and collider derivation into PHY values; the
wind parameter vector; worked sets for the oak tree, bush, grass patch and layered forest.

Out of scope: the synthesis language and kernel (SYN), the physics solver (PHY), the placement of instances in scenes
(ENV), the rendering of parts (REN), the art direction's palettes and ramps (ART), and the bake of output into documents
(EDIT).

## 3. Responsibilities

- Evaluate a validated plan to a `GrmOutput` as a pure function (01 §1 to §6).
- Validate plans against the tables and relations of each kind (01 §2, 02 to 07).
- Derive PHY physics and collider values from the surviving geometry (08).
- Prune and report parts below the pixel thresholds, before physics (09).
- Report budget and validity errors as `err:grm.*` values (01 §10).

## 4. Explicit non-responsibilities

- No commands or queries. A plan change is a SYN command, placement is an ENV command, bake is an EDIT command (ADR-0277).
- No physics representation of its own (ADR-0276) and no physics simulation (ADR-0278).
- No colours. Grammars name region kinds and colour bands; ART owns the colours (01 §8.2).
- No light. A glow region marks a lantern; REN and ENV place lights.

## 5. Dependencies

Consumes from contracts and other owners, listed in `_interfaces.md`: `Seed`, `StreamKey`, `Id`, `ContentHash`,
`DerivationKey` (contracts §§6, 12); `Vec2`, `Vec3`, `Transform`, `Mesh3`, `Aabb3` (GEO); `ArtDirection`, `ColorRamp`,
`pixels_per_metre` (ART); `PhysicsBody`, `Collider`, `Constraint`, `PhysicalMaterial` (PHY); `GeneratorInstance`,
`GenNodeKey`, `VariationSet`, `ResourceLimits` (SYN); anchor resolution (ENV).

## 6. Data structures

Plan types: `TreePlan`, `BushPlan`, `GrassPlan`, `FlowerPlan` (03), `RootPlan`, `VinePlan`, `RockPlan` (04), `TerrainFormationPlan`,
`WaterBodyPlan` (05), `BuildingPlan`, `PropPlan` (06), `ParticleEffectPlan`, `AtmosphericEffectPlan` (07), all with the common
header `GrmPlanHeader` (01 §1.3). Output: `GrmOutput`, `GrmPart`, `PartGeometry`, `RemovedPart`, `GrmDiagnostic`,
`HeightGrid` (05 §1.1), `FoliageWindResponse` (08 §7.1), `StageFingerprint`, `StageState`, `StageOutput`, `ReadabilityReport`,
`RemovalReason`, `FootprintReason`, `GrmMaterial`, `RockMaterial`, `GrmDiagnostic` (14-output-types.md). The kernel's `ColonizationParams`, `TreeSkeleton`,
`BranchChain` are in 02 §2 to §3 and §5.

## 7. Public interfaces

Each kind exposes `validate(plan) -> Result<ValidatedPlan, GrmDiagnostic>` and `evaluate(validated, art) -> Result<GrmOutput,
GrmDiagnostic>` as pure functions (01 §2.2). Stage functions are internal and are driven by the job wrapper (contracts §14). No
command or query is exposed (ADR-0277).

## 8. Functional transformations

Plan → validated plan (01 §2) → stages in the order of 01 §3 → output (01 §6). Family members are produced by the jitter of
01 §9 before validation.

## 9. Algorithms

- Space colonization kernel with trunk pre-growth, pipe-model radii and apical taper (02 §2 to §5; ADR-0275).
- Icosphere subdivision and facet cuts (04 §3.2 to §3.4).
- Value noise and fractal sum (01 §4.3).
- Thermal erosion by steepest-neighbour transfer (05 §1.4) and flood fill of the basin component (05 §2.2).
- Exact orientation predicate by expansion arithmetic for footprint and outline simplicity (05 §2.1, Shewchuk 1997).
- Marching squares for shorelines (05 §2.4).
- Ear clipping for flat roofs (06 §2.2) and octagonal prism and box primitives (06 §4.2).
- Closed-form particle and wrapped atmosphere laws (07).
- Beam chain derivation and cantilever first mode (08 §2, §7.3).
- Sub-pixel pruning with subtree removal (09 §3).

## 10. State transitions

Grammars have no state. Each evaluation is a sequence of stages whose outputs are the only inputs of the next stage (01 §3).
A failed stage ends the evaluation with an error value (01 §10). Cache entries are keyed by stage fingerprint (01 §7).

## 11. Mathematical semantics

The conventions are 01 §4 (streams and noise), 02 §2 to §4 (crown, attractors, radii), 04 §3 (icosphere counts and
displacement), 05 §1 to §2 (heightfield shapes, erosion, water level), 07 §1.4 and §2.3 (particle and atmosphere laws),
08 §2 and §7 (beam and wind formulas). The water surface is the level with no wave term (ADR-0290). Floating-point rules are contracts §10 and 01 §4.4.

## 12. Invariants

Listed with their requirements in `11-requirements-core.md` and `12-requirements-kinds.md`: INV-GRM-502, INV-GRM-510 to
INV-GRM-513 (skeleton and radii), INV-GRM-520, INV-GRM-530 to INV-GRM-532 (roots, blades, rocks), INV-GRM-541 (water bands),
INV-GRM-550 to INV-GRM-555 (particles, physics, readability, pruned physics).

## 13. Error behaviour

Every error is an `err:grm.*` code defined in 01 §10 or in its kind document, returned as a value. No partial output is
returned (REQ-GRM-513). Budget errors carry `{budget, limit, observed}` and never a partial skeleton.

## 14. Edge cases

The edge case tables of 02 §8, 03 §1.6 and §3.4, 04 §4, 05 §4, 06 §6, 07 §4 and 09 §3 give the required behaviour for each
case. Worked sets in 10 are the reference inputs.

## 15. Resource constraints

Budgets are in 01 §8.1 and are checked before and during work: `MAX_WORK_UNITS = 50 000 000`, `MAX_PARTS = 4 096` (equal to SYN's default parts limit, 01 §8.1),
`MAX_SKELETON_NODES = 50 000` (hard) with the per-kernel ceiling `KERNEL_NODE_CEILING = 20 000`, `MAX_ATTRACTORS = 100 000`,
`MAX_BLADES = 1 000`, `MAX_HEIGHTFIELD_CELLS = 1 048 576`, `MAX_CHAIN_SEGMENTS = 256`, `MAX_PARTICLES_PER_EMITTER = 4 096`,
`MAX_COLLIDER_HULL_VERTICES = 32`, `MAX_ITERATIONS = 2 000`. Work runs as a job (contracts §14).

## 16. Platform considerations

Output is bit-identical on native x86-64, native aarch64 and wasm32 because the operations are IEEE-correct and
transcendental functions come from `eidovra-math` (contracts §10). No threads are spawned by a grammar; parallelism is the
job system's.

## 17. Security considerations

Plans are untrusted input at the boundary. Validation rejects non-finite values and out-of-range values before any stage
runs (REQ-GRM-502), and budgets bound memory and time (§15). Grammars read no files and no environment (REQ-GRM-500).

## 18. Interaction behaviour

Grammars do not interact with users. The user changes a plan through SYN, and sees the output through the viewport, which
uses the canonical output or its preview (contracts §13). Readability thresholds depend on the art direction's scale, so
changing the scale changes which parts are pruned.

## 19. Testing requirements

`13-verification.md` defines `TEST-GRM-500` to `TEST-GRM-564`, one per requirement, and `15-verification-review-r1.md` defines
`TEST-GRM-565` to `TEST-GRM-592` for the review round 1 criteria. Each test states the verification method of each criterion. Golden fixtures are versioned with `grammar_version`.

## 20. Acceptance criteria

The acceptance criteria are the `AC-GRM-5xx.n` headings of `11-requirements-core.md`, `12-requirements-kinds.md` and
`14-requirements-review-r1.md`. Their
subjective criterion (AC-GRM-563.2) is paired with exact criteria under the same requirement (REQ-GRM-563).

## References

- Runions, Lane, Prusinkiewicz, "Modeling Trees with a Space Colonization Algorithm", Eurographics Workshop on Natural
  Phenomena 2007, DOI 10.2312/NPH/NPH07/063-070. https://algorithmicbotany.org/papers/colonization.egwnp2007.html
- Müller, Heidelberger, Hennix, Ratcliff, "Position Based Dynamics", Journal of Visual Communication and Image
  Representation 18(2), 2007, DOI 10.1016/j.jvcir.2007.01.005.
- Eberly, "Triangulation by Ear Clipping", Geometric Tools. https://www.geometrictools.com/Documentation/TriangulationByEarClipping.pdf
- Blevins, "Formulas for Natural Frequency and Mode Shape", Van Nostrand Reinhold (1979).
