# Deterministic replay

Owner: PER. Contract basis: contracts §15 (revisions carry enough to replay), §10 (determinism of transitions); ARCH
`transition.md` (`transition` is pure); DATA `serialization.md` (canonical encoding). Revision fields: `revisions-branches.md`
§2. Decision: ADR-0861 (roots and `pre_root`, identity by object hash).

## 1. What replay means

Replaying a revision means: starting from the working state recorded by its `pre_root`, apply the revision's stored command
with the stored envelope fields, and obtain the state the revision records (its `root`). Replay is the proof that the history
is an honest record: a stored revision whose replay does not reproduce its `root` is corrupt.

Replay starts from `pre_root` and not from `parents[0]`. Undo, redo, checkout and fast-forward change the working state
without creating a revision (`history-undo.md` §4, `revisions-branches.md` §9), so the state a command ran on is not, in
general, the state of its first parent. `pre_root` records that state exactly (`revisions-branches.md` §3, step 5).

Replay is a **verification and debugging** tool, not the way the state is loaded. Loading always reads the stored `root`.

## 2. Inputs

A replayable revision carries:

- `pre_root`: the `ProjectRoot` hash of the working state the command ran on (`revisions-branches.md` §2).
- `command.bytes`: the canonical encoding of the top-level `Command` (`revisions-branches.md` §2), at most
  `REVISION_COMMAND_MAX_BYTES` = 16 MiB.
- `actor`, `replica`, `issued_at`: the envelope fields (ARCH REQ-ARCH-010 and DATA envelope rules).
- `inputs`: the revisions the command read from outside its own state, by kind (ADR-0868):
  - `Merge`: `[head(target), head(source), base]` (`diff-merge.md` §2, §5): ours, theirs and the merge base. The base is
    found by a history walk, so replay reads it from `inputs` and does not walk.
  - `Revert`: `[head(branch), revision]` (`history-undo.md` §5): the branch head that the check reads and the chosen
    revision, whose `pre_root` supplies the restored document value.
  - `Undo`: `[target]` (`collaboration/live-undo.md` §4, ADR-1603): the revision whose effect is removed; replay reads its `pre_root` and `root` document values and recomputes the three-way merge of `live-undo.md` §1 from `pre_root`.
  - `Edit`, `Transaction`, `Registry` and the `Baseline` of `project.new` and `document.create`: empty.
  - A `Baseline` of `project.import` is not replayable. Its command reads a source store that is not part of the revision
    (ADR-0868). It is excluded from REQ-PER-096 and from AC-PER-114.1, and its root is checked by the import validators
    (`import-export.md` §3). The history copied by a `KeepIds` import replays normally. The objects of its `Baseline` are read by hash, never by path, so replay is independent of the source store's location (`import-export.md` §3).
  - Other kinds: empty.

Nothing else may influence the result: no clock reads, no random numbers, no store reads except the objects named in
`pre_root` and `inputs`, and no environment. Identifier allocation during replay uses the id counters of `pre_root`
(DATA REQ-DATA-004), so the ids equal those of the original run. [checks: AC-PER-097.2, AC-PER-114.2, AC-PER-097.3]

## 3. Algorithm

`replay(revision, lookup) -> ProjectState`, where `lookup` resolves a hash to its decoded object, and only hashes named by
`pre_root` and `inputs` are requested:

1. Load the `ProjectRoot` of `pre_root` and build the state from it (the documents named in it are loaded by hash), with the
   replay session of §3.1 as its `session`.
2. Decode `command.bytes` with the DATA command decoder. A decode failure is `err:revision.replay_decode` (details `revision`).
3. Build the envelope from `actor`, `replica`, `issued_at`.
4. Load the `inputs` into the session before the call: each revision of `inputs`, and each document value reachable from it, is placed in
   `state.session.persistence.revisions` as a loaded value (`RevisionIndex`, ADR-0863). Then call `transition(state, envelope)` with the
   contracts §4 signature (`contracts.md` §4; `transition` never waits and performs no I/O). `transition` reads the `Merge` base and the
   `Revert` head from those loaded entries and from nothing else (`diff-merge.md` §2, `history-undo.md` §5). A live `Merge` fills the
   base entry from the ancestry walk of ADR-0863 before the call, so the same entry is read in a live run and in a replay.
5. Compare the resulting `ProjectRoot` hash with `revision.root`. Equal: replay succeeded. Unequal: `err:revision.replay_mismatch`
   (details: first differing `EntityKey`).
