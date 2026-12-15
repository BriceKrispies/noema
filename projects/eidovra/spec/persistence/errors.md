# Error codes of the persistence area

Owner: PER. Codes follow the `err:<namespace>.<name>` form of DATA `errors.md` and ARCH `commands.md` §6. Each row names the
code, its meaning and the file that raises it. Details are the structured fields named in the raising file. Codes owned by
DATA (`err:validate.*`) are listed in DATA `errors.md` and are used here unchanged.

## 1. store.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:store.locked` | another process holds the writer lock | `layouts.md` §4, `store-api.md` §6 |
| `err:store.read_only` | a write was requested on a read-only open | `store-api.md` §6, `layouts.md` §3 |
| `err:store.corrupt` | a complete record or object failed its checksum or decode, mid-file; or a stored `outgoing` set differs from the derived set on open (details `reason` `outgoing_mismatch`, `document`) | `pack-format.md` §7, `object-model.md` §3.1, `store-api.md` §4 |
| `err:store.write_failed` | an append, sync or copy failed; details `reason` (`io`, `quota_exceeded`, `disk_full`) | `store-api.md` §6, `layouts.md` §3 |
| `err:store.object_missing` | a root or reference names an object not in the store | `dependencies-cache-gc.md` §1.3, §5 |
| `err:store.object_too_large` | an object exceeds `OBJECT_BYTES_MAX` | `object-model.md` §4 |
| `err:store.record_too_large` | a record payload exceeds `RECORD_PAYLOAD_MAX` (or `COMMIT_PAYLOAD_MAX`); nothing is written | `pack-format.md` §3, `store-api.md` §6 |
| `err:store.pack_too_large` | a pack would exceed the platform's addressable size (wasm32 bound in `pack-format.md` §8.3), or its `Object` record count would exceed `MAX_PACK_OBJECTS` (details `reason = object_count`) | `store-api.md` §6, `pack-format.md` §7, `pack-format.md` §8.3 |
| `err:store.location_invalid` | the location kind is not supported by the adapter or the layout, or the handle is not usable | `store-api.md` §8, `layouts.md` §1 |
| `err:store.compaction_failed` | the rewrite failed before the atomic replace; the old store is intact | `dependencies-cache-gc.md` §3 |
| `err:store.compaction_unsupported` | the layout or platform cannot replace atomically | `pack-format.md` §6 |
| `err:store.unsupported_format` | a version greater than the reader's maximum | `migration.md` §1 |
| `err:store.migration_failed` | a migration refused a field; the store is unchanged | `migration.md` §2 |
| `err:store.batch_too_large` | an append batch exceeds `MAX_APPEND_BATCH_BYTES` | `store-api.md` §1, `transactions.md` §3 |
| `err:store.source_too_large` | an import source exceeds `IMPORT_SOURCE_MAX_BYTES` (or `_WASM`) | `import-export.md` §4 |
| `err:store.not_found` | the location does not exist | `store-api.md` §6 |
| `err:store.confirmation_required` | a destructive store action needs `confirmed` | `store-api.md` §8, `commands-project-document.md` §1 |
| `err:store.target_exists` | a `WriteFolder` target folder exists and `overwrite` is false; nothing written; details `folder` | `store-requests-io.md` §1 |
| `err:store.write_partial` | a `WriteFolder` failed and some written entries could not be removed (details `written`, `failed`), or an overwrite replaced entries that cannot be restored | `store-requests-io.md` §1 |

Diagnostics (not errors, reported with the result of a successful open or lookup): `store.tail_truncated`
(`autosave-recovery.md` §4), the scan reason `scan_limit` in `pack-format.md` §7, and `store.derived_corrupt`
(`dependencies-cache-gc.md` §4.2, ADR-0871), which turns a cache hit with a bad `output_hash` into a miss.

