# DOM: domain concepts, content lifecycle and worked examples

Owner: DOM (area code `DOM`, identifier range `REQ-DOM-001..999` and `TEST-DOM-001..999`, ADR range 0150 to 0199
(ADR-0151 and ADR-0152 are decided in `data-model/`). Subsystem index in the template order of `spec/README.md`.

This directory defines the concepts that more than one subsystem shares and that no single owner's type can state
alone: the seven content categories and their lifecycles, how projects, documents and assets relate, and how one
model represents every kind of content. The Rust types are owned by DATA (`data-model/`); DOM states what those
types mean over time and how they are used together.

Files: `concepts.md` (project, document, asset, scene and render-binding relations), `lifecycle.md` (the seven content
categories), `examples.md` (creature, character, vegetation, terrain, structure, object, effect, environment; quadruped,
tree and forest scene as concrete data), `tests.md` (TEST-DOM registry).

## 1. Purpose

State once, for every subsystem, what each kind of data is, who owns it, how it is identified, what it depends on, how
it is versioned, when it is invalidated and how it is persisted, so that no subsystem invents a second lifecycle for the
same category.

## 2. Scope

The seven categories of contracts §3 (table), the project, document and asset concepts, the representation of content
kinds, and their worked examples. Not in scope: any type definition (DATA), the persistence format (PER), or the
behaviour of a particular generator, renderer or simulator.

## 3. Responsibilities

- Classify every piece of data into exactly one category (`lifecycle.md` §1).
- Define for each category: layer, identity kind, dependencies, versioning, invalidation and persistence.
- Define how projects contain documents, documents contain assets and sprites, and scenes place assets from the same
  project (`concepts.md`).
- Show that one model represents every content kind, with concrete data (`examples.md`).

## 4. Explicit non-responsibilities

- Type definitions, encodings and validation rules (DATA).
- Object store layout, revisions, branches and autosave (PER).
- Generator grammars and their parameters (SYN, GRM).
- Override semantics and bake mechanics (EDIT).
- Simulation and rendering algorithms (PHY, REN).

## 5. Dependencies

DATA (types, identities, references, validation), SYN (generator instances and derived keys), EDIT (overrides, conflicts,
bake), PER (persistence and revisions), ENV (scenes), REN and EXP (render and export requests). DOM uses these names as
defined in `data-model/_interfaces.md`.

## 6. Data structures

DOM defines no Rust types. Its structures are the category table (`lifecycle.md` §1), the relation table
(`concepts.md` §2), and the worked-example documents (`examples.md`), all expressed in DATA's JSON form.

## 7. Public interfaces

None beyond DATA's commands and queries. DOM fixes the meaning of their results: for example, which values a query
may return from the derived cache and which only from the project layer (`lifecycle.md` §3).

## 8. Functional transformations

- Generation: generator instance and inputs to a generator output (derived layer).
- Bake: generator output to stored `Baked` nodes (project layer).
- Rendering and export: request to output, both in the derived layer.
- Simulation: state and explicit steps to a new state; recorded runs in the derived layer.

## 9. Algorithms

Invalidation is the propagation rule of `lifecycle.md` §4: a derived value is stale exactly when its input hash differs
from the hash recorded with it. No algorithm in DOM is numeric.

## 10. State transitions

Each category's transitions are listed in `lifecycle.md` §2 with the layer they cross. A transition that moves data
from the derived layer into the project layer is always an explicit command (bake or export write), never implicit.

## 11. Mathematical semantics

None. Hashes are the BLAKE3 digests of DATA's canonical bytes (`data-model/identity.md` §5).

## 12. Invariants

INV-DOM-001 (each category is in exactly one layer), INV-DOM-002 (a derived value is valid iff its recorded input hash
equals the current input hash), INV-DOM-003 (project-layer data is never changed by a derived-layer operation).
These are stated in `lifecycle.md` §5.

## 13. Error behaviour

A derived value that cannot be computed is reported by its owner's job error and is never stored as a valid value.
Missing derived data is recomputed; it is never an error for a query (contracts §3).

## 14. Edge cases

A derived cache entry that is evicted is recomputed to the same value (`lifecycle.md` §3, REQ-DOM-002 to 008). A
document with no assets is valid. A scene placing an asset of a closed project is a query result, not a validation
error, because closed projects still answer queries (project-document.md §6).

## 15. Resource constraints

DATA's limits (`data-model/limits.md`) apply to the project layer. Derived-cache size is a PERF budget.

## 16. Platform considerations

Derived values are reproducible on every platform (contracts §10), so the cache may be shared between native and
browser builds only by content hash, never by file name.

## 17. Security considerations

Derived data and exports never contain the stored project's identifiers beyond what their request names. Exported
data contains no replica ids (ARCH and SEC own the policy that replicas are session facts).

## 18. Interaction behaviour

Users see categories as: authored (editable), generated (read-only, edited through overrides), baked (editable, with
provenance shown), derived and rendered (read-only, refreshed on demand), simulation (playable and resettable), exports
(written by explicit action). UI owns the presentation; DOM owns the rule set.

## 19. Testing requirements

`tests.md` lists TEST-DOM-001 to TEST-DOM-011, each verifying a REQ-DOM requirement.

## 20. Acceptance criteria

Each requirement in `lifecycle.md`, `concepts.md` and `examples.md` carries measurable acceptance criteria (REQ-DOM-001
to REQ-DOM-011).

## References

- `architecture/contracts.md` §3 (state layers and the category table), §6 (identity), §8 (time), §12 (randomness).
- `data-model/index.md` and the files it links to.