[checks: PC-C4-47, AC-PER-096.3, AC-PER-700.1, AC-PER-114.3, AC-PER-700.2]

For a `Transaction` revision, the command is the `txn.apply` command, which contains its sub-commands in order; replay is the
same algorithm. For a `Merge` revision, replay recomputes the merge from `inputs[0]` (ours), `inputs[1]` (theirs) and
`inputs[2]` (base), read from the loaded entries of step 4, and must produce the same `root`. For a `Revert` revision, replay recomputes the revert from `inputs[1]`
(the chosen revision's `pre_root` document value). For a `Baseline` of `project.new`, the parent state is the empty state
(its `id_counters` is the empty map), and the project id is allocated from the envelope's replica; for `document.create`
the parent state is the project's `pre_root`. [checks: AC-PER-096.1]

Under ADR-0015 the `transition` run here is the code Noema emits from PER's definitions. Replay is therefore also the
agreement check between that code and Noema's reference machine on stored histories.

### 3.1 The replay session

Replay calls `transition` on a **replay session**, built from the revision and the objects of its `pre_root` and `inputs`
only. The gates and the authorization step of `transition` (contracts R2.3; the project gate and the document gate of
`commands-project-document.md` §1; the bindings of `revisions-branches.md` §6 and §8) are not skipped. Their inputs are set
as follows: [checks: AC-PER-701.1]

- `open_projects` holds `revision.project` and nothing else. Its `StoreBinding` has `location: None`, `opening: None`,
  `pending: None` and `degraded: None`, so replay issues no store request.
- `open_documents` holds every document of the `ProjectRoot` of `pre_root`. Each is open on the branch that `revision.moved`
  names for that document, or on its `main` branch when `moved` does not name it.
- `bindings[(revision.actor, d)]` is that same branch for every document `d`. No other actor has a binding.
- `permissions` grants `revision.actor` the capabilities that SEC's command table names for the command, at the scope of
  its target (`security/capabilities.md`). This is not a second decision on authority. A revision is recorded only by a
  transition whose authorization passed (contracts R2.3 and R2.4), and grants change over time (`grants.md`), so the grant
  of the live run is not stored and is not a replay input. Replay checks that the stored command yields the stored `root`.
- `session.live` is `None`, except for a revision whose command is in the namespace `live` (`cmd:live.undo`, `cmd:live.redo`),
  for which it is `Some` with role `Client` and `shared` mapping each document of `pre_root` to the branch the revision moved for
  it, or to its `main` branch when it moved none (`collaboration/index.md` §7.2, ADR-1603 item 12). It is a function of the
  revision alone, so replay stays a function of the stored revision and its inputs.
- `precondition` is `None`. A `Precondition::DocumentHead` is a live concurrency check that the live run passed
  (`revisions-branches.md` §8). It is not stored and is not a function of `pre_root`.
- `mode` is `Execute`. The effects that `transition` returns are discarded, including the audit record of the live run
  (`store-api.md` §3, Audit row). Replay performs no store request.
[checks: AC-PER-701.2, AC-PER-701.3, AC-PER-701.4, AC-PER-701.5, AC-PER-701.6]

An envelope issued by an agent actor therefore replays with no grant in the replay input (AC-PER-096.2). [checks: AC-PER-096.2]

## 4. Migration

A revision whose objects were rewritten by a migration replays through the migration map (`migration.md` §2.1): `pre_root`,
`inputs` and `root` are resolved through the map before comparison (REQ-PER-113). [checks: AC-PER-113.1]

## 5. Requirements

### REQ-PER-096 — Replay reproduces every stored revision

- **Statement:** For every revision of a store other than a `project.import` baseline (ADR-0868), replaying its command on the state of its `pre_root` with its `inputs` reproduces its `root` exactly.
- **Priority:** must

#### AC-PER-096.1 — Whole-history replay

- **Criterion:** For 500 generated histories of up to 300 commands each (edits, transactions, merges, reverts, fast-forwards, undo and redo, and baselines of `project.new` and `document.create`), the replay of every replayable revision reproduces its `root` hash, in 100% of revisions.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, history(max_commands(300), kinds(edit, transaction, merge, revert, fast_forward, undo, redo, baseline_project_new, baseline_document_create)))].
do := [replay(each(replayable_revision))].
expect := [every_replayed_root == stored_root_of(revision)].
```

#### AC-PER-096.2 — Replay of agent revisions without stored grants

- **Criterion:** For 500 generated histories in which agent actors issue edits, transactions and reverts on their bound branches, and in which the grants of the live run are removed from the replay input (the input holds only `pre_root`, the command bytes, `inputs`, `actor`, `replica` and `issued_at`), the replay of every such revision, built as §3.1 states, reproduces its `root` hash, in 100% of revisions.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, agent_history(kinds(edit, transaction, revert), bound_branches())), replay_input(pre_root, command_bytes, inputs, actor, replica, issued_at)].
do := [replay(each(agent_revision), replay_session_of_3_1())].
expect := [every_replayed_root == stored_root_of(revision)].
```

