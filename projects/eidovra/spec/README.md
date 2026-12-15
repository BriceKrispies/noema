# Eidovra — Specification

Eidovra is an agent-native 2.5D pixel art asset synthesis, editing, simulation and compilation
studio. It is written entirely in Rust (wgpu, egui/eframe, WebAssembly, WGSL) around a purely
functional core, and it runs as a native desktop application, a browser application, a headless
CLI and an MCP server. All four share the same domain core and command system.

This repository is the **specification only**. It contains no application code. Its purpose is to
let independent implementation agents build each subsystem without making undocumented
architectural, behavioural, visual or product decisions.

## How to read this specification

1. `architecture/contracts.md` holds the cross-subsystem contracts: identity, units, coordinates,
   time, colour, numerics, determinism, commands, effects and ownership. **Every other document is
   subordinate to it.** Where a subsystem document disagrees with it, the contract wins and the
   disagreement is a deficiency.
2. `glossary.md` is the vocabulary. Every term has one authoritative definition, in the document
   that owns it. The glossary links to it.
3. `decisions/` holds the architecture decision records (ADR-NNNN). A decision recorded there is
   settled; changing it needs a new ADR that supersedes it.
4. Each subsystem directory follows the subsystem template below.
5. `traceability/` holds the machine-generated registry of every identifier and its relationships,
   the pixel editor parity matrix, and the requirement → acceptance → test map.
6. `reviews/` holds the deficiency registry and the review records.
7. `implementation/` holds the dependency graph and the work packages.

## Directory map

| Directory | Owns |
|---|---|
| `architecture/` | Functional core rules, crate graph, transition/effect/query model, enforcement |
| `requirements/` | Product-level requirements and the generated requirement index |
| `domain/` | Domain concepts shared by several subsystems (project, document, asset lifecycle) |
| `data-model/` | The canonical Rust data types, serialization, validation |
| `synthesis/` | The synthesis language, its kernel, and the domain generation grammars |
| `geometry/` | Planar and volumetric geometry, spatial queries |
| `raster/` | Pixel buffers, colour modes, compositing, blend modes, raster algorithms |
| `rendering/` | Pixel art rendering pipeline, projection, art direction, GPU renderer |
| `rigging/` | Skeletons, skinning, FK/IK, retargeting, locomotion |
| `physics/` | Physical representation, solvers, sandbox, recording |
| `animation/` | Unified animation model, timelines, blending, state machines |
| `environments/` | Scenes, terrain, biomes, scattering, spatial indexing, LOD |
| `editor/` | Editing operations: pixel editor-parity tools, non-destructive editing, conflicts |
| `frontend/` | Application shell, design system, components, panels, viewport, interactions, accessibility, workspaces, mockups |
| `mcp/` | MCP server, tools, resources, sessions, permissions |
| `automation/` | CLI, SDK, headless operation, batch processing |
| `persistence/` | Project format, object store, history, revisions, autosave, migration |
| `export/` | Asset compilation, export formats, engine interoperability contract |
| `platforms/` | Native and WebAssembly hosting, platform capability handling |
| `security/` | Capabilities, isolation, threat model |
| `performance/` | Budgets, reference workloads, incremental computation, caching |
| `verification/` | Test strategy, coverage, golden images, conformance |
| `reference-scenarios/` | The six end-to-end scenarios, fully traced |
| `decisions/` | ADRs |
| `traceability/` | Registries and matrices |
| `reviews/` | Deficiency registry and review records |
| `implementation/` | Dependency graph and work packages |

## Subsystem document template

Every subsystem has an `index.md` (or `README.md`) that covers, in this order, linking to focused
documents where a section is large:

1. Purpose  2. Scope  3. Responsibilities  4. Explicit non-responsibilities  5. Dependencies
6. Data structures  7. Public interfaces  8. Functional transformations  9. Algorithms
10. State transitions  11. Mathematical semantics  12. Invariants  13. Error behaviour
14. Edge cases  15. Resource constraints  16. Platform considerations  17. Security considerations
18. Interaction behaviour  19. Testing requirements  20. Acceptance criteria

A section that genuinely does not apply says so in one sentence with the reason.

## Identifiers

Identifier syntax, definition rules and validation are specified in
`traceability/identifiers.md` and enforced by `tools/specval.py`. Run it from the repository root:

```sh
python tools/specval.py            # validate, write registries
python tools/specval.py --check    # validate only, non-zero exit on any error
```

## The landing check

Every change to `spec/` or `tools/` runs one command from the repository root before it lands, and the coordinator runs it
on the stack:

```sh
python tools/landing.py            # specval --check, the three selftests, and the roots check
```

The roots check (`python -I tools/eidovra-spec/translate.py roots-check`) translates the whole specification and fails when
the application roots `app.init`, `app.step` and `app.view` reach a hole or a name no unit defines: a type no section
declares, a function nobody defines, a constructor with the wrong arity, a non-exhaustive case. Such a specification cannot be
emitted, so it does not land (WG-6860). It prints each hole with its reason; fix it at its source in the spec, never in
emitted code. `python tools/landing.py --fast` leaves the roots check out; it is for the middle of an edit, not for landing.

## Status

The status of this specification is not kept in a document. Open problems are deficiencies in
`reviews/deficiencies/`; overall progress is tracked in Workgraph under WG-6577.
