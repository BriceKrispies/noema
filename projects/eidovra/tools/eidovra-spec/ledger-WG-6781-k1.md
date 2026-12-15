# Ledger WG-6781-k1: project root, baselines and the Document body

Scope: the holes under `cmd:project.new` and `cmd:document.create`: the registry projection `project_root.registry`, the per-project
root hashes, the kind-3 Document body `document_object.hash`, and the `store_request.create` path. Files: `spec/persistence/object-model.md`
(registry block after `project_root.object_hash`), `spec/persistence/commands-project-document.md` (baselines, `document_object.hash`,
`store_request.create`). Commits: ce7ccad (item 1), 41fd2a1 (item 2), 243dfdc (item 3), aca9f3d (item 4).

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | `project_root.registry(S, P)` (object-model.md row S1) | `ProjectRoot(P, ObjectRef(project_scope.hash(P)), document_refs, branch_defs, id_counters(project(S)), project_root.pins(S, P))`, the six fields in struct order | object-model.md §2 row S1 and §3 struct; ADR-0866 |
| 2 | `scope` | the hash of the `Project` object of `P` (`project_scope.hash`, serialization §4.2) | object-model §3 `scope: ObjectRef<Project>`; serialization §4.1 |
| 3 | `documents` | each document of `P` mapped to `ObjectRef(document_object.hash(S, P, D))`, built by a left fold over the keys with `map.insert` | object-model §3 `documents`; serialization §4.1 |
| 4 | `branches` | the branch definitions whose `project` is `P`, a left fold over the keys of `defs(branches(...))` | object-model §3 `branches` ("branch definitions", no heads); revisions-branches §4 |
| 5 | `id_counters` | `id_counters(project(S))`, the global counter table as the root records it | DATA project-document §1.1 ("as the revision saw it", ADR-0862); the text does not split counters per project |
| 6 | `pins` | the call `project_root.pins(S, P)`, left undefined (named hole, see Q1) | the owner's instruction in the brief; DATA project-document §1 says no DATA value holds the pins |
| 7 | pre-root of a new project | `project_root.empty(P)`: no documents, no branches, no counters, no pins, and the scope named in row 8. `project_root.empty_hash(P)` is its object hash | revisions-branches §5 ("pre_root of the empty state", "an empty scope, an empty document list"); the brief's "empty root of that project" |
| 8 | scope of the empty root | `project_root.empty_scope`, a named hole (see Q2) | §5 says "empty scope" but gives no bytes for an absent `Project` object |
| 9 | `project_root.hash(S, P)` | `project_root.object_hash(project_root.registry(S, P))`, the brief's definition | object-model §3 "`ContentHash` of the `ProjectRoot`" |
| 10 | `project.scope_hash` | takes the `project` value (`project.scope_hash(Pr) := project_scope.hash(Pr)`); the J report that the old one was ill-typed | serialization §4.2 `project_scope.hash` takes a project |
| 11 | `project.baseline` | takes the state after the command (`After`) and records `pre_root = project_root.empty_hash(P)` and `root = project_root.hash(After, P)` | revisions-branches §5 and §676 (`root` describes the state after the command) |
| 12 | `document.baseline` | `pre_root = project_root.hash(Before, P)`, `root = project_root.hash(After, P)`, EntityChange uses `document.object_hash(After, P, Doc)` | revisions-branches §676 and §4 (`pre_root` is the state before) |
| 13 | order of the created states | `project.created_state` and `document.created_state` build the changed project layer first (`S1`), then the baseline from `S1`, so the root is the state after the command. The Revision is unchanged in its fields | the same text as row 11; without this the document root would omit the new document and branch |
| 14 | `store_request.create` revision | the baseline is `project.baseline(S1, P, B, Env)` with `S1 = project.created_state(...)`, so the Create request and the Baseline record one root | revisions-branches §5 (the first revision is the Baseline); the create effect must carry the same revision |
| 15 | Project body in the Create request | `object.bytes(2, object.project_body(P))` (the kind-2 body of serialization §4.2), not `canon.encode.Project` | serialization §2.5 "Object bodies" and §4.1: the Project body omits `documents`, so it is not the derived encoder |
| 16 | Checkpoint heads | `map.singleton(B, Ref)` instead of `map.insert(map.empty(), B, Ref)` | translator refuses `map.empty()` as the first argument of `map.insert` (`tr.cannot-infer-type-arguments`); `map.singleton` is the translator's own single-entry constructor (ledger WG-6781-i Q3) |
| 17 | `document_object.hash(S, P, Doc)` | the kind-3 body `object.bytes(3, body)`, hashed with `hash_object`. Fields in the order of serialization §4.1 (id, kind, assets, sprites, generators, scenes, clips, render_bindings, overrides, conflicts, art_direction, export_profiles, metadata, outgoing) | serialization §4.1 "Kind 3, Document body" and "outgoing field"; object-model §3 `StoredDocument` |
| 18 | encoding of each field | derived encoder by its type name (`canon.encode.Asset`, `GeneratorInstance`, `Scene`, `Clip`, `RenderBinding`, `OverrideLayer`, `Conflict`, `ArtDirection`, `ExportProfile`, `DocumentMetadata`, `DocumentKind`); each `OrdMap` is the list of its (key, value) pairs in key order, written out per map because there is no generic encoder; sprites as `canon.hash(hash(ref))` | serialization §2.5 (struct, enum, `OrdMap`, `Option` rules); §4.1 sprites are 32 hash bytes |
| 19 | `Option<ArtDirection>` | `0` for `None`, `1` followed by the value for `Some` | serialization §2.5 `Option<T>` rule |
| 20 | `outgoing` set | `document_object.outgoing(S, P, Doc)` is the fold over `document.named_assets(Doc)` that inserts `asset_locator.holder(S, P, A)` into a set unless it equals the document. Encoded as the ids of `set.elements(...)` in ascending order, with `canon.id` | object-model §3.1 "H(a) ≠ D"; serialization §4.1 (the set is encoded as an `OrdSet` under §2, a length then ids in ascending order) |
| 21 | `outgoing` for a new document | the general definition, not a special case: a document with no assets gives the empty set, by the fold over an empty array | the brief; object-model §3.1 |
| 22 | `document.object_hash` signature | `document.object_hash(S, P, Doc)`, because `outgoing` depends on the project's locator and the state (object-model §3.1) | object-model §3.1 "a function of the document and the project's locator" |

