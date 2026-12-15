# Project-wide operations: plan, preview, atomic apply, undo

Owner: PER. Decisions: ADR-1466 (a project operation is a plan of ordinary commands applied as one transaction), ADR-1467 (apply is bound to the plan it was previewed with).
Requirements: REQ-PER-160 to REQ-PER-165. The namespace is `project` (PER). This file adds the batch operations of the brief: rename, move, retag, replace references, delete, relink and naming-convention changes across documents,
transactional, undoable and previewed with their affected entities before execution.

## 1. Model

A **project operation** is a typed description of a change over many entities. It has no semantics of its own beyond a **compilation**: `compile(state, ops) -> Vec<(Id<Document>, Command)>` is a pure function that turns the operations, in list order against the evolving state, into the ordinary commands of the owners
(`cmd:catalog.info_set`, `cmd:asset.rename`, `cmd:asset.delete`, `cmd:scene.override_set`, library commands). Application is `cmd:txn.apply` over those commands, so every guarantee of `transactions.md` holds with no new mechanism: all-or-nothing in state and store (REQ-PER-100), one revision that
moves every changed branch (REQ-PER-102), one undo entry per changed document with the shared `group` (history-undo.md §3.1), deterministic replay (`replay-determinism.md`). The graphical interface and MCP use the same two entry points (§3).

### type:ProjectOperation

- **Owner:** PER

```rust
pub enum ProjectOperation {
    /// Add and remove tags and collections and set the folder of every target. Absent options change nothing.
    CatalogAssign { targets: Vec<AnyId>, add_tags: Vec<CatalogTag>, remove_tags: Vec<CatalogTag>, add_collections: Vec<CollectionName>, remove_collections: Vec<CollectionName>, folder: Option<FolderPath> },
    /// Move every entity in `from` (and its subfolders) to the same relative path under `to`.
    MoveFolder { from: FolderPath, to: FolderPath },
    RenameTag { from: CatalogTag, to: CatalogTag },
    RenameCollection { from: CollectionName, to: CollectionName },
    /// Rename entities by a convention (§2); references are by id, so no reference changes.
    RenameByConvention { convention: NamingConvention, targets: Vec<AnyId> },
    /// Redirect every reference to `from` (of the named rows, or all rows when empty) to `to`; both must be entities of the same kind.
    ReplaceReferences { from: AnyId, to: AnyId, rows: Vec<RefRow> },
    /// Delete the targets in reverse dependency order. A target with a referrer outside the target set is refused (Reject rows).
    Delete { targets: Vec<AnyId> },
    /// Delete every entity of `qry:dep.unused` for the given kinds and documents, as planned at plan time.
    DeleteUnused { kinds: Vec<CatalogKind>, documents: Vec<Id<Document>> },
    /// Apply the repairs of `cmd:dep.repair` inside this transaction.
    Repair { entries: Vec<RepairEntry> },
    /// Set `template` and `keep` flags of the targets.
    SetFlags { targets: Vec<AnyId>, template: Option<bool>, keep: Option<bool> },
}
```

Limits: at most `limit.per_batch_ops_max` = 256 operations; at most `limit.per_batch_targets_max` = 100,000 targets across them; at most `limit.per_batch_documents_max` = 1,024 documents changed; the compiled batch at most `MAX_APPEND_BATCH_BYTES` (`transactions.md` §3). [checks: AC-PER-696.1, AC-PER-696.2]

## 2. Naming conventions

### type:NamingConvention

- **Owner:** PER

```rust
/// A rule set for names of assets, scenes, clips and other named entities; also the rule set of export names (`export/pipelines.md` §3 reuses this type).
pub struct NamingConvention {
    pub case: NameCase,                       // Snake | Kebab | Camel | Pascal | Lower | Preserve
    pub separator_map: Vec<(u32, u32)>,       // replaced characters as Unicode scalar values (the encoding `canon.char` would write; no declared type has a `char` field, serialization.md section 2.6), in order, at most 16 pairs
    pub prefix_by_kind: OrdMap<CatalogKind, SmolStr>,   // e.g. Asset -> "spr_", Scene -> "lvl_"; each at most 16 bytes
    pub suffix_by_tag: OrdMap<CatalogTag, SmolStr>,     // e.g. "variant" -> "_var"; applied in tag order
    pub max_len: u16,                         // 1..=128 bytes after the rules
    pub allowed: AllowedChars,                // Ascii | Unicode
    pub collision: CollisionPolicy,           // Error | Number (append _2, _3, ... by id order)
}
```

### type:AllowedChars

- **Owner:** PER

```rust
pub enum AllowedChars { Ascii, Unicode }
```