#### AC-PER-096.3 — Replay starts from the stored pre-state

- **Criterion:** For every replayable revision, the state that step 1 of §3 builds from `pre_root` has the hash of `pre_root` as its `ProjectRoot` and the replay session of §3.1 as its `session`, in every revision. Fails when the built state's root hash differs from `pre_root` or its session is not the replay session of §3.1.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision()].
do := [replay_step_1(each_revision)].
expect := [built_state_root_hash == pre_root_of(revision), built_state_session == replay_session_of_3_1()].
```

### REQ-PER-097 — Replay is a pure function of stored fields

- **Statement:** Replaying a revision gives the same result on any machine, at any time, and in any thread count, given the same stored fields and the objects they name.
- **Priority:** must

#### AC-PER-097.1 — Cross-run equality

- **Criterion:** For 200 generated revisions, replay on two runs with different thread counts and with the system clock altered produces identical `root` hashes, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, revision), runs(different_thread_counts(), clock_altered())].
do := [replay(run_1), replay(run_2)].
expect := [root_of(run_1) == root_of(run_2)].
```

#### AC-PER-097.2 — No clock or random input

- **Criterion:** For every replayable revision, two replays run with the system clock and the random source altered between the runs give identical `root` hashes, and neither run reads the clock or draws a random number. Fails when a replay reads the clock or draws a random number, or the two roots differ.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision(), runs(clock_altered(), random_source_altered())].
do := [replay(run_1), replay(run_2)].
expect := [root_of(run_1) == root_of(run_2), clock_reads_during_replay == 0, random_draws_during_replay == 0].
```

#### AC-PER-097.3 — Identifiers come from the counters of `pre_root`

- **Criterion:** For every replayable revision that allocates an identifier, each identifier that replay allocates equals the identifier the original run allocated for the same entity, because allocation starts from the id counters of `pre_root`. Fails when a replayed identifier differs from the identifier of the original run or the counters at the start of replay are not the id counters of `pre_root`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision_allocating_ids()].
do := [replay(each_revision)].
expect := [replayed_identifiers == original_identifiers, id_counters_at_start_of_replay == id_counters(pre_root_of(revision))].
```

#### AC-PER-097.4 — Replay runs only the domain transition

- **Criterion:** For every stored revision, replay decodes `command.bytes` with the DATA decoder and calls only `transition`, and a command whose bytes hold an unknown field fails to decode with `err:revision.replay_decode`. Fails when replay calls any function other than `transition`, or a command with an unknown field decodes.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision(), revision_with_unknown_command_field()].
do := [replay(each_revision)].
expect := [replay_calls_made == ["transition"], unknown_field_replay_result == Err("revision.replay_decode")].
```

### REQ-PER-098 — Commands over the size bound are refused before they run

- **Statement:** A command whose canonical encoding exceeds `REVISION_COMMAND_MAX_BYTES` is refused before it runs and creates no revision.
- **Priority:** must

#### AC-PER-098.1 — Size bound

- **Criterion:** For 2,000 generated commands with encodings of 16 MiB - 1 byte to 16 MiB + 1 byte, the commands above the bound return `err:revision.command_too_large` with no state change, and those at or below it run, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sized_command,
        (holds(command_bytes_len(C) > limit.per_revision_command_max)
            => (holds(cmd(C) == Err("revision.command_too_large")) & (state_after(C) ~~ state_before(C))))
        & (holds(command_bytes_len(C) =< limit.per_revision_command_max) => holds(command_ran(C)))).
evidence := sampled(gen.SizedCommand(limit.per_revision_command_max - 1, limit.per_revision_command_max + 1), 2000).
```

### REQ-PER-114 — Replay reads only the objects its revision names

