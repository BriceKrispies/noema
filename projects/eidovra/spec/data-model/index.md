# DATA: canonical data model, identity, serialization and validation

Owner: DATA (area code `DATA`, identifier range `REQ-DATA-001..999`, ADR range `ADR-0200..0249`). ADR-0151 and
ADR-0152 use the DOM range (`0150..0199`) and are cited here because they decide the document and project model.
Subsystem index in the template order of `spec/README.md`. Domain concepts that several subsystems share are in
`domain/` (DOM).

## 1. Purpose

Define the one canonical representation of everything the user authors: projects, documents, assets, nodes,
components, identities, references, canonical bytes, JSON form and validation. Every other subsystem stores,
transforms or displays data in these types.

## 2. Scope

In scope: the Rust types of the `project` layer of `AppState` that belong to content (contracts §3), the identity
types (contracts §6), canonical and JSON encodings (contracts §10, §15), reference rules (contracts §6.4),
validation of all of them, and the `asset`, `node`, `component` and `validate` commands and queries.

Out of scope: sprite pixel data (PXL, RAS), generator definitions (SYN), override semantics (EDIT), storage layout
and history (PER), the encoding of other owners' payloads (each owner defines its payload and the owner's validator).

## 3. Responsibilities

- Define `Id<T>`, the prefix table, replicas and counters, derived ids, and the id-normalised content hash (identity.md, prefixes.md, identity-normalised.md).
- Define `ProjectState`, `Project`, `Document`, the derived `AssetLocator`, `RenderBinding` (REN's type, stored by DATA) and names (project-document.md).
- Define the asset tree: `Asset`, `Node`, the stored and effective trees, world transforms (asset-node.md).
- Define the closed `Component` enum, `Provenance`, semantic tags and extensions (components.md).
- Define every reference field, its policies and its remap rules (references.md).
- Define canonical encoding, the object envelope, the schema gate and the JSON form (serialization.md).
- Define every invariant and validation report (validation.md), every error code (errors.md) and every limit
  (limits.md).
- Define the `asset`, `node`, `component` commands and the read and validation queries (operations.md,
  commands-*.md).

## 4. Explicit non-responsibilities

- Persistence layout, revisions, branches, undo history and autosave (PER).
- Payload internals of components: each owner validates its own payload (components.md §2).
- Generator evaluation and derived id semantics of semantic keys and ordinals (SYN).
- Override and conflict semantics and the bake (EDIT).
- Rendering, rigging, physics and animation semantics (REN, RIG, PHY, ANI).
- Any platform storage API or UI widget (PLAT, UI).

## 5. Dependencies

Depends on ARCH (command envelope, error shapes, path segments), GEO (transforms and affine maps), and the
collection crates of ADR-0009. Other areas depend on DATA through `_interfaces.md`. The full list is in
`_interfaces.md`, under "Consumes" and "Provides".

## 6. Data structures

| Concept | Definition |
|---|---|
| Identity | `Id<T>`, `ReplicaId`, `DerivationKey`, `DerivationRoot`, `ContentHash`, `Timestamp`, `SchemaVersion` (identity.md) |
| Prefix table | Entity types with three-letter prefixes (prefixes.md §1) |
| Project layer | `ProjectState`, `Project`, `Libraries`, `Document`, `DocumentMetadata`, names (project-document.md). `RenderBinding` and its frame range are REN's and are stored in `Document::render_bindings` |
| Asset model | `Asset`, `Node`, `NodeTransform` (asset-node.md) |
| Components | `Component`, `ComponentKey`, `Provenance`, `SemanticTag`, `SemanticTags`, `Extension`, `SchemaId` (components.md) |
| References | `DeletionPolicy`, `IdRemap` (references.md) |
| Encoding | `ObjectKind`, `ObjectHeader`, `ObjectEnvelope` (serialization.md) |
| Validation | `ValidationReport`, `ValidationIssue`, `IssueSeverity`, `RuleId` (validation.md) |
| Errors | `ModelError` (errors.md) |
| Commands and queries | `AssetCommand`, `NodeCommand`, `ComponentCommand`, `ValidateCommand`, `DataReceipt`, `AssetQuery`, `NodeQuery`, `ComponentQuery`, `ValidateQuery` (operations.md, commands-*.md) |

## 7. Public interfaces

Commands: `cmd:asset.create`, `cmd:asset.delete`, `cmd:asset.duplicate`, `cmd:asset.rename`, `cmd:node.create`,
`cmd:node.delete`, `cmd:node.reparent`, `cmd:node.reorder`, `cmd:node.rename`, `cmd:node.set_transform`,
`cmd:node.set_semantic_tags`, `cmd:component.add`, `cmd:component.remove`, `cmd:component.set`, and
`cmd:asset.set_export_metadata` (ADR-0218): 15 commands.

Queries: `qry:asset.list`, `qry:asset.get`, `qry:node.get`, `qry:node.world_transforms`, `qry:component.get`,
`qry:validate.asset`, `qry:validate.document`, `qry:validate.project` (8 queries).

Rust surface: `alloc_authored`, `Id::derived`, `Id::parse`, `Component::key`, `Provenance::is_storable`,
`SemanticTag::new`, `SchemaId::new`, `world_transforms`, the canonical encoder and decoder, `validate_*`.

Every command's MCP, CLI and SDK form is generated from its definition (ADR-0010; operations.md §2, REQ-DATA-034).

## 8. Functional transformations

Each command is a pure function `(ProjectState, CommandEnvelope payload) -> Result<ProjectState, ModelError>`,
following operations.md §1: gates, ingestion, algorithm, validation, result. Queries are pure functions of the state.
One command takes a second input (DEF-DATA-R11-121): `cmd:asset.delete` is `(ProjectState, &SessionState, CommandEnvelope payload) -> Result<ProjectState, ModelError>`.
Its `&SessionState` is the `SessionState` of the same `AppState` that the ARCH transition passes to the project-open gate (operations.md §1). The command reads only `SessionState::animation`, through ANI's `playback_refers_to_asset` (commands-asset.md step 2), and changes no session field. Any other DATA command that needs session data names the argument in its own section and here.
Derived-id computation, canonical encoding and validation are pure functions of their inputs.

## 9. Algorithms

- Id text encoding and decoding: identity.md §2.
- Derived id: identity.md §3.1 (BLAKE3 derive-key mode, context `eidovra.derived-id.v1`, over the entity prefix and the canonical encoding of the key; ADR-0214).
- Authored allocation: identity.md §4.1.
- World transforms: asset-node.md §4.1 (stack traversal, `Affine3` composition).
- Reparent, delete, duplicate, component checks: commands-*.md.
- Canonical encoding (postcard profile): serialization.md §2.
- Schema gate: serialization.md §5.
- Validation order: validation.md §4.

## 10. State transitions

The state changes only through the commands of §7. Every transition is listed in its command's Algorithm, and the
undo behaviour of each is in its `Undo` field. Id counters advance on allocation and never decrease (REQ-DATA-028).
The asset locator is derived and no command maintains it; it is rebuilt from the project hash (project-document.md §1.3, ADR-0210).

## 11. Mathematical semantics

- Affine composition of node transforms: asset-node.md §4 (`world(c) = world(p) ∘ local(c)`), with GEO's `Affine3`.
- Id bit layout and the 130-bit Crockford encoding: identity.md §1 and §2.
- Floating point: finite `f64` only; `-0.0` stored as `+0.0`; NaN and infinities rejected (serialization.md §2.2).

## 12. Invariants

INV-DATA-001 to INV-DATA-032 in validation.md (INV-DATA-002 in prefixes.md; INV-DATA-030 is checked on `AppState`, ADR-0210).
Owner rule ids are not defined here (validation.md §3).

## 12.1 Normative artefacts (DEF-DATA-R1-020)

- The `type:` blocks of this directory (the fenced `rust` blocks under each `type:` heading, and the function
  signatures of identity.md, project-document.md and asset-node.md) are **normative**. Where they differ from a
  prose statement, the block wins and the prose is a deficiency against this directory.
- Under ADR-0015 the source of every DATA type and function is a set of Noema definitions, authored through Noema's
  native interface and linked to the REQ and AC identifiers of this directory. The Rust blocks are the shape of the
  emitted code (Noema's Rust target). A difference between a block and the emitted code is a deficiency against the
  emitter or the definition, not a silent edit of the generated code.
- The derived artefacts (conformance vectors, the BLAKE3 digests of TEST-DATA-003, TEST-DATA-023 and TEST-DATA-043, and
  the `AssetLocator` cache) are generated from these blocks and are never normative on their own.

## 13. Error behaviour

Every rejection is a `ModelError` with a fixed code and detail keys (errors.md §2). A failing command leaves the
state unchanged (REQ-DATA-027). A decoder never returns a partially decoded value.

## 14. Edge cases

Listed in the file that owns each case: root-only assets and empty children (asset-node.md §7), the 4,096-child
boundary (asset-node.md §5), counter exhaustion (identity.md §4.1), no-op commands (operations.md §1), empty tag sets
(components.md §5), extension payload boundaries (components.md §6), and dangling references on import (references.md §4).

## 15. Resource constraints

All numeric bounds are in limits.md §1. The largest asset holds 65,536 nodes at depth at most 64 with at most 4,096
children per node. The largest encoded object is 64 MiB. Canonical command payloads are at most 4 MiB.

## 16. Platform considerations

Canonical bytes, ids and hashes are identical on native x86-64, native aarch64 and wasm32 (serialization.md §7;
TEST-DATA-003 and TEST-DATA-023). No pointer-sized integer appears in any encoding. Platform storage is outside
this area (PER, PLAT).

## 17. Security considerations

- Input is hostile: every decoder and every command payload is strict (`deny_unknown_fields`, no defaults, duplicate
  keys rejected, bounded sizes, NFC text). Serialization.md §6 and limits.md §1.
- Reserved extension names (`eidovra.`) cannot be used to smuggle closed kinds (components.md §6).
- Replica ids come from the boundary, not from the core, so an agent cannot forge an id namespace it was not given
  (ADR-0201; ARCH envelope validation).
- Messages never contain file-system paths (commands.md rule E2).

## 18. Interaction behaviour

Interaction lives in UI: outliner, inspector, viewport gizmos and document menu bind to the commands listed in each
`Surfaces` field. DATA guarantees only that a command with a valid payload either succeeds or returns a code the UI
can show (REQ-DATA-027). Undo and redo are PER's and apply to each command as one step (REQ-DATA-034).

## 19. Testing requirements

tests.md lists TEST-DATA-001 to TEST-DATA-043, each with the acceptance criteria it verifies. Test strategy and gates
are VER's; this area names the tests it needs.

## 20. Acceptance criteria

Each requirement carries its own acceptance criteria (REQ-DATA-001 to REQ-DATA-035, each with measurable AC-DATA-NNN.n).
The requirements index is generated in `traceability/requirements-index.md`.

## Files

| File | Contents |
|---|---|
| identity.md | Id, derivation, replicas, hashes, timestamps, schema version |
| identity-normalised.md | Id-normalised content hash for replay equality (REQ-DATA-036, ADR-0221) |
| annotations.md | The `user_authored` field annotation and its registry form (REQ-DATA-037, ADR-0222) |
| prefixes.md | Prefix table |
| project-document.md | ProjectState, Project, Document, RenderBinding, names, undo rules |
| asset-node.md | Asset, Node, stored and effective trees, transforms, hierarchy rules |
| components.md | Component enum, provenance, semantic tags, extensions |
| references.md | Reference table, deletion policy, duplication, import |
| serialization.md | Canonical encoding, object envelope, schema gate, JSON form |
| validation.md | Invariants and reports |
| errors.md | ModelError and the err: table |
| limits.md | Numeric bounds |
| operations.md | Shared command rules, query definitions, command contract requirements |
| commands-asset.md | asset.* commands |
| commands-node.md | node.* commands |
| commands-component.md | component.* commands |
| tests.md | TEST-DATA registry |
| _interfaces.md | Provides, consumes, contract issues |

## References

- Contracts: `architecture/contracts.md` §3, §6, §8, §9, §10, §15, §16, §17.
- ADR-0006 (canonical postcard, BLAKE3), ADR-0007 (ids), ADR-0009 (ordered collections), ADR-0010 (MCP generated from
  commands), ADR-0202 (external tagging), ADR-0203 to ADR-0206, ADR-0151, ADR-0152, ADR-0207 (superseded by ADR-0214), ADR-0211 to ADR-0218, ADR-0015 (Noema source).
- postcard wire format: https://postcard.jamesmunns.com/wire-format (varint and enum encodings).
- BLAKE3 API (`derive_key(context: &str, key_material: &[u8]) -> [u8; 32]`, `keyed_hash`): https://docs.rs/blake3/latest/blake3/fn.derive_key.html ; repository and test vectors: https://github.com/BLAKE3-team/BLAKE3
- Unicode Standard Annex #15, normalization forms: https://unicode.org/reports/tr15/ (NFC).
- Crockford base32: https://www.crockford.com/base32.html (alphabet and decoding rules).
- serde external enum tagging: https://serde.rs/enum-representations.html.