### type:CollisionPolicy

- **Owner:** PER

```rust
pub enum CollisionPolicy { Error, Number }   // Number appends _2, _3, ... by id order
```

### type:NameCase

- **Owner:** PER

```rust
pub enum NameCase { Snake, Kebab, Camel, Pascal, Lower, Preserve }
```

`naming_convention.identity` is the identity convention of `Project::export_naming` and the value an encoding omits (`data-model/serialization.md` section 4.1):

```noema naming_convention.identity
def naming_convention.identity :: naming_convention.
naming_convention.identity := NamingConvention(Preserve(), array.empty(), map.empty(), map.empty(), 128, Unicode(), Error()).
```

`apply(convention, entity) -> Result<Name, NameError>` is pure: split the name into words at case changes and at `-`, `_`, space and the separator map; apply `case`; add the prefix of the entity's kind and the suffixes of its tags in tag order; check `allowed` and `max_len`. Applying a convention never produces an
invalid name (`project-document.md` §4); a name that cannot comply is a plan warning `NameCannotComply` and the entity is left unchanged. [checks: AC-PER-165.3, AC-PER-165.4]

## 3. Plan and apply

### type:OperationPlan

- **Owner:** PER

```rust
pub struct OperationPlan {
    pub steps: Vec<PlanStep>,              // one per compiled command, in application order
    pub impact: ImpactReport,              // dependency-graph.md §2: every affected entity with its effect
    pub documents: Vec<Id<Document>>,      // documents that change, ascending
    pub registry_writes: u32,              // project-scope table changes (`ProjectEdit`, history-undo.md §2.1); undone by the project stack, not by a document undo
    pub estimated_bytes: u64,              // upper bound of the append batch
    pub warnings: Vec<PlanWarning>,
    pub plan_hash: ContentHash,            // BLAKE3 of the canonical encoding of (operations, steps)
}

pub struct PlanStep { pub document: Option<Id<Document>>, pub command: CommandId, pub summary: SmolStr, pub targets: u32 }
pub enum PlanWarning { NameCannotComply(AnyId), AlreadyApplied(usize), NoEffect(usize), LargeBatch { bytes: u64 } }
```

### qry:project.batch_plan — Preview a project operation

- **Satisfies:** REQ-PER-160, REQ-PER-161
- **Parameters:** `{ project: Id<Project>, ops: Vec<ProjectOperation> }`
- **Result:** `OperationPlan`
- **Errors:** `err:project.not_found`, `err:project.batch_invalid`, `err:project.batch_too_large`, `err:permission.denied`, `err:dep.too_large`
[checks: PC-C4-45, AC-PER-160.3, AC-PER-160.4, AC-PER-160.5]

The plan is computed without changing state and without a store write; it may issue store reads for documents that are not resident (the `Referrers` rounds). It is deterministic: equal `(state, ops)` give equal plans, hash included. `err:project.batch_invalid` (details `index`, `reason`) is returned
for an operation that would fail when applied after the earlier operations: an unknown target, a `ReplaceReferences` between kinds, a name that is already taken, a `Delete` that a `Reject` row blocks, two operations that write the same field with different values (`reason = "conflict"`). [checks: AC-PER-161.2, AC-PER-160.9]

### cmd:project.batch_apply — Apply a project operation

- **Satisfies:** REQ-PER-160, REQ-PER-162, REQ-PER-163
- **Payload:** `{ project: Id<Project>, ops: Vec<ProjectOperation>, expected_plan: ContentHash, label: SmolStr }`
- **Result:** `BatchResult { revision: RevisionId, documents: Vec<Id<Document>>, commands_applied: u32, registry_writes: u32 }`
- **Errors:** `err:project.not_found`, `err:project.batch_invalid`, `err:project.batch_too_large`, `err:project.plan_stale`, `err:project.degraded`, `err:permission.denied`, `err:store.batch_too_large`
- **Undo:** One revision of kind `Transaction` with `label`; one `history.undo` of any changed document restores every changed document and head together (`history-undo.md` §4). Project-scope table steps are `ProjectEdit` (`history-undo.md` §2.1): they are one entry on the project stack, pushed with the revision, and `history.undo` of a document does not restore them; when `registry_writes > 0` the result names it, and the plan reported it before.
- **Surfaces:** MCP tool `project_batch_apply`; CLI `eidovra project batch-apply` (and `eidovra project batch-plan` for the query); UI: the Apply button of `ui:dialog.scene_batch_plan` after the preview.
[checks: PC-C4-46, AC-PER-160.6, AC-PER-160.7, AC-PER-163.2, AC-PER-163.3, AC-PER-160.8]

