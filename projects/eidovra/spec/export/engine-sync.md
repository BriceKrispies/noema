# Live engine sync and external modification of exported files

Owner: EXP. Decisions: ADR-1478 (sync is a host-driven re-run of a pipeline into a watched folder, with atomic replacement), ADR-1479 (an exported file changed by someone else is never overwritten without a decision). Requirements: REQ-EXP-180 to REQ-EXP-184.
Builds on `pipelines.md` (staging and move), `persistence/external-changes.md` (observation, hashing, states).

## 1. Model

A **sync target** is a stored pairing of a pipeline and a destination folder that a game engine watches. While sync is running, a change to the project's committed state re-runs the affected stages and replaces the changed output files, so the engine can hot-reload them.

### type:SyncTarget

- **Owner:** EXP

```rust
/// Prefix `syn`. Stored in `Project::engine_sync_targets` (DATA request CR-EXP-2).
pub struct SyncTarget {
    pub id: Id<SyncTarget>,
    pub name: ExportName,
    pub pipeline: Id<ExportPipeline>,
    pub location: ExternalLocation,        // persistence/external-changes.md §2; the destination folder, granted by the host
    pub trigger: SyncTrigger,
    pub debounce_ms: u32,                  // 100..=10_000, default 500
    pub on_modified: ModifiedPolicy,
}

pub enum SyncTrigger { OnCommit, OnSave, Manual }
pub enum ModifiedPolicy { Ask, Overwrite, SkipFile }   // for output files changed by someone else
```

Sync state is session state, never stored: `Stopped`, `Idle`, `Running`, `Waiting` (debouncing), `Blocked` (a modified file awaits a decision), `Failed`.

## 2. Behaviour

1. **Start.** `cmd:export.sync_start` marks the target running. The runtime observes the project's committed head. On start it runs the pipeline once (a full run) so the destination equals the project.
2. **Trigger.** On a trigger (`OnCommit`: the head of the active branch of any source document moved; `OnSave`: autosave or explicit save completed), a timer effect waits `debounce_ms` after the last trigger (`eff:Timer`), then computes the **affected stages** from the dependency graph (`persistence/dependency-graph.md`): a stage is affected if any of its sources is in the reverse closure of a changed entity. Unaffected stages are not recompiled.
3. **Compile, then write only changed files.** Affected stages compile in memory. The runtime compares each produced file's digest with the **last written digest** of that path recorded in the sync ledger (§3). A file whose digest is unchanged is not written. A changed file is written by the **atomic replace protocol** of §4.
4. **Order.** Within a run, data files are replaced before the manifest of their package, so a watching engine that reloads on manifest change sees a consistent set.
5. **Agents** may start and stop sync only for a sync target whose pipeline and sources are on their branch's view; sync always reads the **human's active branch heads**, never an agent branch, so agent work reaches the engine only after it is accepted.
6. **Never blocks editing.** Compile and write are jobs; a new trigger while a run is in flight marks the run stale and queues one rerun after it finishes (at most one queued).

## 3. The sync ledger and modification detection

The runtime keeps, per sync target, a **sync ledger** in session state: for each path it wrote, the BLAKE3 hash and size written. It is rebuilt at start by hashing the destination files that exist (`persistence/external-changes.md` §3 steps 1 and 2, reused): the ledger entry is the hash of the file as found if the run wrote it before in this project's recorded **sync manifest** (`<destination>/.eidovra-sync.json`, written by each run, holding the paths and digests it wrote and the project id). A file not in the manifest is **foreign**: it is never touched, never deleted.

Before replacing a file the runtime re-observes it. If its current hash differs from the ledger hash, or the path carries a **kept marker** (set by `Keep`, below), the file was **modified externally** (an engine tool re-saved it, or a person edited it). Then `on_modified` decides:

| Policy | Behaviour |
|---|---|
| `Ask` | the target becomes `Blocked`, the file is listed in `qry:export.sync_status` and the domain event `export.destination_modified` is emitted; nothing is written for that file; other files of the run continue to be written only if they are not in the same package as the modified one (a package is replaced as a unit) |
| `Overwrite` | the file is replaced; the previous bytes are first copied to `.eidovra-sync-backup/<run id>/<path>` and the replacement is reported |
| `SkipFile` | the file is left; the run reports it as skipped and the output is known to differ from the project |

