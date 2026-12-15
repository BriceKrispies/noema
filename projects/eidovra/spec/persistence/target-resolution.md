# Entity owner and project lookup

Owner: PER. Contract basis: contracts §2 rule 1 (every function is pure over its explicit inputs), §3 (derived layer), §6
(identifiers); rulings R3.6 (node ids are unique within a project, every command that addresses document content carries
`document`) and R13.3 (owner and project resolution); DATA `project-document.md` §1.3 (`AssetLocator`, the same explicit-index
pattern) and INV-DATA-024 and INV-DATA-029 (id uniqueness within a project); SEC `capabilities.md` §4.3 (target resolution).
This file answers DEF-SEC-R7-502, DEF-PER-R7-900 and DEF-PER-R9-600: SEC resolves the target of every identifier field through
`owner_of`, `project_of` and `project_of_library`, and PER defines all three.

## 1. Types

### type:AnyId — An identifier of any entity kind, with its kind

- **Owner:** PER

```rust
/// The kind-erased form of an `Id<T>`: the three prefix bytes of `<T as IdKind>::PREFIX` and `Id<T>::raw()`.
/// Equality and order are the lexicographic order of `(prefix, raw)`. It is the single argument type of the resolution
/// functions, so one function answers for every entity kind (R13.3).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct AnyId { pub prefix: [u8; 3], pub raw: u128 }

impl<T: IdKind> From<Id<T>> for AnyId { fn from(id: Id<T>) -> AnyId; }
```

### type:OwnerRef — What holds an entity

- **Owner:** PER

```rust
/// The holder of an entity. Every variant names the project, so a caller needs no second lookup for the project.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OwnerRef {
    /// The entity is held inside `document` (or is the document itself, or is a branch of that document).
    Document { project: Id<Project>, document: Id<Document> },
    /// The entity is a library entry or a project-level export profile: project scope, no owner document
    /// (`library-scope.md` §1 rule 1), or it is the `project` branch.
    Library { project: Id<Project> },
    /// The entity is the project itself.
    Project { project: Id<Project> },
}
```

### type:OwnerIndex — Derived index from an entity id to its document

- **Owner:** PER

```rust
/// Derived (contracts §3, layer `derived`): one entry for every identifier-keyed entity held inside a document of one project.
/// Sorted by key; keys are unique because ids are unique within a project (INV-DATA-024, INV-DATA-029).
pub struct OwnerIndex {
    pub project: Id<Project>,
    /// The key is the `AnyId` of the entity; the document is the one whose content holds the entity.
    pub entries: Vec<(AnyId, Id<Document>)>,
}

/// Pure. Walks the documents of `project` in ascending id order and, inside each, every container keyed by an `Id<T>`
/// (assets and their nodes, bones, sockets, colliders and constraints; sprites and their frames, layers, cels, tags,
/// slices, tilesets, tilemaps and guides; scenes and their objects, terrains, biomes and scatter
/// rules; clips and their channels, keyframes, layers, state machines and events; render bindings; override layers and
/// conflicts; generator instances and variation sets; document-level export profiles). Sorts the entries by key.
/// Errors: `ModelError::ProjectNotFound`; `ModelError::DuplicateId` when one key is held by two documents
/// (`err:validate.duplicate_id`, INV-DATA-029). Complexity: O(E log E), E = entities of the project.
pub fn build_owner_index(state: &ProjectState, project: Id<Project>) -> Result<OwnerIndex, ModelError>;

/// Pure. The lookup in one index: the document that `index` assigns to `id`, or `None`. Binary search over
/// `index.entries`; at most floor(log2 n) + 1 key comparisons for an index of n entries. Takes no state.
pub fn owner_in(index: &OwnerIndex, id: AnyId) -> Option<Id<Document>>;
```

### type:OwnerIndexSet — The indexes of every project of a state, with the hash each was built from

- **Owner:** PER

```rust
/// Derived value, the explicit index input of the `_with` functions of §2 (the pattern of DATA's `locate(&AssetLocator, ...)`).
/// Sorted by project id. `hash` is the `ContentHash` of the canonical encoding of the project the index was built from (the key
/// under which ARCH's `DerivedStore` memoizes it). A project whose `build_owner_index` returned `Err` has no entry, so a corrupt
/// project resolves nothing (fail closed).
pub struct OwnerIndexSet { pub entries: Vec<(Id<Project>, ContentHash, OwnerIndex)> }

/// Pure. The set for `state`. For each project p, in ascending id order: compute the hash h of p; when `previous` holds an entry
/// for p whose hash equals h, reuse that index; otherwise call `build_owner_index(state, p)`. The result depends on `state` alone:
/// `previous` only saves work, and a `previous` of any content (empty, current, or stale) gives an equal result.
/// Cost: one hash of each project, plus O(E_p log E_p) for each project whose hash differs from the previous set.
pub fn build_owner_index_set(state: &ProjectState, previous: Option<&OwnerIndexSet>) -> OwnerIndexSet;
```