Algorithm. (1) Compute the plan from the current state; if `plan_hash != expected_plan`, return `err:project.plan_stale` (details `expected`, `actual`) and change nothing. (2) Emit the store reads for documents that are not resident (the load phase is a cancelable job, `eff:Job`; cancelling it leaves the project unchanged).
(3) Run the compiled commands as one `txn.apply` in memory; if any fails, the whole batch fails with that command's error and details `index` (ARCH REQ-ARCH-031), and nothing is written. (4) Append the one batch (revision, objects, ref updates, commit record). Step 4 is atomic by `transactions.md` §3; a crash before its commit record is durable leaves no trace.
The commit phase (3 and 4) is not cancelable. [checks: AC-PER-162.2, AC-PER-162.3, AC-PER-162.4, AC-PER-160.2]

**Permissions.** The command carries the capabilities of every compiled command: an actor that lacks one is refused with `err:permission.denied` at plan time naming the command. An agent actor's document changes land on its own branches of the documents (`mcp/agent-sessions.md`); a project-scope table step is authorized like the others, so a batch that an agent could not complete never starts. [checks: AC-PER-697.1, AC-PER-697.2, AC-PER-697.3]

## 4. Semantics of the operations

| Operation | Compiles to | Notes |
|---|---|---|
| `CatalogAssign` | `catalog.info_set` per target with the merged info | tags and collections are unions and differences; a folder replaces |
| `MoveFolder` | `catalog.info_set` per entity in the subtree | the target path must be valid (depth at most 8 after the move) else `batch_invalid` |
| `RenameTag`, `RenameCollection` | `catalog.info_set` per holder | if `to` already exists on an entity, the entity ends with one copy of it |
| `RenameByConvention` | the owner's rename command per target (`asset.rename`, `scene.rename`, `document.rename`) | collisions by the convention's policy; an `Error` policy fails the plan |
| `ReplaceReferences` | for each edge `(holder, row)` to `from`: the owner command that sets that field (`scene.object_update`, `export.profile_update`, `tilelayer.set_kit`, `scene.template_rebase`, `catalog.variant_rebase`, ...) | rows that no command can set are listed in `batch_invalid` (`reason = "row_not_settable"`); overlay entries that hold `from` are rewritten |
| `Delete` | the owner's delete commands in reverse dependency order | a `Reject` referrer outside the targets is `batch_invalid` (`reason = "in_use"`) with the referrers; a `Cascade` row removes its holders and they are listed in the plan |
| `DeleteUnused` | as `Delete` over the unused set at plan time | the set is fixed by the plan; entities that became used by an earlier operation are skipped with `NoEffect` |
| `Repair` | `dep.repair` effect | |
| `SetFlags` | `catalog.info_set` | |
[checks: AC-PER-698.1, AC-PER-698.2, AC-PER-698.3, AC-PER-165.2, AC-PER-164.3, AC-PER-164.4, AC-PER-164.5, AC-PER-164.6, AC-PER-164.7, AC-PER-698.4, AC-PER-698.5]

Operations apply in list order against the evolving state, so `RenameTag` followed by `CatalogAssign` of the new tag is valid. [checks: AC-PER-698.6]

## 5. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:project.batch_invalid` | An operation would fail after the earlier ones, or two operations conflict. | `index`, `reason`, `referrers` |
| `err:project.batch_too_large` | A count limit of §1 is exceeded, or the estimated batch exceeds `MAX_APPEND_BATCH_BYTES`. | `field`, `limit`, `value` |
| `err:project.plan_stale` | The plan hash differs from the expected one. | `expected`, `actual` |

## 6. Requirements

### REQ-PER-160 — Plan then apply, bound by hash
- **Statement:** A project operation is previewed by `qry:project.batch_plan` and applied by `cmd:project.batch_apply` with the plan hash; apply refuses a changed plan and changes nothing; plan and apply compile to the same commands.
- **Priority:** must

#### AC-PER-160.1 — Plan equals execution
- **Criterion:** For 2,000 generated projects and operation lists, the commands applied by `cmd:project.batch_apply` equal the steps of the plan, in order, the changed entities equal `plan.impact`, and the plan hash is equal for equal inputs on native and wasm32.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, batch_case, holds(per.applied_commands(B) == per.plan_steps(B)) & holds(per.changed_entities(B) == per.plan_impact(B)) & holds(per.plan_hash(B) == per.plan_hash_other_platform(B))).
evidence := sampled(gen.BatchCase, 2000).
```

#### AC-PER-160.2 — Stale plan refused
- **Criterion:** After a plan is computed and one targeted entity is edited, `cmd:project.batch_apply` with the old hash returns `err:project.plan_stale` with both hashes in the details and the store and state are byte-identical to before the call.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_assets(50), plan_of_catalog_assign(10)].
do := [edit_one_target(), batch_apply_with_old_plan()].
expect := [error_code(2) == "project.plan_stale", details_hashes_differ(2), store_bytes_unchanged_by(2), state_unchanged_by(2)].
```

