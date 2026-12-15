# Synthesis: the Eidos language and execution kernel

Owner: SYN. Subsystem index, covering the 20 template sections of `spec/README.md` in order. Area codes: SYN (this directory),
GRM (`grammars/`, not owned here). Identifier range REQ-SYN-001..999.

## 1. Purpose

Eidos is the general-purpose, composable asset-synthesis language of Eidovra. A generator is a deterministic, serializable,
inspectable, versioned and independently testable typed graph that builds semantic parts (geometry, shapes, raster bodies)
from parameters and a seed (brief §6). This subsystem specifies the language, its evaluation kernel, the operation catalog,
generator and instance versions, and variation sets. The domain grammars (creatures, plants, terrain, buildings, props,
particles; GRM) are written in this language and are out of scope here.

## 2. Scope

In scope: the canonical graph, the surface syntax and its round trip, the type system, evaluation and memoization, fuel and
resource limits, errors, semantic keys and seeds, the operation catalog for every family of brief §6, generator library
entries and their versions and migrations, instances and their overrides, variation sets, and the commands and queries that
drive them.

Implementation basis (ADR-0015): the functional core of this subsystem is authored as Noema definitions and emitted as Rust. The
Rust blocks of this specification are the shape of the emitted code and the types the definitions denote; the emitted code
agrees with Noema's reference machine (TEST-SYN-095), and the evaluator's purity and totality are checked by Noema's kernel.

Out of scope, owned elsewhere: the grammars (GRM); geometry types and tessellation (GEO); raster and colour (RAS); the canonical
renderer that `rasterize` calls (REN); art direction (ART); rig skeletons (RIG); document, node and derived-id rules (DATA);
job scheduling and the derived store (ARCH); persistence and undo (PER); export (EXP); MCP and CLI generation (MCP, AUTO).

## 3. Responsibilities

- Define the graph, the grammar that denotes it and the printer that inverts the parser (`language/`).
- Define the type system and its judgments (`language/types.md`).
- Define evaluation, keys, memoization, fuel charging order and incremental regeneration (`semantics/evaluation.md`).
- Define limits, fuel formulas and the errors of every phase (`semantics/limits-and-fuel.md`, `semantics/errors.md`).
- Define semantic keys, ordinals and seed streams (`semantics/seeds-and-keys.md`).
- Define every catalog operation with its signature, defaults, class, semantics and errors (`nodes/*.md`).
- Define generators, versions, instances and migrations (`instances-and-versioning.md`) and variation sets (`variation.md`).
- Define the `generator` and `variation` commands and queries (`commands.md`).
- Define the node id and `PartId` values of generated parts, and `qry:generator.parts` (`generated-parts.md`).

## 4. Explicit non-responsibilities

- No file, network, clock or process access; no evaluation of external state (`requirements-runtime.md` REQ-SYN-035).
- No rendering pipeline, rig solver or export format (other owners).
- No grammar for any domain asset (GRM).
- No UI layout or panel identifiers (UI owns them; `_interfaces.md`).
- No undo storage (PER) and no job scheduler (ARCH).

## 5. Dependencies

Consumed: ARCH (commands, jobs, seeds, derived store), DATA (ids, hashes, serialization, semantic keys), GEO (vectors, meshes, curves,
shapes, subdivision), RAS (pixel buffers, colour modes, palettes), ART (art direction, patterns, projection presets), REN (canonical
render), RIG (skeletons), EXP, PER, PERF, VER, MCP, AUTO, UI, PLAT. The full list with what each provides is in `_interfaces.md`.

## 6. Data structures

