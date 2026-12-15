# Project dependency graph: referrers, impact, unused and missing references

Owner: PER. Namespace `dep`, shared with `architecture/derived-content.md` §8 (the graph queries `qry:dep.graph` and `qry:dep.impact` are defined there; this file defines the reference-row edges, unused entities and repair; PER request CR-PER-1). Decisions: ADR-1464 (the dependency graph is derived from the reference rows and is never stored), ADR-1465 (repair rewrites stored objects, it does not weaken decoding).
Requirements: REQ-PER-150 to REQ-PER-155. Extends `dependencies-cache-gc.md` §1 (recorded references and `outgoing`) from documents to every entity, with direction, kinds and impact.

## 1. The graph

### type:DepEdge

- **Owner:** PER

```rust
/// One reference from a holder to a target. The graph is the set of all such edges of a project.
pub struct DepEdge {
    pub holder: AnyId,         // the entity whose value holds the reference (asset, scene, tile layer's scene, export profile, ...)
    pub row: RefRow,           // the reference row of `data-model/references.md` or `environments/composition.md` §9 (R01..R41, R42..R53)
    pub path: SmolStr,         // the field path inside the holder, for display (`objects/sob_12/content/asset`)
    pub target: AnyId,         // the referenced entity (project-scoped identity)
    pub policy: DeletePolicy,  // the row's delete policy: Reject, Cascade, Nullify, Keep
}
```

The graph is **derived**: a pure function of the stored `Document` values and `Project` records, rebuilt incrementally per document, never stored (ADR-1464). Each document contributes an **edge list** computed from its own value (every reference row that has a holder in that document); the
edge list is cached under `DerivedKind::DepEdges` keyed by the document's content hash and the engine version, so a document whose hash is unchanged is never rescanned. The project graph is the union of the document edge lists, the project records' edges (export profiles, pipelines, library catalog) and the library entries' edges.
`target` resolution uses the `OwnerIndexSet` of `target-resolution.md` §1, so a reverse query does not read documents that cannot contain the target. [checks: AC-PER-606.1, AC-PER-150.3, AC-PER-606.2, AC-PER-150.4, AC-PER-606.3]

**Edge classes.** Hard edges are rows whose policy is `Reject` or `Cascade`: the holder cannot exist without the target. Soft edges are `Nullify` and `Keep` rows. Impact analysis follows hard and soft edges; the unused analysis follows hard edges only from roots (§3).

### REQ-PER-606 — The dependency graph is derived and cached per document, and a reverse query reads only documents that can hold the target
- **Statement:** The graph is never stored: it is rebuilt per document from the document value, a document edge list is reused while its content hash is unchanged, and a reverse query reads no document whose owner index cannot contain the target.
- **Priority:** must

#### AC-PER-606.1 — The graph is never written and equals its recomputation
- **Criterion:** Querying the dependency graph writes nothing to the store, and the graph returned equals the graph recomputed from the stored `Document` values and `Project` records. Fails when the query writes any object, or the result differs from the recomputed graph.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-references")].
do := [dep_graph_query(project)].
expect := [store_writes_during_query == 0, graph_result == graph_recomputed_from_stored_values].
```

#### AC-PER-606.2 — An unchanged document is not rescanned
- **Criterion:** A document whose content hash is unchanged since its edge list was cached is queried again without being rescanned, and its cached edge list is reused. Fails when the document is rescanned, or its cached edge list is recomputed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-cached-edge-lists")].
do := [dep_graph_query(project)].
expect := [rescanned_documents == [], cached_edge_list_reused == true].
```

