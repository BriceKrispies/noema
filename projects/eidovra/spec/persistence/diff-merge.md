# Diff, render comparison and three-way merge

Owner: PER. Contract basis: contracts §15 (revisions and branches; merge surfaces conflicts), §9.1 (`qry:revision.diff`,
`revision.compare`), §13 (the canonical renderer is authoritative for every compared image). Model: `revisions-branches.md`.
Commands: `commands-history-revision-branch.md` §2 (`revision.compare`), §3 (`branch.merge`) and §5 (`qry:revision.diff`).
Decisions: ADR-0856 (merge), ADR-0863 (inputs must be loaded), ADR-0864 (per-document heads).

## 1. Diff

`qry:revision.diff { document, from, to, key }` returns the changes between two revisions of one document. `from` may be
`null`, meaning the empty document. Both revisions and their document values must be in the `RevisionIndex`
(`revision.load`), otherwise `err:revision.not_loaded`. The query reads only that index; it performs no store read. [checks: PC-C3-109, AC-PER-080.2, AC-PER-080.3]

```rust
pub struct DiffItem {
    pub key: DiffKey,                 // identifies the changed node (§1.1)
    pub change: DiffChange,
}

pub enum DiffChange {
    Added { after: ValueSummary },
    Removed { before: ValueSummary },
    Modified { before: ValueSummary, after: ValueSummary, fields: Vec<FieldPath> },
}

/// The node's kind and its content hash. Owned by PER.
pub struct ValueSummary { pub kind: NodeKind, pub hash: ContentHash }   // NodeKind is DATA's node kind enum

/// A field path inside a node: a sequence of field names and typed ids (DATA). Owned by PER.
pub struct FieldPath(pub Vec<PathSegment>);
pub enum PathSegment { Field(SmolStr), Id(SmolStr), Key(OverrideEntryKey) }   // Id holds the id text form; Key is EDIT's composite entry key (ADR-0509)

/// Field-level detail returned for one key: the field path and its before and after summaries.
pub struct FieldDiff { pub path: FieldPath, pub before: Option<ValueSummary>, pub after: Option<ValueSummary> }
```

`ValueSummary` is the node's kind and its content hash. Field-level detail is computed on demand by the same query
with `key` set (a second call); it is not returned in bulk, so that a diff of a large document stays bounded by
`DIFF_ITEMS_MAX` = 10,000 items (`err:revision.diff_too_large` above it). [checks: PC-C3-110, PC-C3-111, AC-PER-080.4]

### 1.1 DiffKey

A `DiffKey` is the stable path of a node in the document value: a sequence of segments, each being a typed id
(`Id<Layer>`, `Id<Frame>`, `Id<Cel>`, and the other typed ids that DATA defines) or a field name. Ids are stable across
revisions (DATA REQ-DATA-004), so a key names the same entity in both revisions even when its position changed. Positions
(order in a list) are compared as `Modified` with a `fields` entry for the ordering field; a pure reorder is a
`Modified` on the parent.

**Composite entry segment.** An override entry is identified by `OverrideEntryKey { replica: ReplicaId, counter: u64 }`
(EDIT `editor/non-destructive/model.md` §3, ADR-0509). A `DiffKey` therefore accepts `PathSegment::Key(OverrideEntryKey)`
as a segment, so the entry path of EDIT's merge rule is `[Field("overrides"), Id(layer), Field("entries"), Key(entry)]`
(`editor/non-destructive/merge.md` §1).

- **Text form.** `entry:<replica>.<counter>`, with both numbers in decimal and `<replica>` the `get()` value of the
  `ReplicaId` (DATA `identity.md`). The text form appears in `MergeConflict::path` (§5) as one path component.
- **Canonical encoding.** The segment is the variant tag of `PathSegment` (variant index 2) followed by the two fields
  in declaration order, `replica` then `counter`, each encoded as a `u64`-class value under DATA `serialization.md` §6.
- **Ordering.** `PathSegment` orders by variant first (`Field` < `Id` < `Key`, the declaration order), then by value; a
  `Key` segment orders by the derived lexicographic order of `OverrideEntryKey` (replica first, then counter, ADR-0509).
  `DiffKey` is the lexicographic order over its segments, so the entries of one layer sort by replica and then counter.
- **Merge of entries.** Entries under one layer are keyed children of the layer's `entries` container and are merged by
  key with the table of §3, applied per key. The layer-level rules of EDIT (`editor/non-destructive/merge.md` §2) apply on
  top: a difference on both sides is a conflict (`BothModified` or `BothAdded`), and a pixel-uniqueness conflict is a
  conflict at the entry path. Entries have no ordering field, so the ordering rule of §3 does not apply to them; their
  application order is key order (ADR-0509).

### REQ-PER-080 — Diff reports every changed node once

- **Statement:** For two revisions, the diff lists each node whose content hash differs exactly once, with the key that names it, and lists no node whose hash is equal.
- **Priority:** must

#### AC-PER-080.1 — Diff completeness

- **Criterion:** For 2,000 generated pairs of document states, applying the diff items to the `from` state yields a state whose hash equals the `to` state's hash, and no unchanged node appears, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Pr, document_state_pair,
        holds(object_hash(apply_diff(from(Pr), diff_items(Pr))) == object_hash(to(Pr)))
        & all(I, diff_item,
            holds(array.any(diff_items(Pr), Same(I)))
            => holds(node_hash_before(Pr, I) \== node_hash_after(Pr, I)))).
evidence := sampled(gen.DocumentStatePair, 2000).
```

#### AC-PER-080.2 — A diff from null is the diff from the empty document
- **Criterion:** For every generated revision `R`, `qry:revision.diff` with `from` null returns the same items as the diff of the empty document against the revision `to`. Fails when the result differs from the diff against the empty document.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, revision_case, holds(qry:revision.diff(document_of(R), None(), to_revision(R)) == diff_against_empty_document(to_revision(R)))).
evidence := universal.
```

#### AC-PER-080.3 — The diff reads only the revision index
- **Criterion:** The diff query reads only the `RevisionIndex`: it performs no store read. Fails when any store read happens during a `qry:revision.diff` call whose two revisions are loaded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("revisions-loaded-in-revision-index")].
do := [qry_revision_diff(document, from, to, null)].
expect := [store_reads_during_query == 0].
```

#### AC-PER-080.4 — Field-level detail is never returned in bulk
- **Criterion:** A `qry:revision.diff` call with `key` null over more than 10,000 items returns `err:revision.diff_too_large`, and field-level detail is returned only by a call with `key` set, never in the bulk result. Fails when the call with more than 10,000 items succeeds, or the bulk result carries field-level detail.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-above-diff-items-limit")].
do := [qry_revision_diff(document, from, to, null), qry_revision_diff(document, from, to, changed_node)].
expect := [result(1) == Err("revision.diff_too_large"), field_diffs_in_bulk_result == 0].
```