| Structure | Where defined |
|---|---|
| `GenGraph`, `GenScope`, `GenNode`, `GenNodeKind`, `GenNodeKey`, `GenNodePath`, `GenArg`, `GenOperand`, `GenMigration`, `Span` | `language/graph-model.md` §2 to §7 |
| `GenValue`, `UnitLiteral`, `UnitSuffix` | `language/graph-model.md` §3 |
| `GenNodeKey` (canonical encoding fixed) | `language/graph-model.md` §2 |
| `GenType`, `Dim`, `GenPart`, `PartBody` | `language/types.md` §2, §3, §3.1 |
| `ResourceLimits`, `Limit`, fuel classes | `semantics/limits-and-fuel.md` §2 to §6 |
| `GenError`, `GenErrorKind`, `MigrationRule` | `semantics/errors.md` §2 |
| `EvalRequest`, `EvalResult`, `CacheEntry`, `NodeKey`, `NodeKeyInput`, `OperandKey` | `semantics/evaluation.md` §1, §4.2 |
| `StreamKey` (ARCH, contracts §12, used through `StreamKey::new`), `SemanticKey` (SYN, rulings-r1 R3.4), stream seeds | `semantics/seeds-and-keys.md` §2 |
| `Generator` (with `layout` and `next_node_index`), `GeneratorVersion`, `ParamSpec`, `OutputSpec`, `GenParamDescriptor`, `GeneratorInstance`, `GenerationOutput`, `RunKey` | `instances-and-versioning.md` §2 to §5 |
| `VariationSet`, `ParamDistribution`, `VariationMember` | `variation.md` §1, §3 |
| `GeneratorCommand`, `VariationCommand`, `GeneratorQuery`, `VariationQuery`, `VariationDefinition`, `ParamMap`, `GeneratorSummary`, `InstanceStatus`, `NodeView`, `GraphEdit`, `GenPort`, `NewNodeKind`, `GeneratorReceipt`, `VariationReceipt` | `commands.md` §1, §2 |
| `GeneratedPartRow`, `GeneratedSurface`, `qry:generator.parts` | `generated-parts.md` §2 |
| `GeneratorOrigin`, the native library ids, `qry:generator.artifacts`, `cmd:generator.instance_mount` (`GeneratorCommand::InstanceMount`) | `libraries-and-mounts.md` §1 to §5 |
| `VariationMember`, `VariationMemberStatus`, `ParamDistribution` | `variation.md` §3 |
| `EvalRequest`, `EvalResult`, `RasterizeProvider`, `RasterizeRequest` | `semantics/evaluation.md` §1 |

## 7. Public interfaces

- The transition interface: the `generator.*` and `variation.*` commands of `commands.md` §3, applied by `transition` (ARCH).
- The query interface: the `generator.*` and `variation.*` queries of `commands.md` §4, answered by `query` (ARCH).
- The pure evaluator: `evaluate(&EvalRequest, &dyn RasterizeProvider) -> Result<EvalResult, GenError>` (`semantics/evaluation.md`
  §1; the provider is an argument, ADR-0270), wrapped by the job `JobKind::GeneratorEval` (§11 of that file).
- The checks: `check` of a source, `qry:generator.check`, `qry:generator.format`.
- The catalog as data: each operation has a name, signature, defaults, class and `catalog_version` (`nodes/*.md`).
- The noise function `noise_gradient` and its hash (`nodes/noise-pattern-material.md` §1).

## 8. Functional transformations

Each transformation is a pure function of its inputs: parse (text to graph), validate (graph to graph or error), print (graph to
text), type-check (graph to types or error), evaluate (request to result or error), member (set, base, version, index to
configuration), migrate (instance and version chain to instance or error), normalize ordinals (part sequence to part sequence),
and derive ids (derivation key to id, in DATA). The sequence is specified in `language/syntax.md`, `language/types.md`,
`semantics/evaluation.md`, `variation.md` §3 and `instances-and-versioning.md` §4.

## 9. Algorithms

- Parsing and printing: `language/syntax.md` §3, §6, §8.
- Type checking: `language/types.md` §8 (`check_scope`).
- Demand-driven evaluation with structural keys and fuel in demand order: `semantics/evaluation.md` §3 to §6.
- Ordinal normalization: `semantics/evaluation.md` §8.3.
- Gradient noise and octave combination: `nodes/noise-pattern-material.md` §1.
- Lathe revolution: GEO's `Shape::Lathe` (requested), `nodes/shape-and-topology.md` §1.2.
- Primitive shapes and their tessellation: GEO (`geometry/shapes.md`, `geometry/tube.md`), called by `nodes/shape-and-topology.md` §1.1
  (ADR-0271). The rotation-minimizing sweep of `tube` is GEO's (Wang et al. 2008, see References).
