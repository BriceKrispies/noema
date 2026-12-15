# Autosave and recovery

Owner: PER. Contract basis: contracts §3 (timers are host events), §9.1 (`autosave.*`), §15 (durability); ARCH
`effects-jobs.md` (timer effects) and `domain-events.md` (`TimerFired`); SEC `host.clock` capability; ADR-0854
(autosave as durability and marker), ADR-0862 (state restored after a crash). Records: `pack-format.md` §4.3
(`Checkpoint`) and §4.4 (`Commit`); `store-api.md` §3 (`Append`, `Sync`).

## 1. Model

Autosave is not a second copy of the project. It has two effects:

1. **Durability of committed batches.** Every top-level command already appends its revision and ref updates at D0
   (`pack-format.md` §5). Autosave issues `Sync(Flushed)` so that the committed batches reach the disk.
2. **A recovery marker.** It writes an `Autosave` checkpoint with the current heads. Recovery reads the marker to report the
   time of the last autosave and whether work is pending.
[checks: AC-PER-070.3, AC-PER-070.4, AC-PER-070.5]

Autosave never moves `saved_heads` and never changes any document value (REQ-PER-070). It does not select the state that
a reopen restores: the state is always the last committed batch (ADR-0862). [checks: AC-PER-070.6, AC-PER-070.1]

## 2. Timer and commands

- The host owns the clock (SEC `host.clock`). For each open project with autosave enabled, the host arms a timer with key
  `autosave.<project-text>` through `cmd:app.timer_set` (ARCH `effects-jobs.md`).
- Interval: the default is the value of the preference `files.recover_interval_s` (ASE `editor/pixel-editor/parity/part-d-preferences.md`
  §1.3: 60 s, range 5 to 3600 s). `AUTOSAVE_INTERVAL_DEFAULT_MS` is that value in milliseconds: the preference value times 1,000, so
  60,000 with the default preference. `AUTOSAVE_INTERVAL_MIN_MS` = 5,000 and `AUTOSAVE_INTERVAL_MAX_MS` = 3,600,000 equal the
  preference range (5 s and 3600 s) and are the bounds of `cmd:autosave.configure`. PER does not hold a second default: when the
  preference changes, the host issues `autosave.configure` with the new value (REQ-PER-123). Stated difference from pixel editor:
  its Data Recovery default is 2 minutes, and Eidovra keeps 60 s.
- When the timer fires, the host observes `DomainEvent::TimerFired` and issues `autosave.run { project }`.
- `autosave.run` algorithm: if the project is read-only, return `Ok` and emit nothing (REQ-PER-071). If no batch was
  committed since the last autosave (`pending == false`), return `Ok` and emit nothing. Otherwise emit
  `Store(Append { records: [Checkpoint(Autosave { heads, at })], sync: Flushed, purpose: Autosave })`, and set `pending` to
  false when the output arrives successfully.
- `autosave.flush` does the same as `run` regardless of `pending`, for an explicit user or agent request.
- A failed autosave degrades the project (`layouts.md` §5) and reports `err:store.write_failed`; the timer is re-armed
  so that the next attempt happens at the next interval.
[checks: PC-C3-50, AC-PER-070.7, AC-PER-123.2, AC-PER-123.3, AC-PER-123.4, AC-PER-070.8, AC-PER-071.2, AC-PER-070.9, AC-PER-070.10, AC-PER-070.11, AC-PER-070.12, AC-PER-070.13]

### type:AutosaveState — Per-project autosave state (session)

- **Owner:** PER

```rust
pub struct AutosaveState {
    pub enabled: bool,
    pub interval_ms: u32,                 // in the three bounds of §2
    pub pending: bool,                    // a batch was committed since the last successful autosave
    pub last_autosave_at: Option<Timestamp>,
    pub last_save_at: Option<Timestamp>,
    pub recovery_pending: bool,           // set by the open pipeline when the restored heads differ from the save heads (§4)
}
```

The state of a session with no project: autosave is enabled by default (`files.recover_enabled` is on, `editor/pixel-editor/parity/part-d-preferences.md` section 1.3), the interval is `AUTOSAVE_INTERVAL_DEFAULT_MS` = 60,000 (section 2), nothing is pending and no autosave or save has happened. [checks: AC-PER-540.1, AC-PER-540.2, AC-PER-540.3]

```noema autosave_state.initial
def autosave_state.initial :: autosave_state.
autosave_state.initial := AutosaveState(true, 60000, false, None(), None(), false).
```

### REQ-PER-070 — Autosave runs on the timer and never moves saved heads

- **Statement:** With autosave enabled, an autosave is attempted at each due time and writes only when batches are pending; an autosave makes committed batches durable and never changes `saved_heads` or any document value.
- **Priority:** must

#### AC-PER-070.1 — Cadence and saved heads (see also `commands-history-revision-branch.md` §4)

- **Criterion:** For 500 generated sessions with random edits and intervals of 5 s to 60 s on a fake clock, an autosave is emitted at each due time with pending batches and never otherwise, and `saved_heads` is unchanged by every autosave, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, session(random_edits)), fake_clock(interval_s(5, 60))].
expect := [autosave_emitted_at_due_time_with_pending(), no_autosave_otherwise(), saved_heads_unchanged_by_autosave()].
```

## 3. Durability bound

With autosave enabled, the window of uncommitted-to-disk batches is bounded: at most one interval of D0 batches can be lost
at a crash. The window is reported by `qry:autosave.status` as `pending_changes`. The bound is a property of the sync
point, not of the save. A user who needs no loss in the window closes the project: `project.close` syncs before it closes
(`commands-project-document.md` §2). [checks: PC-C3-51, AC-PER-070.14, AC-PER-070.15]

#### AC-PER-070.2 — Autosave is host-only

- **Criterion:** For 1,000 generated commands of `cmd:autosave.run` and `cmd:autosave.probe`, each issued by an actor of Human or agent trust, each returns `err:permission.denied` with no store request and no state change, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, autosave_command_case,
        holds(actor_trust(C) == Human() or actor_trust(C) == Agent())
        => (holds(cmd:autosave.run(C) == Err("permission.denied") and cmd:autosave.probe(C) == Err("permission.denied")
                and store_requests(C) == array.empty())
            & (next(C, cmd:autosave.run(C)) ~~ C)
            & (next(C, cmd:autosave.probe(C)) ~~ C))).
evidence := sampled(gen.AutosaveCommandCase, 1000).
```