#### AC-PER-606.3 — A reverse query skips documents outside the owner index
- **Criterion:** A reverse query for a target reads no document whose `OwnerIndexSet` cannot contain the target. Fails when a document outside the `OwnerIndexSet` of the target is read.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-documents-outside-owner-index")].
do := [dep_graph_reverse_query(target)].
expect := [documents_read_outside_owner_index == []].
```

## 2. Queries

The graph queries are not defined here. They are the queries of `architecture/derived-content.md` §8, extended once for the reference-edge class (ADR-1508):

| Need | Query | How |
|---|---|---|
| Who refers to an entity (referrers, transitive closure) | `qry:dep.graph` | `direction = Reverse`, `depth` up to 32, `classes` of this file |
| What an entity refers to | `qry:dep.graph` | `direction = Forward` |
| The neighbourhood for display | `qry:dep.graph` | `limit` is the node bound, `kinds` selects `Resolves`, `Uses` and `Exports` for the reference-row edges |
| The affected set of an edit, rename, move, delete or replace | `qry:dep.impact` | `ImpactChange::Operation { targets, kind }` with `ImpactKind` one of `Edit`, `Rename`, `Move`, `Delete`, `Replace(ObjectRef)` |
| Unused entities | `qry:dep.unused` | §3 |
| Missing references | `qry:dep.missing` | §4 |
| Repair | `cmd:dep.repair` | §4 |

`DepClasses` is one of `Hard`, `Soft`, `All` (§1, edge classes) and `DepCursor` is the opaque page cursor; `qry:dep.graph` takes `classes: DepClasses` (default `All`) and `after: Option<DepCursor>` and returns `next: Option<DepCursor>` and `truncated_documents: Vec<Id<Document>>` (a document that could not be read is named there). A reverse closure lists a holder once, at its minimum depth, with the edge through which it was first reached, ordered by `(depth, holder, row, path)`. Each edge of the reference-row class carries the `DepEdge` of §1 as its payload (`row`, `path`, `policy`); `DepEdge` is the `Resolves`, `Uses` and `Exports` subset of `dep.edges`. The `ImpactEffect` words of the earlier draft are the `AffectEffect` values `Recompute` (an edit propagates and the holder shows the new value), `Refused` (a `Reject` row blocks a delete), `Remove` (a `Cascade` row removes the holder), `Cleared` (a `Nullify` row clears the reference), `Orphan` (an overlay entry becomes orphaned) and `Retargeted` (a `Replace` rewrites the reference); `ImpactReport.blocked` lists every `Refused` with its row. The preview of a project operation (`project-operations.md`) is made of these reports.

## 3. Unused entities

An entity is **unused** if no root reaches it by following hard edges from the holder side. The **roots** are:

1. every entity named by an export profile or a pipeline (rows R21, R38 to R41 and `ExportPipeline` sources),
2. every render binding and its sources,
3. every entity whose `CatalogInfo::keep` is true,
4. every scene that no other scene nests or derives from and that has `keep` or is named by a root above; a scene that nothing uses and is not a root is itself unused,
5. documents are never roots.

`unused(E)` is true iff there is no chain of hard edges `root -> ... -> E`, where a chain edge goes from a holder to its target. A placement in an unused scene does not make its asset used. An asset used only by an unused variant is unused. The relation is a pure function of the graph and the `keep` flags. [checks: PC-C3-100, AC-PER-152.2, AC-PER-152.3, AC-PER-152.4]

### qry:dep.unused — Unused entities

- **Satisfies:** REQ-PER-152
- **Gating:** REQ-PER-152
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, kinds: Vec<CatalogKind>, documents: Vec<Id<Document>>, after: Option<AnyId>, limit: u32 }`
- **Result:** `{ entities: Vec<UnusedRow { id: AnyId, kind, name, document: Option<Id<Document>>, bytes: u64, last_modified: Option<Timestamp> }>, next: Option<AnyId>, total: u64, reclaimable_bytes: u64 }` ordered by `(kind, document, id)`.
- **Errors:** `err:project.not_found`, `err:catalog.query_invalid`
[checks: PC-C3-101, PC-C3-102, PC-C3-103, AC-PER-152.5, AC-PER-152.6, AC-PER-152.7]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-152` |
| 2 | `Limit < 1 or Limit > 512 or dep.after_invalid(Kinds, After)` | `err:catalog.query_invalid` | `AC-PER-152.7` |
| 3 | `true` | `ok(dep.unused_page(State, Project, Kinds, Documents, After, Limit))` | `REQ-PER-152` |

`err:catalog.query_invalid` is returned (ADR-1643 item 29, the pattern of `qry:catalog.search`, `asset-catalog.md` §1) when `limit` is outside `1..=512`, the range of `CatalogQuery.limit`, or when `after` is set and is not an id of one of the listed `kinds` (every kind when `kinds` is empty). `dep.after_invalid(Kinds, After)` holds in the second case. An empty `documents` list means every document of the project. [checks: AC-PER-152.7]

Deleting the unused entities is a project operation (`project-operations.md`, `DeleteUnused`): it is previewed with `qry:dep.impact` and removes entities in reverse dependency order so that each deletion's `Reject` rows are already cleared. [checks: AC-PER-151.3, AC-PER-151.4]

## 4. Missing references and repair

A reference is **missing** when its target cannot be resolved in the project as stored. The decoder refuses such a document (`err:validate.reference_dangling`, DATA), so a missing reference is found by a scan of the stored objects that reads the reference fields only. It arises from:
a project folder copied without all its documents, a document file deleted outside the application, an import with `Keep` rows whose targets are absent in the destination (R45), and an external link whose file is gone (`external-changes.md`).

### type:MissingRef

- **Owner:** PER

```rust
pub struct MissingRef {
    pub holder: AnyId,
    pub document: Id<Document>,
    pub row: RefRow,
    pub path: SmolStr,
    pub target: AnyIdText,           // the raw id text of the absent target and its kind prefix
    pub candidates: Vec<RepairCandidate>, // at most 8, ranked
}