#### AC-PER-160.3 — Plan parameters
- **Criterion:** The parameters of qry:project.batch_plan are a project id and a vector of ProjectOperation, in that order. Fails when the parameter names or types differ.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(batch_plan_parameters() == ["project", "ops"] and batch_plan_parameter_types() == ["id(project)", "array(project_operation)"]).
evidence := concrete.
```

#### AC-PER-160.4 — Plan result type
- **Criterion:** The result of qry:project.batch_plan is an OperationPlan. Fails when the result is any other type.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(batch_plan_result_type() == operation_plan()).
evidence := concrete.
```

#### AC-PER-160.5 — Plan error codes
- **Criterion:** Invalid qry:project.batch_plan requests return err:project.not_found, err:project.batch_invalid, err:project.batch_too_large, err:permission.denied or err:dep.too_large, each for its cause. Fails when a request returns another code, or a code that does not match its cause.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_absent(), invalid_batch_fixture(), oversized_batch_fixture(), actor_without_capability(), dependency_too_large_fixture()].
do := [batch_plan(1), batch_plan(2), batch_plan(3), batch_plan(4), batch_plan(5)].
expect := [error_code(1) == "project.not_found", error_code(2) == "project.batch_invalid", error_code(3) == "project.batch_too_large", error_code(4) == "permission.denied", error_code(5) == "dep.too_large"].
```

#### AC-PER-160.6 — Apply payload and result
- **Criterion:** The payload of cmd:project.batch_apply is project, ops, expected_plan and label, and its result is a BatchResult. Fails when a payload field is missing, renamed or extra, or the result is another type.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(batch_apply_payload_fields() == ["project", "ops", "expected_plan", "label"] and batch_apply_result_type() == batch_result()).
evidence := concrete.
```

#### AC-PER-160.7 — Apply error codes
- **Criterion:** cmd:project.batch_apply returns err:project.not_found, err:project.batch_invalid, err:project.batch_too_large, err:project.plan_stale, err:project.degraded, err:permission.denied or err:store.batch_too_large for its causes, including err:project.plan_stale and err:store.batch_too_large. Fails when a failing apply returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_absent(), batch_invalid_fixture(), plan_stale_fixture(), store_batch_too_large_fixture()].
do := [batch_apply(1), batch_apply(2), batch_apply(3), batch_apply(4)].
expect := [error_code(1) == "project.not_found", error_code(2) == "project.batch_invalid", error_code(3) == "project.plan_stale", error_code(4) == "store.batch_too_large"].
```

#### AC-PER-160.8 — Batch surfaces
- **Criterion:** project_batch_apply is an MCP tool, project batch-apply and project batch-plan are CLI commands, and the Apply button of ui:dialog.scene_batch_plan applies the previewed batch. Fails when any of the four surfaces is missing or does not apply the batch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_batch_plan_previewed()].
do := [mcp_call("project_batch_apply"), cli_run("project batch-apply"), cli_run("project batch-plan"), click(apply_button("ui:dialog.scene_batch_plan"))].
expect := [mcp_tool_present == true, cli_commands_present == true, apply_button_applies_batch == true].
```

#### AC-PER-160.9 — Plan rejects a batch that fails after earlier operations
- **Criterion:** A batch whose operation would fail after the earlier ones is refused by qry:project.batch_plan with err:project.batch_invalid and details index and reason, here an unknown target. Fails when the plan succeeds or the error or its reason detail is missing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_asset("rock")].
do := [batch_plan([catalog_assign(["rock"], add_tags(["a"])), catalog_assign(["ghost"], add_tags(["a"]))])].
expect := [error_code == "project.batch_invalid", error_detail_present("index") == true, error_detail_reason == "unknown target"].
```

### REQ-PER-161 — Complete affected-entity preview
- **Statement:** The plan lists every entity the operation changes, with the effect, the blocked entities and the registry writes, before anything is executed.
- **Priority:** must

#### AC-PER-161.1 — No silent effect
- **Criterion:** For 2,000 generated operation lists including `Delete` with `Cascade` rows and `ReplaceReferences` across documents, every stored value that differs after apply is named in the plan, with zero unlisted changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, batch_case, holds(per.unlisted_changes(B) == [])).
evidence := sampled(gen.BatchCase, 2000).
```