- Dart throwing with exact grid acceptance for `scatter_dart`: `nodes/surface-and-composition.md` §4.1 (ADR-0260).
- Exact planar simplicity by pairwise edge tests with the Shewchuk `orient2d` predicate: `nodes/shape-and-topology.md` §2 (`polygon`).
- Variation sampling by per-parameter streams: `variation.md` §3.

## 10. State transitions

- Source lifecycle: text to graph (valid) to canonical text stored in a version; every change of canonical text appends a version,
  including comment-only changes (`instances-and-versioning.md` §2.2, ADR-0265).
- Instance status: `NotRun`, `Pending`, `Failed`, `Current`, `Stale` (`instances-and-versioning.md` §5.2, ADR-0264).
- Job: `Queued`, `Running`, `Done` or `Failed` or `Cancelled`, with the steps of `semantics/evaluation.md` §11.
- Variation set: defined, then materialized (instances created) without changing the set (`variation.md` §5).

## 11. Mathematical semantics

- Scalars are f64 with dimension exponents in `-4..=4` (`language/types.md` §2). Arithmetic is the IEEE operation, correctly
  rounded, with no FMA (contracts §10). Transcendentals come from libm.
- Literals denote correctly rounded binary64 values; unit literals multiply a stored magnitude by an exact factor
  (`language/syntax.md` §4).
- Noise is the Perlin improved gradient function with a counter-based hash; its value is in `[−1, 1]`
  (`nodes/noise-pattern-material.md` §1).
- Transforms are TRS, applied as `R (S p) + t`; composition of non-uniform scales is refused unless representable (catalog
  `transform_compose`).
- Bend is the closed-form arc of `nodes/constraint-attach-deform.md` §3; twist is linear in the axial coordinate.
- Variation distributions are the affine map of a uniform draw, or a choice by index (`variation.md` §3.2).

## 12. Invariants

INV-SYN-001 to INV-SYN-007 in `invariants.md`: type determinism, checking without evaluation, purity and single evaluation,
cache independence of results and fuel, limit compliance, seed determinism, and stored-fact consistency.

## 13. Error behaviour

Every error is a `GenError` with a kind, a span and a graph path, mapped to an `err:generator.*` or `err:variation.*` code
(`semantics/errors.md`). Errors are values; a failed command leaves the state unchanged; a failed run stores nothing; the
core never panics on reachable input (contracts §16, `REQ-SYN-016`).

## 14. Edge cases

- Empty lists require an annotation; `option_none()` requires one (`language/types.md` §5.2).
- `repeat` with count 0 returns its initial state; `map` over an empty list returns an empty list.
- `select` and `choose` evaluate only the chosen operand; unreached operands are type-checked only.
- Comment-only edits change the graph hash and not the semantic hash, and they append a version (ADR-0265).
- A part key that is valid text but not a valid `SemanticKey` is rejected at construction.
- Variation count 1 yields one member; adding members never changes existing members.
- A migration `default` for a parameter the instance already overrides changes nothing.
- A scatter request that cannot place its count fails rather than returning fewer points.

## 15. Resource constraints

`ResourceLimits::DEFAULT` (`semantics/limits-and-fuel.md` §2): source 1 MiB; strings 4096 bytes; 4096 nodes; scope depth 8; list
and parts 4096; repeat and map 4096; mesh 1,048,576 vertices and 2,097,152 triangles; curve 4096 points; raster 16,777,216 pixels;
octaves 8; subdivision levels 4; fuel 50,000,000; run value bytes 256 MiB. Limits may only be lowered.

## 16. Platform considerations

Bit-identical results on native x86-64, native aarch64 and wasm32 (`REQ-SYN-032`), because the arithmetic is IEEE correctly rounded
and transcendentals come from libm (contracts §10). Evaluation is single-threaded per job and runs in Web Workers in the browser
(ADR-0005). `rasterize` uses the canonical renderer, so it is identical on every platform; the GPU viewport is not involved.
Platform capabilities are PLAT's (`platforms/`).

