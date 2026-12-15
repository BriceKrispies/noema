# Synthesis interfaces

Owner: SYN. Cross-area needs of the synthesis subsystem: what it consumes from other owners, what it provides, and the crate
placement it depends on. Other owners' identifiers are referenced by the names their owners give them, without the `type:`, `cmd:`
or `err:` prefix, so that this specification never defines them. Round-2 integration decisions are recorded in ADR-0262 (placement,
amended by ADR-0270), ADR-0270 and ADR-0271; round-3 decisions in ADR-0272 (native library run budgets) and ADR-0274 (SemanticKey); `reviews/resolutions/r2-syn.yaml` lists every deficiency this document answers.

## Crate placement (DEF-SYN-R1-002; ADR-0262, ADR-0270)

- `eidovra-synth` depends on `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art`
  and `eidovra-rig`. `eidovra-rig` depends on `eidovra-math`, `eidovra-base` and `eidovra-geometry` only, so `joint_chain` adds no cycle.
- `eidovra-synth` does not depend on `eidovra-render-core` or `eidovra-env`. `eidovra-env` depends on `eidovra-synth`; the graph is acyclic.
  The rule is checked by AC-SYN-035.2 (TEST-SYN-083): the graph of `architecture/crate-graph.md` plus `eidovra-synth-render` has no
  cycle, and the dependency set of `eidovra-synth` is exactly `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry`,
  `eidovra-raster`, `eidovra-art` and `eidovra-rig`.
- Placement of the two operations that touch other areas (DEF-SYN-R1-002): `rasterize` lives in the SYN kernel as a call through
  `RasterizeProvider`, implemented outside SYN by `eidovra-synth-render`, which is above `eidovra-render-core` and `eidovra-synth`;
  `joint_chain` lives in `eidovra-synth` and calls `Skeleton::chain` of `eidovra-rig`, which is below `eidovra-synth`. Neither
  operation needs a crate that depends on `eidovra-synth`.
- `rasterize` is evaluated through `RasterizeProvider`, a trait defined in `eidovra-synth`. `evaluate` takes the provider as an argument
  (ADR-0270), so no job input holds a trait object.
- The provider is implemented by the new crate `eidovra-synth-render`, which depends on `eidovra-synth` and `eidovra-render-core`. The
  job adapter at the boundary calls `evaluate` with it.
- Requested from ARCH: `architecture/crate-graph.md` must record `eidovra-synth-render`, and `eidovra-synth`'s dependency on
  `eidovra-rig`. SYN cannot edit that file; the request is a deficiency in `reviews/resolutions/r2-syn.yaml`. AC-SYN-035.2 and
  TEST-SYN-083 check the recorded graph.

## Consumes

