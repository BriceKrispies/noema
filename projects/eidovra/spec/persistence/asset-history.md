# Asset version history: per-asset revisions, visual comparison and restoration

Owner: PER. Decisions: ADR-1468 (an asset's history is the filtered revision history of its document; there is no second history). Requirements: REQ-PER-170 to REQ-PER-174.
Revisions, branches and render comparison are `revisions-branches.md`, `diff-merge.md` and `commands-history-revision-branch.md`; this file adds the per-entity view of them for the asset browser and the asset editors: which revisions changed one asset, what it looked like, and how to put one back.

## 1. The asset's history

An asset is embedded in its document (ADR-0211), so its history is the revisions of the document's branch in which the asset's stored value differs from the value in the revision's parent. The change test is by value hash: `asset_hash(rev) = H(canonical encoding of the Asset with every node, component and mount)`,
and a revision is in the asset's history iff `asset_hash(rev) != asset_hash(parent(rev))`, or the asset is created or deleted by it. Merge revisions are in the history of an asset iff the merged value differs from the first parent's. [checks: PC-C3-46, PC-C3-47, AC-PER-170.2, AC-PER-170.3, AC-PER-170.4]

### type:AssetRevision

- **Owner:** PER

```rust
pub struct AssetRevision {
    pub revision: RevisionId,
    pub parents: Vec<RevisionId>,
    pub time: Timestamp,                    // from the revision's metadata; display only
    pub author: ActorLabel,
    pub label: SmolStr,                     // the command label of the revision
    pub change: AssetChange,
    pub asset_hash: ContentHash,
    pub thumbnail: ThumbnailState,          // asset-catalog.md §5, keyed by this revision's resolved key
    pub also_changed: u32,                  // other entities of the document the same revision changed
}

pub enum AssetChange { Created, Edited { nodes_changed: u32 }, Renamed, Deleted, Restored }
```

### qry:revision.asset_history — Revisions that changed an asset

- **Satisfies:** REQ-PER-170
- **Parameters:** `{ document: Id<Document>, branch: BranchId, asset: Id<Asset>, after: Option<RevisionId>, limit: u32 }` with `limit` 1..=256
- **Result:** `{ revisions: Vec<AssetRevision>, next: Option<RevisionId>, history_complete: bool }` newest first.
- **Errors:** `err:document.not_found`, `err:branch.not_resident`, `err:branch.document_mismatch`, `err:revision.not_loaded`, `err:branch.history_not_loaded`

`history_complete = false` when the loaded history of the branch ends before the asset's creation (`branch.load_history`, `commands-history-revision-branch.md` §3 is the way to load more). The query never loads history itself (effects stay at the boundary). [checks: AC-PER-170.1]

## 2. Visual comparison

### cmd:revision.asset_compare — Render an asset at two revisions and compare

- **Satisfies:** REQ-PER-171
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, from: Option<RevisionId>, to: RevisionId, threshold: u32, view: ThumbnailView, size: ThumbnailSize }`
- **Result:** `()`. A job; the result is a derived artifact announced by `evt:revision.compared` (the event of `cmd:revision.compare`), with the body `AssetComparison`.
- **Errors:** `err:document.not_found`, `err:revision.not_loaded`, `err:revision.asset_absent`; asynchronous: `err:revision.render_failed`
- **Undo:** None (`NoEntry`).
- **Surfaces:** MCP tool `revision_asset_compare`; CLI `eidovra revisions asset-compare`; UI: `ui:panel.scene_revision_compare`.

```rust
pub struct AssetComparison {
    pub from_thumb: ContentHash, pub to_thumb: ContentHash,           // renders at `size` of the two states
    pub differing_pixels: u64, pub total_pixels: u64, pub regions: Vec<Rect>,   // `diff-merge.md` §4 exact regional counts
    pub structural: Vec<DiffItem>,                                    // `qry:revision.diff` restricted to the asset, at most `limit.per_diff_items_max`
    pub only_in: Option<CompareSide>,                                 // the asset exists in one side only
}
```

The render of each side uses the document value of that revision and the project's current libraries and art direction (the libraries are not versioned per branch, `library-scope.md`), and the comparison of pixels is exact over the canonical render with the per-channel `threshold` (`diff-merge.md` §4). `view` selects the frame or binding as in `ThumbnailView`.
`from = None` compares against the empty state (the asset's creation). An asset that does not exist at `from` or `to` is `only_in`, not an error, except when it exists at neither (`err:revision.asset_absent`). [checks: PC-C3-48, AC-PER-171.2, AC-PER-171.3, AC-PER-171.4]

## 3. Restoration

### cmd:revision.asset_restore — Restore one asset to its value at a revision

- **Satisfies:** REQ-PER-172
- **Payload:** `{ document: Id<Document>, branch: BranchId, asset: Id<Asset>, revision: RevisionId, mode: RestoreMode }`
- **Result:** `{ revision: RevisionId, restored_nodes: u32, orphaned_entries: u32 }`
- **Errors:** `err:document.not_found`, `err:branch.not_resident`, `err:branch.document_mismatch`, `err:branch.checked_out_by_agent`, `err:revision.not_found`, `err:revision.not_loaded`, `err:revision.asset_absent`, `err:revision.restore_blocked`, `err:project.degraded`
- **Undo:** `Edit` (revision kind `Edit`, undoable): one step restores the value before the restore.
- **Surfaces:** MCP tool `revision_asset_restore`; CLI `eidovra revisions asset-restore`; UI: `ui:panel.scene_revision_compare` "Restore this version", `ui:panel.scene_asset_catalog` inspector history list.

`RestoreMode` is `InPlace`, `AsNew` or `Undelete`. `AsNew` creates a new asset in the document with the old value and fresh authored ids (the current asset is untouched; the new name is the old name with the suffix ` (restored)` made unique); `RestoreMode::InPlace` replaces the current asset's stored value by the old value **with the same ids**, so every reference to the asset and to its nodes stays valid. [checks: PC-C3-49, AC-PER-172.5, AC-PER-172.6, AC-PER-172.7]

**InPlace rules.**

1. `InPlace` requires the asset to exist at the branch head. `Undelete` is for an asset deleted at the head: it re-creates the asset with its old ids, and is allowed only if none of those ids is in use in the project (`err:revision.restore_blocked`, `details.blockers` names the users of the ids).
2. After replacing the value, every reference **into** the asset (rows R02, R06 to R11, R20, R25, R26, instance overlay entries, variant overlay entries, override layers anchored to its nodes) is checked. A reference that still resolves is kept. A reference to a node that the old value lacks:
   - a `Reject` or `Cascade` row of another entity (an animation channel target, a collider endpoint) makes the restore **blocked**: `err:revision.restore_blocked` with `details.blockers` (the holder and row), and nothing changes. The user resolves them first or restores `AsNew`.
   - an overlay entry or override-layer anchor is **kept and orphaned** (`composition.md` §4.4) and counted in `orphaned_entries`; no correction is deleted.
3. Override layers and manual pixel corrections of the asset (EDIT) are part of the document and are **not** restored: restoration changes the source value only and the corrections reconcile onto it (`non-destructive/reconciliation.md`); a correction that no longer anchors is parked as a conflict, never dropped.
4. The restore is one revision on the named branch; it is a new head, never a rewrite of history. An agent actor may restore only on a branch it owns.
[checks: AC-PER-172.8, AC-PER-172.9, AC-PER-172.10, AC-PER-172.11, AC-PER-172.12]

## 4. Requirements

### REQ-PER-170 — Asset history is exact
- **Statement:** `qry:revision.asset_history` lists exactly the revisions of the branch whose asset value hash differs from the parent's (and creations and deletions), newest first, with the stated change kind.
- **Priority:** must

#### AC-PER-170.1 — History equals the reference
- **Criterion:** For 2,000 generated branches of up to 200 revisions with edits to several assets, the pages of `qry:revision.asset_history` for each asset concatenated equal the reference filter of the revisions by asset hash change, with the right `AssetChange` for each, and `history_complete` is false exactly when the loaded history does not reach the asset's creation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, asset_history_case, holds(per.asset_history_pages(B) == per.reference_asset_history(B)) & holds(per.history_complete_flag(B) == per.reaches_creation(B))).
evidence := sampled(gen.AssetHistoryCase, 2000).
```