- **Statement:** Replay requests from the store only the objects named by `pre_root` and `inputs`, and none by path or by the current heads.
- **Priority:** must

#### AC-PER-114.1 — Named reads only

- **Criterion:** For 500 generated replays, every object lookup made during replay is a hash that is `pre_root`, an element of `inputs`, or reachable from them, in 100% of lookups, verified by a recording lookup.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Rp, generated_replay,
        all(L, object_lookup,
            holds(array.any(lookups_during(Rp), Same(L)))
            => holds(hash_of(L) == pre_root_hash(Rp)
                or array.any(inputs(Rp), Same(hash_of(L)))
                or reachable_from_pre_root_or_inputs(Rp, hash_of(L))))).
evidence := sampled(gen.GeneratedReplay, 500).
```

#### AC-PER-114.2 — Store reads limited to `pre_root` and `inputs`

- **Criterion:** For every replay, every store request names the hash `pre_root` or a hash that is an element of `inputs`, so no store object outside those two is read. Fails when a store request names a hash that is neither `pre_root` nor an element of `inputs`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision(), recording_store()].
do := [replay(each_revision)].
expect := [store_requests_outside(pre_root_of(revision), inputs_of(revision)) == []].
```

#### AC-PER-114.3 — Merge base and Revert head come from loaded entries

- **Criterion:** For every `Merge` and `Revert` revision, `transition` reads the merge base and the revert head only from the entries that step 4 of §3 loads, and from no other source. Fails when `transition` reads either value from a source other than those loaded entries.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision_of_kind(merge, revert), loaded_entries_of_step_4()].
do := [replay(each_revision)].
expect := [merge_base_reads_outside_loaded == 0, revert_head_reads_outside_loaded == 0].
```

### REQ-PER-700 — Replay failures are reported with their codes and never repaired

- **Statement:** A stored command that does not decode fails replay with `err:revision.replay_decode`, a replay whose result differs from the stored root fails with `err:revision.replay_mismatch`, and a mismatch is reported without rewriting the stored revision.
- **Priority:** must

#### AC-PER-700.1 — Undecodable command

- **Criterion:** For every stored revision whose `command.bytes` do not decode, replay returns `err:revision.replay_decode` with details `revision`. Fails when such a replay returns any other result or its details name another key.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision_with_undecodable_command()].
do := [replay(each_revision)].
expect := [replay_result == Err("revision.replay_decode"), replay_details_key == "revision"].
```

#### AC-PER-700.2 — Root mismatch

- **Criterion:** For every stored revision whose replayed root differs from its stored `root`, replay returns `err:revision.replay_mismatch` with details naming the first differing `EntityKey`, and a revision whose root is equal replays successfully. Fails when a differing root replays successfully, an equal root returns an error, or the details name a key other than the first differing one.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision(), stored_root_altered_for_some_revisions()].
do := [replay(each_revision)].
expect := [differing_root_result == Err("revision.replay_mismatch"), differing_root_details == first_differing_entity_key(), equal_root_result == Ok()].
```

#### AC-PER-700.3 — Mismatch is diagnosed, not repaired

- **Criterion:** After a `replay_mismatch` is found in an open store, the store opens at its stored heads, a diagnostic reports the mismatch, and the stored revision object is unchanged. Fails when the store opens at other heads, no diagnostic is reported, or the revision object changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store_with_replay_mismatch")].
do := [open_store(), replay_all_revisions()].
expect := [opened_heads == stored_heads, mismatch_diagnostics_reported >= 1, revision_object_after_replay == revision_object_before_replay].
```

### REQ-PER-701 — Replay runs the gates on a session built from stored fields

- **Statement:** Replay calls `transition` on a replay session built only from the revision and the objects of its `pre_root` and `inputs`, with every gate and the authorization step still applied and no store request issued.
- **Priority:** must

#### AC-PER-701.1 — Gates and authorization not skipped

- **Criterion:** For every replayable revision, the gates and the authorization step of `transition` run during replay as they do in the live run, and none is skipped. Fails when a gate or the authorization step does not run during replay.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision()].
do := [replay(each_revision)].
expect := [gates_run_in_replay == gates_run_in_live_run(), authorization_steps_skipped == 0].
```

#### AC-PER-701.2 — Replay session opens only the revision's project

- **Criterion:** For every replayable revision, `open_projects` holds only `revision.project`, its store binding has `location`, `opening`, `pending` and `degraded` all `None`, and replay issues no store request. Fails when another project is open, a binding field is set, or a store request is made during replay.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision()].
do := [replay(each_revision)].
expect := [open_projects == [revision_project()], store_binding_fields_none == true, store_requests_during_replay == 0].
```