#### AC-PER-080.5 — The key null and key set results have their own value kinds
- **Criterion:** With `key` null the diff lists `DiffItem` values, and with `key` set it returns the `FieldDiff` values of that node. Fails when the null-key result holds field-level values, or the set-key result holds `DiffItem` values.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-revisions-with-one-modified-node")].
do := [qry_revision_diff(document, from, to, null), qry_revision_diff(document, from, to, modified_node)].
expect := [items_are_diff_items(1) == true, fields_are_field_diffs(2) == true].
```

### qry:revision.diff — Diff between two revisions of a document

- **Satisfies:** REQ-PER-080
- **Gating:** REQ-PER-080, REQ-PER-109
- **Limits:** limit.per_diff_items_max
- **Parameters:** `{ document: Id<Document>, from: Option<RevisionId>, to: RevisionId, key: Option<DiffKey> }`. With `key` null, the result
  lists `DiffItem` values; with `key` set, it returns the field-level `FieldDiff` values of that node.
- **Result:** `{ items: [DiffItem] }` or `{ fields: [FieldDiff] }`.
- **Errors:** `err:document.not_found`, `err:revision.not_found`, `err:revision.not_loaded` (details `missing`),
  `err:revision.diff_too_large`, `err:branch.document_mismatch`.
[checks: PC-C3-112, PC-C3-113, PC-C3-114, PC-C3-115, PC-C3-116, PC-C3-117, PC-C3-118, PC-C3-119, PC-C3-120, PC-C3-121, AC-PER-080.5]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-080` |
| 2 | `(\+ revision_known(State, From, Document)) or (\+ revision_known(State, To, Document))` | `err:revision.not_found` | `REQ-PER-109` |
| 3 | `(\+ revision_loaded(State, From)) or (\+ revision_loaded(State, To))` | `err:revision.not_loaded` | `REQ-PER-109` |
| 4 | `Key == null and diff.item_count(State, Document, From, To) > limit.per_diff_items_max` | `err:revision.diff_too_large` | `REQ-PER-080` |
| 5 | `revision_of_other_document(State, Document, From) or revision_of_other_document(State, Document, To)` | `err:branch.document_mismatch` | `REQ-PER-080` |
| 6 | `true` | `ok(diff.result(State, Document, From, To, Key))` | `REQ-PER-080` |

The rows follow the order of the `Errors` field (rule 7 of `commands-project-document.md` section 1). `document_exists(S, D)` is as in `commands-document-activate-revert.md`. `revision_known(S, R, D)` holds when `R` is `null`, the empty document, or a revision of a branch of `D` in the history of the store. `err:revision.not_found` is returned for an id that is not a revision of the document's history in the store (or, for `From` or `To`, of `D`); `err:revision.not_loaded` for a known revision that is not resident. `err:branch.document_mismatch` is returned when `From` or `To` belongs to a branch of another document. `revision_loaded(S, R)` holds when `R` is `null` or its revision and document value are in the `RevisionIndex` (`revision.load`). `revision_of_other_document(S, D, R)` holds when `R` is not `null` and its branch belongs to a document other than `D`. `diff.item_count(S, D, F, T)` is the number of `DiffItem` values of section 1 for the diff of `F` and `T`. `diff.result(S, D, F, T, K)` is the `{ items }` of section 1 when `K` is `null`, and the `{ fields }` of the node `K` otherwise. The guard of row 4 applies only to the item list, because field-level detail is not returned in bulk.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.per_diff_items_max` | `10000` | items | `REQ-PER-080` |
[checks: PC-C3-122]

## 2. Merge inputs

`branch.merge { document, source, target, message }` merges the state of `source` into `target`. [checks: PC-C3-123]

- **Ours** = the document value at `head(target)`; **theirs** = the document value at `head(source)`; both must be resident
  (`branch.load`); a merge whose `source` or `target` head is not resident is refused with `err:branch.not_resident` and changes nothing (row 6 of the decision table of `cmd:branch.merge`, ADR-1643 item 30). [checks: AC-PER-607.1] The registries of the two heads must agree, otherwise `err:branch.scope_diverged`: the project scope, the
  document list and every branch definition that a revision of the source's history since the base names (in `moved` or as a
  merge input) must be equal in both heads. `id_counters` are not compared, because each counter is per replica and only grows:
  the merged root keeps the target's registry with every `id_counters[r]` raised to the larger value of the two heads, so no id
  allocated on either side can be allocated again (ADR-1603 item 10; amended for WG-6871, where a shared branch advances
  `id_counters` and adds branch definitions with almost every command, so the former equality rule refused every merge of a
  private or agent branch).
- **Base** = the set of minimal common ancestors of `head(source)` and `head(target)` (§2.1). The base document value is
  the document value of that revision, which must be in the `RevisionIndex`; a missing revision is
  `err:branch.history_not_loaded` with the missing references as details, and the boundary loads them and retries.
- The ancestry walks run over loaded revisions only, bounded by `DAG_WALK_MAX` = 4,096 (`err:branch.history_too_deep`); they
  are pure bounded work run inline in `transition` (contracts §14, rulings R2.8). The three merge inputs (ours, theirs,
  base) are recorded as the `inputs` of the `Merge` revision (ADR-0868), and replay reads them as loaded entries without walking
  (`replay-determinism.md` §3, step 4).
[checks: AC-PER-607.2, AC-PER-607.3, AC-PER-607.4, AC-PER-607.5, AC-PER-607.6]

### 2.1 Minimal common ancestors

`A(h)` is the set of revisions reachable from `h` through `parents`, including `h`. The common set is
`C = A(head(target)) ∩ A(head(source))`. A member of `C` is **minimal** when no other member of `C` has it as an
ancestor. The walk computes `C` by a breadth-first traversal of both heads that stops at revisions already in `C`.

- Exactly one minimal ancestor: it is the base.
- No common ancestor: the base is the empty document (a merge of two unrelated histories, which version 1 allows only
  when both sides are baselines of the same project; otherwise `err:branch.merge_ambiguous_base`).
- Two or more minimal ancestors (a criss-cross history, which agent merges produce): refused with
  `err:branch.merge_ambiguous_base`, listing the minimal ancestors as details. No recursive base construction exists in
  version 1; the user merges the one side into a new branch first.
[checks: PC-C3-124, AC-PER-084.2, AC-PER-084.3, AC-PER-084.4]

### REQ-PER-607 — Merge inputs are loaded, registry-compatible and recorded
- **Statement:** A merge takes its three inputs only from loaded revisions, refuses diverged registries and ancestry walks beyond `DAG_WALK_MAX`, reports missing history for the boundary to load, and records its inputs so that replay reads them without walking.
- **Priority:** must

#### AC-PER-607.1 — Refusal code when a head is not resident
- **Criterion:** `cmd:branch.merge` of two branches of one open document, where the head of `source` is not resident, returns `err:branch.not_resident`, and so does one where the head of `target` is not resident; in both cases the state is unchanged (ADR-1643 item 30). Fails when the merge proceeds, returns another code, or changes state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project", project("P")), "document D open with branches main and feature, the head of feature not resident", "document E open with branches main and feature, the head of main not resident"].
do := [cmd:branch.merge(document("D"), source("feature"), target("main"), "m"), cmd:branch.merge(document("E"), source("feature"), target("main"), "m")].
expect := [result(1) == Err("branch.not_resident"), result(2) == Err("branch.not_resident"), at(2, state) == at(0, state)].
```

#### AC-PER-607.2 — Diverged registries are refused with scope_diverged
- **Criterion:** When the registries of the two heads differ in project scope, document list or a branch definition named by the source history since the base, `branch.merge` returns `err:branch.scope_diverged`. Fails when a diverged pair merges, or another error code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-heads-with-diverged-project-scope"), fixture("two-heads-with-diverged-document-list"), fixture("two-heads-with-diverged-source-branch-definition")].
do := [cmd_branch_merge(source_1, target_1), cmd_branch_merge(source_2, target_2), cmd_branch_merge(source_3, target_3)].
expect := [result(1) == Err("branch.scope_diverged"), result(2) == Err("branch.scope_diverged"), result(3) == Err("branch.scope_diverged")].
```