`cmd:export.sync_resolve` applies a decision to a blocked file.

## 4. Atomic replace

Each file is written as: write `<path>.eidovra-tmp` in the same folder, verify size and digest, then replace `<path>` by an atomic rename (native: rename over the existing file; browser: one `Effect::Store` batch that swaps the entry). A failure leaves the old file intact and removes the temporary file. A crash leaves at most `*.eidovra-tmp` files and the previous complete files; the next start removes the temporary files named in the sync manifest. A watching engine therefore never reads a partial file.

## 5. Commands and queries

### cmd:export.sync_target_set — Create or update a sync target

- **Satisfies:** REQ-EXP-180
- **Payload:** `{ project: Id<Project>, id: Option<Id<SyncTarget>>, target: SyncTargetSpec }`
- **Result:** `Id<SyncTarget>`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`, `err:export.sync_invalid`, `err:export.pipeline_not_found`, `err:export.name_invalid`, `err:export.name_taken`, `err:external.location_invalid`, `err:validate.id_exhausted`
- **Undo:** One step restores the previous target or removes the new one.
- **Surfaces:** MCP tool `export_sync_target_set`; CLI `eidovra export sync-target`; UI: `ui:panel.scene_pipelines` Sync tab.

### cmd:export.sync_target_remove — Remove a sync target

- **Satisfies:** REQ-EXP-180
- **Payload:** `{ project, id }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`, `err:export.sync_running`
- **Undo:** One step restores it.
- **Surfaces:** MCP tool `export_sync_target_remove`; CLI `eidovra export sync-target-remove`; UI: `ui:panel.scene_pipelines` Sync tab context menu.

### cmd:export.sync_start — Start syncing

- **Satisfies:** REQ-EXP-181
- **Payload:** `{ project, id: Id<SyncTarget> }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`, `err:export.sync_running`, `err:export.pipeline_invalid`, `err:external.unreadable`
- **Undo:** None (session state).
- **Surfaces:** MCP tool `export_sync_start`; CLI `eidovra sync` (blocking watch mode, §7); UI: `ui:panel.scene_pipelines` Sync Start.

### cmd:export.sync_stop — Stop syncing

- **Satisfies:** REQ-EXP-181
- **Payload:** `{ project, id }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`
- **Undo:** None (session state).
- **Surfaces:** MCP tool `export_sync_stop`; CLI: SIGINT of `eidovra sync`; UI: `ui:panel.scene_pipelines` Sync Stop.

Stopping lets a run in flight finish its current file and cancels the rest of the run at a file boundary.

### cmd:export.sync_run_now — Run a sync immediately

- **Satisfies:** REQ-EXP-181
- **Payload:** `{ project, id, full: bool }`
- **Result:** `()`; progress by job events.
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`, `err:export.sync_blocked`
- **Undo:** None (session state).
- **Surfaces:** MCP tool `export_sync_run_now`; CLI `eidovra export sync-once`; UI: `ui:panel.scene_pipelines` Sync Run now.

`full = true` recompiles every stage regardless of the dependency analysis.

### cmd:export.sync_resolve — Decide for a modified file