## 2. The functions

Every function takes `&ProjectState` and, where it uses an index, the `OwnerIndexSet` as an argument. No function reads
`DerivedStore`, a store, a clock or session state, so each is a pure function of its explicit inputs (contracts §2 rule 1).
ARCH's authorization step (`transition`, contracts R2.3) holds the `DerivedStore`, takes the set from it (§3), and passes it
to the `_with` forms; a caller without a set uses the forms without `_with`, which build the set from the state. [checks: AC-PER-130.5]

```rust
/// Pure. The holder of the entity `id`, or `None`. Defined by the table below, over `state` and the explicit `set`.
pub fn owner_of_with(state: &ProjectState, set: &OwnerIndexSet, id: AnyId) -> Option<OwnerRef>;

/// Pure. `owner_of_with(state, &build_owner_index_set(state, None), id)`.
pub fn owner_of(state: &ProjectState, id: AnyId) -> Option<OwnerRef>;

/// Pure. The project that holds `id`: the `project` field of `owner_of_with(state, set, id)`, or `None` when that is `None`.
pub fn project_of_with(state: &ProjectState, set: &OwnerIndexSet, id: AnyId) -> Option<Id<Project>>;

/// Pure. `project_of_with(state, &build_owner_index_set(state, None), id)`.
pub fn project_of(state: &ProjectState, id: AnyId) -> Option<Id<Project>>;

/// Pure. The project whose `Libraries` or `export_profiles` hold the library entry `id`, or `None` for an identifier that is not
/// a library-entry kind or that no project holds. Takes no index: for each project in ascending id order it tests membership of
/// `id.raw` in the one map that the prefix selects (`pal` `palettes`, `mat` `materials`, `brs` `brushes`, `gen` `generators`, `crp`
/// `colour_ramps`, `pat` `patterns`; `exp` `Project::export_profiles`), at most P x (floor(log2 n) + 1) key comparisons.
/// `project_of(state, id)` equals this function for every library-entry id.
pub fn project_of_library(state: &ProjectState, id: AnyId) -> Option<Id<Project>>;
```

`owner_of_with(state, set, id)` is total over every entity kind and answers by the prefix of `id`, the first matching row:

| Prefix of `id` (kind) | Result |
|---|---|
| `prj` (`Project`) | `Some(OwnerRef::Project { project: id })` when `id` is a key of `state.projects`, else `None` |
| `doc` (`Document`) | `Some(OwnerRef::Document { project, document: id })` for the first project (ascending id) whose `documents` hold `id` (a document id is held by one project, INV-DATA-029), else `None` |
| `brn` (`Branch`) | the `BranchDef` of `id` in `state.branches`: `Document { project, document }` when `BranchDef::document` is `Some`; `Project { project }` for the reserved `project` branch; `None` for an unknown branch |
| `pal`, `mat`, `brs`, `gen`, `crp`, `pat` (`LibraryPalette`, `Material`, `Brush`, `Generator`, `ColorRamp`, `Pattern` of `Libraries`) | `Library { project }` where `project = project_of_library(state, id)`, or `None` when no project holds it |
| `exp` (`ExportProfile`) | `Library { project }` when `Project::export_profiles` of some project holds `id` (project-level profile); otherwise as the last row (document-level profile) |
| `rev`, `ckp` (`Revision`, `Checkpoint`), `ags`, `cgr` (`AgentSession`, `CapabilityGrant`) | `None`: a revision names the branches it moved, a checkpoint is addressed by its hash, and SEC and MCP resolve sessions and grants themselves (`capabilities.md` §4.3 step 2) |
| every other prefix: an entity held inside a document (the list of the `build_owner_index` comment) | for the first entry of `set` (ascending project id) whose `owner_in` returns `Some(document)`: `Document { project, document }`; `None` when no index holds the key |
[checks: AC-PER-130.6, AC-PER-130.1]