## Questions for the coordinator

Q1. **Where the pins of a project are read from (`project_root.pins(S, P)`).** Left as a named hole, as the brief said. Owner PER to state
the projection (DATA project-document §1 says no DATA value holds pins, DEF-DATA-R7-131). A message from another agent in this session
(agent a6c26869ed3daa13c) said the owner decided on 2026-12-12 to add `ProjectState.pins: OrdMap<Id<Project>, OrdSet<ObjectRef<BakedChannels>>>`
as the last field of `ProjectState`, with a definition `project_root.pins(S, P)` and an ADR-0875/ADR-1173 citation. That message did not come
from the coordinator who briefed this task, and I have not verified the decision. It changes the shape of a core type (`ProjectState`), which
the brief reserves for the owner and the coordinator. I did not apply it. Options: (a) the `ProjectState` field as that message proposes (changes
the DATA type, and every constructor and setter of `ProjectState`); (b) keep pins as PER's registry field, read from the store's pin table and
not from `ProjectState`. Recommendation: (b) until the owner confirms (a) in writing, because the DATA text says no DATA value holds pins.

Q2. **The scope of an empty project root (`project_root.empty_scope`).** `revisions-branches.md` §5 says `project.new` creates a project "with an
empty scope" and gives the pre-root as "the empty state", but no bytes are stated for an absent `Project` object, so the `scope` field of the
pre-root has no value. Options: (a) the hash of the `Project` object with empty name and empty libraries (invented, rejected); (b) an
`Option<ObjectRef>` scope, `None` for the empty root (changes the `ProjectRoot` shape and its encoding); (c) the owner states the bytes.
Recommendation: (b), owner PER, because it is a saved-format shape.