#### AC-PER-607.3 — The merged registry keeps the target and the larger counters
- **Criterion:** After a successful merge the merged root keeps the target registry, and each `id_counters[r]` is the larger of the two heads' values for that replica. Fails when the merged registry differs from the target registry, or some counter is not the larger of the two.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, successful_merge, holds(merged_registry(M) == registry_of(target(M))) & holds(array.all(replicas_of(M), R => id_counter(merged_root(M), R) == (id_counter(target(M), R) =< id_counter(source(M), R) -> id_counter(source(M), R) ; id_counter(target(M), R))))).
evidence := universal.
```

#### AC-PER-607.4 — A missing base revision is reported for the boundary to load
- **Criterion:** When the base document value's revision is not loaded, `branch.merge` returns `err:branch.history_not_loaded` with the missing references as details, and the merge succeeds when retried after the boundary loads them. Fails when the merge proceeds without the base, the details omit the missing references, or the retry fails with that code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("merge-with-unloaded-base-revision")].
do := [cmd_branch_merge(source, target), boundary_loads_missing_references(), cmd_branch_merge(source, target)].
expect := [result(1) == Err("branch.history_not_loaded"), details_missing_references(1) == missing_references_of_base(), result(3) \== Err("branch.history_not_loaded")].
```

#### AC-PER-607.5 — Ancestry walks are bounded by DAG_WALK_MAX
- **Criterion:** Every ancestry walk for a merge is bounded by `DAG_WALK_MAX` = 4,096 revisions, and a walk that would visit more is refused with `err:branch.history_too_deep`. Fails when a walk visiting more than 4,096 revisions is not refused with that code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, ancestry_walk, holds(walk_visited_count(W) > limit.per_dag_walk_max) => holds(walk_result(W) == Err("branch.history_too_deep"))).
evidence := universal.
```

#### AC-PER-607.6 — A merge revision records its inputs and replay does not walk
- **Criterion:** A `Merge` revision records ours, theirs and base as its `inputs`, and replaying it reads those loaded entries without walking the history. Fails when the recorded inputs differ from head(target), head(source) and base, or replay walks an ancestry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("merge-revision-with-three-inputs")].
do := [replay_revision(merge_revision)].
expect := [inputs_of_merge_revision == [head_target, head_source, base], ancestry_walks_during_replay == 0].
```

## 3. Merge algorithm

Merging is performed on the three document values (base, ours, theirs), node by node, with keys from §1.1. The table
below is complete over the presence of a key on each side. "`o` = `t`" is equal object hash; "`b`" is the base value. [checks: AC-PER-081.2, AC-PER-083.2]

| base | ours | theirs | result |
|---|---|---|---|
| absent | absent | absent | not in the union; no row |
| absent | `o` | absent | `o` (added on ours) |
| absent | absent | `t` | `t` (added on theirs) |
| absent | `o` | `o` | `o` (added identically) |
| absent | `o` | `t`, `o != t` | **conflict** `BothAdded` |
| `b` | `b` | `b` | `b` |
| `b` | `o` | `b` | `o` (only ours changed) |
| `b` | `b` | `t` | `t` (only theirs changed) |
| `b` | `o` | `o` | `o` (both changed identically) |
| `b` | `o` | `t`, `o != t`, both `!= b` | **conflict** `BothModified` |
| `b` | absent | absent | absent (both removed) |
| `b` | absent | `b` | absent (removed on ours, theirs unchanged) |
| `b` | `b` | absent | absent (removed on theirs, ours unchanged) |
| `b` | absent | `t`, `t != b` | **conflict** `ModifiedRemoved` (removed on ours, modified on theirs) |
| `b` | `o`, `o != b` | absent | **conflict** `ModifiedRemoved` (modified on ours, removed on theirs) |
[checks: AC-PER-083.3, AC-PER-083.4, AC-PER-083.5, AC-PER-083.6, AC-PER-082.3, AC-PER-083.7, AC-PER-083.8, AC-PER-083.9, AC-PER-083.10, AC-PER-082.4, AC-PER-083.11, AC-PER-083.12, AC-PER-083.13, AC-PER-082.5, AC-PER-082.6]

Every combination of presence and of equal or different values on both sides is one row above. A row that would produce
a value none of the inputs holds does not exist (REQ-PER-083). [checks: PC-C3-125]

**Containers.** A key whose value is a container (a document's sprites, layers, frames, cels, tags, palette entries, and
similar) is merged by its children, recursively, with the rules above applied per child key. A container deleted on one
side and edited on the other is a `ModifiedRemoved` conflict at the container key; a container deleted on one side and
unchanged on the other is removed. A container edited on both sides is not a conflict at its own key: its children are merged by
the table, and the key is never reported as `BothModified`. A conflict is created at a leaf, at a child whose two sides conflict,
or at a container key of the `ModifiedRemoved` kind named in this paragraph, and nowhere else. [checks: AC-PER-083.14, AC-PER-082.7, AC-PER-083.15, AC-PER-082.8, AC-PER-082.9]

**Order.** A list is never merged by position. Each child carries an ordering field (DATA order fields). Children are
ordered by the merged ordering value, with ties broken by source side (base, then ours, then theirs) and then by key. The
merged ordering fields are then renumbered `0, 1, 2, …` in that order, so every merged order value is unique within its
container (REQ-PER-082). Renumbering is the only merged value that no input holds; it is defined by this rule and is
excluded from the provenance check of REQ-PER-083. [checks: AC-PER-082.10, AC-PER-082.11, AC-PER-082.12, AC-PER-083.16]

**Leaf values.** Non-container values are compared by hash. Text fields compare by NFC value; no textual three-way merge
is performed in version 1 (ADR-0856). [checks: PC-C3-126, AC-PER-083.17, AC-PER-083.18]

## 4. Render comparison

`revision.compare { document, from, to, threshold }` renders the document value of `from` (or the empty document) and of
`to` with the canonical renderer (REN `RenderRequest`, one request per view in the document's render bindings, in binding
order), and compares the encoded pixels of each view region by region. It is a job (ARCH `JobRequest`, kind
`RevisionRenderDiff`); its output is a `DerivedArtifact` (kind 19, `DerivationId` = `DERIVATION_REVISION_RENDER_DIFF`,
`dependencies-cache-gc.md` §4). Its result is stored without a base-revision condition (rulings R2.7): the artifact is keyed
by the object hashes of both renders, so a result for superseded revisions is a cache entry that no request matches. [checks: PC-C3-127, PC-C3-128, AC-PER-110.4, AC-PER-110.5]

- A pixel **differs** when any encoded channel differs by more than `threshold` (0 means any difference). Channels are the
  8-bit encoded values of RAS (`contracts.md` §11).
- The view is divided into square regions of `DIFF_REGION_SIZE` = 16 pixels, numbered row-major from the top-left.
- The result body is `RenderDiff { views: Vec<ViewDiff> }` with `ViewDiff { view: ViewSpec, width: u32, height: u32, regions: Vec<RegionDiff> }`
  and `RegionDiff { x: u32, y: u32, differing: u32 }`, listing only regions with `differing > 0`, in row-major order.
  All values are exact integers.