| Owner | Identifier (as named by the owner) | What SYN needs |
|---|---|---|
| ARCH | `Command` enum variants `Generator(GeneratorCommand)` and `Variation(VariationCommand)` | The variant shape exactly as `architecture/commands.md` §1 lists it, with the payload enums of `commands.md` §2. `GeneratorCommand::GraphEdit` is a variant of that payload enum. |
| ARCH | `QueryRequest` variants `Generator(GeneratorQuery)` and `Variation(VariationQuery)` | The query enum shape, with the payload enums of `commands.md` §2. |
| ARCH | `Effect::Job(JobRequest)`, `JobId`, `Step<JobState, Output>`, `Progress` | The job protocol of `contracts.md` §14 and `architecture/effects-jobs.md`, for `evaluation.md` §11. `JobRequest` has no step-size field; SYN's step function takes a unit budget (`evaluation.md` §11, ADR-0025). |
| ARCH | `JobKind::GeneratorEval` whose input is the owned fields of `EvalRequest` (`graph`, `semantic_hash`, `params`, `seed`, `art`, `limits`, `library_budgets`, `cache`), by value and without a provider object (ADR-0270) | The `JobKind` variant of `architecture/effects-jobs.md` §3.2 that wraps the pure function `evaluate`. SYN uses the ARCH name (rulings-r1 R2.7). |
| ARCH | `EffectResult` carrying a job failure as a `GenError` and a job cancellation with no error to queries | `evaluation.md` §11 and ADR-0264: the failure is recorded in session state as `InstanceStatus::Failed`. |
| ARCH | `CommandError`, `ErrorDetails`, `DetailValue`, `PathSegment` | The shapes of `architecture/commands.md` §4, used by `semantics/errors.md` §4. |
| ARCH | `Seed`, `Seed::derive`, `StreamKey` (private field; `StreamKey::new` is its only constructor, ADR-0112), `draw_u64`, `draw_unit_f64` (`eidovra-seed`) | `contracts.md` §12 and rulings-r1 R3.3: ARCH owns all of them. SYN uses them and does not define them. |
| ARCH | `DerivedStore`, `SessionState`, `EffectResult`, `ActorId`, `CommandId` | Storage of `GenerationOutput` and `CacheEntry` under their keys; `Failed` records in `SessionState`; actor and command identity in envelopes. |
| ARCH | The lint configuration that denies `unwrap`, `expect`, indexing and FMA in core crates | A regression check on the emitted code and the trusted runtime. The definitions are checked by Noema's kernel (ADR-0015): `REQ-SYN-035`, `TEST-SYN-057`. |
| ARCH | Crate `eidovra-synth-render` and the `eidovra-rig` dependency in `architecture/crate-graph.md` | ADR-0262, ADR-0270. Requested from ARCH (see Crate placement). |
| DATA | `Id<T>`, `Id::derived`, `DerivationKey` with `root: DerivationRoot`, the `gin_`, `gen_`, `vst_` and `gnd_` prefixes | The derived-id rule of `data-model/identity.md` §3, with `DerivationRoot::GeneratorInstance` (rulings-r1 R3.2; DATA owns `DerivationRoot`). |
| DATA | `SemanticTag` and its grammar | `data-model/identity.md` §3.1, used for part tags. The `SemanticKey` type is SYN's (provided below). |
| DATA | `ContentHash` (BLAKE3-256) and the canonical postcard encoding with ordered maps, including the canonical encoding of `Option` | `data-model/serialization.md`, for every key and hash of this specification (ADR-0006, `instances-and-versioning.md` §5). Hashes use `blake3::derive_key` (rulings-r1 R3.1). |
| DATA | `Document`, `Project`, `Asset`, `Node`, `Provenance::Generated` | The containers of `contracts.md` §3.1 and the generator-owned node rule of `data-model/asset-node.md`. |
| DATA | `SchemaVersion` | Version tags of stored generator versions. |
| GEO | `Transform`, `Vec2`, `Vec3`, `Quat`, `Affine3`, `Aabb3` and their operations | `geometry/vectors-transform.md`. Used by `hinge`, `mirror` and `rasterize`. |
| GEO | `Mesh3`, `MeshClass`, `PartId`, `MAX_MESH_VERTICES`, `MAX_MESH_TRIANGLES` | `geometry/mesh3.md`. |
| GEO | `Shape` (`Sphere`, `Ellipsoid`, `Box`, `Capsule`, `Frustum`, `Tube`, `Extrude`), `RadiusProfile`, `CapKind`, `Tessellation` (with `DEFAULT`), `TessellationResult`, the tessellation rules REQ-GEO-040 to REQ-GEO-048, `GEO_CHORD_MIN`, `GEO_CHORD_MAX`, `EXTRUDE_SCALE_MAX` | `geometry/shapes.md`, `geometry/tube.md`, `geometry/tolerances.md`. Every primitive of `nodes/shape-and-topology.md` §2 is one of these (ADR-0271). |
| GEO | `Shape::Lathe` (a profile in the `(x = ρ, y)` plane revolved about Y, tessellated with `Tessellation`) | Requested from GEO for `lathe` (DEF raised, `reviews/resolutions/r2-syn.yaml`). |
| GEO | `Curve2`, `Curve3`, `CURVE_ARC_SAMPLES_PER_SEGMENT`, `MAX_CURVE_POINTS`, arc-length evaluation | `geometry/curves.md`. |
| GEO | `Polyline`, `Polygon`, `Mesh2` | `geometry/planar.md`. |
| GEO | `SubdivideMode` (`Loop`, `Midpoint`), `MAX_SUBDIVIDE_LEVELS`, subdivision entry point | `geometry/subdivision.md`, for `subdivide`. |
| RAS | `PixelBuffer` with a `mode()` method, `ColorMode` (`Rgba`, `Grayscale`, `Indexed { transparent }`), `Palette` | `raster/pixel-buffer.md` and `raster/colour-modes.md`. |
| ART | `ArtDirection`, its hash and `pixels_per_metre`; `Pattern`, `PatternKind`, `StripeAxis` (`U`, `V`), the pattern constructors with their range diagnostics | `rendering/art-direction/model.md` and `materials-patterns.md`. |
| ART | `ProjectionPresetKey` (preset `"dimetric-2-1"`) | `rendering/art-direction/model.md`. |
| REN | A canonical render entry point that renders one part with a projection preset and an art direction into an RGBA raster, through `RasterizeProvider`, and the revision of the renderer (`provider.revision()`) | `rendering/pipeline.md`, for `rasterize` (ADR-0016 integer pipeline). Requested from REN. |
| REN | The 2×3 matrix `M_P` of each projection preset in unit-density orthographic axes, and the sampling and rounding rule of the canonical renderer | `rendering/` preset table, for `nodes/noise-pattern-material.md` §5.1. Requested from REN. |
| RIG | `Skeleton::chain(points: &[Vec3], names: &[RigName], ids: &[Id<Bone>]) -> Result<Skeleton, RigError>` with rules S1 to S5 and the errors of `rigging/commands.md` §6 | `rigging/generation.md` §1.3 (type `SkeletonChain`), for `joint_chain` (`nodes/constraint-attach-deform.md` §4). Provided by RIG; SYN passes the caller-derived bone ids as `ids`. |
| EDIT | Use of `GenPart.fingerprint`: an override records the fingerprint, and a mismatch on regeneration is a conflict, never a reattachment | `semantics/seeds-and-keys.md` §5.1, ADR-0266. Requested from EDIT. |
| EXP | Diagnostics for unresolved material names | `export/`, for `material` (`nodes/noise-pattern-material.md` §4.2). |
| PER | Undo and history integration of authored commands | `persistence/`, for `REQ-SYN-024`. |
| PERF | Derived-store eviction policy; the reference machine for the 50 ms parse bound and for the cancellation latency of `AC-SYN-023.4` | `performance/`; `instances-and-versioning.md` §6.2, `TEST-SYN-006`, `TEST-SYN-081`. |
| VER | Corpus generators, conformance vector store, and the Noema reference machine used for agreement tests | `verification/`; `tests.md` §2, §5 and TEST-SYN-095. |
| MCP | Generation of MCP tools from `cmd:` and `qry:` identifiers, named `<namespace>_<verb>` (`generator_graph_edit` for `cmd:generator.graph_edit`) | `mcp/`; `REQ-SYN-028`. |
| AUTO | Generation of CLI forms `eidovra <namespace> <verb>` | `automation/`; `REQ-SYN-028`. |
| UI | The identifiers `ui:panel.generator_graph`, `ui:panel.generation_params`, the generator library, instance inspector and variation panels | `frontend/`, registry `frontend/application-shell/panel-registry.md`. SYN names these surfaces only as "owned by UI" in `commands.md`. |
| PLAT | wasm32 and native targets, the WebGPU notes for `rasterize` | `platforms/`; `REQ-SYN-032`. |
| Noema | The definitions that the emitted core is authored in, and the reference machine (ADR-0015) | Noema's native authoring interface and emitter. Used by `REQ-SYN-032`, `TEST-SYN-095`. |