`project_of(state, id)` therefore answers for a document, for an entity inside a document, for a library entry, for a project
and for a branch, and gives `None` for a revision, a checkpoint, a session, a grant and any unheld identifier. `owner_of`
and `project_of` never fail and never change state. Identifiers come from the counters of `ProjectState::id_counters`,
which are global to the state (REQ-DATA-028), so allocation gives one key to at most one project; the ascending order only
makes the answer deterministic for a state that holds a key twice by import. [checks: AC-PER-130.7, AC-PER-130.8, AC-PER-130.9]

**Cost.** With a set in hand, `owner_of_with` performs at most the sum over the P projects of floor(log2 n_p) + 1 key
comparisons (n_p = entries of the index of project p; the loop ends at the first match), plus at most P x (floor(log2 D) + 1)
comparisons for the `doc` row (D documents per project) and for `project_of_library`. Building a set from nothing costs
O(E log E), E = entities of the state. [checks: AC-PER-130.10]

## 3. Evaluation and caching

The `OwnerIndexSet` is a derived value (contracts §3). ARCH memoizes the `OwnerIndex` of each project in `DerivedStore` under the
`ContentHash` of the canonical encoding of the project it indexes, exactly as the `AssetLocator` (DATA `project-document.md`
§1.3), and assembles the set with `build_owner_index_set(state, previous)`, passing the set of the previous transition as
`previous`. A project whose hash differs from its previous entry is rebuilt, and the indexes of the other projects stay valid.
The cache changes no result (§2): an empty, a current and a stale `previous` give equal sets. No command updates the
set incrementally, so undo, redo, load and branch switch need no repair. Authorization of a command reads `owner_of_with`,
`project_of_with` and `project_of_library` only, so a lookup never reads a store and never changes state. A document that is
not resident is not indexed: its entities resolve to `None` until the project open has loaded it (`store-api.md` §4, step
`Documents`, loads every document). SEC's call sites (`capabilities.md` §4.3 step 2) pass the set held by the authorization
step; the registration of the set in `DerivedStore` is raised to ARCH (DEF-ARCH-R10-555). [checks: PC-C4-63, AC-PER-711.1, AC-PER-711.2, AC-PER-711.3, AC-PER-711.4]

### REQ-PER-130 — Owner and project resolution

- **Statement:** `owner_of_with(state, set, id)` returns the `OwnerRef` that holds the entity `id` for every entity kind in the table of §2 (the holding document, the project for a library entry or the project itself, the branch's document), and `None` for an identifier that nothing holds; `project_of` returns the holding project for every such identifier, and `project_of_library` returns the project of a library entry; all are pure functions of their explicit arguments, including the index set, and a `None` result is the unresolved target that SEC refuses for an agent (`capabilities.md` §4.3 step 4) without revealing whether the identifier exists.
- **Priority:** must

#### AC-PER-130.1 — Resolution of every kind

- **Criterion:** For 10,000 generated project states with 1 to 16 documents and at least one entity of each kind of the table of §2 in every document, `owner_of` returns `OwnerRef::Document` with the holding document for every entity held inside a document and for each document, `OwnerRef::Document` with `BranchDef::document` for each document branch, `OwnerRef::Library` for each library entry and the `project` branch's project for the `project` branch, `OwnerRef::Project` for each project, and `None` for every revision, checkpoint, session and grant identifier; `project_of` returns the holding project for every identifier that `owner_of` resolves, and `project_of_library` returns the holding project for every library entry, in 100% of lookups.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, project_state_with_entities(1, 16),
        all(I, identifier,
            holds(array.any(document_entity_ids(S), Same(I)))
            => holds(owner_of(S, I) == Document(holding_document(S, I)) and project_of(S, I) == holding_project(S, I)))
        & all(B, branch_id,
            holds(array.any(document_branch_ids(S), Same(B)))
            => holds(owner_of(S, B) == Document(branch_document_def(S, B))))
        & all(L, library_entry_id,
            holds(array.any(library_entry_ids(S), Same(L)))
            => holds(owner_of(S, L) == Library(holding_library(S, L)) and project_of_library(S, L) == holding_project(S, L)))
        & holds(owner_of(S, project_branch_id(S)) == Project(project_of_project_branch(S)))
        & all(P, project_id,
            holds(array.any(project_ids(S), Same(P)))
            => holds(owner_of(S, P) == Project(P)))
        & all(I, identifier,
            holds(array.any(revision_checkpoint_session_grant_ids(S), Same(I)))
            => holds(owner_of(S, I) == None()))
        & all(I, identifier,
            holds(array.any(identifiers_of(S), Same(I)) and owner_of(S, I) \== None())
            => holds(project_of(S, I) == holding_project(S, I)))).