#### AC-PER-070.3 — Autosave issues Sync(Flushed)

- **Criterion:** An autosave with committed batches issues `Sync(Flushed)` so that every committed batch reaches the disk. Fails when an autosave that has committed batches emits no sync request, or emits one that is not `Flushed`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_committed_batches("p1", 3)].
do := [autosave_run("p1")].
expect := [store_sync_mode(1) == "Flushed", committed_batches_on_disk(1) == 3].
```

#### AC-PER-070.4 — Autosave writes a recovery marker with the current heads

- **Criterion:** An autosave writes an `Autosave` checkpoint holding the current heads, and recovery reads that marker for the time of the last autosave. Fails when the checkpoint is missing, is not an `Autosave` checkpoint, or holds heads other than the current heads.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_committed_batches("p1", 2)].
do := [autosave_run("p1")].
expect := [checkpoint_kind(1) == "Autosave", checkpoint_heads(1) == current_heads("p1")].
```

#### AC-PER-070.5 — Top-level commands append at D0

- **Criterion:** Every top-level command appends its revision and ref updates at durability level D0. Fails when a top-level command completes without appending its revision and ref updates, or appends them at another level.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open("p1")].
do := [top_level_command("layer.set")].
expect := [appended_at_durability(1) == "D0", revision_appended(1) == true].
```

#### AC-PER-070.6 — Autosave changes no document value

- **Criterion:** An autosave never changes a document value, so the document values before and after an autosave are equal. Fails when an autosave changes any document value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pending_batches("p1")].
do := [autosave_run("p1")].
expect := [document_values_equal_before(1) == true].
```

#### AC-PER-070.7 — The host arms the autosave timer for each open project

- **Criterion:** For each open project with autosave enabled, the host arms a timer with key `autosave.<project>` through `cmd:app.timer_set`. Fails when an open project with autosave enabled has no armed timer, or the key differs from `autosave.<project>`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_autosave("p1")].
do := [project_opened("p1")].
expect := [timer_set_command(1) == "app.timer_set", timer_key(1) == "autosave.p1"].
```

#### AC-PER-070.8 — A fired timer runs an autosave for its project

- **Criterion:** When the timer `autosave.<project>` fires, the host observes `DomainEvent::TimerFired` and issues `autosave.run` for that project. Fails when a fired timer issues no `autosave.run`, or issues it for another project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_autosave("p1"), timer_armed("autosave.p1")].
do := [timer_fires("autosave.p1")].
expect := [domain_event(1) == "TimerFired", autosave_run_issued_for(1) == "p1"].
```

#### AC-PER-070.9 — No pending batches means Ok and no emission

- **Criterion:** `autosave.run` on a project with no batch committed since its last autosave returns `Ok` and emits nothing. Fails when such a run returns an error or emits any effect.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_no_pending_batches("p1")].
do := [autosave_run("p1")].
expect := [returns_ok(1) == true, effects_emitted(1) == 0].
```

#### AC-PER-070.10 — Pending batches append an Autosave checkpoint and clear pending

- **Criterion:** `autosave.run` with batches pending appends one `Checkpoint(Autosave)` record with sync `Flushed` and purpose `Autosave`, and clears `pending` when the output arrives successfully. Fails when the appended record, sync or purpose differs, or `pending` stays true after success.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pending_batches("p1")].
do := [autosave_run("p1")].
expect := [record_kind(1) == "Checkpoint(Autosave)", sync_mode(1) == "Flushed", purpose(1) == "Autosave", pending_after(1) == false].
```

#### AC-PER-070.11 — Autosave flush ignores pending

- **Criterion:** `autosave.flush` writes an `Autosave` checkpoint like `autosave.run`, regardless of `pending`. Fails when `autosave.flush` with no pending batches emits nothing, or emits a record other than the `Autosave` checkpoint.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_no_pending_batches("p1")].
do := [autosave_flush("p1")].
expect := [effects_emitted(1) == 1, record_kind(1) == "Checkpoint(Autosave)"].
```

#### AC-PER-070.12 — A failed autosave degrades the project

- **Criterion:** A failed autosave degrades the project and reports `err:store.write_failed`. Fails when the project is not degraded after the write fails, or the reported error is another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pending_batches("p1"), store_write_fails("p1")].
do := [autosave_run("p1")].
expect := [project_degraded(1) == true, error_code(1) == "store.write_failed"].
```

#### AC-PER-070.13 — Timer re-armed after a failed autosave

- **Criterion:** After a failed autosave the timer `autosave.<project>` is re-armed for the next interval. Fails when no timer is armed after the failure, or the re-armed interval differs from the project interval.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pending_batches("p1"), store_write_fails("p1"), interval_ms("p1", 60000)].
do := [autosave_run("p1")].
expect := [timer_armed_after(1) == "autosave.p1", timer_interval_ms_after(1) == 60000].
```

#### AC-PER-070.14 — Crash loss is at most one interval of batches

- **Criterion:** With autosave enabled, a crash loses at most one interval of committed D0 batches. Fails when a crash after 60 seconds of committed batches loses batches committed more than one interval before the crash.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, session_with_autosave(60))].
do := [crash_at_random_point()].
expect := [lost_batches_age_s_max =< 60].
```

#### AC-PER-070.15 — Status reports the pending changes window

- **Criterion:** `qry:autosave.status` reports the durability window as `pending_changes` of the project. Fails when the status omits `pending_changes`, or reports a value that differs from the number of batches not yet synced to disk.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_unsynced_batches("p1", 4)].
do := [autosave_status("p1")].
expect := [field(result(1), "pending_changes") == 4].
```

#### AC-PER-070.16 — Autosave writes only to the bound store

- **Criterion:** Autosave writes only to the bound store of the project, and no command payload can redirect that write. Fails when an autosave write targets a store other than the project bound store for any command case.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, autosave_command_case,
        holds(store_target(cmd:autosave.run(project(C))) == bound_store(project(C)))).
evidence := universal.
```

## 4. Recovery

At open, after the `Scan` and `Heads` steps (`store-api.md` §4), the pipeline restores the heads of the newest committed
batch, which the scan reports (`ScanSummary::heads`). The newest `Save` checkpoint gives the saved heads. Then: [checks: PC-C3-52, AC-PER-073.1]

- `recovery_pending` is true when the restored heads differ from the saved heads for any branch (ADR-0862 clause 3). A truncated
  uncommitted tail does not set it; the scan reports it only by the diagnostic `store.tail_truncated`. The working state is the
  restored state, and each document whose checked-out head differs from its saved head is dirty.