#### AC-PER-170.2 — Asset history is the revisions whose value hash changed

- **Criterion:** The asset history of a branch is the list of its revisions whose stored asset value hash differs from the hash of the revision parent. Fails when a generated branch yields a history with a revision whose hash equals its parent hash, or omits a revision whose hash differs from its parent.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, asset_history_case,
        holds(per.asset_history(B)
              == array.filter(per.branch_revisions(B), R => per.asset_hash(R) \== per.asset_hash(per.parent(R))))).
evidence := universal.
```

#### AC-PER-170.3 — Membership also covers creation and deletion

- **Criterion:** A revision is in an asset history if and only if its asset hash differs from its parent hash, or the revision creates or deletes the asset. Fails when a revision is listed without either change, or is absent from the history with one of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, asset_revision_case,
        holds(per.in_asset_history(R)
              == ((per.asset_hash(R) \== per.asset_hash(per.parent(R))) or per.creates_or_deletes_asset(R)))).
evidence := universal.
```

#### AC-PER-170.4 — A merge is in the history iff its value differs from the first parent

- **Criterion:** A merge revision is in an asset history if and only if its merged asset value differs from the value of its first parent. Fails when a merge whose merged value equals its first parent value is listed, or one that differs is not listed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, merge_revision_case,
        holds(per.in_asset_history(M) == (per.asset_hash(M) \== per.asset_hash(per.first_parent(M))))).