#### AC-PER-701.3 — Replay session opens every document of `pre_root`

- **Criterion:** For every replayable revision, `open_documents` holds every document of its `pre_root`, each open on the branch its `moved` list names for it or on `main` when `moved` does not name it. Fails when a document of `pre_root` is missing or is open on another branch.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision()].
do := [replay(each_revision)].
expect := [open_documents == documents_of_pre_root(), open_branch_of_each_document == moved_or_main_branch()].
```

#### AC-PER-701.4 — Bindings hold the revision's actor only

- **Criterion:** For every replayable revision, `bindings` hold the revision's actor only, bound for every document of `pre_root` to the branch the revision moved for that document, or to its `main` branch. Fails when a binding names another actor or another branch.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, replayable_revision,
        holds(array.all(documents_of_pre_root(R), D => session_binding(replay_session(R), actor(R), D) == moved_or_main_branch(R, D)))
        & holds(array.all(binding_actors(replay_session(R)), A => A == actor(R)))).
evidence := universal.
```

#### AC-PER-701.5 — Live undo and redo replay session

- **Criterion:** For every revision whose command is in the namespace `live`, the session's `live` is `Some` with role `Client`, and `shared` maps each document of `pre_root` to the branch the revision moved for it, or to its `main` branch when it moved none. Fails when `live` is `None` for such a revision, its role is not `Client`, or `shared` maps a document to another branch.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_stored_revision_of_namespace(live)].
do := [replay(each_revision)].
expect := [session_live_is_some == true, session_live_role == Client(), session_live_shared == moved_or_main_mapping()].
```

#### AC-PER-701.6 — Replay session precondition, mode and effects

- **Criterion:** For every replayable revision, `precondition` is `None`, `mode` is `Execute`, the effects that replay returns are discarded, and replay performs no store request. Fails when a precondition is set, the mode is not `Execute`, an effect is persisted, or a store request is made.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_replayable_revision()].
do := [replay(each_revision)].
expect := [precondition_of_session == None(), mode_of_replay == Execute(), effects_persisted == [], store_requests_during_replay == 0].
```

### TEST-PER-700 — Replay failure codes
- **Verifies:** AC-PER-700.1, AC-PER-700.2
- **Method:** replay

### TEST-PER-701 — Mismatch diagnosis
- **Verifies:** AC-PER-700.3
- **Method:** integration

### TEST-PER-702 — Replay session suite
- **Verifies:** AC-PER-701.1, AC-PER-701.2, AC-PER-701.3, AC-PER-701.5, AC-PER-701.6
- **Method:** replay

### TEST-PER-703 — Replay session bindings
- **Verifies:** AC-PER-701.4
- **Method:** property

### TEST-PER-704 — Replay purity and named reads
- **Verifies:** AC-PER-096.3, AC-PER-097.2, AC-PER-097.3, AC-PER-097.4, AC-PER-114.2, AC-PER-114.3
- **Method:** replay

## 6. Replay failure

A `replay_mismatch` means either the code changed the meaning of a command (a determinism bug, or a breaking change without a
migration) or the store was damaged. The recovery action is not to rewrite the revision. The store opens at its stored heads,
the mismatch is reported as a diagnostic, and the owner decides whether to keep the revision. A fixture that reproduces the
mismatch is added to `tests.md` before the fix. [checks: AC-PER-700.3]

## 7. Errors

`err:revision.replay_decode`, `err:revision.replay_mismatch`, `err:revision.command_too_large`, `err:store.object_missing`
(all in `errors.md`).

## 8. Security considerations

Replay executes only the domain transition. It never executes text as code. Command bytes are decoded with the DATA
decoder, which rejects unknown fields for the command kind. [checks: AC-PER-097.4]

## 9. Testing

TEST-PER-096 to TEST-PER-098 and TEST-PER-114 in `tests.md`.

## 10. Acceptance criteria

REQ-PER-096 to REQ-PER-098 and REQ-PER-114 (§5), with AC-PER-096.2 (§3.1 and §5).

## References

- Event sourcing and replay of commands (the general pattern), https://martinfowler.com/eaaDev/EventSourcing.html