pub struct RepairCandidate { pub target: AnyId, pub reason: CandidateReason }
/// Why a candidate is suggested, in rank order.
pub enum CandidateReason { SameContentHash, SameNameAndKind, SameNameOtherKind, SameKindUnique }
```

### qry:dep.missing — Find missing references

- **Satisfies:** REQ-PER-153
- **Parameters:** `{ project, documents: Vec<Id<Document>>, after: Option<MissingCursor>, limit: u32 }`
- **Result:** `{ missing: Vec<MissingRef>, next: Option<MissingCursor>, unscanned: Vec<Id<Document>> }` ordered by `(document, holder, row, path)`.
- **Errors:** `err:project.not_found`
[checks: PC-C3-104, PC-C3-105, PC-C3-106, AC-PER-153.3, AC-PER-153.4]

Candidates are found among the entities of the same `RefRow` target kind, by the ranks above: an entity with the same content hash as the last known hash of the target (the `Referrers` rounds record it where the row stores a hash), then the same name and kind, then the same name of another kind that the row accepts, then the only entity of the kind. Ties are broken by `AnyId`. [checks: AC-PER-153.5, AC-PER-153.6, AC-PER-153.7, AC-PER-153.8, AC-PER-153.9]

### type:RepairAction

- **Owner:** PER

```rust
pub enum RepairAction {
    /// Point the reference at another existing entity of an accepted kind.
    Relink(AnyId),
    /// Clear the reference where the row's policy and cardinality allow (`Nullify` rows and optional fields).
    Clear,
    /// Remove the holder when the row is `Cascade`.
    RemoveHolder,
    /// Create an empty placeholder entity of the target kind with the missing id (an asset with one empty root node, a scene with the default fields) so every holder resolves; the placeholder is marked in its `CatalogInfo` with the tag `missing`.
    Placeholder,
}
```

### cmd:dep.repair — Repair missing references

- **Satisfies:** REQ-PER-154
- **Payload:** `{ project: Id<Project>, repairs: Vec<RepairEntry>, expected_plan: ContentHash, confirm_lose: u32 }` with `RepairEntry { document: Id<Document>, holder: AnyId, row: RefRow, path: SmolStr, action: RepairAction }`; at most `limit.per_repair_entries_max` = 4096. `confirm_lose` is required only when an entry has action `RemoveHolder`; it is the number of holders those entries remove plus the number of held content items removed with them, as the dry run reports it for the same plan.
- **Result:** `RepairReport { applied: u32, revision: RevisionId }`
- **Errors:** `err:project.not_found`, `err:dep.repair_invalid`, `err:dep.plan_stale`, `err:dep.too_large`, `err:project.degraded`, `err:store.batch_too_large`, `err:destructive.confirm_mismatch` (details `expected`, `actual`)
- **Undo:** The repair is one revision that moves every repaired document (ADR-0864); one `history.undo` of any of them restores all of them, including every holder the revision removed and the content it held (`history-undo.md` §4). The revision kind is `Transaction` with the label `repair` (`RevisionKind` has no other kind that moves several documents; undoable).
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when an entry has action `RemoveHolder`; removes the holder and the content it holds; the dry run reports the counts by kind (holders, held items) and the ids in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP tool `dep_repair`; CLI `eidovra dep repair`; UI: `ui:panel.dependencies` Missing tab, the Repair dialog.
[checks: PC-C3-107, PC-C3-108, AC-PER-154.3, AC-PER-154.4, AC-PER-154.5, AC-PER-154.6, AC-PER-154.7, AC-PER-154.8, AC-PER-154.9, AC-PER-154.10, AC-PER-154.5, AC-PER-154.11, AC-PER-154.12, AC-PER-154.13, AC-PER-154.14, AC-PER-154.15, AC-PER-154.16, AC-PER-154.17]

The repair is an object-level rewrite, not a weaker decode (ADR-1465): for each repaired document the boundary reads the stored `Document` object, `repair_document(bytes, entries) -> bytes` applies the entries to the reference fields they name and nothing else, the result is validated by the ordinary decoder (so a repaired document satisfies every
invariant), and the project is committed in one batch with the revision. `expected_plan` is the hash of the plan, computed over every repair entry, over the missing set of `qry:dep.missing` for the entries' documents, and, for each holder removed by `RemoveHolder`, over that holder's `ContentHash` together with the hashes of the content it holds. The command therefore refuses (`err:dep.plan_stale`) if the missing set changed since the user previewed it, and also if the content a `RemoveHolder` would remove changed after the preview (a plan made before the held content changed is stale). `err:dep.repair_invalid` is returned when an action is not allowed by the row (a `Clear` on a required
reference, a `Relink` to a wrong kind or to an entity that does not exist, `RemoveHolder` on a non-`Cascade` row, `Placeholder` for a kind with no default value), with `details.index`. A repair that leaves another missing reference in the same document is accepted and reports the remainder in `qry:dep.missing`. Nothing is deleted
that the entry did not name: an unrepaired reference is left in place and the document stays unopenable until the set is empty. [checks: AC-PER-154.18, AC-PER-154.19, AC-PER-154.20, AC-PER-154.21, AC-PER-154.22, AC-PER-154.23, AC-PER-154.24, AC-PER-154.25, AC-PER-154.26, AC-PER-154.27, AC-PER-154.1]

## 5. Requirements

### REQ-PER-150 — Referrer and dependency queries are exact
- **Statement:** The referrers, dependencies and neighbourhood of an entity equal the edges of the reference rows over the stored values, for any document set, in the stated order, including transitive closure with minimal depth.
- **Priority:** must

#### AC-PER-150.1 — Closure equals the reference
- **Criterion:** For 5,000 generated projects of up to 12 documents with references of every row kind including cross-document and nested scenes, `qry:dep.graph` with `direction = Reverse` and `depth = 32` equals the reference reverse closure with minimal depths, and `qry:dep.graph` equals the forward closure.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, dep_project_case, holds(per.referrers_closure(P) == per.reference_reverse_closure(P)) & holds(per.dependencies_closure(P) == per.reference_forward_closure(P))).
evidence := sampled(gen.DepProjectCase, 5000).
```

#### AC-PER-150.2 — Incremental rebuild
- **Criterion:** After an edit of one document, the rebuilt edge list differs from the cached one only for that document, the other documents' edge lists are served from the cache, and the project graph equals a full rescan.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, dep_edit_case, holds(per.graph_after_incremental(P) == per.graph_after_full_scan(P)) & holds(per.rescanned_documents(P) == per.edited_documents(P))).
evidence := sampled(gen.DepEditCase, 2000).
```

#### AC-PER-150.3 — The edge list contains every reference row of its document
- **Criterion:** For every document, its edge list contains every reference row that has a holder in that document. Fails when a reference row with a holder in the document is absent from its edge list.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, document_value, holds(array.all(reference_entries_of(D), E => edge_list_has(D, E)))).
evidence := universal.
```

