# EDIT merge of override content across branches

Owner: EDIT. Basis: `model.md` §3 (`OverrideLayer`, `OverrideEntryKey`, `next_entry_key`), `reconciliation.md` §1 (reconciliation
after a document change), contracts §6.2 (replica-scoped authored ids), PER `persistence/diff-merge.md` §1.1 (DiffKey paths), ADR-0509
(entry identity per replica). Requirement REQ-EDIT-027. This file states the rule that
`_interfaces.md` row PER-1 refers to (DEF-EDIT-R1-018).

## 1. DiffKey paths

Every piece of override content has a stable DiffKey path in the document value (PER diff-merge.md §1.1). Ids are stable across
revisions (DATA REQ-DATA-004), so a path names the same datum on both branches.

| Datum | DiffKey path |
|---|---|
| Layer | `[Field("overrides"), Id(layer)]` |
| Layer field `name`, `host`, `enabled` or `next_entry_key` | `[Field("overrides"), Id(layer), Field(<name>)]` |
| Entry | `[Field("overrides"), Id(layer), Field("entries"), Key(entry)]`, where `Key` is the composite segment of `OverrideEntryKey` (`replica`, `counter`) |
| Conflict | `[Field("conflicts"), Id(conflict)]` (informational; see §2, rule 6) |

`Key(OverrideEntryKey)` is not a segment form that PER defines today. PER must accept it (DEF-PER-R2-490; ADR-0509 names it as a
cross-area need).

## 2. Merge rule

Inputs are the common ancestor `B`, the side `O` and the side `T`. The rules are symmetric in `O` and `T`.

1. **Layers.** A layer is merged by `Id<OverrideLayer>`. A layer present on one side only, and unchanged on the other side since `B`,
   is taken. A layer added with different content on both sides is a merge conflict on its layer path.
2. **Layer fields.** A field changed on one side only takes that side's value. A field changed differently on both sides is a merge
   conflict on its field path. `host` is fixed at creation (model.md §3), so a difference in `host` is always a merge conflict.
3. **`next_entry_key`.** Each replica's counter is the maximum of its values on the two sides. No counter is reused after the merge
   (INV-EDIT-002).
4. **Entries.** Entries are merged by `OverrideEntryKey`:
   a. an entry present on one side only, or changed or removed on one side only since `B`, takes that side's result;
   b. an entry with identical content on both sides is kept once;
   c. an entry changed or removed differently on both sides is a merge conflict on its entry path. Neither side is applied, and the
      merge produces no revision until the author resolves the conflict (PER merge-conflict reporting);
   d. an entry added on both sides under the same key with different content can occur only when one replica wrote two lineages from
      one base. It is handled as rule 4c.
5. **Pixel entries.** After rules 1 to 4, every `(binding, frame)` that has two Pixel entries in one layer (INV-EDIT-003) is a merge
   conflict on both entry paths. Two branches that paint the same frame with different replicas therefore report a conflict and do not
   silently keep both patches.
6. **Conflicts and derived state.** Conflict records are not merged. After the merge the document is reconciled (reconciliation.md §1),
   which recomputes the conflict map and allocates conflict ids from the merging replica. Entry states are derived, so no state is
   merged that reconciliation would not produce.
7. **Stored tree.** `Asset::nodes` is not part of this merge; DATA merges it.
8. **Limits.** After rules 1 to 5, a result with more than `MAX_LAYERS_PER_DOCUMENT` layers, or more than `MAX_ENTRIES_PER_DOCUMENT`
   entries, is reported as one merge conflict on the path `[Field("overrides")]` and produces no revision. Together with
   INV-EDIT-006 this bounds the conflicts of every stored document by `MAX_ENTRIES_PER_DOCUMENT` (ADR-0518). A layer whose host
   is absent after the merge is an orphan and is merged like any other layer (ADR-0519).

## 3. Determinism

The merged result depends only on `B`, `O` and `T` as sets of keyed values, not on which side is named first, on the iteration order of
the stores, or on the thread count (contracts §10 rule 7). Entries applied after the merge keep the application order of
precedence.md §2, which is key order, so the replica id is the first sort key (ADR-0509).

## 4. Undo

A merge is one revision of the document. Undoing it restores the revision before the merge (PER). EDIT adds no undo step of its own.