evidence := universal.
```

### REQ-PER-171 — Visual comparison of asset revisions
- **Statement:** Two states of an asset are rendered canonically and compared exactly; the structural diff is restricted to the asset; an asset present on one side only is reported.
- **Priority:** must

#### AC-PER-171.1 — Exact and deterministic comparison
- **Criterion:** For a fixture asset edited in one node between two revisions, `AssetComparison.differing_pixels` equals the reference count at threshold 0, is identical on native and wasm32, `structural` lists the changed node and no change outside the asset, and `from = None` yields `only_in = To`.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("asset_two_revisions"), compare_threshold(0)].
golden := stored_golden_image(criterion("AC-PER-171.1")).
tolerance := exact.
expect := [differing_pixels_equals_reference, structural_lists_only_changed_node, from_none_gives_only_in_to, results_equal_on_wasm32].
```

#### AC-PER-171.2 — Each side renders its revision with the current libraries

- **Criterion:** Each side of a `cmd:revision.asset_compare` is rendered from the document value of its revision, with the project current libraries and art direction. Fails when a side is rendered from the current document value instead of its revision, or with libraries of its own revision that differ from the current ones.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("asset_two_revisions_with_library_change"), compare_threshold(0)].
do := [compare_asset("hero", "r1", "r2")].
golden := stored_golden_image(criterion("AC-PER-171.2")).
tolerance := exact.
expect := [side_from_revision_value("r1") == true, side_uses_current_libraries == true].
```

#### AC-PER-171.3 — Pixel comparison is exact at the per-channel threshold

- **Criterion:** The pixel comparison of `cmd:revision.asset_compare` is exact over the canonical render of each side at the per-channel `threshold` of the command, as `diff-merge.md` section 4 defines the count. Fails when the counted pixels differ from the exact count that section 4 gives at that threshold.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("asset_two_revisions"), compare_threshold(2)].
do := [compare_asset("hero", "r1", "r2")].
golden := stored_golden_image(criterion("AC-PER-171.3")).
tolerance := exact.
expect := [differing_pixels_equal_exact_count_at_threshold(2) == true].
```

#### AC-PER-171.4 — An asset on one side only is reported as only_in

- **Criterion:** An asset that exists at one side of a comparison is reported as `only_in`, and `from = None` compares against the empty state; `err:revision.asset_absent` is returned only when the asset exists at neither revision. Fails when an asset present on one side returns an error, or an asset absent from both sides returns `only_in` instead of the error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_present_only_at("r2", "hero"), asset_absent_at_both("ghost")].
do := [asset_compare("hero", "none", "r2"), asset_compare("ghost", "r1", "r2")].
expect := [only_in_side(1) == "To", error_code(2) == "revision.asset_absent"].
```

### REQ-PER-172 — Restore one asset without losing work
- **Statement:** `cmd:revision.asset_restore` replaces one asset with its older value as one undoable revision, keeping every reference that resolves, refusing a restore that would break a hard reference, orphaning (never deleting) overlay entries and corrections, and never rewriting history.
- **Priority:** must

#### AC-PER-172.1 — In-place restore preserves ids and references
- **Criterion:** For 2,000 generated documents and restores, the restored asset's stored value equals its value at the revision, every reference that resolved before still resolves or the command returned `err:revision.restore_blocked` with the blocking holders, and the other assets and scenes of the document are byte-identical.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, restore_case, holds(per.restored_value_equals_old(R)) & holds(per.references_resolve_or_blocked(R)) & holds(per.other_entities_unchanged(R))).
evidence := sampled(gen.RestoreCase, 2000).
```