#### AC-PER-150.4 — The project graph is the union of its sources
- **Criterion:** The project graph is the union of the document edge lists, the project record edges (export profiles, pipelines, library catalog) and the library entry edges. Fails when the project graph contains an edge from none of these sources, or lacks an edge from one of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, dep_project_case, holds(project_graph(P) == graph_union(document_edge_lists(P), project_record_edges(P), library_entry_edges(P)))).
evidence := universal.
```

### REQ-PER-151 — Impact reports before execution
- **Statement:** `qry:dep.impact` lists every entity a change would affect with its effect, blocked deletions and the total, completely, before anything is executed.
- **Priority:** must

#### AC-PER-151.1 — The report equals the execution
- **Criterion:** For 2,000 generated projects and changes (edit, rename, move, delete, replace), the set of entities whose stored value or visible result changes when the change is executed equals the set listed by `qry:dep.impact`, and every `Refused` entry corresponds to an `err:*.in_use` of the real command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, impact_case, holds(per.changed_entities_after_execution(C) == per.impact_entities(C)) & holds(per.refused_equal_in_use_errors(C))).
evidence := sampled(gen.ImpactCase, 2000).
```

#### AC-PER-151.2 — Limits
- **Criterion:** An impact over more than 100,000 entities returns `err:dep.too_large` and lists nothing; an impact of 99,999 entities returns every one, and `total` equals the listed count.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_referrers(100001), project_with_referrers(99999)].
do := [impact_of_shared_asset(1), impact_of_shared_asset(2)].
expect := [error_code(1) == "dep.too_large", listed_count(2) == 99999, total(2) == 99999].
```

#### AC-PER-151.3 — DeleteUnused removes entities in reverse dependency order
- **Criterion:** Executing DeleteUnused removes the unused entities in reverse dependency order, so that each deletion's `Reject` rows are already cleared when it runs. Fails when an entity is removed before an entity that depends on it, or a deletion runs while one of its `Reject` rows is still set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unused-dependency-chain")].
do := [project_delete_unused()].
expect := [deletion_order == reverse_dependency_order, reject_rows_cleared_before_each_deletion == true].
```

#### AC-PER-151.4 — DeleteUnused is previewed with qry:dep.impact first
- **Criterion:** The unused entities are previewed with `qry:dep.impact` before any of them is removed. Fails when an entity is removed before a `qry:dep.impact` preview exists, or the preview is produced by another query.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unused-entities")].
do := [project_delete_unused()].
expect := [impact_preview_before_first_removal == true, preview_query == "qry:dep.impact"].
```

### REQ-PER-152 — Unused entities
- **Statement:** The unused set is exactly the entities not reachable by hard edges from the roots; `keep` makes a root; transitive uses count only through used holders.
- **Priority:** must

#### AC-PER-152.1 — Unused equals the reference
- **Criterion:** For 5,000 generated projects with roots of every kind, `qry:dep.unused` equals the reference unreachable set, an asset placed only in an unused scene is unused, and setting `keep` on that scene removes the asset from the result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unused_case, holds(per.unused_set(P) == per.reference_unreachable(P)) & holds(per.keep_makes_root(P))).
evidence := sampled(gen.UnusedCase, 5000).
```

#### AC-PER-152.2 — An entity is unused exactly when no hard chain reaches it
- **Criterion:** For every entity of every generated project, `unused(E)` holds exactly when no chain of hard edges from a root reaches E. Fails when an entity is reported unused while a hard chain from a root reaches it, or reported used when none does.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unused_case, holds(array.all(entities_of(P), E => unused(P, E) == (\+ hard_chain_from_root(P, E))))).
evidence := universal.
```

#### AC-PER-152.3 — An asset placed only in unused scenes is unused
- **Criterion:** For every generated project, an asset placed only in unused scenes is unused, because a placement in an unused scene does not make its asset used. Fails when such an asset is reported used.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unused_case, holds(array.all(assets_placed_only_in_unused_scenes(P), A => unused(P, A)))).
evidence := universal.
```

#### AC-PER-152.4 — An asset used only by an unused variant is unused
- **Criterion:** For every generated project, an asset used only by an unused variant is unused. Fails when such an asset is reported used.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unused_case, holds(array.all(assets_used_only_by_unused_variants(P), A => unused(P, A)))).
evidence := universal.
```

#### AC-PER-152.5 — Unused rows are ordered by kind, document and id
- **Criterion:** `qry:dep.unused` returns its rows ordered by `(kind, document, id)`. Fails when two adjacent rows of a result are out of that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unused_case, holds(entities_of(qry:dep.unused(P)) == array.sorted_by(entities_of(qry:dep.unused(P)), R => order_key(R)))).
evidence := universal.
```