- The user chooses one of three actions, each a command:
  - **Keep** (default): the working state stays. Documents remain dirty, and the next `project.save` makes it saved.
  - **Discard** (`project.discard_recovery`, `commands-project-document.md` §2): heads reset to the save heads, or to the
    `base` of a branch created after the save, and a document created after the save is removed (`commands-project-document.md` §2); undo stacks cleared.
  - **Inspect** (`qry:revision.list`, `qry:revision.get`, `revision.load`, by branch name with no checkout, ADR-0867): the
    revisions are present; nothing is changed.
- Recovery never replays commands. The state is the stored state of the committed heads (ADR-0852 as amended by ADR-0861).
- If the scan reports an uncommitted or damaged tail (`pack-format.md` §7), the project opens at the last committed batch
  and a diagnostic `store.tail_truncated` is emitted; the recovery decision uses the batches that survived.
[checks: PC-C3-53, AC-PER-072.2, AC-PER-072.3, AC-PER-072.4, AC-PER-072.5, AC-PER-072.6, AC-PER-072.7, AC-PER-072.8]

### REQ-PER-072 — Recovery opens the last committed state and asks before discarding

- **Statement:** A project opens at the heads of its last committed batch, whether or not an autosave marker is newer than the save; `recovery_pending` is set exactly when those heads differ from the save heads, and no head changes without a user or agent command.
- **Priority:** must

#### AC-PER-072.1 — Recovery selection

- **Criterion:** For 1,000 generated stores with random save, autosave and edit batches, the opened heads equal the heads of the last committed batch in 100% of cases; `recovery_pending` equals (opened heads ≠ save heads) in 100% of cases; and no head differs from the stored heads until a command runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history,
        holds(opened_heads(H) == last_committed_heads(H))
    & holds(recovery_pending(H) == (opened_heads(H) \== save_heads(H)))
    & holds(heads_before_command(H) == stored_heads(H))).
evidence := sampled(gen.StoreHistory, 1000).
```

#### AC-PER-072.2 — Recovery pending when any branch head differs

- **Criterion:** A project opened after a crash has `recovery_pending` true when the restored heads differ from the saved heads for any branch. Fails when `recovery_pending` is false while some branch restored head differs from its saved head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_branches([("main", saved("h1"), restored("h2")), ("alt", saved("h3"), restored("h3"))])].
do := [project_open("p1")].
expect := [recovery_pending_after(1) == true].
```

#### AC-PER-072.3 — A truncated tail does not set recovery_pending

- **Criterion:** A project opened over a store with an uncommitted or damaged tail does not set `recovery_pending`, and reports only the diagnostic `store.tail_truncated`. Fails when `recovery_pending` is true with heads equal to the saved heads, or the diagnostic is not reported.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_damaged_tail("p1", heads_equal_saved)].
do := [project_open("p1")].
expect := [recovery_pending_after(1) == false, diagnostics_after(1) == ["store.tail_truncated"]].
```

#### AC-PER-072.4 — Documents with a differing head are dirty

- **Criterion:** After a recovered project opens, each document whose checked-out head differs from its saved head is dirty, and no other document is. Fails when a document with a differing head is clean, or a document with its saved head is dirty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_documents([("d1", head_differs), ("d2", head_same)])].
do := [project_open("p1")].
expect := [dirty_documents_after(1) == ["d1"]].
```

#### AC-PER-072.5 — Keep leaves documents dirty until the next save

- **Criterion:** After the user chooses Keep, the working state stays, documents remain dirty, and the next `project.save` makes them saved. Fails when Keep changes the working heads, leaves no document dirty, or the next save leaves a document dirty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recoverable_entry("p1"), recovered_working_state("p1")].
do := [autosave_recover("p1", "keep"), project_save("p1")].
expect := [working_heads_after(1) == working_heads_before(1), dirty_documents_after(1) == ["d1"], dirty_documents_after(2) == []].
```

#### AC-PER-072.6 — Inspect changes nothing

- **Criterion:** Inspecting a recovered project branch by revision list lists its revisions and changes no head, dirty flag or document value. Fails when the revision list changes any of them, or a revision of the branch is missing from it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recoverable_entry("p1")].
do := [revision_list_by_branch("p1", "main")].
expect := [revisions_present(1) == true, state_unchanged_after(1) == true].
```

#### AC-PER-072.7 — Recovery never replays commands

- **Criterion:** Opening a recovered project restores the stored state of the committed heads and replays no command. Fails when any command is replayed, or the restored state differs from the stored state of the committed heads.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_committed_commands("p1", 5)].
do := [project_open("p1")].
expect := [commands_replayed(1) == 0, state_equals_stored_heads(1) == true].
```

#### AC-PER-072.8 — Open at the last committed batch with the tail diagnostic

- **Criterion:** When the scan reports an uncommitted or damaged tail, the project opens at the last committed batch, the recovery decision uses only the surviving batches, and `store.tail_truncated` is emitted. Fails when the project opens at a head other than the last committed batch, or the diagnostic is not emitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_damaged_tail("p1")].
do := [project_open("p1")].
expect := [opened_at_last_committed_batch(1) == true, diagnostic_emitted(1) == "store.tail_truncated"].
```

### REQ-PER-073 — Crash loss is bounded by the last committed batch

- **Statement:** After a simulated crash at any byte offset of an append, the reopened project equals the state of the last committed batch, and no state of an uncommitted batch appears.
- **Priority:** must

#### AC-PER-073.1 — Crash injection

- **Criterion:** For 10,000 generated crash points in 500 generated histories, the reopened state equals the state recorded by the last committed batch before the crash point, in 100% of cases, and every reopen reports the tail diagnostic exactly when the crash point is inside a batch that was not committed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, crash_case,
        holds(reopened_state(K) == committed_state_before_crash(K))
    & holds(tail_diagnostic_reported(K) == crash_inside_uncommitted_batch(K))).