## 2. project.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:project.not_found` | no project with the id | `commands-project-document.md` §1 |
| `err:project.limit_exceeded` | `MAX_PROJECTS_PER_STATE` (64) reached | `commands-project-document.md` §2 |
| `err:project.already_open` | the project or location is open | `commands-project-document.md` §2 |
| `err:project.opening` | the location is being opened in this session | `commands-project-document.md` §2 |
| `err:validate.wait_lock_ms_too_large` | `wait_lock_ms` above `limit.per_wait_lock_ms_max` (60,000), in `project.open`, `autosave.recover` | `commands-project-document.md` §2, `autosave-recovery.md` §4.2 |
| `err:project.unsaved_changes` | a close with dirty documents and `confirmed` false (ADR-0869); details `documents` | `commands-project-document.md` §2 |
| `err:project.no_location` | save without a bound location | `commands-project-document.md` §2 |
| `err:project.target_exists` | save-as or export target exists and `force` is false | `commands-project-document.md` §2 |
| `err:project.in_use` | close while an agent session is open | `commands-project-document.md` §2 |
| `err:project.no_recovery` | discard-recovery without pending recovery | `commands-project-document.md` §2 |
| `err:project.degraded` | the project refuses writes after a store failure | `layouts.md` §5 |
| `err:project.pin_limit` | a pin would exceed `MAX_PINS_PER_PROJECT`; details `limit` | `object-model.md` §3.2 |
| `err:project.cross_project` | one command names documents of two projects; details `projects` | `transactions.md` §4 |

## 3. document.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:document.not_found` | no document with the id in the project | `commands-project-document.md` §3 |
| `err:document.not_open` | the document is not open in the session | `commands-project-document.md` §3 |
| `err:document.already_open` | the document is already open | `commands-project-document.md` §3 |
| `err:document.limit_exceeded` | `MAX_DOCUMENTS_PER_PROJECT` (1,024) reached | `commands-project-document.md` §3 |
| `err:document.too_many_open` | `MAX_OPEN_DOCUMENTS` (64) reached | `commands-project-document.md` §3 |
| `err:document.not_dirty` | `document.revert` of a document whose head equals its saved head | `commands-project-document.md` §3 |
| `err:document.unsaved_changes` | close of a dirty document with `confirmed` false (ADR-0869) | `commands-project-document.md` §3 |
| `err:document.in_use` | an agent session holds a branch of the document | `commands-project-document.md` §3 |
| `err:document.referenced` | delete refused by a referrer (details `referrers`) | `commands-project-document.md` §3, `dependencies-cache-gc.md` §1.2 |

## 4. history.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:history.nothing_to_undo` | the undo stack is empty | `history-undo.md` §4 |
| `err:history.nothing_to_redo` | the redo stack is empty | `history-undo.md` §4 |
| `err:history.position_out_of_range` | goto position outside the stacks | `history-undo.md` §4 |
| `err:history.project_conflict` | a project-stack undo or redo found a table entry that no longer holds the value the entry recorded; details `table`, `key` | `history-undo.md` §4 (H9) |
| `err:history.limit_invalid` | undo limit outside `UNDO_LIMIT_MIN`..=`UNDO_LIMIT_MAX` | `history-undo.md` §8 |

## 5. revision.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:revision.not_found` | no revision with the id, or not reachable from the branch head | `revisions-branches.md` §14, `history-undo.md` §5 |
| `err:revision.not_loaded` | the revision or its document value is not in the `RevisionIndex` | `commands-history-revision-branch.md` §2, `diff-merge.md` §1 |
| `err:revision.limit_invalid` | `revision.list` limit above `limit.per_revision_list_max` (1,000); details `max` | `commands-history-revision-branch.md` §2 |
| `err:revision.limit_exceeded` | `MAX_LOADED_REVISIONS` (4,096) reached | `revisions-branches.md` §11 |
| `err:revision.not_head` | revert target's document changed after it on the branch | `history-undo.md` §5 |
| `err:revision.id_collision` | two revision objects share a `RevisionId` | `revisions-branches.md` §2 |
| `err:revision.command_too_large` | command encoding above `REVISION_COMMAND_MAX_BYTES` | `revisions-branches.md` §2 |
| `err:revision.checkpoint_exists` | checkpoint name already used in the document | `commands-history-revision-branch.md` §2 |
| `err:revision.checkpoint_not_found` | no such checkpoint name | `commands-history-revision-branch.md` §2 |
| `err:revision.checkpoint_name_invalid` | checkpoint name grammar; details `reason` | `commands-history-revision-branch.md` §2 |
| `err:revision.message_too_long` | checkpoint message above `limit.per_revision_message_bytes_max` (256 bytes); details `max` | `commands-history-revision-branch.md` §2 |
| `err:revision.replay_decode` | a stored command does not decode | `replay-determinism.md` §3 |
| `err:revision.replay_mismatch` | a replayed root differs from the stored root | `replay-determinism.md` §3 |
| `err:revision.diff_too_large` | diff above `DIFF_ITEMS_MAX`, or render regions above `DIFF_REGIONS_MAX` | `diff-merge.md` §1, §4 |
| `err:revision.render_failed` | the canonical renderer failed for a view | `diff-merge.md` §4 |