#### AC-PER-152.6 — The unused query on a missing project
- **Criterion:** `qry:dep.unused` given a project that does not exist returns `err:project.not_found`. Fails when the query succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("no-such-project")].
do := [qry_dep_unused(absent_project)].
expect := [result(1) == Err("project.not_found")].
```

#### AC-PER-152.7 — Invalid catalog query parameters
- **Criterion:** `qry:dep.unused` returns `err:catalog.query_invalid` for a `limit` of 0, for a `limit` of 513, and for an `after` that is the id of a kind not in a non-empty `kinds`; it succeeds for a `limit` of 1 and of 512 (ADR-1643 item 29). Fails when any of the three invalid calls succeeds or returns another code, or a valid boundary call is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project", project("P")), "project with one unused asset and one unused scene"].
do := [qry:dep.unused(project("P"), [], [], none(), 0), qry:dep.unused(project("P"), [], [], none(), 513), qry:dep.unused(project("P"), ["Asset"], [], some(id_of("the unused scene")), 10), qry:dep.unused(project("P"), [], [], none(), 1), qry:dep.unused(project("P"), [], [], none(), 512)].
expect := [result(1) == Err("catalog.query_invalid"), result(2) == Err("catalog.query_invalid"), result(3) == Err("catalog.query_invalid"), result_is_ok(4) == true, result_is_ok(5) == true].
```

### REQ-PER-153 — Missing-reference detection
- **Statement:** `qry:dep.missing` lists every reference whose target is absent, by scanning stored reference fields only, with ranked relink candidates; unreadable documents are named, not skipped silently.
- **Priority:** must

#### AC-PER-153.1 — Detection is complete
- **Criterion:** For 2,000 generated projects in which `n` in 1..=20 reference fields of random rows were redirected to absent ids, `qry:dep.missing` returns exactly those `n` references, each with the row and path, and a document made unreadable appears in `unscanned`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, missing_case, holds(per.missing_set(P) == per.injected_missing(P)) & holds(per.unscanned_set(P) == per.unreadable_documents(P))).
evidence := sampled(gen.MissingCase, 2000).
```

#### AC-PER-153.2 — Candidate ranking
- **Criterion:** For a missing asset reference with a same-hash entity, a same-name entity and a same-kind unique entity present, the candidates are ranked `SameContentHash`, `SameNameAndKind`, `SameKindUnique`, and ties inside one rank are ordered by `AnyId`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(per.candidate_ranks(per.fixture_missing_asset()) == [Reason("SameContentHash"), Reason("SameNameAndKind"), Reason("SameKindUnique")]).
evidence := concrete.
```

#### AC-PER-153.3 — Missing rows are ordered by document, holder, row and path
- **Criterion:** `qry:dep.missing` returns its rows ordered by `(document, holder, row, path)`. Fails when two adjacent rows are out of that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, missing_case, holds(missing_rows(qry:dep.missing(P)) == array.sorted_by(missing_rows(qry:dep.missing(P)), R => order_key(R)))).
evidence := universal.
```

#### AC-PER-153.4 — The missing query on a missing project
- **Criterion:** `qry:dep.missing` given a project that does not exist returns `err:project.not_found`. Fails when the query succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("no-such-project")].
do := [qry_dep_missing(absent_project)].
expect := [result(1) == Err("project.not_found")].
```

#### AC-PER-153.5 — Relink candidates have the target kind of the row
- **Criterion:** Relink candidates for a missing reference are limited to entities of the `RefRow` target kind. Fails when a candidate of another kind is listed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, missing_ref_case, holds(array.all(candidates(M), C => target_kind(C) == row_target_kind(M)))).
evidence := universal.
```

#### AC-PER-153.6 — A same-hash candidate ranks before a same-name candidate
- **Criterion:** A candidate with the same content hash as the last known hash of the target ranks before a candidate with the same name and kind. Fails when a same-name-and-kind candidate is listed before a same-hash candidate.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, missing_ref_case, holds(array.all(candidates(M), A => array.all(candidates(M), B => (\+ (reason(A) == SameContentHash() and reason(B) == SameNameAndKind())) or position(M, A) < position(M, B))))).
evidence := universal.
```

#### AC-PER-153.7 — A same-name other-kind candidate ranks after same-name-and-kind
- **Criterion:** A candidate with the same name as the target but another kind accepted by the row ranks after a candidate with the same name and kind. Fails when the other-kind candidate is listed before the same-name-and-kind candidate.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, missing_ref_case, holds(array.all(candidates(M), A => array.all(candidates(M), B => (\+ (reason(A) == SameNameAndKind() and reason(B) == SameNameOtherKind())) or position(M, A) < position(M, B))))).
evidence := universal.
```

#### AC-PER-153.8 — Ties inside one rank are ordered by AnyId
- **Criterion:** Candidates that tie inside one rank are ordered by `AnyId`. Fails when tied candidates are listed out of `AnyId` order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-candidates-tied-in-one-rank")].
do := [qry_dep_missing(project)].
expect := [candidates_order == sorted_by_any_id(tied_candidates)].
```

#### AC-PER-153.9 — The last known hash is the one the Referrers rounds record
- **Criterion:** For a row that stores a hash, the last known hash of the target is the hash that the `Referrers` rounds record. Fails when the last known hash differs from the recorded hash of such a row.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, missing_ref_case, holds(row_stores_hash(M)) => holds(last_known_hash(M) == referrers_recorded_hash(M))).
evidence := universal.
```

#### AC-PER-153.10 — The Missing tab offers the Repair dialog

- **Criterion:** Opening the Missing tab of `ui:panel.dependencies` in a project with a missing reference offers the Repair dialog for repairing the missing references. Fails when the Repair dialog is not offered on the Missing tab.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with one missing reference"), panel("ui:panel.dependencies")].
do := [click_tab("ui:panel.dependencies", "Missing")].
expect := [repair_dialog_offered == true].
```