#### AC-PER-172.2 — Overrides and corrections survive
- **Criterion:** Restoring an asset to a revision before node N existed leaves an instance overlay entry addressed to N stored and `Orphaned`, leaves a correction layer anchored to N parked as a conflict with its pixel count unchanged, and one undo restores both to `Live`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_node_added_after_revision("r5"), overlay_entry_to_node, correction_layer_anchored_to_node(120)].
do := [asset_restore_in_place("r5"), conflict_list(), undo()].
expect := [entry_status_after(1) == "Orphaned", conflict_pixels_after(2) == 120, entry_status_after(3) == "Live", correction_pixels_after(3) == 120].
```

#### AC-PER-172.3 — Hard references block
- **Criterion:** Restoring an asset to a version that lacks a node targeted by an animation channel of another asset or by a collider endpoint returns `err:revision.restore_blocked` naming that channel and that collider endpoint, changes nothing, and `RestoreMode::AsNew` succeeds with the current asset untouched.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_clip_channel_targeting_node, asset_with_collider_endpoint_targeting_node, old_revision_without_node].
do := [asset_restore_in_place(), asset_restore_as_new()].
expect := [error_code(1) == "revision.restore_blocked", list_contains(blockers(1), the_channel), list_contains(blockers(1), the_collider_endpoint), document_unchanged_by(1), new_asset_exists_after(2), current_asset_unchanged_by(2)].
```

#### AC-PER-172.4 — Restore is a new revision
- **Criterion:** After a restore the history of the branch has one more revision, every earlier revision is unchanged, the restored asset's history lists the restore with `AssetChange::Restored`, and an agent restore on another actor's branch returns `err:branch.checked_out_by_agent`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_history(10), agent_actor, other_actor_branch].
do := [asset_restore_in_place("r5"), asset_history(), agent_restore_on_other_branch()].
expect := [revisions_added(1) == 1, earlier_revisions_unchanged, first_history_row_change(2) == "Restored", error_code(3) == "branch.checked_out_by_agent"].
```

#### AC-PER-172.5 — AsNew creates a new asset with the old value and fresh ids

- **Criterion:** `cmd:revision.asset_restore` in mode `AsNew` creates a new asset in the document whose value, modulo ids, is the old value, with fresh authored ids, and the current asset is unchanged. Fails when the new asset value differs from the old value, reuses an authored id of the current asset, or the current asset changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_asset("hero", revision("r1")), current_asset_changed_since("r1")].
do := [asset_restore_as_new("hero", "r1")].
expect := [new_asset_value_modulo_ids(1) == revision_value("r1"), new_asset_ids_disjoint(1) == true, current_asset_unchanged(1) == true].
```

#### AC-PER-172.6 — AsNew name is the old name with a unique suffix

- **Criterion:** The name of an asset restored in mode `AsNew` is the old name with the suffix ` (restored)`, made unique in the document. Fails when the first restore of an unclashed name is not `hero (restored)`, or two assets of the document share a name after restores.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_asset("hero")].
do := [asset_restore_as_new("hero", "r1"), asset_restore_as_new("hero", "r1")].
expect := [name_after(1) == "hero (restored)", names_unique_after(2) == true].
```

#### AC-PER-172.7 — InPlace keeps the ids and every resolving reference

- **Criterion:** `cmd:revision.asset_restore` in mode `InPlace` replaces the stored value of the asset by its value at the revision, with the same authored ids, and every reference to the asset and its nodes that resolved before still resolves. Fails when an authored id of the asset changes, or a reference that resolved before no longer resolves.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_references("hero"), revision_snapshot("r5")].
do := [asset_restore_in_place("hero", "r5")].
expect := [stored_value_equals_snapshot(1) == true, asset_ids_unchanged(1) == true, references_resolve_after(1) == true].
```

#### AC-PER-172.8 — InPlace is refused when the asset is absent at the head

- **Criterion:** `cmd:revision.asset_restore` in mode `InPlace` on an asset that does not exist at the branch head is refused and changes nothing. Fails when the restore succeeds for such an asset, or changes the document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_deleted_at_head("hero"), revision_snapshot("r3")].
do := [asset_restore_in_place("hero", "r3")].
expect := [restore_refused(1) == true, document_unchanged_by(1) == true].
```

#### AC-PER-172.9 — Undelete re-creates the asset with its old ids

- **Criterion:** `cmd:revision.asset_restore` in mode `Undelete` of an asset deleted at the head re-creates it with its old authored ids. Fails when the asset is not re-created, or is re-created with ids different from its old ids.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_deleted_at_head("hero", ids(["ast_1", "nod_1"]))].
do := [asset_restore_undelete("hero")].
expect := [asset_exists_after(1) == true, asset_ids_after(1) == ["ast_1", "nod_1"]].
```

#### AC-PER-172.10 — Undelete is refused when an old id is in use