- **Counted work (ADR-1070).** The unit of the job is one pixel of the two canonical renders compared: one pixel index of
  one view, read from both renders. The job's count of a view is therefore `width × height` units of that view, and the
  job steps over the views in binding order and the pixels of each view in row-major order. Each `step` compares at most
  `JOB_STEP_BUDGET_UNITS` = 2^20 units (ADR-1054), and region counters carry across steps. A 1920 × 1080 view is 2,073,600
  units, compared in two steps. The reference input `WL-CAN-VIEW` is evaluated as this job on the pair of renders of
  its view, one render of the `from` revision and one of the `to` revision, each 1920 × 1080; this is the admitted input
  of AC-PERF-045.1 for `RevisionRenderDiff`.
- `RenderDiff` is identical in every run for the same inputs, on every platform, because both renders are canonical
  (`contracts.md` §13) and are the integer post-quantization outputs of the pixel pipeline (ADR-0016), so the counts are
  exact: both renders are the canonical CPU renders (`contracts.md` §13).
- `DIFF_REGIONS_MAX` = 65,536 regions per view; above it the job finishes `Failed` with `err:revision.diff_too_large`, and no `RenderDiff` is stored. The region count is known only after the job has compared the pixels, so the command cannot refuse it before the job starts.
[checks: PC-C3-129, PC-C3-130, PC-C3-131, PC-C3-132, PC-C3-133, AC-PER-110.6, AC-PER-110.7, AC-PER-110.8, AC-PER-609.1, AC-PER-609.2, AC-PER-609.3]

### REQ-PER-110 — Render comparison is exact and deterministic

- **Statement:** The render comparison reports, for each view, exactly the regions whose pixels differ by more than the threshold, with exact integer counts, and the same report for the same inputs in every run.
- **Priority:** must

#### AC-PER-110.1 — Exact regional counts

- **Criterion:** For 500 generated pairs of document values with random pixel edits, the reported `differing` counts equal an independent count over the two canonical renders for every region, and the regions listed are exactly those with a count above zero, in 100% of cases.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, document_value_pair(random_pixel_edits))].
do := [revision_compare(each_pair())].
golden := independent_region_counts(canonical_renders).
tolerance := exact.
expect := [differing_counts == independent_region_counts(canonical_renders), listed_regions == regions_with_count_above_zero()].
```

#### AC-PER-110.2 — Determinism

- **Criterion:** For 200 generated comparisons run twice, on native and wasm32, the serialized `RenderDiff` values are byte-identical, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, comparison), platforms(native, wasm32)].
do := [run_twice()].
expect := [serialized_render_diff(run_1) == serialized_render_diff(run_2), serialized_render_diff(native) == serialized_render_diff(wasm32)].
```

#### AC-PER-110.3 — Error codes

- **Criterion:** For 200 generated comparisons with an unloaded revision, the command returns `err:revision.not_loaded` with no job started; for 200 generated comparisons whose views have more than `DIFF_REGIONS_MAX` regions, the job finishes `Failed` with `err:revision.diff_too_large` and stores no `RenderDiff`; in 100% of cases. `err:revision.diff_too_large` is an asynchronous job outcome (§4), never a synchronous refusal.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, unloaded_comparison,
        holds((\+ revision_loaded(C)))
        => holds(cmd:revision.compare(C) == Err("revision.not_loaded") and jobs_started(C) == 0))
    & all(C, oversized_comparison,
        holds(max_view_regions(C) > limit.per_diff_regions_max)
        => holds(job_outcome(C) == Failed(Err("revision.diff_too_large")) and array.len(render_diffs_stored(C)) == 0))
    & all(C, comparison,
        holds(cmd:revision.compare(C) \== Err("revision.diff_too_large"))).
evidence := [sampled(gen.UnloadedComparison, 200), sampled(gen.OversizedComparison, 200), universal].
```

#### AC-PER-110.4 — One canonical render request per view in binding order
- **Criterion:** For `revision.compare`, one canonical render request is issued per view in render-binding order, for `from` (or the empty document) and for `to`. Fails when a view receives other than one request on either side, or the requests are not in binding order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-with-two-render-bindings")].
do := [revision_compare(document, from, to, threshold)].
expect := [render_requests_per_view_each_side == 1, render_request_order == render_binding_order].
```

#### AC-PER-110.5 — A render comparison is stored without a base-revision condition
- **Criterion:** A render comparison result is stored without a base-revision condition and is keyed by the object hashes of both renders. Fails when the stored result carries a base-revision condition, or its key is not the pair of render object hashes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-render-comparison-inputs")].
do := [revision_compare(document, from, to, threshold)].
expect := [stored_result_has_base_revision_condition == false, stored_key == [hash_of_render_from, hash_of_render_to]].
```

#### AC-PER-110.6 — A pixel differs exactly when a channel differs by more than the threshold
- **Criterion:** A pixel differs exactly when some encoded channel differs from its counterpart by more than the threshold, so a threshold of 0 means any difference. Fails when a pixel pair whose differs-result disagrees with that channel rule.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pixel_pair_threshold, holds(pixel_differs(P) == array.any(channel_pairs(P), C => (channel_a(C) - channel_b(C) > threshold(P)) or (channel_b(C) - channel_a(C) > threshold(P))))).
evidence := universal.
```

#### AC-PER-110.7 — Regions are 16-pixel squares numbered row-major
- **Criterion:** The view is divided into square regions of 16 pixels numbered row-major from the top-left, so pixel `(x, y)` lies in region `(y / 16) * ((width + 15) / 16) + x / 16`. Fails when a pixel lies in a region with another index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, view_pixel, holds(region_index(P) == (pixel_y(P) / 16) * ((view_width(P) + 15) / 16) + pixel_x(P) / 16)).
evidence := universal.
```

#### AC-PER-110.8 — The render diff lists exactly the regions with a positive count, in row-major order
- **Criterion:** The render diff lists exactly the regions whose differing count is above zero, in row-major order. Fails when a listed region has a count of zero, a region with a positive count is not listed, or the listing is not row-major.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, render_diff_case, holds(array.all(listed_regions(R), G => differing(G) > 0) and array.all(regions_with_differing_pixels(R), G => array.any(listed_regions(R), H => H == G)) and is_row_major_sorted(listed_regions(R)))).
evidence := universal.
```

#### AC-PER-110.9 — A render comparison reads no file
- **Criterion:** A render comparison reads no file: it runs the canonical renderer only on values already in the revision index. Fails when any file read happens during `revision.compare`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("revisions-loaded-in-revision-index")].
do := [revision_compare(document, from, to, threshold)].
expect := [file_reads_during_compare == 0].
```

### REQ-PER-609 — Render comparison counts its work in pixel units within the step budget
- **Statement:** A render comparison counts one unit per pixel of each compared view, every job step compares at most `JOB_STEP_BUDGET_UNITS` units, and region counters carry across steps.
- **Priority:** must

#### AC-PER-609.1 — A view counts width times height units
- **Criterion:** The job's count of a view is `width × height` units of that view, one unit per pixel of each canonical render compared. Fails when the counted units of a view differ from its width times its height.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, view_case, holds(job_units_of_view(V) == view_width(V) * view_height(V))).
evidence := universal.
```