### REQ-PER-154 — Repair is exact, atomic and undoable
- **Statement:** `cmd:dep.repair` rewrites only the named fields, validates the result with the ordinary decoder, commits all documents in one revision, refuses stale plans, and is undone as one step.
- **Priority:** must

#### AC-PER-154.1 — Only the named fields change
- **Criterion:** For 2,000 generated repairs of 1..=50 entries, every stored byte of every repaired document outside the named fields is identical before and after, every repaired document decodes, and the missing set after equals the set before minus the repaired entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, repair_case, holds(per.bytes_outside_named_fields_equal(R)) & holds(per.repaired_documents_decode(R)) & holds(per.missing_after(R) == per.missing_before_minus_repaired(R))).
evidence := sampled(gen.RepairCase, 2000).
```

#### AC-PER-154.2 — Stale plan and atomicity
- **Criterion:** A repair whose `expected_plan` differs from the current missing set returns `err:dep.plan_stale` and writes nothing; a repair with a `RemoveHolder` entry whose held content changed after the plan was made returns `err:dep.plan_stale` and writes nothing; a `RemoveHolder` repair whose `confirm_lose` differs from the dry-run count returns `err:destructive.confirm_mismatch` and writes nothing; a crash at any byte of the repair batch leaves all documents repaired or none, and one `history.undo` restores every repaired document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_missing_references(3)].
do := [repair_with_stale_plan(), repair_with_crash_injection_every_byte(), repair_then_undo()].
expect := [error_code(1) == "dep.plan_stale", store_unchanged_after(1), all_or_none_after_each_crash_point(2), documents_restored_after(3)].
```

#### AC-PER-154.3 — A repair payload above 4096 entries is refused with dep.too_large
- **Criterion:** A `cmd:dep.repair` payload with more than 4096 `RepairEntry` values is refused with `err:dep.too_large`. Fails when the command accepts such a payload, or returns another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, repair_payload, holds(array.len(entries(R)) > 4096) => holds(cmd:dep.repair(R) == Err("dep.too_large"))).
evidence := universal.
```

#### AC-PER-154.4 — confirm_lose is required exactly for RemoveHolder entries
- **Criterion:** `confirm_lose` is required exactly when a repair payload has an entry whose action is `RemoveHolder`. Fails when a payload requires `confirm_lose` without a `RemoveHolder` entry, or has a `RemoveHolder` entry without requiring it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, repair_payload, holds(confirm_lose_required(R) == array.any(entries(R), E => action(E) == RemoveHolder()))).
evidence := universal.
```

#### AC-PER-154.5 — A confirm_lose that differs from the dry-run count is refused
- **Criterion:** A `RemoveHolder` repair whose `confirm_lose` differs from the dry-run count for the same plan is refused with `err:destructive.confirm_mismatch`. Fails when the repair runs with a differing count, or the refusal carries another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("removed-holder-plan-with-dry-run")].
do := [dry_run_count(repair), repair_with_confirm_lose_differing_from_dry_run()].
expect := [result(2) == Err("destructive.confirm_mismatch")].
```

#### AC-PER-154.6 — cmd:dep.repair on a missing project
- **Criterion:** `cmd:dep.repair` given a project that does not exist is refused with `err:project.not_found` at the project gate. Fails when the command runs, or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("no-such-project")].
do := [cmd_dep_repair(absent_project_payload)].
expect := [result(1) == Err("project.not_found")].
```

#### AC-PER-154.7 — A repair action not allowed by its row is refused
- **Criterion:** A repair entry whose action its row does not allow is refused with `err:dep.repair_invalid`. Fails when the entry is accepted, or the refusal carries another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-entry-action-not-allowed-by-row")].
do := [cmd_dep_repair(payload)].
expect := [result(1) == Err("dep.repair_invalid")].
```

#### AC-PER-154.8 — An oversize repair payload is refused
- **Criterion:** A repair payload above the per-payload entry limit is refused with `err:dep.too_large`. Fails when the payload is accepted, or is refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-payload-above-entry-limit")].
do := [cmd_dep_repair(payload)].
expect := [result(1) == Err("dep.too_large")].
```

#### AC-PER-154.9 — Repair on a degraded project is refused
- **Criterion:** `cmd:dep.repair` on a degraded project is refused with `err:project.degraded`. Fails when the repair runs on the degraded project, or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("degraded-project-with-missing-references")].
do := [cmd_dep_repair(payload)].
expect := [result(1) == Err("project.degraded")].
```

#### AC-PER-154.10 — A repair batch above the store limit is refused
- **Criterion:** A repair batch that exceeds the store batch limit is refused with `err:store.batch_too_large`. Fails when the batch is written, or is refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-batch-above-store-batch-limit")].
do := [cmd_dep_repair(all_entries)].
expect := [result(1) == Err("store.batch_too_large")].
```

#### AC-PER-154.11 — A repair is one revision moving every repaired document
- **Criterion:** A committed repair is one revision that moves every repaired document. Fails when the repaired documents are moved by more than one revision, or a document that was not repaired is moved.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-missing-references-in-two-documents")].
do := [cmd_dep_repair(all_entries)].
expect := [revisions_created == 1, documents_moved_by_revision == repaired_documents].
```

#### AC-PER-154.12 — One undo restores every repaired document, removed holders and held content
- **Criterion:** One `history.undo` of any repaired document restores all repaired documents, including every holder the repair removed and the content that holder held. Fails when a repaired document, a removed holder or its held content stays changed after the undo.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-with-removed-holder")].
do := [cmd_dep_repair(all_entries), history_undo(first_repaired_document)].
expect := [all_repaired_documents_restored == true, removed_holders_restored == true, held_content_restored == true].
```