evidence := sampled(gen.CrashCase(500), 10000).
```

### 4.1 The list of recoverable projects

A crash leaves projects that are not open in the new session, so the question "which projects have pending recovery" is answered
before any project is open. The answer is session data, never a store read inside a query (contracts §4), and it is built in
three steps.

1. **Probe at host start.** The host issues `cmd:autosave.probe { locations }` once at start, and again on request from the
   Home view. `locations` is the list of candidate stores the host knows: the stores in the scratch folder (`layouts.md` §3.4,
   listed by the host), and the locations of the recent-project list (UI `prefs`). Each native store is passed as
   `StoreLocation::Native { token }` with a token the adapter issued (`platforms/native-host.md` §10.1), so no path text is in the probe payload. The command emits, for each
   location `L` of the list in list order, one `Store(open_probe(L))`, which is the `Open` request
   `Store(Open { location: L, mode: ReadOnly, wait_lock_ms: 0, purpose: Probe { location: L, step: Scan } })` (the `each` form of
   `traceability/mechanical-forms.md` section 3.1). The
   probe runs the steps `Scan`, `Heads` and `Roots` of `store-api.md` §4 and stops; it builds no `ProjectState`, takes no
   writer lock and writes nothing, so it also reads a store that another process holds.
2. **Decision per location.** A probed store is recoverable when the `Save` checkpoint is missing and some branch has a head
   (an unsaved project), or when some branch head of the newest committed batch differs from the head recorded by the newest
   `Save` checkpoint, This is the head rule of §4 for `recovery_pending`. A truncated tail alone never makes a store recoverable (ADR-0862 clause 3;
   the diagnostic `store.tail_truncated` reports it). A location that fails to open is skipped and reported as the diagnostic
   `autosave.probe_failed` (details `location`, `code`). A location with no pending recovery is not listed.
3. **Entry.** Each recoverable store becomes one `type:RecoverableProject` in the `type:RecoveryList` of the session.
   `dirty_documents` is the number of distinct documents that own a branch whose head differs from the head of the
   `Save` checkpoint (or that has no head in it), read from the branch definitions of the project root (`Roots` step);
   `last_autosave_at` is the `at` of the newest `Autosave` checkpoint, absent when there is none.
[checks: AC-PER-120.3, AC-PER-120.4, AC-PER-120.5, AC-PER-120.6, AC-PER-120.7, AC-PER-120.8, AC-PER-120.9, AC-PER-120.10, AC-PER-120.11, AC-PER-120.12]

### type:RecoverableProject — One project that a crash left with pending recovery

- **Owner:** PER

```rust
pub struct RecoverableProject {
    pub location: StoreLocation,          // where the store lives; the key of the entry
    pub name: ProjectName,                // the name in the project scope at the newest committed head (DATA type)
    pub last_autosave_at: Option<Timestamp>,
    pub dirty_documents: u32,
    pub open_project: Option<Id<Project>>, // Some once the entry was recovered into an open project (§4.2)
}
```

### type:RecoveryList — The recoverable projects of the session

- **Owner:** PER

```rust
/// Session data, never written to the store. At most RECOVERY_PROBE_MAX entries, in name order then location order.
pub struct RecoveryList { pub entries: Vec<RecoverableProject> }

pub const RECOVERY_PROBE_MAX: usize = 64;      // candidate locations accepted by one probe
```

`RecoveryList` is session state of the SessionState (ARCH adds the field, CI-PER-02), beside `PersistenceSession`.

Before the first `cmd:autosave.probe` the list holds no entry (`architecture/state-model.md` section 7, S19). [checks: AC-PER-540.4]

```noema recovery_list.empty
def recovery_list.empty :: recovery_list.
recovery_list.empty := RecoveryList(array.empty()).
```


**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.per_recovery_probe_max` | `64` | candidate locations | `REQ-PER-120` |
[checks: AC-PER-120.13]

### 4.2 Commands

### cmd:autosave.probe — Probe candidate stores for pending recovery

- **Satisfies:** REQ-PER-120
- **Gating:** REQ-PER-070, REQ-PER-120
- **Effects:** eff:Store
- **Limits:** limit.per_recovery_probe_max
- **Payload:** `{ locations: Vec<StoreLocation> }`, at most `RECOVERY_PROBE_MAX`.
- **Result:** `()` when the probes are emitted. The list is replaced by the decisions of §4.1 when all probe results have arrived,
  and the receipt of the command (`evt:app.receipt`) reports the number of entries. A reader sees the new list through
  `qry:autosave.recoverable`.
- **Errors:** `err:autosave.probe_too_many` (details `max`, `actual`), `err:store.location_invalid` (a `Download` or `Audit` location).
- **Undo:** `NoEntry`.
- **Surfaces:** host only at start; the Home view "Recover Files" refresh (UI); MCP `autosave_probe` (Host trust only, `security/capabilities.md` `host.clock`). No CLI form: the CLI actor holds no host capability (rulings R7.4), so `eidovra-headless` cannot issue it.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(Locations) > limit.per_recovery_probe_max` | `err:autosave.probe_too_many` | `REQ-PER-120` |
| 2 | `locations.has_kind(Locations, download) or locations.has_kind(Locations, audit)` | `err:store.location_invalid` | `REQ-PER-120` |
| 3 | `true` | `ok(State, none(), [each(Locations, L, Store(open_probe(L)))])` | `REQ-PER-120`, `AC-PER-120.2` |

The rows follow the order of the `Errors` field. `Locations` is the payload list, each `StoreLocation` flattened to its token text (D12). `locations.has_kind(L, K)` holds when some location of the list has the kind `K` (`download` or `audit`, `platforms/native-host.md` section 10.1). The state is unchanged: the list is replaced when all probe results have arrived. The effect list holds one `Store(open_probe(L))` per element `L` of `Locations`, in list order (the `each` form), each the `Store(Open { ..., purpose: Probe })` request of section 4.1 step 1; the probe builds no `ProjectState` and writes nothing.

### type:AutosaveQuery — Payload enum of the `autosave` namespace

- **Owner:** PER

One variant per `qry:autosave.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum AutosaveQuery {
    Recoverable,
    Status { project: Id<Project> },
}
```

### qry:autosave.recoverable — List the recoverable projects

- **Satisfies:** REQ-PER-120
- **Gating:** REQ-PER-120
- **Limits:** none
- **Parameters:** none.
- **Result:** `Vec<RecoverableProject>` of the session list, in order. It reads session state only.
- **Errors:** none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(recovery_entries(session(State)))` | `REQ-PER-120` |

The query reads session state only: `recovery_entries(session(S))` is the `RecoveryList` of the session in its order (section 4.1 step 3). It has no errors. [checks: AC-PER-120.14]

### cmd:autosave.recover — Recover one listed project with the Keep action