#### AC-PER-609.2 — Each job step compares at most the step budget
- **Criterion:** Each job step compares at most `JOB_STEP_BUDGET_UNITS` = 2^20 units. Fails when a step compares more than 2^20 units.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, job_step, holds(step_units(S) =< limit.job_step_budget_units)).
evidence := universal.
```

#### AC-PER-609.3 — Region counters carry across job steps
- **Criterion:** When a view's comparison spans more than one job step, its region counters carry across the steps, so the counts equal those of an uninterrupted comparison. Fails when the counts of a multi-step comparison differ from those of a single uninterrupted comparison.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("view-spanning-two-job-steps")].
do := [revision_compare(document, from, to, threshold)].
expect := [differing_counts_multi_step == differing_counts_single_step].
```

## 5. Conflicts and results

```rust
pub struct MergeConflict {
    pub key: DiffKey,
    pub path: String,                  // human-readable path from the document root (`layer:<id>/cel:<id>/opacity`)
    pub reason: ConflictReason,
    pub base: Option<ValueSummary>,
    pub ours: Option<ValueSummary>,
    pub theirs: Option<ValueSummary>,
}

pub enum ConflictReason { BothModified, BothAdded, ModifiedRemoved }
```

Conflicts are listed in `DiffKey` order. The list is returned in `err:branch.merge_conflict` details `conflicts`. [checks: AC-PER-608.1, AC-PER-608.2]

- **No conflict.** The merged document value is built from the chosen children (§3). The project registries agree (§2), so the
  merged `ProjectRoot` keeps the target's registry with every `id_counters[r]` raised to the larger value of the two heads. The merged `ProjectRoot` is validated with the DATA validators
  (`err:branch.merge_invalid` on failure, with details `issues`). The `Merge` revision is then created on `target` with
  `moved = [target]`, `parents = [head(target), head(source)]`, `inputs = [head(target), head(source), base]` (ADR-0868), the merged root, the `changes`
  against `head(target)`, and `undoable = true`. `source` is not changed. Its head is kept, so the branch can merge again.
- **Conflicts.** No head changes, no revision, no undo entry. The response is `err:branch.merge_conflict` with the list.
  The UI shows the conflicts in the Revision history panel (`ui:panel.revision_history.conflicts`, `frontend/panels/revision-history.md`); the user resolves them by editing `target` (a normal edit) and merging again, or by
  discarding `source` (ADR-1643 item 31).
[checks: PC-C3-134, AC-PER-608.3, AC-PER-608.4, AC-PER-608.5, AC-PER-608.6, AC-PER-608.7, AC-PER-608.10]

### REQ-PER-081 — Merge output is the deterministic three-way result

- **Statement:** For the same base, ours and theirs, the merge produces the same result or the same conflict list, independent of the order in which the branches were created or loaded.
- **Priority:** must

#### AC-PER-081.1 — Determinism

- **Criterion:** For 2,000 generated triples, running the merge twice with the two sides swapped in loading order returns identical merged hashes or identical conflict lists, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, merge_triple,
        holds(merge_outcome(T) == merge_outcome(load_sides_swapped(T)))).
evidence := sampled(gen.MergeTriple, 2000).
```

#### AC-PER-081.2 — A merge is computed node by node
- **Criterion:** A merge is computed node by node over the base, ours and theirs document values, with the keys of section 1.1. Fails when the merge outcome differs from the node-by-node merge of some generated triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, merge_triple, holds(merge_outcome(T) == merge_node_by_node(base(T), ours(T), theirs(T)))).
evidence := universal.
```

### REQ-PER-082 — Conflicts are exactly the rule violations, and merged order keys are unique

- **Statement:** A conflict is reported for a key if and only if the table of §3 marks it as a conflict; a clean merge reports none; and within every merged container the ordering values are unique.
- **Priority:** must

#### AC-PER-082.1 — Conflict set

- **Criterion:** For 5,000 generated triples, the reported conflict keys equal the keys for which the table of §3 gives "conflict" at a leaf or child key, plus the container keys of the `ModifiedRemoved` kind named in §3 (Containers), computed by an independent reference implementation of the table, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, merge_triple,
        holds(conflict_keys(T) == reference_conflict_keys(T))).
evidence := sampled(gen.MergeTriple, 5000).
```

#### AC-PER-082.2 — Unique order values

- **Criterion:** For 5,000 generated clean merges of containers with reorders on both sides, the merged ordering values of every container are a permutation of `0..n-1`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, clean_merge_with_reorders,
        all(Ct, container,
            holds(array.any(containers(merged(M)), Same(Ct)))
            => holds(is_permutation_of_range(ordering_values(merged(M), Ct), array.len(children(merged(M), Ct)))))).
evidence := sampled(gen.CleanMergeWithReorders, 5000).
```

#### AC-PER-082.3 — Added differently on both sides is a BothAdded conflict
- **Criterion:** For every key triple where the key is absent on the base and added on both sides with different values, the merge reports a `BothAdded` conflict. Fails when the merge reports another outcome for such a triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == AddedDifferently()) => holds(merge_key(T) == Conflict(BothAdded()))).
evidence := universal.
```

#### AC-PER-082.4 — Changed differently on both sides is a BothModified conflict
- **Criterion:** For every key triple where both sides change the key from the base to different values, the merge reports a `BothModified` conflict. Fails when the merge reports another outcome for such a triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == BothChangedDifferently()) => holds(merge_key(T) == Conflict(BothModified()))).
evidence := universal.
```

#### AC-PER-082.5 — Removed on ours and modified on theirs is a ModifiedRemoved conflict
- **Criterion:** For every key triple where ours removes the key and theirs modifies it, the merge reports a `ModifiedRemoved` conflict. Fails when the merge reports another outcome for such a triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == RemovedOnOursModifiedOnTheirs()) => holds(merge_key(T) == Conflict(ModifiedRemoved()))).
evidence := universal.
```

#### AC-PER-082.6 — Modified on ours and removed on theirs is a ModifiedRemoved conflict
- **Criterion:** For every key triple where ours modifies the key and theirs removes it, the merge reports a `ModifiedRemoved` conflict. Fails when the merge reports another outcome for such a triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == ModifiedOnOursRemovedOnTheirs()) => holds(merge_key(T) == Conflict(ModifiedRemoved()))).
evidence := universal.
```

#### AC-PER-082.7 — A container deleted on one side and edited on the other is a ModifiedRemoved conflict
- **Criterion:** A container deleted on one side and edited on the other is a `ModifiedRemoved` conflict at the container key. Fails when such a container key is merged to a value, or is reported with another reason.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, container_triple, holds(container_removed_on_one_side_and_edited_on_other(T)) => holds(merge_key(T) == Conflict(ModifiedRemoved()))).
evidence := universal.
```

#### AC-PER-082.8 — A container edited on both sides is never BothModified at its own key
- **Criterion:** A container edited on both sides is not a conflict at its own key: its children are merged by the table, and the key is never reported as `BothModified`. Fails when the container key is reported as `BothModified`, or a child is not merged by the table.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, container_triple, holds(container_edited_on_both_sides(T)) => holds(merge_key(T) \== Conflict(BothModified()) and array.all(child_keys(T), K => child_merged_by_table(T, K)))).
evidence := universal.
```