## 17. Security considerations

Evaluation has no ambient authority and reads only its request (`REQ-SYN-035`). Source text is untrusted input: it is bounded in size
and depth, every loop is bounded, and fuel bounds the total work, so hostile generators cannot exhaust time or memory beyond the
limits (`TEST-SYN-006`, `TEST-SYN-030`). Material and stream names are validated against their grammars.

## 18. Interaction behaviour

Authoring is by command: each parameter, seed, version or source change is a command that emits a regeneration job. The viewport
and export request evaluation and read status through queries. Undo covers authored changes; derived outputs are never undone.
Variation previews are computed on demand through `qry:variation.member` without evaluation.

## 19. Testing requirements

`tests.md` defines the corpora (C-LIT, C-GRAM, C-VALID, C-MIG, C-GRAPH, C-REQ, C-CMD, C-CONF), one test per acceptance criterion,
golden tests for every catalog family (TEST-SYN-060 to TEST-SYN-073), and cross-platform conformance (TEST-SYN-054).

## 20. Acceptance criteria

The acceptance criteria are the `AC-SYN-NNN.n` headings of `requirements-language.md`, `requirements-runtime.md` and `requirements-closure.md`. Each has a
verification method and a class. The requirement-to-test map is generated in `traceability/requirements-index.md`.

## Files

- `language/graph-model.md`, `language/syntax.md`, `language/types.md`
- `semantics/evaluation.md`, `semantics/limits-and-fuel.md`, `semantics/errors.md`, `semantics/seeds-and-keys.md`
- `nodes/catalog-core.md`, `nodes/shape-and-topology.md`, `nodes/surface-and-composition.md`, `nodes/noise-pattern-material.md`,
  `nodes/constraint-attach-deform.md`
- `instances-and-versioning.md`, `generated-parts.md`, `variation.md`, `commands.md`
- `requirements-language.md`, `requirements-runtime.md`, `requirements-closure.md`, `invariants.md`, `tests.md`
- `_interfaces.md`; decisions ADR-0250 to ADR-0259 in `spec/decisions/`, ADR-0260 to ADR-0269 added by the round-1 fixes, and
  ADR-0270 and ADR-0271 added by the round-2 integration (provider argument; GEO-owned primitives)

## References

- Ken Perlin, "Improving Noise", ACM Transactions on Graphics, SIGGRAPH 2002, DOI 10.1145/566654.566636
  (<https://doi.org/10.1145/566654.566636>); reference implementation at <https://cs.nyu.edu/~perlin/noise/>.
- Wenping Wang, Bert Jüttler, Dayue Zheng, Yang Liu, "Computation of Rotation Minimizing Frames", ACM Transactions on Graphics
  27(1), article 2, 2008, DOI 10.1145/1330511.1330513 (<https://doi.org/10.1145/1330511.1330513>). The double reflection method used by
  GEO's `tube` (`geometry/tube.md`).
- BLAKE3 hashing framework, IETF Internet-Draft draft-aumasson-blake3-00 (<https://www.ietf.org/archive/id/draft-aumasson-blake3-00.html>);
  the `derive_key` mode is the one used by contracts §6.1, §12.
- Postcard wire format, version 1.0.8 specification (<https://docs.rs/crate/postcard/1.0.8/source/spec/src/wire-format.md>), used for
  canonical encoding (ADR-0006).
- Jürgen Shewchuk, "Adaptive Precision Floating-Point Arithmetic and Fast Robust Geometric Predicates", Discrete & Computational
  Geometry 18(3), 305–363, 1997, DOI 10.1007/PL00009321 (<https://doi.org/10.1007/PL00009321>). The exact `orient2d` predicate of
  `polygon` (`nodes/shape-and-topology.md` §2).
- Brief sections 3, 6 and 9 of `spec/requirements/source-brief.md` (owner's verbatim requirements).