#### AC-PER-161.2 — Plan changes no state and writes no store
- **Criterion:** Computing a batch plan changes neither the project state nor the store; store reads may occur for non-resident documents. Fails when the state hash changes or any store write happens while planning.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), non_resident_documents(1)].
do := [batch_plan(batch_over_all_documents())].
expect := [state_hash_after == state_hash_before, store_writes_during_plan == 0].
```

### REQ-PER-162 — Atomic across documents
- **Statement:** A batch is all-or-nothing in memory and in the store; a failing command or a crash leaves no partial change.
- **Priority:** must

#### AC-PER-162.1 — Failure and crash atomicity
- **Criterion:** For 1,000 generated batches over 2 to 8 documents with one injected failing command at a random index, and 1,000 crash points over the append batch, the project after the call or after reopening equals the project before, or equals the fully applied project, with no third outcome.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, batch_failure_case, holds(per.project_after(B) == per.project_before(B) or per.project_after(B) == per.project_fully_applied(B))).
evidence := sampled(gen.BatchFailureCase, 2000).
```

#### AC-PER-162.2 — Cancelled load leaves the project unchanged
- **Criterion:** Cancelling the load phase of cmd:project.batch_apply leaves the project unchanged. Fails when any entity or document changes after the cancelled load.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), non_resident_documents(2)].
do := [batch_apply_load_phase(), cancel_job(1)].
expect := [project_unchanged == true, job_cancelled == true].
```

#### AC-PER-162.3 — Failing command writes nothing
- **Criterion:** When one compiled command fails in memory, the whole batch fails with that command's error and details index, and nothing is written. Fails when any document is written, or the error carries no index detail.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), batch_with_failing_command(2)].
do := [batch_apply()].
expect := [error_detail_present("index") == true, documents_written == 0, store_bytes_unchanged == true].
```

#### AC-PER-162.4 — Commit phase is not cancelable
- **Criterion:** The commit phase of cmd:project.batch_apply is not cancelable, and a crash before its commit record is durable leaves no trace. Fails when a cancel request is honoured during the commit phase, or a crash before the commit record leaves a trace.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_at_commit_phase()].
do := [cancel_request(), crash_before_commit_record()].
expect := [cancel_honoured == false, crash_leaves_trace == false].
```

### REQ-PER-163 — One undo step
- **Statement:** A batch is one revision that moves every changed branch; one undo restores every changed document; redo reapplies; registry writes are reported and are not undone.
- **Priority:** must

#### AC-PER-163.1 — Undo and redo
- **Criterion:** After `cmd:project.batch_apply` over 5 documents, one `history.undo` of any of them restores all 5 documents byte for byte and the heads, and one `history.redo` reproduces the applied bytes; a batch with 2 project-scope table writes leaves them in place after that document undo, one `history.undo` with a null document restores them, and the plan listed `registry_writes = 2`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [project_with_documents(5), batch_over_all_documents, batch_with_two_library_steps].
forward := [batch_apply()].
backward := [undo(), redo()].
expect := [bytes_equal(documents_after_undo, documents_before), heads_equal_before, bytes_equal(documents_after_redo, documents_after_apply), registry_writes_unchanged_by_undo, plan_registry_writes == 2].
```

#### AC-PER-163.2 — One Transaction revision and one undo
- **Criterion:** A batch over several documents records one revision of kind Transaction with its label, and one undo restores every changed document and head together. Fails when the batch records other than one Transaction revision with the label, or one undo leaves a changed document or head different.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, applied_batch_case, holds(array.len(revisions_added(B)) == 1 and revision_kind(only_revision(B)) == Transaction() and revision_label(only_revision(B)) == label(B)) & all(D, id(document), holds(array.any(changed_documents(B), Same(D))) => holds(array.all(changed_documents(B), X => document_after_undo(B, D, X) == document_before(B, X)) and array.all(changed_heads(B), H => head_after_undo(B, D, H) == head_before(B, H))))).
evidence := universal.
```

#### AC-PER-163.3 — Project-scope steps are a project-stack entry
- **Criterion:** Project-scope table steps of a batch are one ProjectEdit entry on the project stack, pushed with the revision, and history.undo of a document does not restore them. Fails when they are not one entry on the project stack, or a document undo restores them.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_with_two_library_steps(), project_with_documents(2)].
do := [batch_apply(), history_undo(document(1))].
expect := [project_stack_entries == 1, project_scope_steps_restored == false, document_restored == true].
```

### REQ-PER-164 — Replace references and delete in dependency order
- **Statement:** `ReplaceReferences` rewrites every settable edge to the target and reports unsettable rows; `Delete` removes entities in reverse dependency order and refuses targets with referrers outside the set.
- **Priority:** must