- **Satisfies:** REQ-PER-120, REQ-PER-072
- **Gating:** REQ-PER-028, REQ-PER-072, REQ-PER-120
- **Effects:** eff:Store
- **Limits:** limit.per_projects_per_state_max, limit.per_wait_lock_ms_max
- **Payload:** `{ location: StoreLocation, wait_lock_ms: u32 }`, `wait_lock_ms` at most `limit.per_wait_lock_ms_max`.
- **Result:** `()` when the pipeline starts, as `cmd:project.open` with `mode: ReadWrite` (`commands-project-document.md` §2), whose
  completion is `evt:project.opened`. The project opens at the heads of its last committed batch, `recovery_pending`
  is true, every document whose head differs from its saved head is dirty, and the working state stays: this is the Keep action of
  §4, done as one step with no further command. When the open completes the entry gets `open_project = Some(id)`.
- **Errors:** `err:autosave.not_recoverable` (details `location`; no entry of the list has this location), `err:project.limit_exceeded`, `err:project.opening` and `err:project.already_open` (the synchronous errors of `cmd:project.open`), `err:store.not_found`, `err:store.locked` and `err:store.corrupt` (the adapter reports of `cmd:project.open`), and `err:validate.wait_lock_ms_too_large` (`wait_lock_ms` above `limit.per_wait_lock_ms_max`).
- **Announced errors:** in `evt:project.open_failed`, never returned by the call: `err:store.unsupported_format`. A failed open leaves the entry in the list.
- **Undo:** `NoEntry`.
- **Surfaces:** the Home view "Recover Files" (UI), by double-click or by select then Recover; MCP `autosave_recover`. No CLI form: a list exists only after a host probe, so the CLI cannot name a listed project. A CLI user recovers a crashed store with `project.open` read-write, which opens at the last committed heads with `recovery_pending` set, the same Keep action (REQ-PER-072).
[checks: PC-C3-54, PC-C3-55, AC-PER-120.15, AC-PER-120.16, AC-PER-120.17]

An entry leaves the list when its project is saved (`project.save` makes the saved heads equal the working heads), when its recovery is
discarded (`project.discard_recovery`), or when a later probe of the location finds no pending recovery. `project.close` with
`confirmed` is a discard (ADR-0869) and removes the entry too. [checks: AC-PER-120.18, AC-PER-120.19, AC-PER-120.20, AC-PER-120.21]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ listed(State, Location)` | `err:autosave.not_recoverable` | `REQ-PER-120`, `AC-PER-120.1` |
| 2 | `wait_lock_ms > limit.per_wait_lock_ms_max` | `err:validate.wait_lock_ms_too_large` | `REQ-PER-072` |
| 3 | `map.len(projects(State)) >= limit.per_projects_per_state_max` | `err:project.limit_exceeded` | `REQ-PER-072` |
| 4 | `set.has(opening(session(State)), Location)` | `err:project.opening` | `REQ-PER-072` |
| 5 | `bound_open(State, Location)` | `err:project.already_open` | `REQ-PER-072` |
| 6 | `store.reports(store.not_found, Location)` | `err:store.not_found` | `REQ-PER-120` |
| 7 | `store.reports(store.locked, Location)` | `err:store.locked` | `REQ-PER-072`, `REQ-PER-022` |
| 8 | `store.reports(store.corrupt, Location)` | `err:store.corrupt` | `REQ-PER-120`, `REQ-PER-029` |
| 9 | `true` | `ok(open.started(State, Location), none(), [Store(open(Location))])` | `REQ-PER-072`, `REQ-PER-120` |

The rows follow the order of the `Errors` field (rule 7 of `commands-project-document.md` section 1). `listed(S, L)` holds when an entry of `recovery_entries(session(S))` has the location `L`. `opening`, `bound_open` and `open.started` are as in `cmd:project.open` of `commands-project-document.md`. `Store(open(Location))` is the `Open` request with mode `ReadWrite` and the location flattened (D12). The payload check of `wait_lock_ms` (row 2) is first; the other rows follow the order of the `Errors` field.

### REQ-PER-120 — Recoverable projects are listed at host start and recover to the last committed batch

- **Statement:** After a crash, the probe lists exactly the stores whose last committed batch differs from their save heads, each with its name, the time of its last autosave marker and its dirty document count, and `cmd:autosave.recover` opens one listed project at the heads of its last committed batch as one step.
- **Priority:** must

#### AC-PER-120.1 — Listing and recovery after a simulated crash

- **Criterion:** For 200 generated stores, each with random save, edit and autosave batches followed by a crash at a random byte offset (the injection of AC-PER-073.1), the probe lists exactly the stores whose opened heads differ from their save heads, each entry's `dirty_documents` equals the count of documents with a differing head, `last_autosave_at` equals the `at` of the newest `Autosave` checkpoint, and `autosave.recover` yields a project whose content hash equals the hash recorded by the last committed batch before the crash with every differing document dirty, in 100% of cases; a location not in the list returns `err:autosave.not_recoverable` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, crash_store,
        holds(listed_locations(St) == differing_locations(St))
    & all(E, recoverable_project, holds(array.any(recovery_entries(St), Same(E)))
        => holds(dirty_documents(E) == differing_document_count(St, location(E))
            and last_autosave_at(E) == newest_autosave_at(St, location(E))))
    & all(L, store_location, holds(array.any(candidate_locations(St), Same(L)))
        => ((holds(array.any(listed_locations(St), Same(L)))
            => holds(content_hash(recovered(St, L)) == last_committed_hash(St)
                and array.all(differing_documents(St), dirty_in(recovered(St, L)))))
           & (holds((\+ array.any(listed_locations(St), Same(L))))
            => holds(autosave.recover(St, L) == Err("autosave.not_recoverable")
                and (autosave.state_after(St, L) ~~ autosave.state_before(St, L))))))).
evidence := sampled(gen.CrashStore, 200).
```

#### AC-PER-120.2 — Probe writes nothing

- **Criterion:** For 200 generated stores, including stores held by a second process, the bytes of every probed store are identical before and after the probe, and the probe returns without the writer lock, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probe_store,
        holds(probed_bytes_after(St) == probed_bytes_before(St))
    & holds(probe_holds_writer_lock(St) == false)).
evidence := sampled(gen.ProbeStore, 200).
```

#### AC-PER-120.3 — Probe issued at start and on request

- **Criterion:** The host issues `cmd:autosave.probe` once when it starts, and again each time the Home view requests a refresh. Fails when no probe is issued at start, or a Home view refresh issues no probe.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_starting(), home_view_open()].
do := [host_start(), home_view_refresh()].
expect := [probes_at_start(1) == 1, probes_on_request(2) == 1].
```