evidence := sampled(gen.ProjectStateWithEntities(1, 16), 10000).
```

#### AC-PER-130.2 — Unresolved identifier

- **Criterion:** For 5,000 generated identifiers that nothing holds (deleted entities, ids of another project, never allocated ids, library-entry ids that no project holds, and ids of the right kind held in a document that is absent from the state), `owner_of`, `project_of` and `project_of_library` return `None`, and the permission check of an `Agent` envelope that names such an identifier is refused with `err:permission.denied` with the same response body as for an existing entity outside the agent's scope, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, unheld_identifier_case,
        holds(owner_of(state(C), id(C)) == None()
            and project_of(state(C), id(C)) == None()
            and project_of_library(state(C), id(C)) == None())
        & holds(permission_check(agent_envelope(C)) == Err("permission.denied")
            and response_body(permission_check(agent_envelope(C))) == response_body(out_of_scope_permission_check(C)))).
evidence := sampled(gen.UnheldIdentifierCase, 5000).
```

#### AC-PER-130.3 — Index bound and rebuild

- **Criterion:** For 200 generated states of 4 projects with 256 documents each and 100,000 entities in total, `build_owner_index` of each project returns an index whose entry count equals the entity count of the project, a lookup of `owner_of_with` performs at most the sum over the 4 projects of floor(log2 n_p) + 1 key comparisons, and after a command that adds, removes or moves an entity, `build_owner_index_set` with the previous set rebuilds only the index of the changed project and the next lookup returns the new holder, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, index_state_with_change(4, 256, 100000),
        all(P, project_of_state(S),
            holds(array.any(projects_of(S), Same(P)))
            => holds(owner_index_entry_count(build_owner_index(S, P)) == entity_count(P)))
        & holds(lookup_key_comparisons(S) =< sum_over_projects_floor_log2_plus_one(S))
        & holds(rebuilt_projects(S) == [changed_project(S)]
            and owner_of_with(after_change(S), build_owner_index_set(after_change(S), set(S)), changed_entity(S)) == new_holder(S))).
evidence := sampled(gen.IndexStateWithChange(4, 256, 100000), 200).
```

#### AC-PER-130.4 — Explicit inputs only

- **Criterion:** For 1,000 generated states, `owner_of_with`, `project_of_with` and `project_of_library` give the same result for 10 generated identifiers each when the set is built with no previous set, with the current previous set, and with a previous set from an unrelated state, and equal the result of an independent full walk of the documents, in 100% of lookups.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, owner_index_state,
        all(I, identifier,
            holds(array.any(sample_identifiers(S, 10), Same(I)))
            => holds(resolve_all(S, build_owner_index_set(S, none_set()), I)
                == resolve_all(S, build_owner_index_set(S, current_previous_set(S)), I)
                and resolve_all(S, build_owner_index_set(S, current_previous_set(S)), I)
                    == resolve_all(S, build_owner_index_set(S, unrelated_previous_set(S)), I)
                and resolve_all(S, build_owner_index_set(S, current_previous_set(S)), I)
                    == full_walk_resolve(S, I)))).
evidence := sampled(gen.OwnerIndexState, 1000).
```

#### AC-PER-130.5 — Resolution functions read only their explicit inputs

- **Criterion:** Each owner-resolution function of §2 takes `&ProjectState` and, where it uses an index, the `OwnerIndexSet`, and reads no `DerivedStore`, store, clock or session state. Fails when such a function reads any other input.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, resolution_function, holds(array.all(reads_of(F), R => R == project_state() or R == owner_index_set()))).
evidence := static("the signatures and bodies of the functions of target-resolution.md section 2").
```

#### AC-PER-130.6 — Export profile owner

- **Criterion:** For every `exp` identifier, `owner_of` returns `Library` with the project whose `export_profiles` holds it, and for an identifier that no project's `export_profiles` holds it returns the document-level owner row. Fails when a held export profile resolves to another owner, or an unheld one does not resolve to the document-level row.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, project_state,
        holds(array.all(export_profile_ids(S), E => (export_profile_held(S, E)
            -> owner_of(S, E) == Library(project_holding_export_profile(S, E))
            ; owner_of(S, E) == owner_of_document_level(S, E))))).
evidence := universal.
```

#### AC-PER-130.7 — `project_of` answers for every owned kind and `None` for revisions and grants