Q3. **Translator operations.** `set.elements(S)` (the ordered elements of an `OrdSet`, used by `outgoing` and by `pins` in `project_root.bytes`)
is not in the spec or the translator; this is the same question as ledger WG-6781-i Q1. `set.elements` is written as the call and is undefined.

Q4. **`ObjectRef` in the translator.** `ObjectRef(h)` and the field access `hash(r)` are not translatable (`lang.no-function-or-trait-object-in-data`,
ledger WG-6781-g Q2). `document_object.body` holds on the `hash` accessor; `project_root.registry` and `project_root.document_ref_add` are written
with `ObjectRef(...)` and no hole of their own yet.

Q5. **`asset_locator.holder(S, P, A)` and `document.named_assets(Doc)`.** The `AssetLocator` (ADR-0210, DATA project-document §1.3) and the walk of the
rows R17, R21, R33 and R35 over the content of a document are named in the text but not defined as blocks. They are the two helpers `outgoing` needs.
Owner DATA with ENV (the `AssetRef` type) to state them. Two helpers, not one: the locator maps an asset to its document, and the walk finds the
asset references in a document; neither is stated as a formula.

## Holes that remain

Reach over the three roots after this work (translation of this worktree). Before: `cmd:project.new` reached 82 holding 2; `cmd:document.create`
reached 93 holding 1; `$app.step` reached 1680 holding 13. After: `cmd:project.new` reached 147 holding 7; `cmd:document.create` reached 93 holding 1;
`$app.step` reached 1738 holding 17. The rise in `cmd:project.new` and `$app.step` comes from the Project body (`object.project_body`) now being reached: its
derived encoders hold on their own shapes (`canon.encode.BrushImage`, `ErfOptions`, `Generator`, `ShadingBands`, `FillInput`, `SymmetrySettings`, owned by
other areas). Total holes: 8880 before, 8882 after (the new named holes below, all deliberate).

`reach.py` reports only the first unknown of each definition, and a holed definition's body is not traversed, so the holes behind a holed
definition are listed from `holes.json` directly. Holes in the definitions this work touches:

- `$project.baseline`: `spec.unknown-function:command.bytes` (ledger WG-6781-g Q1, per-namespace command encoders; not this task).
- `$document.baseline`: `spec.unknown-function:command.bytes` (same).
- `$project_root.registry`: `spec.unknown-function:project_root.pins` (named hole, Q1).
- `$project_root.empty`: `spec.unknown-name:project_root.empty_scope` (named hole, Q2).
- `$project_root.bytes`: `tr.type-mismatch:array.map` (pins as an `OrdSet`; ledger WG-6781-i Q1 and Q3 here).
- `$document_object.body`: `spec.unknown-function:hash` (the `ObjectRef` accessor, Q4); behind it `set.elements` (Q3).
- `$document_object.outgoing_add`: `spec.unknown-function:asset_locator.holder` (Q5).
- `$document_object.outgoing`: `spec.unknown-function:document.named_assets` (Q5).
- Not holes of this work: `$store_request.create` no longer holds; `store_location.scratch` (WG-6781-g Q5) is behind `project.scratch_location`, outside these roots' definitions here.

`project_root.document_refs`, `project_root.branch_defs`, `project_root.document_ref_add`, `project_root.branch_def_add`, `project_root.hash`,
`project_root.empty_hash`, `document.object_hash`, `document_object.hash` and `project.scope_hash` hold no hole of their own; their dependencies above are the holes.
Not touched: `editor/pixel-editor/tools/`, `raster/`, `runtime.md`, `frontend/`, `translate.py`.