#### AC-PER-120.4 — Native stores are passed by token with no path text

- **Criterion:** A native store is passed to the probe as `StoreLocation::Native` with the token the adapter issued, and the probe payload holds no path text. Fails when a native store appears in the payload as path text, or without a token.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, native_store_location,
        holds(probe_payload_text(L) == token_text(L))
        & holds((\+ path_text_in(probe_payload(L))))).
evidence := universal.
```

#### AC-PER-120.5 — One open_probe per location in list order

- **Criterion:** The probe emits, for each location of the list in list order, exactly one `Store(open_probe(L))` request. Fails when a location has no request, has two, or the requests are not in list order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ls, location_list,
        holds(effects_of_probe(Ls) == array.map(Ls, L => Store(open_probe(L))))).
evidence := universal.
```

#### AC-PER-120.6 — The probe builds no ProjectState and takes no writer lock

- **Criterion:** The probe runs the steps `Scan`, `Heads` and `Roots` and stops: it builds no `ProjectState`, takes no writer lock and writes nothing. Fails when a probe builds a `ProjectState`, or takes the writer lock.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probe_store,
        holds(project_state_built(St) == false)
        & holds(probe_holds_writer_lock(St) == false)).
evidence := universal.
```

#### AC-PER-120.7 — A store with no Save checkpoint and a head is recoverable

- **Criterion:** A probed store is recoverable when its `Save` checkpoint is missing and some branch has a head. Fails when such a store is not recoverable.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probed_store,
        holds((\+ has_save_checkpoint(St)) and branch_with_head_exists(St))
        => holds(recoverable(St) == true)).
evidence := universal.
```

#### AC-PER-120.8 — A truncated tail alone is not recoverable

- **Criterion:** A probed store whose only difference from its save is a truncated tail is not recoverable. Fails when such a store is listed as recoverable.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probed_store,
        holds(has_only_truncated_tail(St))
        => holds(recoverable(St) == false)).
evidence := universal.
```

#### AC-PER-120.9 — A failed open is skipped and reported

- **Criterion:** A probed location that fails to open is skipped, and the probe reports it as the diagnostic `autosave.probe_failed` with details `location` and `code`. Fails when the failing location is listed, or no diagnostic is reported for it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [location_unreadable("bad"), valid_store_with_pending("good")].
do := [autosave_probe(["bad", "good"])].
expect := [listed_locations(1) == ["good"], diagnostic_code(1) == "autosave.probe_failed", diagnostic_details_location(1) == "bad", diagnostic_details_has_code(1) == true].
```

#### AC-PER-120.10 — A location with no pending recovery is not listed

- **Criterion:** A probed location with no pending recovery is not listed in the recovery list. Fails when such a location appears in the recovery list.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, probed_location_case,
        holds((\+ has_pending_recovery(L))) => holds((\+ listed(L)))).
evidence := universal.
```

#### AC-PER-120.11 — One RecoverableProject entry per recoverable store

- **Criterion:** Each recoverable store becomes exactly one `RecoverableProject` entry in the session `RecoveryList`. Fails when a recoverable store has no entry, or more than one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probed_store,
        holds(array.all(recoverable_stores(St), S => array.count(recovery_entries_of(St), E => recoverable_location(E) == location_of(S)) == 1))).
evidence := universal.
```

#### AC-PER-120.12 — last_autosave_at is the newest Autosave checkpoint time, or absent

- **Criterion:** For a recoverable project, `last_autosave_at` is the `at` of the newest `Autosave` checkpoint, and it is absent when the store holds none. Fails when the value differs from that `at`, or is set when no `Autosave` checkpoint exists.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, probed_store,
        holds(recoverable(St) == true)
        => holds(last_autosave_at(entry_of(St))
                 == (has_autosave(St) -> Some(at(newest_autosave(St))) ; None()))).
evidence := universal.
```

#### AC-PER-120.13 — More than 64 locations are refused

- **Criterion:** `cmd:autosave.probe` with more than `limit.per_recovery_probe_max` (64) locations returns `err:autosave.probe_too_many`. Fails when a probe of 65 or more locations is accepted, or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ls, location_list,
        holds(array.len(Ls) > limit.per_recovery_probe_max)
        => holds(cmd:autosave.probe(Ls) == Err("autosave.probe_too_many"))).
evidence := universal.
```

#### AC-PER-120.14 — The recoverable query reads session state only

- **Criterion:** `qry:autosave.recoverable` returns the session RecoveryList in its order and issues no store request. Fails when the returned names are out of the list order, or the query issues any store request.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [probed_session_with_entries(["alpha", "beta"])].
do := [autosave_recoverable()].
expect := [names_in_order(1) == ["alpha", "beta"], store_requests(1) == 0].
```

#### AC-PER-120.15 — Recover opens at committed heads with recovery_pending

- **Criterion:** `cmd:autosave.recover` on a listed location opens the project at the heads of its last committed batch with `recovery_pending` set, marks each document whose head differs dirty, and keeps the working state. Fails when the opened heads differ from the last committed batch, recovery_pending is false, or the working state changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [probed_listed_store("p1", committed_heads("h2"), saved_heads("h1"))].
do := [autosave_recover(location("p1"), 0)].
expect := [opened_heads_equal_last_committed(1) == true, recovery_pending_after(1) == true, dirty_documents_after(1) == ["d1"], working_state_unchanged(1) == true].
```

#### AC-PER-120.16 — The entry gets open_project when the open completes

- **Criterion:** When the recover open completes, the entry for that location gets `open_project` set to the opened project id. Fails when the entry has no `open_project` after `evt:project.opened`, or names another project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [probed_listed_store("p1")].
do := [autosave_recover(location("p1"), 0), project_opened_event_arrives("p1")].
expect := [entry_open_project_after(2) == project_id("p1")].
```

#### AC-PER-120.17 — A failed recover open keeps the entry

- **Criterion:** When the recover open fails with `evt:project.open_failed`, the announced error is `err:store.unsupported_format` and the entry stays in the recovery list. Fails when the entry leaves the list after the failure, or the announced error is another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [probed_listed_store("p1", unsupported_format())].
do := [autosave_recover(location("p1"), 0), open_failed_event_arrives("p1")].
expect := [announced_error(2) == "store.unsupported_format", entry_listed_after(2) == true].
```