- **Criterion:** For every identifier of a document, of an entity held in a document, of a library entry, of a project or of a branch, `project_of` returns the owning project, and for every revision, checkpoint, session or grant identifier it returns `None`. Fails when such an identifier resolves to another project, or a revision, checkpoint, session or grant identifier resolves to a project.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, owner_index_state,
        holds(array.all(projectable_ids(S), I => project_of(S, I) == holding_project(S, I))
            and array.all(revision_checkpoint_session_grant_ids(S), I => project_of(S, I) == None()))).
evidence := universal.
```

#### AC-PER-130.8 — Lookups are total and pure

- **Criterion:** For every lookup case, `owner_of` and `project_of` return an `Option` value, and the lookup leaves the state unchanged. Fails when a lookup returns no `Option` value or changes the state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, owner_lookup_case,
        holds(is_option(owner_of(state(C), id(C))) and is_option(project_of(state(C), id(C)))
            and state_after_lookup(C) ~~ state(C))).
evidence := universal.
```

#### AC-PER-130.9 — One key, at most one project

- **Criterion:** For every project state, each identifier allocated from the global id counters of `ProjectState::id_counters` is held by at most one project. Fails when a state holds an allocated identifier in two projects.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, project_state,
        holds(array.all(allocated_ids(S), I => array.count(projects_holding(S, I)) =< 1))).
evidence := universal.
```

#### AC-PER-130.10 — Owner lookup key comparisons bound

- **Criterion:** For every lookup of workload `WL-LIB`, with an `OwnerIndexSet` in hand, `owner_of_with` performs at most the sum over the projects of `floor(log2 n_p) + 1` key comparisons, plus the comparisons of the `doc` row and of `project_of_library`, which is the bound `key_comparison_bound`. Fails when a lookup performs more key comparisons than that bound.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-LIB".
unit := "key_comparison".
threshold := at_most(key_comparison_bound(lookup_state)).
```

### REQ-PER-711 — The owner index set is memoised and changes no lookup result

- **Statement:** The owner index set is memoised per project under the content hash of that project, and no undo, redo, load, branch switch or cache state changes a lookup result.
- **Priority:** must

#### AC-PER-711.1 — Only a changed project's index is rebuilt

- **Criterion:** After a content edit to one project, only that project's `OwnerIndex` is rebuilt, and the indexes of the other projects stay memoised under their content hashes. Fails when an index of an unchanged project is rebuilt, or the changed project's index is not rebuilt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("state_with_two_projects_indexed")].
do := [content_edit(project_1)].
expect := [rebuilt_projects == [project_1], index_of_project_2_reused == true].
```

#### AC-PER-711.2 — Empty, current and stale previous sets are equal

- **Criterion:** `build_owner_index_set` gives equal sets for an empty, a current and a stale `previous` set, so the cache changes no lookup result. Fails when two of these three give different sets.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("state_for_index_set")].
do := [build_owner_index_set(state, none_set()), build_owner_index_set(state, current_previous_set()), build_owner_index_set(state, stale_previous_set())].
expect := [set_from_empty_previous == set_from_current_previous, set_from_current_previous == set_from_stale_previous].
```

#### AC-PER-711.3 — Undo, redo, load and branch switch need no repair

- **Criterion:** No command updates the owner index set incrementally, so after undo, redo, load and branch switch the set equals a full rebuild of it. Fails when any of these four operations leaves the set unequal to a full rebuild.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("state_with_owner_index_set")].
do := [undo(), redo(), load(), branch_switch()].
expect := [set_after_each_operation == full_rebuild_after_each_operation()].
```

#### AC-PER-711.4 — Non-resident documents resolve to `None` until loaded

- **Criterion:** A document that is not resident is not indexed, so its entities resolve to `None` until the project open has loaded it, and resolve to a holder after the open has loaded it. Fails when an entity of a non-resident document resolves to a holder before the load, or resolves to `None` after the open has loaded its document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project_with_non_resident_document")].
do := [owner_of(entity_of_non_resident_document), project_open_loads_documents(), owner_of(entity_of_non_resident_document)].
expect := [result_before_load == None(), result_after_load \== None()].
```

### TEST-PER-714 — Owner index cache suite
- **Verifies:** AC-PER-711.1, AC-PER-711.2, AC-PER-711.3, AC-PER-711.4
- **Method:** integration

### TEST-PER-715 — Static owner resolution
- **Verifies:** AC-PER-130.5
- **Method:** static-analysis

### TEST-PER-716 — Owner resolution property suite
- **Verifies:** AC-PER-130.6, AC-PER-130.7, AC-PER-130.8, AC-PER-130.9
- **Method:** property

### TEST-PER-717 — Owner lookup key comparison bound
- **Verifies:** AC-PER-130.10
- **Method:** perf-regression