- **Criterion:** `cmd:revision.asset_restore` in mode `Undelete` returns `err:revision.restore_blocked` with `details.blockers` naming the users of the ids whenever one of the old ids is in use in the project. Fails when an undelete succeeds while an old id is in use, or the blockers do not name every user of those ids.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, undelete_case,
        holds(array.any(undelete_ids(R), I => project.id_in_use(R, I)))
        => holds(cmd:revision.asset_restore(document(R), branch(R), asset(R), revision(R), Undelete()) == Err("revision.restore_blocked")
                 and restore_blockers(R) == id_users(R))).
evidence := universal.
```

#### AC-PER-172.11 — Overlay entries and anchors are kept and orphaned

- **Criterion:** A restore that removes a node addressed by an overlay entry or an override-layer anchor keeps that entry, marks it orphaned and counts it in `orphaned_entries`, deleting no correction. Fails when the entry is deleted, is not orphaned, or is not counted in `orphaned_entries`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_overlay_entry_to_node("hero", "nod_B"), override_anchor_to_node("hero", "nod_B"), revision_without_node("hero", "nod_B")].
do := [asset_restore_in_place("hero", "r_without")].
expect := [orphaned_entries(1) == 2, overlay_entry_present_after(1) == true, entry_status_after(1) == "Orphaned"].
```

#### AC-PER-172.12 — Overrides and corrections are not restored

- **Criterion:** `cmd:revision.asset_restore` changes the source value only: override layers and manual pixel corrections are not restored, and a correction that no longer anchors is parked as a conflict rather than dropped. Fails when an override layer or correction is reverted to its value at the revision, or a non-anchoring correction is deleted instead of parked.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_overrides_and_corrections("hero"), revision_snapshot("r2")].
do := [asset_restore_in_place("hero", "r2")].
expect := [overrides_after(1) == overrides_before(1), correction_pixels_after(1) == correction_pixels_before(1), non_anchoring_corrections_parked(1) == true, non_anchoring_corrections_dropped(1) == 0].
```

### REQ-PER-173 — History is bounded by the loaded history
- **Statement:** The queries read only the loaded history and never load it themselves; a deep history is loaded by `cmd:branch.load_history` and the answer says when it is incomplete.
- **Priority:** must

#### AC-PER-173.1 — No hidden loads
- **Criterion:** `qry:revision.asset_history` and `cmd:revision.asset_compare` over a branch whose history is not loaded return `err:branch.history_not_loaded` or `err:revision.not_loaded` and emit no store effect.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [branch_with_unloaded_history].
do := [asset_history(), asset_compare()].
expect := [error_code(1) == "branch.history_not_loaded", error_code(2) == "revision.not_loaded", effects_emitted == 0].
```

### REQ-PER-174 — Asset history scale
- **Statement:** The asset history of an asset in a branch of 10,000 loaded revisions returns its first page within a bounded time using per-revision asset hashes cached in the revision index.
- **Priority:** should

#### AC-PER-174.1 — Page budget
- **Criterion:** `qry:revision.asset_history` over 10,000 loaded revisions returns the first 64 rows within 100 ms at the 95th percentile of 50 queries on HW-A.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-HIST-L".
hardware := "HW-A".
percentile := 95.
threshold := 100.
runs := 50.
```

## 5. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:revision.asset_absent` | The asset exists at none of the compared or restored revisions. | `asset`, `revision` |
| `err:revision.restore_blocked` | A hard reference would break, or an old id is in use. | `blockers` |

## 6. Tests

### TEST-PER-170 — Asset history suite
- **Verifies:** AC-PER-170.1, AC-PER-173.1, AC-PER-174.1
- **Method:** property test against a reference filter; integration test of the no-load rule; the performance regression on the stated workload.

### TEST-PER-171 — Asset comparison suite
- **Verifies:** AC-PER-171.1
- **Method:** golden comparison on the fixture with the exact counts, on native and wasm32.

### TEST-PER-172 — Restore suite
- **Verifies:** AC-PER-172.1, AC-PER-172.2, AC-PER-172.3, AC-PER-172.4
- **Method:** property test of restore equality and reference resolution; integration tests of orphaning, blocking and branch ownership.

### TEST-PER-547 — Asset history membership (new checks)
- **Verifies:** AC-PER-170.2, AC-PER-170.3, AC-PER-170.4
- **Method:** property

### TEST-PER-548 — Asset comparison (new checks)
- **Verifies:** AC-PER-171.2, AC-PER-171.3, AC-PER-171.4
- **Method:** golden-image, integration

### TEST-PER-549 — Asset restore (new checks)
- **Verifies:** AC-PER-172.5, AC-PER-172.6, AC-PER-172.7, AC-PER-172.8, AC-PER-172.9, AC-PER-172.10, AC-PER-172.11, AC-PER-172.12
- **Method:** property, integration