- **Satisfies:** REQ-EXP-182
- **Payload:** `{ project, id, path: SmolStr, decision: ModifiedDecision, confirm_lose: u32 }` with `ModifiedDecision` one of `Overwrite`, `Keep`, `AcceptIntoProject`; `confirm_lose` is required when `decision` is `Overwrite` and is the number of externally modified files the decision replaces (1 for the named path), as the dry run reports it for the same state.
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`, `err:export.sync_path_unknown`, `err:export.sync_not_modified`, `err:destructive.confirm_mismatch` (details `expected`, `actual`)
- **Undo:** None (session state). The backup that `Overwrite` writes to `.eidovra-sync-backup/<run id>/<path>` is the recovery: copying it back over the path restores the removed external edit.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when `decision` is `Overwrite`; removes the external edit of the exported file; the dry run reports the counts by kind (files) and the paths in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP tool `export_sync_resolve`; CLI `eidovra export sync-resolve`; UI: `ui:panel.scene_pipelines` Sync modified-file rows (Overwrite and Keep per file).

`Overwrite` replaces with a backup and clears the kept marker of the path. `Keep` records the content hash of the external file that was kept as the **kept marker** on that path's sync ledger entry (a field of the ledger entry, session state). The ledger hash is not changed; it remains the digest the runtime last wrote. The target is no longer blocked for the file at this moment, but while the marker is set the file counts as modified externally whatever its current hash, so the next export write over that path is refused with `err:export.destination_modified` (the target is blocked again, the file is listed in `qry:export.sync_status`) and nothing is written for it. A write over the path proceeds only after an `Overwrite` decision (which backs up and clears the marker) or after an `AcceptIntoProject` import has completed (the project then holds the external content, and the marker is cleared at that point). The project keeps its own value in the meantime. `AcceptIntoProject` is offered only for files whose kind has an import path (a PNG that is an exported atlas or sprite sheet of a sprite in the project) and starts the import command of that kind as a separate user action; the marker stays until that import completes.

### qry:export.sync_status — Sync state

- **Satisfies:** REQ-EXP-183
- **Parameters:** `{ project, id: Option<Id<SyncTarget>> }`
- **Result:** `Vec<SyncStatus { id, state: SyncState, last_run: Option<PipelineRunSummary>, modified: Vec<SyncModified { path, ledger_hash, current_hash }>, skipped: Vec<SmolStr>, pending_triggers: u32 }>`
- **Errors:** `err:project.not_found`, `err:export.sync_not_found`

## 6. Effects at the boundary

The core emits `Job(Compile)`, `Timer` (debounce), `WriteFiles` or `Store` (replace), `Job(HashExternal)` for re-observation, and `Emit`. File watching of the destination is the host's, reported by `cmd:external.observe` for ledger paths (`persistence/external-changes.md` §3). Every path comes from the pipeline's derived and mapped names under the granted folder; the core never constructs a path outside it (`err:export.path_invalid`).

## 7. Requirements

### REQ-EXP-180 — Sync targets are stored values
- **Statement:** Sync targets are project content with validated structure and undo.
- **Priority:** must

#### AC-EXP-180.1 — Validation
- **Criterion:** `sync_target_set` rejects `debounce_ms` 99 and 10,001, an unknown pipeline and an invalid location with the stated errors, removing a running target returns `err:export.sync_running`, and each success is undone by one `history.undo`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pipeline("p1"), running_target("t1")].
do := [set_debounce(99), set_debounce(10001), set_unknown_pipeline(), set_location("../x"), remove("t1"), set_valid(), undo()].
expect := [error_codes_1_2_all("export.sync_invalid"), error_code(3) == "export.pipeline_not_found", error_code(4) == "external.location_invalid", error_code(5) == "export.sync_running", targets_after(7) == targets_before(6)].
```

### REQ-EXP-181 — Sync writes only what changed, atomically, in a consistent order
- **Statement:** A sync run recompiles only affected stages, writes only files whose digest differs from the ledger, replaces files atomically with each package's manifest last, and a crash leaves the previous complete files.
- **Priority:** must

#### AC-EXP-181.1 — Minimal and equal output
- **Criterion:** For 1,000 generated projects and edit sequences, after each sync run the destination equals the output of a full pipeline run, the set of rewritten files equals the files whose digest changed, and recompiled stages equal the affected stages of the dependency graph.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, sync_edit_case, holds(exp.destination_after_sync(S) == exp.full_run_output(S)) & holds(exp.rewritten_files(S) == exp.changed_digest_files(S)) & holds(exp.recompiled_stages(S) == exp.affected_stages(S))).
evidence := sampled(gen.SyncEditCase, 1000).
```

#### AC-EXP-181.2 — Atomic replacement
- **Criterion:** With a crash injected at every write step of a run, every destination file is either its previous complete version or its new complete version, no file is partial, and the next start removes `*.eidovra-tmp` files named in the sync manifest.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_destination(20), edit_changing(8)].
do := [run_with_crash_at_every_step(), restart()].
expect := [every_file_old_or_new, no_partial_file, tmp_files_removed_after(2)].
```