#### AC-PER-120.18 — project.save removes the recovery entry

- **Criterion:** A recovery entry leaves the list when `project.save` makes its saved heads equal its working heads. Fails when the entry stays listed after such a save.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recovered_entry("p1")].
do := [project_save("p1")].
expect := [entry_listed_after(1) == false].
```

#### AC-PER-120.19 — project.discard_recovery removes the recovery entry

- **Criterion:** A recovery entry leaves the list when `project.discard_recovery` discards its recovery. Fails when the entry stays listed after the discard.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recovered_entry("p1")].
do := [project_discard_recovery("p1")].
expect := [entry_listed_after(1) == false].
```

#### AC-PER-120.20 — A later probe with no pending recovery removes the entry

- **Criterion:** A recovery entry leaves the list when a later probe of its location finds no pending recovery. Fails when the entry stays listed after such a probe.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recovered_entry("p1"), store_repaired("p1")].
do := [autosave_probe(["p1"])].
expect := [entry_listed_after(1) == false].
```

#### AC-PER-120.21 — project.close confirmed discards and removes the entry

- **Criterion:** `project.close` with `confirmed` discards the recovery of the project and removes its entry. Fails when the entry stays listed, or the recovery is not discarded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [open_project_with_recovery_entry("p1")].
do := [project_close("p1", "confirmed")].
expect := [entry_listed_after(1) == false, recovery_discarded(1) == true].
```

### REQ-PER-123 — The autosave interval is the preference value

- **Statement:** The autosave interval default equals `files.recover_interval_s` times 1,000 milliseconds, and `autosave.configure` accepts exactly the preference range of 5,000 to 3,600,000 milliseconds.
- **Priority:** must

#### AC-PER-123.1 — Default and range

- **Criterion:** For each preference value 5 to 3600 s, a project opened with that preference value has `AutosaveState::interval_ms` equal to the value times 1,000, and `autosave.configure` accepts 5,000 and 3,600,000 and returns `err:autosave.invalid_interval` for 4,999 and 3,600,001, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, autosave_preference_s,
        holds(interval_ms(opened_project(P)) == P * 1000))
    & holds(cmd:autosave.configure(5000) == Ok() and cmd:autosave.configure(3600000) == Ok()
        and cmd:autosave.configure(4999) == Err("autosave.invalid_interval")
        and cmd:autosave.configure(3600001) == Err("autosave.invalid_interval")).
evidence := [exhaustive, concrete].
```

#### AC-PER-123.2 — Default interval comes from the preference

- **Criterion:** A project opened with the default preference has an autosave interval equal to `files.recover_interval_s` times 1,000 milliseconds. Fails when the interval of a project opened with default preferences differs from that product.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(autosave.interval_ms(open_with_default_preferences())
        == files.recover_interval_s(default_preferences()) * 1000).
evidence := concrete.
```

#### AC-PER-123.3 — The default interval constant is 60,000 ms

- **Criterion:** `AUTOSAVE_INTERVAL_DEFAULT_MS` is the preference value times 1,000, which is 60,000 under the default preference. Fails when the constant differs from `files.recover_interval_s` times 1,000 under default preferences, or from 60,000.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(autosave.interval_default_ms
        == files.recover_interval_s(default_preferences()) * 1000
        and autosave.interval_default_ms == 60000).
evidence := concrete.
```

#### AC-PER-123.4 — A changed preference is sent to autosave.configure

- **Criterion:** When the interval preference changes, the host issues `autosave.configure` with the new preference value. Fails when no `autosave.configure` follows a preference change, or the value it carries differs from the new preference value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_autosave("p1"), preference("files.recover_interval_s", 60)].
do := [set_preference("files.recover_interval_s", 120)].
expect := [autosave_configure_issued(1) == true, autosave_configure_value(1) == 120].
```

## 5. Retention of autosave checkpoints

Only the newest `Autosave` checkpoint is kept by compaction (`pack-format.md` §6, step 4); older autosave checkpoints are
unreachable from the roots and are removed at compaction (`dependencies-cache-gc.md` §2). No diagnostic reads older
autosave checkpoints. [checks: AC-PER-541.1, AC-PER-541.2, AC-PER-541.3]

## 6. Read-only and agent sessions

- A read-only open has no pending batches and no autosave writes (REQ-PER-071).
- An agent session has no autosave of its own; the project's autosave covers it. An agent's uncommitted edits are
  committed revisions on the agent branch, so they are covered by the same batches.
[checks: AC-PER-542.1, AC-PER-542.2, AC-PER-071.1]

### REQ-PER-071 — Read-only projects are never written by autosave

- **Statement:** `autosave.run` on a project opened read-only emits no store effect and returns `Ok`.
- **Priority:** must

#### AC-PER-071.1 — Read-only autosave

- **Criterion:** For 200 generated read-only sessions, `autosave.run` emits no store effect in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, read_only_session,
        holds(array.len(store_effects(cmd:autosave.run(S))) == 0)).
evidence := sampled(gen.ReadOnlySession, 200).
```

#### AC-PER-071.2 — Read-only autosave returns Ok and emits nothing

- **Criterion:** `autosave.run` on a read-only project returns `Ok` and emits no effect. Fails when the run returns an error or emits any effect.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_read_only("p1")].
do := [autosave_run("p1")].
expect := [returns_ok(1) == true, effects_emitted(1) == 0].
```

### REQ-PER-540 — Initial autosave state of a session with no project

- **Statement:** The autosave state of a session with no project is enabled with an interval of 60,000 ms, nothing is pending, no autosave or save is recorded, and the recovery list is empty before the first probe.
- **Priority:** must

#### AC-PER-540.1 — Autosave is enabled by default with no project

- **Criterion:** The autosave state of a session with no project has `enabled` true, and the preference `files.recover_enabled` is on by default. Fails when the initial state has `enabled` false, or the preference default is off.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(autosave.enabled(autosave_state.initial) == true
        and files.recover_enabled(default_preferences()) == true).
evidence := concrete.
```

#### AC-PER-540.2 — Initial interval is 60,000 ms

- **Criterion:** The autosave state of a session with no project has `interval_ms` equal to 60,000. Fails when the initial `interval_ms` differs from 60,000.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(autosave.interval_ms(autosave_state.initial) == 60000).
evidence := concrete.
```

#### AC-PER-540.3 — Nothing pending and no autosave or save initially