#### AC-PER-154.13 — The repair revision is a Transaction labelled repair
- **Criterion:** The revision created by a committed repair has kind `Transaction` and label `repair`. Fails when the revision kind or the label differs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, repair_result, holds(revision_kind(revision_of(R)) == Transaction() and revision_label(revision_of(R)) == "repair")).
evidence := universal.
```

#### AC-PER-154.14 — A RemoveHolder entry triggers the destructive guard
- **Criterion:** A repair payload with an entry whose action is `RemoveHolder` is subject to the destructive guard of `architecture/derived-content.md` section 6.7. Fails when such a payload is executed without the destructive guard applying.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, repair_payload, holds(array.any(entries(R), E => action(E) == RemoveHolder())) => holds(destructive_guard_applies(R))).
evidence := universal.
```

#### AC-PER-154.15 — The dry run reports counts by kind and ids in ascending order
- **Criterion:** The dry run of a `RemoveHolder` repair reports counts by kind (holders, held items) and the ids in ascending order. Fails when the counts for a kind are missing, or an id list is not in ascending order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-plan-with-removed-holder")].
do := [dry_run(repair)].
expect := [count_for_kind("holders") == holders_removed_by(repair), count_for_kind("held_items") == held_items_removed_by(repair), listed_ids_ascending == true].
```

#### AC-PER-154.16 — The CLI runs the repair as the command specifies
- **Criterion:** The CLI `eidovra dep repair` performs the repair as `cmd:dep.repair` specifies. Fails when the CLI outcome differs from the outcome of the command on the same payload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-missing-references")].
do := [cli_dep_repair(payload), cmd_dep_repair(payload)].
expect := [outcome_of(result(1)) == outcome_of(result(2))].
```

#### AC-PER-154.17 — The MCP tool runs the repair as the command specifies
- **Criterion:** The MCP tool `dep_repair` performs the repair as `cmd:dep.repair` specifies. Fails when the MCP outcome differs from the outcome of the command on the same payload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-missing-references")].
do := [mcp_dep_repair(payload), cmd_dep_repair(payload)].
expect := [outcome_of(result(1)) == outcome_of(result(2))].
```

#### AC-PER-154.18 — The project and the revision are committed in one batch
- **Criterion:** A committed repair writes the project and the revision in one batch. Fails when the project and the revision are written in separate batches.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-missing-references-in-two-documents")].
do := [cmd_dep_repair(all_entries)].
expect := [project_and_revision_in_one_batch == true].
```

#### AC-PER-154.19 — expected_plan is the hash of entries, missing set and removed content
- **Criterion:** `expected_plan` is the hash of the plan computed over every repair entry, over the missing set of `qry:dep.missing` for the entries' documents, and over each removed holder's `ContentHash` with the hashes of the content it holds. Fails when the expected plan hashes any other set of values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, repair_preview, holds(expected_plan(P) == plan_hash(repair_entries(P), missing_set_for_documents(P), removed_holder_content_hashes(P)))).
evidence := universal.
```

#### AC-PER-154.20 — A plan made before held content changed is stale
- **Criterion:** A repair whose `RemoveHolder` would remove held content that changed after the preview is refused with `err:dep.plan_stale`. Fails when the repair runs on a stale plan, or the refusal carries another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("repair-plan-previewed")].
do := [change_held_content_of_removed_holder(), cmd_dep_repair(previewed_plan)].
expect := [result(2) == Err("dep.plan_stale")].
```

#### AC-PER-154.21 — A Clear on a required reference is refused
- **Criterion:** A `Clear` action on a required reference returns `err:dep.repair_invalid` with `details.index` set to the index of that entry. Fails when the command accepts the action, or returns another code or another index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, repair_entry_case, holds(action(E) == Clear() and reference_required(E)) => holds(cmd:dep.repair(payload_of(E)) == Err("dep.repair_invalid") and details_index(cmd:dep.repair(payload_of(E))) == index_of(E))).
evidence := universal.
```

#### AC-PER-154.22 — A Relink to a wrong kind or a missing entity is refused
- **Criterion:** A `Relink` action to an entity of the wrong kind, or to an entity that does not exist, returns `err:dep.repair_invalid` with `details.index` set to the index of that entry. Fails when the command accepts the action, or returns another code or another index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, repair_entry_case, holds(is_relink(E) and (\+ relink_target_valid(E))) => holds(cmd:dep.repair(payload_of(E)) == Err("dep.repair_invalid") and details_index(cmd:dep.repair(payload_of(E))) == index_of(E))).
evidence := universal.
```