#### AC-EXP-181.3 — Debounce and stale runs
- **Criterion:** 50 commits within the debounce window start one run; a commit during a run queues exactly one rerun; editing remains responsive (no command waits on the run).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [running_sync(debounce_ms: 500)].
do := [fifty_commits_within_window(), commit_during_run()].
expect := [runs_started(1) == 1, queued_reruns(2) == 1, commands_blocked_by_run == 0].
```

### REQ-EXP-182 — External modification of exported files is detected and never overwritten silently
- **Statement:** A destination file whose hash differs from the ledger is modified; with `Ask` nothing in its package is written until a decision, `Overwrite` backs up first, `SkipFile` reports; foreign files are never touched.
- **Priority:** must

#### AC-EXP-182.1 — Policies
- **Criterion:** The run report carries `err:export.destination_modified` for the edited file. For a destination with one externally edited file in a package of 3 files and one foreign file, `Ask` blocks the package and emits one `export.destination_modified` event; `Overwrite` writes after copying the previous bytes to the backup folder; `SkipFile` leaves the file and lists it as skipped; in every case the foreign file's bytes are unchanged. After `Keep` on the edited file, the next run that would write it reports `err:export.destination_modified` and writes nothing for it until an `Overwrite` or a completed `AcceptIntoProject` decision; an `Overwrite` whose `confirm_lose` differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_destination, externally_edited_file_in_package, foreign_file].
do := [run_with_ask(), run_with_overwrite(), run_with_skip()].
expect := [state_after(1) == "Blocked", events(1, "export.destination_modified") == 1, package_unwritten_after(1), backup_equals_previous_bytes(2), file_new_after(2), skipped_listed(3), foreign_bytes_unchanged_all].
```

#### AC-EXP-182.2 — Touch without change
- **Criterion:** A destination file touched with equal bytes is not modified: no event, no block.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_destination].
do := [touch_file_with_equal_bytes(), run()].
expect := [events == 0, state_after(2) == "Idle"].
```

### REQ-EXP-183 — Sync status is complete
- **Statement:** `qry:export.sync_status` reports the state, last run, modified and skipped files and pending triggers.
- **Priority:** must

#### AC-EXP-183.1 — Status equals state
- **Criterion:** After each step of a generated scenario the reported state, modified list and skipped list equal the reference machine's.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, sync_scenario, holds(exp.reported_status(S) == exp.reference_status(S))).
evidence := sampled(gen.SyncScenario, 1000).
```

### REQ-EXP-184 — Sync never reads agent branches
- **Statement:** Sync compiles from the human's active branch heads; agent branch changes do not reach the destination until accepted.
- **Priority:** must

#### AC-EXP-184.1 — Branch isolation
- **Criterion:** A commit on an agent branch of a source document causes no sync run and no destination change; accepting the branch causes one run that writes the changed files.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [running_sync, agent_branch_of_source_document].
do := [agent_commits_edit(), accept_branch()].
expect := [runs_started(1) == 0, destination_unchanged_by(1), runs_started(2) == 1, files_changed(2) > 0].
```

## 8. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:export.sync_not_found` | No sync target with the id. | `id` |
| `err:export.sync_invalid` | A field of the target is out of range. | `field`, `reason` |
| `err:export.sync_running` | The target is running. | `id` |
| `err:export.sync_blocked` | Modified files await a decision. | `paths` |
| `err:export.sync_path_unknown` | The path is not in the sync ledger. | `path` |
| `err:export.sync_not_modified` | The file is not modified. | `path` |
| `err:export.destination_modified` | A destination file changed externally and the policy requires a decision (carried by the run report and the domain event `export.destination_modified`). | `path`, `ledger_hash`, `current_hash` |

## 9. Tests

### TEST-EXP-180 — Sync target suite
- **Verifies:** AC-EXP-180.1, AC-EXP-183.1
- **Method:** integration test of validation and undo; property test of the status machine.

### TEST-EXP-181 — Sync run suite
- **Verifies:** AC-EXP-181.1, AC-EXP-181.2, AC-EXP-181.3, AC-EXP-184.1
- **Method:** property test of minimal and equal output; integration tests with crash injection, debounce and branch isolation.

### TEST-EXP-182 — External modification suite
- **Verifies:** AC-EXP-182.1, AC-EXP-182.2
- **Method:** integration tests over a synced destination fixture.

## Owned event

| Event | Payload (`DetailValue::Map`) | Emitted by |
|---|---|---|
| `evt:export.destination_modified` | `target: Id`; `path: Text`; `policy: Text` | the sync run (`cmd:export.sync_start`) |

Emitted by the sync run when a destination file changed externally and the policy is `Ask` (§6).

## Terms (WG-6849)

- **Sync target** (`term:sync-target`): A project record naming an engine project folder and the policy by which exports are written into it (`SyncTarget`).