## 6. branch.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:branch.not_found` | no branch with the id | `revisions-branches.md` §14 |
| `err:branch.document_mismatch` | branch does not belong to the document | `revisions-branches.md` §14 |
| `err:branch.not_resident` | the target value is not in memory | `revisions-branches.md` §7 |
| `err:branch.checked_out_by_agent` | the branch is owned by an agent and the actor is not its owner (ADR-0867) | `revisions-branches.md` §6 |
| `err:branch.name_invalid` | name grammar failed; details `reason` | `revisions-branches.md` §4 |
| `err:branch.name_exists` | name already used in the document | `commands-history-revision-branch.md` §3 |
| `err:branch.reserved_name` | reserved name or prefix | `revisions-branches.md` §4 |
| `err:branch.limit_exceeded` | per-document, per-project or resident limit | `revisions-branches.md` §11 |
| `err:branch.depth_too_large` | `branch.load_history` depth above `limit.per_dag_walk_max` (4,096); details `max` | `commands-history-revision-branch.md` §3 |
| `err:branch.in_use` | bound by an actor, or owned by an open session | `revisions-branches.md` §10 |
| `err:branch.default_protected` | `main` or `project` cannot be deleted | `revisions-branches.md` §10 |
| `err:branch.head_moved` | fast-forward expected head differs | `revisions-branches.md` §9 |
| `err:branch.not_fast_forward` | target is not an ancestor of source | `revisions-branches.md` §9 |
| `err:branch.scope_diverged` | project registries differ | `revisions-branches.md` §9 |
| `err:branch.history_too_deep` | ancestry walk above `DAG_WALK_MAX` | `revisions-branches.md` §11 |
| `err:branch.history_not_loaded` | an ancestor or base revision is not loaded; details `missing` | `revisions-branches.md` §7, `diff-merge.md` §2 |
| `err:branch.merge_conflict` | merge has conflicts; details `conflicts` | `diff-merge.md` §5 |
| `err:branch.merge_invalid` | merged project fails validation; details `issues` | `diff-merge.md` §5 |
| `err:branch.merge_ambiguous_base` | more than one minimal common ancestor (criss-cross) | `diff-merge.md` §2 |

## 7. autosave.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:autosave.invalid_interval` | interval outside `AUTOSAVE_INTERVAL_MIN_MS`..=`AUTOSAVE_INTERVAL_MAX_MS` | `autosave-recovery.md` §2 |
| `err:autosave.not_recoverable` | `autosave.recover` named a location that is not in the recovery list; details `location` | `autosave-recovery.md` §4.2 |
| `err:autosave.probe_too_many` | `autosave.probe` named more than `RECOVERY_PROBE_MAX` locations; details `max`, `actual` | `autosave-recovery.md` §4.2 |

## 8. Shared DATA codes used by PER

`err:validate.project_not_open`, `err:validate.invalid_name`, `err:validate.id_exhausted` and `err:validate.import_invalid`
are defined by DATA `errors.md` and are used here unchanged. A document description that fails its limit, NFC or control-character
rule is `err:validate.invalid_name` with `field` = `description` and `reason` = `too_long`, `not_nfc` or `control_character`
(DATA `errors.md`, `limits.md` row `MAX_DOC_DESCRIPTION_BYTES`); PER has no description code of its own.

## 9. Rule

Codes in §1 to §7 are the complete set raised by PER. A code is not added to this file without an entry in the raising
file, and a raising file names only codes listed here. Removed in this revision: the transaction code for several documents of one project
(`transactions.md` §4 now allows several documents in one project).

## 10. Testing

Each code appears in at least one test of `tests.md` that asserts the code and the no-change result.