#### AC-PER-082.9 — A conflict appears only at a leaf, a conflicting child or a ModifiedRemoved container key
- **Criterion:** A conflict is created at a leaf, at a child whose two sides conflict, or at a container key of the `ModifiedRemoved` kind, and nowhere else. Fails when a conflict is reported at a container key of another kind, or at a key that is neither a leaf nor a child whose sides conflict.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, merge_outcome_case, holds(array.all(conflicts_of(M), C => is_leaf_key(key_of(C)) or child_sides_conflict(M, key_of(C)) or (is_container_key(key_of(C)) and reason_of(C) == ModifiedRemoved())))).
evidence := universal.
```

#### AC-PER-082.10 — A list is never merged by position
- **Criterion:** A list is never merged by position: each child is matched by its ordering field. Fails when a child is matched to another child by its position.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, list_triple, holds(matched_children(T) == match_children_by_ordering_field(T))).
evidence := universal.
```

#### AC-PER-082.11 — Children are ordered by merged ordering value, then source side, then key
- **Criterion:** Children are ordered by the merged ordering value, with ties broken by source side (base, then ours, then theirs) and then by key. Fails when the children of a merged container are not in that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, merged_container_case, holds(ordered_children(M) == array.sorted_by(children(M), C => order_tuple(C)))).
evidence := universal.
```

#### AC-PER-082.12 — Merged ordering fields are renumbered from 0 in order
- **Criterion:** After a clean merge the merged ordering fields of each container are renumbered 0, 1, 2 in merged order. Fails when a merged ordering value of a container differs from its index in that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, clean_merge, holds(array.all(containers(merged_root(M)), C => array.all(container_indices(merged_root(M), C), I => ordering_value_at(merged_root(M), C, I) == I)))).
evidence := universal.
```

### REQ-PER-083 — A merge never loses a change silently

- **Statement:** For every key, the merged value equals one of the three inputs chosen by §3, except for the renumbered ordering fields of §3, which are defined by the order rule.
- **Priority:** must

#### AC-PER-083.1 — Provenance of merged values

- **Criterion:** For 5,000 generated clean merges, each merged leaf hash that is not an ordering field equals the hash of the base, ours or theirs leaf that §3 selects, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, clean_merge,
        all(L, leaf_key,
            holds(array.any(merged_leaves(M), Same(L)) and (\+ is_ordering_field(L)))
            => holds(merged_leaf_hash(M, L) == selected_leaf_hash(M, L)))).
evidence := sampled(gen.CleanMerge, 5000).
```

#### AC-PER-083.2 — Every key presence and equality combination has a merge row
- **Criterion:** Every combination of key presence and value equality on the two sides has one row of the merge table of section 3. Fails when some combination has no row in the table.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, merge_key_case, holds(merge_table_has_row(C))).
evidence := exhaustive.
```

#### AC-PER-083.3 — A key absent everywhere has no merge row
- **Criterion:** A key absent on the base, on ours and on theirs has no row: it is not in the merged union. Fails when the merged result holds the key.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == AbsentEverywhere()) => holds(merge_key(T) == None())).
evidence := universal.
```

#### AC-PER-083.4 — Added on ours only merges to the ours value
- **Criterion:** A key absent on the base and on theirs and added on ours merges to the ours value. Fails when the merged value is not the ours value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == AddedOnOurs()) => holds(merge_key(T) == Some(ours(T)))).
evidence := universal.
```

#### AC-PER-083.5 — Added on theirs only merges to the theirs value
- **Criterion:** A key absent on the base and on ours and added on theirs merges to the theirs value. Fails when the merged value is not the theirs value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == AddedOnTheirs()) => holds(merge_key(T) == Some(theirs(T)))).
evidence := universal.
```

#### AC-PER-083.6 — Added identically on both sides merges to the ours value
- **Criterion:** A key absent on the base and added with the same value on both sides merges to that value. Fails when the merged value differs from the ours value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == AddedIdentically()) => holds(merge_key(T) == Some(ours(T)))).
evidence := universal.
```

#### AC-PER-083.7 — An unchanged key merges to the base value
- **Criterion:** A key with the same value on the base, ours and theirs merges to the base value. Fails when the merged value differs from the base value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == Unchanged()) => holds(merge_key(T) == Some(base(T)))).
evidence := universal.
```

#### AC-PER-083.8 — Only ours changed merges to the ours value
- **Criterion:** A key changed on ours only merges to the ours value. Fails when the merged value differs from the ours value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == OnlyOursChanged()) => holds(merge_key(T) == Some(ours(T)))).
evidence := universal.
```

#### AC-PER-083.9 — Only theirs changed merges to the theirs value
- **Criterion:** A key changed on theirs only merges to the theirs value. Fails when the merged value differs from the theirs value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == OnlyTheirsChanged()) => holds(merge_key(T) == Some(theirs(T)))).
evidence := universal.
```

#### AC-PER-083.10 — Changed identically on both sides merges to the ours value
- **Criterion:** A key changed identically on both sides merges to the ours value. Fails when the merged value differs from the ours value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == BothChangedIdentically()) => holds(merge_key(T) == Some(ours(T)))).
evidence := universal.
```

#### AC-PER-083.11 — Removed on both sides is absent
- **Criterion:** A key present on the base and removed on both sides is absent from the merge. Fails when the merged key is present.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == BothRemoved()) => holds(merge_key(T) == None())).
evidence := universal.
```

#### AC-PER-083.12 — Removed on ours and unchanged on theirs is absent
- **Criterion:** A key removed on ours and left unchanged on theirs is absent from the merge. Fails when the merged key is present.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == RemovedOnOursTheirsUnchanged()) => holds(merge_key(T) == None())).
evidence := universal.
```

#### AC-PER-083.13 — Removed on theirs and unchanged on ours is absent
- **Criterion:** A key removed on theirs and left unchanged on ours is absent from the merge. Fails when the merged key is present.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, key_triple, holds(key_case(T) == RemovedOnTheirsOursUnchanged()) => holds(merge_key(T) == None())).
evidence := universal.
```

#### AC-PER-083.14 — A container is merged by its children recursively
- **Criterion:** For every container key, each child key is merged recursively with the table applied to that child key. Fails when a child key merges to a value other than the table gives for its own triple.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, container_triple, holds(array.all(child_keys(T), K => merge_key(child_triple(T, K)) == merged_child(merge_key(T), K)))).
evidence := universal.
```

#### AC-PER-083.15 — A container deleted on one side and unchanged on the other is removed
- **Criterion:** A container deleted on one side and unchanged on the other is removed. Fails when the container key keeps a value, or reports a conflict.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, container_triple, holds(container_removed_on_one_side_unchanged_on_other(T)) => holds(merge_key(T) == None())).
evidence := universal.
```

#### AC-PER-083.16 — Renumbered ordering fields are excluded from the provenance check
- **Criterion:** Renumbered ordering fields are excluded from the provenance check: every other merged leaf of a clean merge is held by one of the three inputs. Fails when a merged leaf that is not a renumbered ordering field is held by none of the inputs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, clean_merge, holds(array.all(merged_leaves(M), L => is_renumbered_ordering_field(M, L) or merged_value_held_by_input(M, L)))).
evidence := universal.
```