#### AC-PER-154.23 — RemoveHolder on a non-Cascade row is refused
- **Criterion:** A `RemoveHolder` action on a row that is not `Cascade` returns `err:dep.repair_invalid` with `details.index` set to the index of that entry. Fails when the command accepts the action, or returns another code or another index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, repair_entry_case, holds(is_remove_holder(E) and (\+ row_policy_is_cascade(E))) => holds(cmd:dep.repair(payload_of(E)) == Err("dep.repair_invalid") and details_index(cmd:dep.repair(payload_of(E))) == index_of(E))).
evidence := universal.
```

#### AC-PER-154.24 — Placeholder for a kind with no default is refused
- **Criterion:** A `Placeholder` action for a kind with no default value returns `err:dep.repair_invalid` with `details.index` set to the index of that entry. Fails when the command accepts the action, or returns another code or another index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, repair_entry_case, holds(is_placeholder(E) and (\+ kind_has_default_value(E))) => holds(cmd:dep.repair(payload_of(E)) == Err("dep.repair_invalid") and details_index(cmd:dep.repair(payload_of(E))) == index_of(E))).
evidence := universal.
```

#### AC-PER-154.25 — A repair may leave another missing reference in the document
- **Criterion:** A repair that leaves another missing reference in the same document is accepted, and `qry:dep.missing` reports the remainder. Fails when the repair is refused, or the remainder is not reported by `qry:dep.missing`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-with-two-missing-references")].
do := [cmd_dep_repair(repair_first_reference_only), qry_dep_missing(project)].
expect := [field(result(1), "applied") == 1, missing_rows_after_repair == [second_reference]].
```

#### AC-PER-154.26 — A repair deletes nothing that its entries did not name
- **Criterion:** A repair deletes nothing that its entries did not name: an unrepaired reference stays in place. Fails when an entity that no entry names is deleted, or an unrepaired reference is removed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-missing-references-in-two-documents")].
do := [cmd_dep_repair(entries_for_first_reference)].
expect := [deleted_entities_not_named == [], unrepaired_reference_present == true].
```

#### AC-PER-154.27 — A document with an unrepaired reference stays unopenable
- **Criterion:** While a document still has a missing reference after a repair, the document stays unopenable and the unrepaired reference is left in place; once every missing reference is repaired, it opens. Fails when the document opens with a missing reference still present, or the unrepaired reference is not left in place, or the document does not open after its last missing reference is repaired.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-with-two-missing-references")].
do := [cmd_dep_repair(repair_first_reference_only), open_document(document), cmd_dep_repair(repair_remaining_reference), open_document(document)].
expect := [error_code(2) == "validate.reference_dangling", missing_references_of_document_after(1) == 1, document_openable_after(4) == true].
```

### REQ-PER-155 — Dependency graph bounds
- **Statement:** The graph of a project of 100,000 entities and 1,000,000 edges is queried within bounded time and memory, loading only the documents involved.
- **Priority:** should

#### AC-PER-155.1 — Query budgets
- **Criterion:** On WL-DEP-L, a transitive `qry:dep.graph` of one asset returns within 200 ms at the 95th percentile of 50 queries with edge lists cached, and the cached edge lists occupy at most 128 MiB.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DEP-L".
hardware := "HW-A".
percentile := 95.
threshold := 200.
runs := 50.
```

## 6. Errors

The errors of this file (`err:dep.unknown_target`, `err:dep.too_large`, `err:dep.plan_stale`, `err:dep.repair_invalid`) are defined once in `architecture/derived-content.md` §8 (the error table of namespace `dep`). `err:dep.too_large` also covers a result or an entry count above `limit.per_impact_entities_max` and `limit.per_repair_entries_max` (details `field`, `limit`, `observed`).

## 7. Tests

### TEST-PER-150 — Graph query suite
- **Verifies:** AC-PER-150.1, AC-PER-150.2, AC-PER-155.1
- **Method:** property tests against a reference graph implementation; the performance regression on the stated workload.

### TEST-PER-151 — Impact suite
- **Verifies:** AC-PER-151.1, AC-PER-151.2
- **Method:** property test comparing the report with executed commands; integration test at the limit boundary.

### TEST-PER-152 — Unused suite
- **Verifies:** AC-PER-152.1
- **Method:** property test against the reference reachability.

### TEST-PER-153 — Missing and repair suite
- **Verifies:** AC-PER-153.1, AC-PER-153.2, AC-PER-154.1, AC-PER-154.2, AC-PER-153.10
- **Method:** property tests of detection and repair over generated projects with injected damage; crash injection for atomicity.

### TEST-PER-602 — Scripted graph, impact, unused, missing and repair runs
- **Verifies:** AC-PER-606.1, AC-PER-606.2, AC-PER-606.3, AC-PER-151.3, AC-PER-151.4, AC-PER-152.6, AC-PER-152.7, AC-PER-153.4, AC-PER-153.8, AC-PER-154.5, AC-PER-154.6, AC-PER-154.7, AC-PER-154.8, AC-PER-154.9, AC-PER-154.10, AC-PER-154.11, AC-PER-154.12, AC-PER-154.15, AC-PER-154.16, AC-PER-154.17, AC-PER-154.18, AC-PER-154.20, AC-PER-154.25, AC-PER-154.26, AC-PER-154.27
- **Method:** integration

### TEST-PER-603 — Formal graph, unused, missing and repair rules
- **Verifies:** AC-PER-150.3, AC-PER-150.4, AC-PER-152.2, AC-PER-152.3, AC-PER-152.4, AC-PER-152.5, AC-PER-153.3, AC-PER-153.5, AC-PER-153.6, AC-PER-153.7, AC-PER-153.9, AC-PER-154.3, AC-PER-154.4, AC-PER-154.13, AC-PER-154.14, AC-PER-154.19, AC-PER-154.21, AC-PER-154.22, AC-PER-154.23, AC-PER-154.24
- **Method:** property