#### AC-PER-164.1 — Replace is complete
- **Criterion:** After `ReplaceReferences { from, to }` over a generated project, `qry:dep.graph` of `from` is empty, the referrers of `to` include every former holder, and no holder row of another target changed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, replace_case, holds(per.referrers_after(P, "from") == []) & holds(per.former_holders_refer_to(P, "to")) & holds(per.other_targets_unchanged(P))).
evidence := sampled(gen.ReplaceCase, 2000).
```

#### AC-PER-164.2 — Delete refusal lists referrers
- **Criterion:** `Delete` of an asset that a scene outside the target set places returns `err:project.batch_invalid` with `reason = "in_use"` and that scene in `referrers`; adding the scene to the targets makes it succeed, deleting the scene first.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("rock"), scene_placing("rock")].
do := [batch_plan_delete(["rock"]), batch_apply_delete(["rock", "scene1"])].
expect := [error_code(1) == "project.batch_invalid", reason(1) == "in_use", referrers(1) == ["scene1"], deletion_order(2) == ["scene1", "rock"]].
```

#### AC-PER-164.3 — ReplaceReferences rewrites every settable edge
- **Criterion:** ReplaceReferences from A to B rewrites each edge to from through the owner's command that sets that field, so no edge to from remains. Fails when an edge to from remains, or an edge is rewritten by a command other than the owner's.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_referenced_by_overlay_and_scene("old"), replacement_target("new")].
do := [batch_apply([replace_references("old", "new")])].
expect := [edges_to_from_remaining == 0, rewrite_commands_are_owner_commands == true].
```

#### AC-PER-164.4 — Unsettable rows are listed
- **Criterion:** A ReplaceReferences row that no command can set is listed in err:project.batch_invalid with reason row_not_settable, and overlay entries holding from are rewritten. Fails when the row is not listed, or an overlay entry holding from is not rewritten.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [row_no_command_can_set("old"), overlay_entry_holding("old")].
do := [batch_plan([replace_references("old", "new")])].
expect := [error_code == "project.batch_invalid", error_detail_reason == "row_not_settable", overlay_entry_rewritten == true].
```

#### AC-PER-164.5 — Cascade holder is removed and listed
- **Criterion:** Deleting a target with a Cascade referrer removes its holder, and the holder is listed in the plan. Fails when the holder remains, or is not listed in the plan.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("rock"), scene_placing_with_cascade("rock")].
do := [batch_plan([delete(["rock"])]), batch_apply([delete(["rock"])])].
expect := [plan_lists_holder == "scene1", holder_present_after_apply == false].
```

#### AC-PER-164.6 — Several targets deleted in reverse dependency order
- **Criterion:** Deleting several targets runs the owners' delete commands in reverse dependency order. Fails when a target is deleted before a holder of it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("rock"), scene_placing("rock")].
do := [batch_apply([delete(["rock", "scene1"])])].
expect := [deletion_order == ["scene1", "rock"]].
```

#### AC-PER-164.7 — DeleteUnused skips entities that became used
- **Criterion:** DeleteUnused deletes over the unused set fixed at plan time, and an entity that became used by an earlier operation is skipped with NoEffect. Fails when an entity that became used is deleted, or is not reported with NoEffect.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [unused_asset("u1"), asset_made_used_by_earlier_operation("u2")].
do := [batch_apply([use_asset("u2"), delete_unused(["asset"], [document(1)])])].
expect := [u1_deleted == true, u2_present == true, plan_warning_kind("u2") == "NoEffect"].
```

### REQ-PER-165 — Naming conventions
- **Statement:** A naming convention renames entities deterministically, never produces an invalid name, handles collisions by policy, and does not change any reference.
- **Priority:** should

#### AC-PER-165.1 — Convention properties
- **Criterion:** For 10,000 generated names and conventions, `apply` is idempotent, yields a valid name or a `NameCannotComply` warning, respects `max_len`, and the sorted multiset of ids of references is unchanged by `RenameByConvention`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, naming_case, holds(per.apply_convention(N) == per.apply_convention(per.apply_convention(N))) & holds(per.result_valid_or_warned(N)) & holds(per.length_within_max(N))).
evidence := sampled(gen.NamingCase, 10000).
```