#### AC-PER-083.17 — Non-container values are compared by content hash
- **Criterion:** Two non-container values compare equal in a merge exactly when their content hashes are equal. Fails when the comparison result differs from the equality of the content hashes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, leaf_value_pair, holds(leaf_equal(P) == (content_hash(first_value(P)) == content_hash(second_value(P))))).
evidence := universal.
```

#### AC-PER-083.18 — Text fields compare by NFC value
- **Criterion:** Two text fields compare equal in a merge exactly when their NFC-normalised values are equal, and two text fields changed differently on both sides are never merged textually: the merge reports a `BothModified` conflict. Fails when the comparison of two text fields differs from equality of their NFC values, or such a pair of text fields merges to any value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, text_value_pair, holds(text_equal(P) == (str.nfc(first_text(P)) == str.nfc(second_text(P))))) & all(T, text_key_triple, holds(key_case(T) == BothChangedDifferently()) => holds(merge_key(T) == Conflict(BothModified()))).
evidence := [universal, universal].
```

#### AC-PER-084.2 — One minimal common ancestor is the merge base
- **Criterion:** When two heads have exactly one minimal common ancestor, that ancestor is the merge base. Fails when the merge base differs from the single minimal common ancestor.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, head_pair, holds(array.len(minimal_common_ancestors(H)) == 1) => holds(merge_base(H) == array.at(minimal_common_ancestors(H), 0))).
evidence := universal.
```

#### AC-PER-084.3 — No common ancestor between baselines gives the empty base
- **Criterion:** When two heads have no common ancestor and both sides are baselines of the same project, the merge base is the empty document. Fails when such a pair has a base other than the empty document.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, head_pair, holds(array.len(minimal_common_ancestors(H)) == 0 and baselines_of_same_project(H)) => holds(merge_base(H) == empty_document())).
evidence := universal.
```

#### AC-PER-084.4 — Unrelated histories that are not baselines are refused
- **Criterion:** Two heads with no common ancestor that are not both baselines of the same project are refused with `err:branch.merge_ambiguous_base`. Fails when such a merge runs, or another error code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("unrelated-histories-not-baselines")].
do := [cmd_branch_merge(source, target)].
expect := [result(1) == Err("branch.merge_ambiguous_base")].
```

### REQ-PER-084 — Ambiguous bases are refused

- **Statement:** A merge whose base is not unique is refused with `err:branch.merge_ambiguous_base` and changes nothing.
- **Priority:** must

#### AC-PER-084.1 — Criss-cross refusal

- **Criterion:** For 1,000 generated criss-cross histories (two merges of the same pair of branches in opposite directions), each merge returns `err:branch.merge_ambiguous_base` with the minimal ancestors listed as details, and no head changes, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, criss_cross_history)].
do := [cmd:branch.merge(source_into_target), cmd:branch.merge(target_into_source)].
expect := [every_outcome_is(Err("branch.merge_ambiguous_base")), listed_minimal_ancestors == minimal_ancestors_of_history(), heads_after == heads_before].
```

### REQ-PER-608 — A merge changes heads only when it is clean
- **Statement:** Conflicts are listed in key order and change nothing, a clean merge creates one undoable Merge revision on the target, a merge whose merged root fails validation is refused, and a fast-forward-only request on a non-fast-forward shape is refused.
- **Priority:** must

#### AC-PER-608.1 — Conflicts are listed in DiffKey order
- **Criterion:** Conflicts are listed in `DiffKey` order. Fails when two adjacent conflicts are out of `DiffKey` order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, merge_conflict_case, holds(conflicts_of(M) == array.sorted_by(conflicts_of(M), C => key_of(C)))).
evidence := universal.
```

#### AC-PER-608.2 — A conflicted merge returns the conflicts in its details
- **Criterion:** A merge with conflicts returns `err:branch.merge_conflict` whose details carry the conflicts list. Fails when the code differs, or the details do not carry the conflicts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("merge-with-two-conflicts")].
do := [cmd_branch_merge(source, target)].
expect := [result(1) == Err("branch.merge_conflict"), details_conflicts(1) == conflicts_of_merge()].
```

#### AC-PER-608.3 — A clean merge builds the document from the chosen children
- **Criterion:** A merge without conflicts builds the merged document value from the children chosen by section 3. Fails when the merged document value differs from the value built from the chosen children.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, clean_merge_case, holds(merged_document(M) == build_from_chosen_children(M))).
evidence := universal.
```

#### AC-PER-608.4 — An invalid merged root is refused with merge_invalid
- **Criterion:** A clean merge whose merged `ProjectRoot` fails the DATA validators returns `err:branch.merge_invalid` with the issues in its details. Fails when the merge succeeds, or the details lack the validator issues.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("clean-merge-with-invalid-merged-root")].
do := [cmd_branch_merge(source, target)].
expect := [result(1) == Err("branch.merge_invalid"), details_issues(1) == validator_issues_of_merged_root()].
```

#### AC-PER-608.5 — A clean merge creates the stated Merge revision
- **Criterion:** A clean merge creates a `Merge` revision on target with `moved = [target]`, `parents = [head(target), head(source)]`, `inputs = [head(target), head(source), base]`, the merged root, the changes against `head(target)`, and `undoable = true`. Fails when any of these fields of the new revision differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("clean-merge-of-two-branches")].
do := [cmd_branch_merge(source, target)].
expect := [moved_of_new_revision == [target], parents_of_new_revision == [head_target, head_source], inputs_of_new_revision == [head_target, head_source, base], changes_of_new_revision == changes_against(head_target), undoable_of_new_revision == true].
```

#### AC-PER-608.6 — A clean merge leaves the source head unchanged
- **Criterion:** After a clean merge, `source` is not changed and keeps its head. Fails when the head of source differs after the merge.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("clean-merge-of-two-branches")].
do := [cmd_branch_merge(source, target)].
expect := [head_of_source_after == head_of_source_before].
```

#### AC-PER-608.7 — A conflicted merge changes no head, revision or undo entry
- **Criterion:** A merge with conflicts changes no head, creates no revision and creates no undo entry. Fails when any head moves, or any revision or undo entry is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("merge-with-two-conflicts")].
do := [cmd_branch_merge(source, target)].
expect := [heads_after == heads_before, revisions_created == 0, undo_entries_created == 0].
```

#### AC-PER-608.8 — A fast-forward-only request on a diverged shape is refused
- **Criterion:** A merge requested as fast-forward-only with a shape that is not fast-forward is refused with `err:branch.not_fast_forward`. Fails when such a merge runs, or another error code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("diverged-branches")].
do := [cmd_branch_merge(source, target, fast_forward_only())].
expect := [result(1) == Err("branch.not_fast_forward")].
```

#### AC-PER-608.9 — A fast-forward-shaped merge has the target head as first parent
- **Criterion:** A merge of a fast-forward-shaped pair without fast-forward-only produces a `Merge` revision whose first parent is the head of target. Fails when the first parent of the new revision differs from the head of target before the merge.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("fast-forward-shaped-branches")].
do := [cmd_branch_merge(source, target)].
expect := [first_parent_of_new_revision == head_before(target)].
```

#### AC-PER-608.10 — Conflicts are shown with their two resolutions

- **Criterion:** In the Revision history panel, choosing "Merge into main" on a row of branch `feature` whose changes conflict with `main` on the same layer name changes no revision, shows the conflict block `ui:panel.revision_history.conflicts` listing one line per conflict (path and reason), and shows two buttons, "Edit target" (`ui:panel.revision_history.conflicts.edit_target`) and "Discard source" (`ui:panel.revision_history.conflicts.discard_source`); "Edit target" checks out `main`, so the next edit is on `main`, and merging again is the same menu choice (ADR-1643 item 31). Fails when no conflict line is shown, a button is missing, or the head of either branch changed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.revision_history"), "document with branches main and feature that both rename layer 1 differently"].
do := [open_context_menu("branch row feature"), click("Merge into main"), read_panel("ui:panel.revision_history.conflicts"), click("ui:panel.revision_history.conflicts.edit_target")].
expect := [heads_changed == false, conflict_lines >= 1, buttons == ["Edit target", "Discard source"], active_branch_after == "main"].
```

