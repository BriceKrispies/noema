# Persistence, history and revisions (PER)

Owner: PER. Scope: object model, native pack, directory and OPFS layouts, store API, revisions and branches, undo and
redo, commands and queries, diff, render comparison and three-way merge, autosave and recovery, migration, dependencies,
derived cache and GC, replay, import and export, transactions, error codes, tests.

## Contents

1. Object model: `object-model.md`
2. Native pack format: `pack-format.md`
3. Layouts (directory, OPFS, selection, locks, degraded projects): `layouts.md`
4. Store API: `store-api.md`
5. Revisions, branches, checkout: `revisions-branches.md`
6. Undo, redo, revert: `history-undo.md`
7. Commands for project and document: `commands-project-document.md`
8. Commands for history, revision, branch, autosave, and their queries: `commands-history-revision-branch.md`
9. Diff, render comparison and three-way merge: `diff-merge.md`
10. Autosave and recovery: `autosave-recovery.md`
11. Format migration: `migration.md`
12. Dependencies, derived cache, GC: `dependencies-cache-gc.md`
13. Deterministic replay: `replay-determinism.md`
14. Import and export: `import-export.md`
15. Transactions: `transactions.md`
16. Error codes: `errors.md`
17. Tests: `tests.md`
18. Interfaces and contract issues: `_interfaces.md`
    Library scope and branch isolation: `library-scope.md`; closed documents: `closed-documents.md`; entity owner and project lookup: `target-resolution.md`; document activate and revert: `commands-document-activate-revert.md`; store request encoding: `store-encoding.md`
19. Decisions: `spec/decisions/ADR-0850.md` to `ADR-0860.md` (earlier), and `ADR-0861.md` to `ADR-0865.md` and `ADR-0866.md` to `ADR-0875.md` (latest: closed-document retention and the recovery list, ADR-0874; the pin table of the project root, ADR-0875) (first revision:
    identity by object hash and counters in the root; the Commit record; history loaded before use; per-document heads
    with one revision moving every changed branch; the pending batch of degraded saves)

## Counts

Counted by `python tools/specval.py --check --area PER` (run from the repository root).

## Definitions

Requirements REQ-PER-001 to REQ-PER-131 (the numbers in use) with their acceptance criteria; invariants INV-PER-001 to INV-PER-011;
commands and queries as listed in the command files; tests TEST-PER-001 to TEST-PER-131 (one per requirement, as
listed in `tests.md`); errors as listed in `errors.md`.

## Files added by the scene slice

| File | Content |
|---|---|
| `asset-catalog.md` | Folders, tags, collections, search, thumbnails, asset variants and templates; REQ-PER-140 to 147 |
| `dependency-graph.md` | Referrers, dependencies, impact, unused entities, missing references and repair; REQ-PER-150 to 155 |
| `project-operations.md` | Project-wide operations: plan, preview, atomic apply, undo, naming conventions; REQ-PER-160 to 165 |
| `asset-history.md` | Per-asset history, visual comparison, restore; REQ-PER-170 to 174 |
| `external-changes.md` | External links, detection of modification, resolution; REQ-PER-180 to 185 |
| `evolution.md` | Stored additions, compatibility policy, view mode, crash recovery of the new operations; REQ-PER-190 to 194 |