#### AC-PER-165.2 — Collision policy
- **Criterion:** A RenameByConvention collision follows the convention's policy: an Error policy fails the plan, and a Number policy appends _2 by id order. Fails when an Error policy plans the rename, or a Number policy does not append the suffix.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [two_assets_colliding_on("rock"), convention_with_policy("Error"), convention_with_policy("Number")].
do := [batch_plan([rename_by_convention("Error")]), batch_plan([rename_by_convention("Number")])].
expect := [plan_failed(1) == true, names_after_plan(2) == ["rock", "rock_2"]].
```

#### AC-PER-165.3 — apply is pure and follows its steps
- **Criterion:** For every name and convention, apply(convention, entity) returns the same result for equal inputs and follows the steps of splitting into words, applying the case, adding the kind prefix and tag suffixes in tag order, and checking allowed and max_len. Fails when equal inputs give different results, or a result differs from these steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, naming_case, holds(apply(convention(C), entity(C)) == naming_expected_result(C))).
evidence := universal.
```

#### AC-PER-165.4 — No invalid name; NameCannotComply keeps the entity
- **Criterion:** Applying a convention never produces an invalid name: a name that cannot comply is a plan warning NameCannotComply and the entity is left unchanged. Fails when an invalid name is produced, or a non-complying entity is changed without that warning.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, naming_case, (holds(cannot_comply(C)) => holds(array.any(plan_warnings(C), Same(name_cannot_comply(entity_id(C)))) and entity_after(C) == entity(C))))
    & all(C, naming_case, holds(cannot_comply(C) or valid_name(apply_convention(C)))).
evidence := [universal, universal].
```

### REQ-PER-696 — Batch limits
- **Statement:** A project operation batch holds at most 256 operations, 100,000 targets and 1,024 changed documents, and its compiled batch is at most MAX_APPEND_BATCH_BYTES.
- **Priority:** must

#### AC-PER-696.1 — Operation, target and document limits
- **Criterion:** The limits are limit.per_batch_ops_max = 256, limit.per_batch_targets_max = 100000 and limit.per_batch_documents_max = 1024, and every accepted batch is within them. Fails when a limit has another value, or an accepted batch exceeds one of them.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_batch_ops_max == 256 and limit.per_batch_targets_max == 100000 and limit.per_batch_documents_max == 1024)
    & all(B, batch_case, (holds(accepted(B)) => holds(array.len(operations(B)) =< limit.per_batch_ops_max and target_count(B) =< limit.per_batch_targets_max and documents_changed(B) =< limit.per_batch_documents_max))).
evidence := [concrete, universal].
```

#### AC-PER-696.2 — Compiled batch size
- **Criterion:** Every accepted compiled batch is at most MAX_APPEND_BATCH_BYTES. Fails when a compiled batch larger than MAX_APPEND_BATCH_BYTES is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, compiled_batch_case, (holds(accepted(B)) => holds(compiled_batch_bytes(B) =< limit.max_append_batch_bytes))).
evidence := universal.
```

### REQ-PER-697 — Permissions and agent actors
- **Statement:** A batch carries the capabilities of every compiled command; an actor lacking one is refused at plan time naming the command; an agent actor's document changes land on its own branches; an agent batch it cannot complete never starts.
- **Priority:** must

#### AC-PER-697.1 — Missing capability refused at plan time
- **Criterion:** An actor lacking the capability of one compiled command is refused by qry:project.batch_plan with err:permission.denied naming that command. Fails when the plan is returned, or the error does not name the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [actor_lacking_capability("cmd:asset.delete"), batch_with_delete_of("rock")].
do := [batch_plan(batch_with_delete_of("rock"))].
expect := [error_code == "permission.denied", error_detail_command == "cmd:asset.delete"].
```

#### AC-PER-697.2 — Agent changes land on agent branches
- **Criterion:** An agent actor's document changes land on its own branches of the documents. Fails when an agent batch changes a branch other than its own.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [agent_actor("a1"), project_with_documents(2)].
do := [batch_apply_as(agent("a1"), [catalog_assign(["rock"], add_tags(["a"]))])].
expect := [changed_branches_owned_by_agent == true, main_branches_changed == 0].
```

#### AC-PER-697.3 — Agent batch it cannot complete never starts
- **Criterion:** A project-scope table step is authorized like the other steps, so an agent batch containing a step it cannot authorize never starts. Fails when such a batch starts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [agent_actor_lacking_project_scope_capability("a1"), batch_with_project_scope_step()].
do := [batch_apply_as(agent("a1"))].
expect := [batch_started == false, error_code == "permission.denied"].
```

### REQ-PER-698 — Operation semantics
- **Statement:** Each operation compiles to the stated commands with the stated effect on tags, collections, folders and references; operations apply in list order against the evolving state.
- **Priority:** must