## Provides

| Consumer | Identifier | What is provided |
|---|---|---|
| DATA | `GenNodeKey` (`language/graph-model.md` §2), `GenNodePath`; `SemanticKey` (`semantics/seeds-and-keys.md` §2.1) | The node path type of `DerivationKey.node_path`, with the canonical encoding of text, and the structural name type of parts and streams. |
| ANI | `GeneratorInstance` (`instances-and-versioning.md` §3), `GenNodeKey`, `GenParamDescriptor` and `GenParamKind` (`instances-and-versioning.md` §2.4) | The target of `ChannelTarget::GeneratorParameter` and the descriptor kinds `Scalar`, `Int`, `Bool`, `Str` (`Str` is not animatable). DEF-SYN-R1-505. |
| EDIT | `GenPart` identity `(emitter, key, ordinal)`, `GenPart.fingerprint` and `Parts` | Anchor identity and fingerprint for overrides (`semantics/seeds-and-keys.md` §5). The override store is `GeneratorInstance::overrides`, tier 1 of EDIT's precedence (rulings-r1 R6.11). |
| EDIT | `qry:generator.parts` and `GeneratedPartRow`: the derived node id, part key, `PartId` and `SurfaceKind` of each generated part | The values of `EditAnchor::Surface` (`generated-parts.md`, REQ-SYN-040). |
| EDIT | `GenerationOutput`, `RunKey` | The output and its key for override reconciliation. `RunKey` encodes `art_hash` as an option. |
| ENV | `Parts`, `Transform` results | Instance placement lists for scenes. ENV's `ScatterRule` is unrelated to `scatter_dart` (ADR-0260). |
| EXP | `GenValue`, `GenPart`, `PartBody` | Output values for compilation. |
| GRM | The operation catalog with `catalog_version`, `key_of` (stable names), `key_of_index` (positional), `scatter_dart`, `radial`; `SemanticKey` | The vocabulary the domain grammars are written in (rulings-r1 R3.4). |
| RIG | `noise_gradient` function and `hash3` | Shared exact noise for posing. |
| MCP | `GeneratorCommand`, `VariationCommand`, `GeneratorQuery`, `VariationQuery` | Payload types for tool schemas. |
| UI | `GraphEdit`, `GenPort`, `NewNodeKind` (`commands.md` §1); `Generator::layout` (`instances-and-versioning.md` §2); `NodeView` (`commands.md` §1, the keeper of the identifier by rulings-r1 R8); `VariationMemberStatus` (`variation.md` §3) | The graph-edit payload of `cmd:generator.graph_edit`, the presentation record of node positions (rulings-r1 R4.6), the inspect rows and the variation member rows of the panels. UI renames its own view type to `GraphNodeView` (DEF raised). |
| VER | `EvalRequest`, `EvalResult`, `CacheEntry`, `NodeKey` | The reference interface for the conformance harness. |

## Contract issues

Reviewed against `architecture/contracts.md`, `architecture/rulings-r1.md` and ADR-0015 and ADR-0016.

1. Resolved by rulings-r1 R3.3: `StreamKey`, `Seed::derive`, `draw_u64` and `draw_unit_f64` are ARCH's (`contracts.md` §9.2, §12). SYN consumes them.
2. Resolved by rulings-r1 R2.7: `JobKind` contains `GeneratorEval`. SYN uses that name.
3. Open for DATA: `DerivationKey.root` and `DerivationRoot` (rulings-r1 R3.2). The owner of `DerivationRoot` is not named by `contracts.md` §9.2. SYN assumes DATA defines it with the variants `GeneratorInstance(Id<GeneratorInstance>)` and `ScatterRule(Id<ScatterRule>)` (DEF raised).
4. Open for DATA: `data-model/identity.md` §3.1 gives the `SemanticKey` grammar as a DATA rule. The type is SYN's (rulings-r1 R3.4), so DATA refers to `SemanticKey` and does not define it (DEF raised).