## 6. Fast-forward and merge compared

A fast-forward (`revisions-branches.md` §9) is the case where `target`'s head is an ancestor of `source`'s head; a merge
with that shape is refused as `err:branch.not_fast_forward` only when the caller asked for fast-forward. Merge of such a
pair produces a `Merge` revision whose first parent is `target`'s head, as §5. [checks: PC-C3-135, AC-PER-608.8, AC-PER-608.9]

## 7. Invariants

### INV-PER-008 — Merge parents

- **Statement:** A `Merge` revision has exactly two parents, the first being the target head and the second the source head at the time of the merge.
- **Verification:** property

```formal
statement := all(M, merge_revision,
        holds(array.len(parents(M)) == 2
            and parents(M) == [target_head_at_merge(M), source_head_at_merge(M)])).
evidence := universal.
```

## 8. Errors

`err:branch.merge_conflict`, `err:branch.merge_invalid`, `err:branch.merge_ambiguous_base`, `err:branch.history_too_deep`,
`err:branch.history_not_loaded`, `err:branch.scope_diverged`, `err:revision.diff_too_large`, `err:revision.not_loaded`,
`err:revision.render_failed`, `err:branch.not_resident`, `err:branch.document_mismatch` (all in `errors.md`).

## 9. Security considerations

- Merging an agent branch into a user branch is not granted by default (MCP `security.md`). `cmd:branch.merge` requires
  two rights on its destination branch `target`: `write.branch` (`Write(Namespace)`) and the capability `branch.merge`
  (`BranchMerge`, ADR-1017, `security/capabilities.md` §4.2). Neither is in the `author`, `reviewer`, `exporter` or
  `bridge` profiles, so an agent receives the merge right only by an explicit grant. The command also checks the
  ownership of `source` and `target` (`err:branch.checked_out_by_agent`).
- The merge result is validated before it becomes a revision, so a merge cannot produce a project the validators refuse.
- The render comparison runs only the canonical renderer on values already in the revision index; it reads no file.
[checks: PC-C3-136, AC-PER-610.1, AC-PER-610.2, AC-PER-610.3, AC-PER-610.4, AC-PER-110.9]

### REQ-PER-610 — Merging into a user branch requires an explicit grant
- **Statement:** A merge into a user branch needs the write.branch and branch.merge rights on the target, which none of the four named profiles carries, and the command refuses a source or target that ownership does not allow.
- **Priority:** must

#### AC-PER-610.1 — An agent without a merge grant is refused
- **Criterion:** An agent that requests a merge into a user branch is refused unless it holds an explicit grant of the merge right. Fails when the merge runs for an agent without an explicit grant.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent-without-merge-grant"), fixture("user-branch-target")].
do := [cmd_branch_merge(source, target)].
expect := [merge_performed == false].
```

#### AC-PER-610.2 — A merge needs both write.branch and branch.merge
- **Criterion:** A merge into a destination branch requires the `write.branch` right and the `branch.merge` capability on that branch. Fails when a merge runs with only one of the two.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor-with-write-branch-only"), fixture("actor-with-branch-merge-only")].
do := [merge_as(actor_with_write_branch_only), merge_as(actor_with_branch_merge_only)].
expect := [merge_performed(1) == false, merge_performed(2) == false].
```

#### AC-PER-610.3 — The four named profiles carry neither merge right
- **Criterion:** The author, reviewer, exporter and bridge profiles carry neither `write.branch` nor `branch.merge`. Fails when one of the four profiles carries either right.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, named_profile, holds((\+ profile_carries(P, "write.branch")) and (\+ profile_carries(P, "branch.merge")))).
evidence := exhaustive.
```

#### AC-PER-610.4 — A source or target checked out by an agent is refused
- **Criterion:** The command refuses with `err:branch.checked_out_by_agent` when the ownership of source or target does not allow the merge. Fails when a merge of a source or target checked out by an agent runs, or another error code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("source-checked-out-by-agent")].
do := [cmd_branch_merge(source, target)].
expect := [result(1) == Err("branch.checked_out_by_agent")].
```

## 10. Testing

TEST-PER-080 to TEST-PER-084 in `tests.md`.

### TEST-PER-604 — Scripted merge, diff, render and refusal runs
- **Verifies:** AC-PER-080.3, AC-PER-080.4, AC-PER-080.5, AC-PER-607.1, AC-PER-607.2, AC-PER-607.4, AC-PER-607.6, AC-PER-084.4, AC-PER-608.2, AC-PER-608.4, AC-PER-608.5, AC-PER-608.6, AC-PER-608.7, AC-PER-608.8, AC-PER-608.9, AC-PER-609.3, AC-PER-110.4, AC-PER-110.5, AC-PER-110.9, AC-PER-610.1, AC-PER-610.2, AC-PER-610.4
- **Method:** integration

### TEST-PER-605 — Formal merge table, conflict, ordering, render counting and rights rules
- **Verifies:** AC-PER-080.2, AC-PER-607.3, AC-PER-607.5, AC-PER-084.2, AC-PER-084.3, AC-PER-081.2, AC-PER-083.2, AC-PER-083.3, AC-PER-083.4, AC-PER-083.5, AC-PER-083.6, AC-PER-083.7, AC-PER-083.8, AC-PER-083.9, AC-PER-083.10, AC-PER-083.11, AC-PER-083.12, AC-PER-083.13, AC-PER-083.14, AC-PER-083.15, AC-PER-083.16, AC-PER-083.17, AC-PER-083.18, AC-PER-082.3, AC-PER-082.4, AC-PER-082.5, AC-PER-082.6, AC-PER-082.7, AC-PER-082.8, AC-PER-082.9, AC-PER-082.10, AC-PER-082.11, AC-PER-082.12, AC-PER-608.1, AC-PER-608.3, AC-PER-110.6, AC-PER-110.7, AC-PER-110.8, AC-PER-609.1, AC-PER-609.2, AC-PER-610.3
- **Method:** property, exhaustive

### TEST-PER-801 — Verification of AC-PER-608.10

- **Verifies:** AC-PER-608.10
- **Method:** ui-interaction test of the conflict surface of the Revision history panel.

## 11. Acceptance criteria

REQ-PER-080 to REQ-PER-084 (§1, §3, §4, §5); REQ-PER-110 (§4); INV-PER-008 (§7).

## References

- Three-way merge (base, ours, theirs), https://git-scm.com/docs/git-merge-base
- Lowest common ancestor and minimal common ancestors for revision graphs, https://en.wikipedia.org/wiki/Lowest_common_ancestor
- Criss-cross merges in version control, https://git-scm.com/docs/git-merge#_how_to_merge (the minimal-base refusal is this specification's rule, not git's)