#### AC-PER-698.1 — CatalogAssign set semantics
- **Criterion:** For every CatalogAssign, the tags and collections after apply are the union of the added and the difference of the removed, and a given folder replaces the folder. Fails when a tag or collection differs from that union and difference, or a given folder does not replace the folder.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, catalog_assign_case, holds(tags_after(C) == set.difference(set.union(tags_before(C), add_tags(C)), remove_tags(C)) and collections_after(C) == set.difference(set.union(collections_before(C), add_collections(C)), remove_collections(C)) and (folder_given(C) -> folder_after(C) == folder_value(C) ; folder_after(C) == folder_before(C)))).
evidence := universal.
```

#### AC-PER-698.2 — MoveFolder depth bound
- **Criterion:** For every MoveFolder, a target path deeper than 8 after the move is refused with err:project.batch_invalid, and a target path of depth at most 8 is not refused with that code. Fails when a deeper target is not refused with err:project.batch_invalid, or a valid target is refused with it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, move_folder_case, (holds(target_depth_after(C) > 8) => holds(plan_outcome(C) == Err("project.batch_invalid"))) & (holds(target_depth_after(C) =< 8) => holds(plan_outcome(C) \== Err("project.batch_invalid")))).
evidence := universal.
```

#### AC-PER-698.3 — Rename onto an existing name keeps one copy
- **Criterion:** For every RenameTag or RenameCollection whose target name already exists on an entity, the entity ends with exactly one copy of it. Fails when any holder ends with two copies.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rename_case, holds(array.all(holders(C), E => array.count(names_after(C, E), Same(to(C))) == 1))).
evidence := universal.
```

#### AC-PER-698.4 — Repair compiles to cmd:dep.repair
- **Criterion:** A Repair operation compiles to the cmd:dep.repair command. Fails when a Repair operation compiles to any other command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, repair_operation_case, holds(compiled_commands(O) == [cmd:dep.repair(repair_entries(O))])).
evidence := universal.
```

#### AC-PER-698.5 — SetFlags compiles to cmd:catalog.info_set
- **Criterion:** A SetFlags operation compiles to the cmd:catalog.info_set command. Fails when a SetFlags operation compiles to any other command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, set_flags_case, holds(compiled_commands(O) == [cmd:catalog.info_set(targets(O))])).
evidence := universal.
```

#### AC-PER-698.6 — List-order application
- **Criterion:** Operations apply in list order against the evolving state, so RenameTag followed by CatalogAssign of the new tag is valid. Fails when that batch is refused, or its operations apply out of list order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_asset("rock"), tag_on_asset("old", "rock")].
do := [batch_apply([rename_tag("old", "new"), catalog_assign(["rock"], add_tags(["new"]))])].
expect := [batch_error_absent == true, tags_of("rock") == ["new"]].
```

## 7. Tests

### TEST-PER-160 — Plan and apply suite
- **Verifies:** AC-PER-160.1, AC-PER-160.2, AC-PER-161.1, AC-PER-160.3, AC-PER-160.4, AC-PER-160.5, AC-PER-160.6, AC-PER-160.7, AC-PER-160.8, AC-PER-160.9, AC-PER-161.2
- **Method:** property tests of plan equals execution and of listing completeness; integration test of the stale plan.

### TEST-PER-162 — Atomicity and undo suite
- **Verifies:** AC-PER-162.1, AC-PER-163.1, AC-PER-162.2, AC-PER-162.3, AC-PER-162.4, AC-PER-163.2, AC-PER-163.3
- **Method:** property test with injected failures and crash points; round-trip test over a five-document project.

### TEST-PER-164 — Replace and delete suite
- **Verifies:** AC-PER-164.1, AC-PER-164.2, AC-PER-164.3, AC-PER-164.4, AC-PER-164.5, AC-PER-164.6, AC-PER-164.7
- **Method:** property test of replacement; integration test of the refusal and the order.

### TEST-PER-165 — Naming suite
- **Verifies:** AC-PER-165.1, AC-PER-165.2, AC-PER-165.3, AC-PER-165.4
- **Method:** property test over generated names and conventions.

### TEST-PER-697 — Batch limits suite
- **Verifies:** AC-PER-696.1, AC-PER-696.2
- **Method:** property tests of the batch limits and of the compiled batch size.

### TEST-PER-698 — Permissions suite
- **Verifies:** AC-PER-697.1, AC-PER-697.2, AC-PER-697.3
- **Method:** integration tests of the plan-time refusal, agent branches and agent batch start.

### TEST-PER-699 — Operation semantics suite
- **Verifies:** AC-PER-698.1, AC-PER-698.2, AC-PER-698.3, AC-PER-698.4, AC-PER-698.5, AC-PER-698.6
- **Method:** property tests of the catalog, folder, rename, repair and flag semantics; integration test of list-order application.