- **Criterion:** The autosave state of a session with no project has nothing pending and no autosave or save recorded. Fails when `pending` is true, or `last_autosave_at` or `last_save_at` is set.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(autosave.pending(autosave_state.initial) == false
        and autosave.last_autosave_at(autosave_state.initial) == None()
        and autosave.last_save_at(autosave_state.initial) == None()).
evidence := concrete.
```

#### AC-PER-540.4 — The recovery list is empty before the first probe

- **Criterion:** Before the first `cmd:autosave.probe`, the RecoveryList of the session holds no entry. Fails when the list holds any entry before the first probe.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(recovery_list.entries(recovery_list.empty)) == 0).
evidence := concrete.
```

### REQ-PER-541 — Retention of autosave checkpoints

- **Statement:** Compaction keeps only the newest `Autosave` checkpoint of a store, removes older ones, and every diagnostic reads only the newest.
- **Priority:** must

#### AC-PER-541.1 — Compaction keeps only the newest Autosave checkpoint

- **Criterion:** Compaction keeps only the newest `Autosave` checkpoint of a store. Fails when a compacted store holds more than one `Autosave` checkpoint, or holds one that is not the newest.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, autosave_store_case,
        holds(array.all(autosave_checkpoints(compact(St)), C => C == newest_autosave(St)))
        & holds(array.len(autosave_checkpoints(compact(St))) =< 1)).
evidence := universal.
```

#### AC-PER-541.2 — Older autosave checkpoints are removed at compaction

- **Criterion:** An `Autosave` checkpoint older than the newest one is unreachable from the roots and is removed at compaction. Fails when an older autosave checkpoint is still in the store after compaction.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, autosave_store_case,
        holds(array.all(older_autosave_checkpoints(St), C => (\+ array.any(objects(compact(St)), Same(C)))))).
evidence := universal.
```

#### AC-PER-541.3 — Every diagnostic reads only the newest Autosave checkpoint

- **Criterion:** Every diagnostic reads only the newest `Autosave` checkpoint of a store, and never an older one. Fails when a diagnostic reads an `Autosave` checkpoint other than the newest.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, diagnostic_run_case,
        holds(array.all(autosave_checkpoints_read(D), C => C == newest_autosave(store_of(D))))).
evidence := universal.
```

### REQ-PER-542 — An agent session is covered by the project autosave

- **Statement:** An agent session arms no autosave timer of its own, and its committed edits are covered by the project autosave batches.
- **Priority:** must

#### AC-PER-542.1 — An agent session has no autosave of its own

- **Criterion:** An agent session arms no autosave timer of its own, and the project autosave covers it. Fails when an agent session has an armed autosave timer, or the project autosave timer is not armed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_autosave("p1"), agent_session("p1", "agent1")].
do := [agent_session_open("agent1")].
expect := [agent_autosave_timers(1) == 0, project_autosave_timer_armed(1) == true].
```

#### AC-PER-542.2 — Agent edits are committed revisions covered by the same batches

- **Criterion:** An edit an agent makes on its branch is a committed revision on that branch, and the next project autosave covers it with the same batches as the human edits. Fails when the agent edit is not a committed revision, or the autosave batch excludes it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_autosave("p1"), agent_session("p1", "agent1")].
do := [agent_edit("agent1", "layer.set"), autosave_run("p1")].
expect := [agent_branch_revisions_after(1) == 1, revision_in_autosave_batch(2) == true].
```

### TEST-PER-550 — Autosave run, timer and durability (new checks)
- **Verifies:** AC-PER-070.3, AC-PER-070.4, AC-PER-070.5, AC-PER-070.6, AC-PER-070.7, AC-PER-070.8, AC-PER-070.9, AC-PER-070.10, AC-PER-070.11, AC-PER-070.12, AC-PER-070.13, AC-PER-070.14, AC-PER-070.15, AC-PER-070.16
- **Method:** property, integration, replay

### TEST-PER-551 — Read-only autosave and interval preference (new checks)
- **Verifies:** AC-PER-071.2, AC-PER-123.2, AC-PER-123.3, AC-PER-123.4
- **Method:** integration, unit, property

### TEST-PER-552 — Recovery at open (new checks)
- **Verifies:** AC-PER-072.2, AC-PER-072.3, AC-PER-072.4, AC-PER-072.5, AC-PER-072.6, AC-PER-072.7, AC-PER-072.8
- **Method:** integration

### TEST-PER-553 — Probe, recovery list and recover (new checks)
- **Verifies:** AC-PER-120.3, AC-PER-120.4, AC-PER-120.5, AC-PER-120.6, AC-PER-120.7, AC-PER-120.8, AC-PER-120.9, AC-PER-120.10, AC-PER-120.11, AC-PER-120.12, AC-PER-120.13, AC-PER-120.14, AC-PER-120.15, AC-PER-120.16, AC-PER-120.17, AC-PER-120.18, AC-PER-120.19, AC-PER-120.20, AC-PER-120.21
- **Method:** property, integration

### TEST-PER-554 — Initial autosave state
- **Verifies:** AC-PER-540.1, AC-PER-540.2, AC-PER-540.3, AC-PER-540.4
- **Method:** unit

### TEST-PER-555 — Autosave checkpoint retention
- **Verifies:** AC-PER-541.1, AC-PER-541.2, AC-PER-541.3
- **Method:** property

### TEST-PER-556 — Agent sessions under project autosave
- **Verifies:** AC-PER-542.1, AC-PER-542.2
- **Method:** integration

## 7. Errors

`err:autosave.invalid_interval`, `err:store.write_failed`, `err:project.degraded`, `err:project.not_found`,
`err:validate.project_not_open` (all in `errors.md`).

## 8. Security considerations

- Autosave writes only to the project's bound store. It cannot be redirected by a command.
- `autosave.run` is accepted from Host trust only (SEC `host.clock`, `security/capabilities.md`); an agent cannot trigger a
  write by timing.
[checks: AC-PER-070.16]

## 9. Testing

TEST-PER-070 to TEST-PER-073, TEST-PER-117 and TEST-PER-120 in `tests.md`.

## 10. Acceptance criteria

REQ-PER-070 to REQ-PER-073 (§2, §4, §6), REQ-PER-120 and REQ-PER-123 (§4.2).

## References

- Write-ahead logging and checkpoint recovery (general principle), https://en.wikipedia.org/wiki/Write-ahead_logging
- `fsync` semantics for durability, https://man7.org/linux/man-pages/man2/fsync.2.html
