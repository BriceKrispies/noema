# Transition dispatcher

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §4, §16.
Types: [commands.md](commands.md) (`CommandEnvelope`, `Command`, `ExecutionMode`, `Precondition`,
`CommandError`). Session fields: [state-model.md](state-model.md). Authorization: ADR-1000 and
`security/capabilities.md` (`authorize`).

The transition is the only function that changes application state. Its signature is fixed by
contracts §4:

```rust
pub fn transition(state: &AppState, envelope: &CommandEnvelope)
    -> Result<(AppState, Vec<Effect>), CommandError>;
```

It is a pure function of its two arguments. It reads no clock, environment variable, file, random
number, hash-ordered collection or global. `Timestamp` values it needs come from `envelope.issued_at`
(as metadata only; ADR-1171 decision D3 lets a table read `envelope.issued_at` only to stamp a metadata `Timestamp` field, and the fields are the list of ADR-1171 consequence 6) or from `Command::App(AppCommand::Tick{now})`.

## 1. Entry points

| Entry point | Crate | Behaviour |
|---|---|---|
| `transition` | `eidovra-core` | Algorithm of §2. |
| `query` | `eidovra-core` | Read only; see [queries.md](queries.md). |
| `apply` | `eidovra-runtime` | Calls `transition` on the runtime's single `AppState`, replaces it on `Ok` in `Execute` mode, keeps a preview in `DryRun` mode, and hands the effects of `Execute` to the `EffectRunner` (runtime.md §2). |

No other function in the workspace calls `transition` on a live state (archlint ARCH-LINT-012 allows
calls only from `eidovra-runtime::apply`, from `eidovra-core` tests, from `eidovra-conformance` and from
`eidovra-fixtures`).

## 2. Dispatch algorithm

Input: `state: &AppState`, `envelope: &CommandEnvelope`. Output: `Ok((state', effects))` or
`Err(CommandError)` with `state` untouched (the caller keeps its own copy).

```
transition(state, env):
  1. authorize(state, env)                                  -> §2.4, ADR-1000, rulings-r1 R2.3
  2. validate_envelope(state, env)                          -> §2.1, checks 1 to 4
  3. check_precondition(state, env.precondition)            -> §3
  3b. check_project_gate(state, env.command)                -> §3.1
  3c. check_live_gate(state, env.command)                   -> §3.2, ADR-1603 item 7
  4. ctx := CommandContext { actor, command_id, replica, issued_at }   -> §2.2
  5. (state1, effects1) := dispatch(state, ctx, env.command)            -> §2.2
  5b. (state1b, effects1b) := run_post_transition_steps(state1, ctx)    -> §2.5
  5c. authorize_effects(state, env, effects1 ++ effects1b)              -> §2.4, grants.md §4.1
  5d. state1c := composite.refresh(state1b)                            -> incremental-computation.md §5.1
  6. state2 := state1c with
       session.last_command_per_actor[env.actor] := env.id      (state-model S8; setter session_state.with_last_command_per_actor, state-model §10)
       session.epoch := state1c.session.epoch + 1
       derived.epoch := session.epoch                           (the one place the copy happens, state-model §3)
  7. (state3, effects3) := finalise(state2, effects1 ++ effects1b)     -> §2.3, wake step
  8. effects := effects1 ++ effects1b ++ effects3 ++ [Emit(CommandApplied{id, actor})]
  9. state4 := insert_job_records(state3, env.actor, env.id, effects)   -> §2.3, step 2a
  10. return Ok((state4, effects))      -- the same value for Execute and DryRun (§5)
```

Step 5d brings the canvas composites of `DerivedStore` (state-model §3.1) up to date with the state the command produced: it recomposes the tiles the command's sprite writes marked and builds the composite of a document whose shown sprite or frame changed (incremental-computation.md §5.1, ADR-1089). It reads the state and writes only `derived.composites` and `derived.composite_revision`, so it cannot fail.

Every step that returns `Err` ends the algorithm: the result is that `Err`, `state` is untouched, no effect is returned and
`apply` runs nothing (§1). Steps 1 and 2 run in this order so that an unauthorized caller learns nothing beyond `err:permission.denied`
(rulings-r1 R2.3): payload decoding happens before `transition` and is the only check that precedes step 1.

`dispatch` recurses into `txn.apply` only through the transaction rule of §4, which forbids nesting.

**History.** After a successful top-level command that changes the working state, the transition appends one history entry for each document in the `changes` of the revision that the command creates (`persistence/revisions-branches.md` §3, step 8; ADR-1171, decision D1). A transaction is one top-level command, so it gets one entry per document it changes. When `changes` holds the `ProjectScope` key, the transition also appends one history entry for the Project (ADR-1171, decision D5). No table row lists these entries as effects.

### 2.1 Envelope validation

Checks run in this order, after step 1 (authorization); the first failure is returned.

| Order | Check | Code on failure |
|---|---|---|
| 1 | `env.id.0 != 0` | `err:app.invalid_envelope` (details: `field = "id"`) |
| 2 | `env.actor` matches `[a-z0-9][a-z0-9._-]{0,63}` | `err:app.invalid_envelope` (details: `field = "actor"`) |
| 3 | `env.replica` is a valid `ReplicaId` (eidovra-base) | `err:app.invalid_envelope` (details: `field = "replica"`) |
| 4 | Unless `env.actor` is `system`, and if `state.session.last_command_per_actor` has an entry `e` for `env.actor`, then `env.id.0 > e.0` | `err:app.stale_command_id` (details: `last = e`, `given = env.id`) |

Check 4 is the replay guard. An actor with no entry (never seen, or removed by `evict_actor`, state-model §2.5) has no check 4 on its first envelope. Rule E4: within one actor, `CommandId` values of successfully applied
top-level commands are strictly increasing. A rejected command does not advance
`last_command_per_actor`, so the caller may resubmit the same id after fixing the payload. The actor
`system` (ADR-0118) is exempt because its results arrive in completion order; the runtime rejects host
submissions that name it before they reach `transition`.

### 2.2 Dispatch and the command context

```rust
pub struct CommandContext {
    pub actor: ActorId,            // eidovra-model
    pub command_id: CommandId,     // eidovra-model
    pub replica: ReplicaId,        // eidovra-base
    pub issued_at: Timestamp,      // eidovra-base; metadata only
}
```

`dispatch(state, ctx, command)` matches the `Command` variant (commands.md §1) and calls the owner's
handler. Each handler has the signature `fn(&State, &CommandContext, Payload) -> Result<(State,
Vec<Effect>), CommandError>` over its own state slice. A handler may record `ctx` values as metadata
(for example a revision's author or time, or a `DiagRecord`'s `at` and `actor`). A handler never
branches on them: the decision of a handler depends only on its state and payload (contracts §8, §2
rule 6). The handler is responsible for its own state rules and must return `Err` for any input it
cannot apply. Handlers never call other top-level handlers. A table may read `envelope.issued_at` only to stamp a metadata `Timestamp` field (ADR-1171 decision D3). The fields that may be stamped this way are the complete list of ADR-1171 consequence (6), which names each table that stamps one; for example `created_at` of a new project or document (`persistence/commands-project-document.md`). No table reads it for any other purpose.

**Owner functions.** A handler may call a pure state function that an owner crate exports, when the handler's crate may depend on that crate (crate-graph §3). Such a function returns no `Command` and no `Effect`, opens no transaction, has its errors returned unchanged by the handler, and runs inside the caller's single transition, so the caller's command has one undo entry. `cmd:bake.raster_detach` (EDIT) calls PXL's `sprite_add_raster_layer` and `sprite_write_cel` this way (ADR-0520). A handler never dispatches a top-level handler of another namespace: that is rejected by the rule above (REQ-ARCH-169).

Effects returned by `dispatch` keep the order in which the handler produced them. Effects of a
transaction are the concatenation of the effects of its sub-commands in index order (§4).

### 2.3 Finalisation

`finalise(state2, effects1)` performs exactly:

1. **Wake.** Compute `earliest := min(timers.values() ∪ { w.next_wake(state2) | w ∈ WAKE_SOURCES })`
   in key order and name order (ADR-0116), or `None` if all are empty. If `earliest != session.armed_wake`,
   set `armed_wake := earliest` and append `Effect::Timer(TimerRequest::WakeAt(e))` when
   `earliest = Some(e)`, or `Effect::Timer(TimerRequest::Cancel)` when it is `None`. The wake is a function
   of state: an owner withdraws its wake by changing the state that its `next_wake` reads, never by emitting
   `Cancel` itself (ADR-0121, ADR-0149, state-model §2.4).
2. Rules S1–S24 are not checked at run time. They are checked by the test-only function
   `check_session_rules` in `eidovra-core`, which checks every rule S1 to S24 of state-model §2.1 and which
   every test of the transition calls after each step (TEST-ARCH-012). The rules that constrain a change
   (S13, S14) are checked by comparing the state before and after the step. A violation is a defect of the
   handler that caused it.

`finalise` never fails.

```noema transition.wake
def wake.source_wakes :: app_state -> array(timestamp).
wake.source_wakes(State) :=
    wake.some_of(array.tabulate(2, I, ( I == 0 -> anim_next_wake(State) ; sim_next_wake(State) )), 0, array.empty()).

def wake.at_ms :: int -> option(timestamp).
wake.at_ms(Ms) := ( Ms >= 0 and Ms =< 253402300799999 -> Some(Timestamp(Ms)) ; None() ).

def wake.some_of :: array(option(timestamp)) -> int -> array(timestamp) -> array(timestamp).
wake.some_of(Xs, I, Acc) :=
    ( I >= array.len(Xs) -> Acc
    ; case(array.at(Xs, I), [ Some(T) => wake.some_of(Xs, I + 1, array.push(Acc, T)), None() => wake.some_of(Xs, I + 1, Acc) ]) ).

def wake.timer_values :: app_state -> array(timestamp).
wake.timer_values(State) := map.values(timers(session(State))).

def wake.min_of :: array(timestamp) -> int -> option(timestamp) -> option(timestamp).
wake.min_of(Ts, I, Best) :=
    ( I >= array.len(Ts) -> Best
    ; case(Best, [ None() => wake.min_of(Ts, I + 1, Some(array.at(Ts, I)))
                 , Some(B) => ( ui.ts(array.at(Ts, I)) < ui.ts(B) -> wake.min_of(Ts, I + 1, Some(array.at(Ts, I))) ; wake.min_of(Ts, I + 1, Best) ) ]) ).

def wake.earliest :: app_state -> option(timestamp).
wake.earliest(State) :=
    Sources is wake.source_wakes(State),
    Timers is wake.timer_values(State),
    wake.min_of(array.tabulate(array.len(Sources) + array.len(Timers), I, ( I < array.len(Sources) -> array.at(Sources, I) ; array.at(Timers, I - array.len(Sources)) )), 0, None()).

def transition.wake :: app_state -> (app_state, array(effect)).
transition.wake(State) :=
    Earliest is wake.earliest(State),
    (   Earliest == armed_wake(session(State)) -> (State, array.empty())
    ;   case(Earliest,
             [ Some(T) => (with_armed_wake(State, Earliest), array.tabulate(1, I, Timer(WakeAt(T))))
             , None() => (with_armed_wake(State, None()), array.tabulate(1, I, Timer(Cancel()))) ]) ).

def with_armed_wake :: app_state -> option(timestamp) -> app_state.
with_armed_wake(State, Wake) := app_state.with_session(State, session_state.with_armed_wake(session(State), Wake)).
```

`wake.at_ms(Ms)` is `Timestamp::new(Ms).ok()`: `Some` of the timestamp for `Ms` in `Timestamp::MIN_MS..=Timestamp::MAX_MS` (`0..=253402300799999`, `data-model/identity.md`) and `None()` otherwise. The registry `WAKE_SOURCES` (state-model §2.4) is restated as the two functions of its sources, `anim_next_wake` (animation/time.md section 8) and `sim_next_wake` (PHY): `wake.source_wakes` lists their `Some` values in name order (WG-6739: a function held in data is not expressible in a block, so the registry is the two named calls; `autosave` is not a wake source in state-model §2.4, ledger WG-6739). `array.min` of an empty array is
`None()`, and of a non-empty array the least element. The earliest wake is a time, not a source, so two sources or timers with equal times give the same `Earliest`: no tie-break exists and none is needed (the order of evaluation "in key order and name order" is
immaterial to the result because every function is pure).

**Steps 6 and 7 as definitions (WG-6739).** `transition.stamp` is step 6 without the replay-guard entry: `session.epoch` advances by one and `derived.epoch` takes the new value. `transition.finish(State1, Effects1)` is steps 5d, 6 and 7 for the state and the effects a handler returned: the canvas composites refreshed (`composite.refresh`, step 5d, WG-6837), then the stamped state, then the wake of `transition.wake` on it, and the effect list `Effects1` followed by the effects of finalisation (step 8 without its `Emit(CommandApplied)` effect, which is the application event bus's and no input of the window reads it). The entry `last_command_per_actor[env.actor] := env.id` of step 6 is not in `transition.stamp`: the window of `std.app` has no `CommandId` and no `ActorId` (ledger WG-6739, row 8).

```noema transition.finish
def transition.stamp :: app_state -> app_state.
transition.stamp(State) :=
    Epoch is epoch(session(State)) + 1,
    app_state.with_derived(app_state.with_session(State, session_state.with_epoch(session(State), Epoch)),
                           derived_store.with_epoch(derived(State), Epoch)).

def transition.cat :: array(effect) -> array(effect) -> array(effect).
transition.cat(A, B) :=
    array.tabulate(array.len(A) + array.len(B), I, ( I < array.len(A) -> array.at(A, I) ; array.at(B, I - array.len(A)) )).

def transition.finish :: app_state -> array(effect) -> (app_state, array(effect)).
transition.finish(State, Effects) :=
    Stamped is transition.stamp(composite.refresh(State)),
    Woken is transition.wake(Stamped),
    (fst(Woken), transition.cat(Effects, snd(Woken))).
```

**Step 2a, `insert_job_records`** (run after the effect list is assembled; despite its name it also records the in-flight entries below). For each `Effect::Job(req)`
at position `i` of the list, with `EffectId { actor, command: id, index: i }` (effects-jobs.md §2), it
inserts `jobs[job] := JobRecord { job, effect, kind: req.kind, requested_by: req.requested_by,
status: Queued, progress: Progress { done: 0, total: 0 }, cache_key: req.cache_key, base: req.base,
submitted_at: env.issued_at, running_since: None, show_progress: req.show_progress, input_ref: Some(h) when req.input is JobInput::ByHash(h) and None when it is JobInput::Inline }`, where
`job = derive_job_id(effect)` (ADR-0113). For every effect `e` of the list (not only `Job`), at position `i` with `effect = EffectId { actor, command: id, index: i }`, whose `effect_kind` expects a result (`Store`, `Job`, `Gpu`,
`ClipboardRead`, `WriteFiles` and `PickFile`, effects-jobs §2.1) it inserts
`effects_in_flight[effect] := InFlightEffect { kind: effect_kind(e), actor: effect.actor, issued_by: effect.command }`,
so that rule S3 and INV-ARCH-009 hold and `cmd:effect.result` finds the id (effects-jobs §4, step 2). Effects whose kind expects no
result (`ClipboardWrite`, `CancelJob`, `Timer`, `Notify`, `Emit`, `OpenExternal`, `Log`) are never inserted. If inserting an in-flight entry would exceed `EFFECTS_IN_FLIGHT_MAX`, or inserting a job record would exceed
`JOB_RECORDS_MAX` with no finished record to evict, the whole transition fails with
`err:effect.in_flight_limit` or `err:job.table_full`; the caller keeps its state. Records of finished
jobs are evicted oldest first when `JOB_RECORDS_MAX` is reached (REQ-ARCH-012): the order is ascending `submitted_at`, ties broken by ascending `job` id, and only records whose status is `Done`, `Failed` or `Cancelled` are candidates.

### 2.4 Authorization

`authorize(state, env) -> Result<(), CommandError>` is the pure authorization function of
`eidovra-core` (module `authz`, crate-graph §2.1, ADR-0130). It reads `state.session.permissions`, the
envelope's actor and command, and the data types of `eidovra-security`, and returns the SEC error code on
refusal. It runs first, before envelope validation, the precondition check and dispatch, in both `Execute`
and `DryRun` modes (ADR-1000, rulings-r1 R2.3, REQ-ARCH-047). It does no I/O.

**The actor `system`.** The reserved actor `system` (ADR-0118) has trust `Host` in `authorize`, `authorize_query` and `authorize_effects`: `resolve_actor` (`security/grants.md` §4) must map it to `(Host, None)` before it looks at `session.permissions.actors` (the SEC text change is raised as DEF-SEC-R11-700), so runner results (`cmd:effect.result`, `host.effects`) and timer ticks (`cmd:app.tick`, `host.clock`) pass step 1. The runtime alone can name `system` (it refuses a host submission naming it, ADR-0118), and an agent or human actor still returns `err:permission.denied` for those two commands. The SEC change is raised as DEF-SEC-R11-700.

Queries are authorized in the same way, as data: `query` takes a `QueryEnvelope { actor, request }` and
calls `authorize_query` as its first step before it reads (queries.md §1, rulings-r1 R2.2; `authorize_query` is not a step
of `transition`).

**Effect egress (step 5c).** `authorize_effects(state, env, effects)` of `security/grants.md` §4.1 is pure. It runs after
the handler and the post-transition steps have produced their effects (`effects1 ++ effects1b`), before the bookkeeping of
step 6 and before any effect is returned, in `Execute` and in `DryRun` alike. A refusal is `Err(err:permission.denied)`: the
state is unchanged, no effect is returned, and the `AuthorizationDenied` record with the path `effect egress` is written by
`append_denial_audit` on the `Err` branch of `apply` (`security/audit-and-secrets.md` §2.1, runtime.md §2 and rules R3a and R3b). The check reads the effects of
the handler and of the steps only; the effects of finalisation (`Timer`, `Emit`, `Job` records) need no right.

### 2.5 Post-transition steps

`POST_TRANSITION_STEPS: &[PostTransitionStep]` is a static registry, sorted by `name` (ADR-0127):

```rust
pub struct PostTransitionStep {
    pub name: &'static str,   // owner-prefixed, for example "edit.reconcile"
    pub run: fn(AppState, &CommandContext) -> Result<(AppState, Vec<Effect>), CommandError>,
}
```

- **Owners.** An owner registers a step by adding an entry in the change that introduces it. At this revision
  the only registered step is `edit.reconcile`, which reconciles override layers with the inputs that changed
  (EDIT, ADR-0503, rulings-r1 R6.11). EDIT's hook, named in its `_interfaces.md` ARCH-1, is this step name,
  `edit.reconcile`. It runs in `DryRun` too, and its effects are returned like those of `dispatch`; replay runs it again
  from the same arguments (INV-ARCH-010, ADR-0127). The step list is the only post-transition hook, so no owner adds
  logic after finalisation.
- **Order.** Steps run in name order, once each, after `dispatch` returns and before the bookkeeping of
  step 6. Each step receives the state after the previous step. A step that returns `Err` makes the whole
  transition return that error, with the path of the failing step's owner, and the input state is kept.
- **Scope.** A step runs for every successful top-level command, in `Execute` and `DryRun` alike, so a dry
  run returns the reconciled state and effects (§5). For `txn.apply` the steps run once, after the last
  sub-command. A step with nothing to do returns its input unchanged and no effects.
- **Replay.** A step is a pure function of its arguments, so replaying the envelope log reproduces its
  result (INV-ARCH-010).
- **Determinism.** Steps are not ordered by registration time, so the same registry gives the same order on
  every platform.
- **Step errors are gates.** A code that a registered step returns is a gate of every command, like the codes of §2.1 and §3.1,
  and need not be repeated in each command's `Errors` line (contracts §16 is read with this exception, ADR-0092 item 5).
  The codes of the registered steps are listed in commands.md §4.1. At this revision the only step, `edit.reconcile`, can return
  `err:validate.id_exhausted` (details as DATA's row in `data-model/errors.md`): it is returned when the counter of the
  envelope's replica is `u64::MAX` and reconciliation must allocate a conflict id (ADR-0518, `data-model/identity.md` §4.1).
  The transition then fails with the input state kept, as for any step error above.

### 2.6 Historic inputs of Merge and Revert

A handler that reads revision history (PER's `cmd:branch.merge` and `cmd:revision.revert`) reads it only from the entries of
`state.session.persistence.revisions` (`RevisionIndex`, ADR-0863) and never from the store (ADR-0090 item 5).

- **Merge.** The handler reads three entries: ours `head(target)`, theirs `head(source)` and the base. The base entry is the
  single minimal common ancestor that PER's pure walk `merge_base` finds over loaded revisions (`persistence/diff-merge.md` §2.1;
  bounded by `DAG_WALK_MAX`, so the walk is bounded work and performs no I/O). A base that is not loaded makes the command return
  `err:branch.history_not_loaded` with the missing `RevisionRef` values, as ADR-0863 item 2 says.
- **Revert.** The handler reads the entry for `head(branch)` (through `head_of(&state.session.persistence, branch)`, then
  `revisions[id]`) and the entry of the chosen revision.
- **Live run.** Before `apply` calls `transition` for a `Merge`, the runtime boundary (`eidovra-runtime`) runs the ancestry walk of
  ADR-0863 over the loaded index and loads the missing entries by the store rounds of ADR-0863 item 2, so the base entry is present
  when the handler reads it. An entry is an immutable value fixed by its `RevisionRef`, so loading it changes no
  application meaning, exactly as the entries that `cmd:revision.load` inserts.
- **Replay.** The replay driver (`persistence/replay-determinism.md` §3 step 4) places the `inputs` of the revision in the same
  index before the call. The handler reads the same entries through the same function in both runs, so there is one read path and
  one result (INV-ARCH-010).

## 3. Preconditions

`Precondition` (commands.md §3) is checked after authorization and before dispatch.

| Variant | Check | Failure |
|---|---|---|
| `ProjectHash(h)` | `project_content_hash(&state.project) == h`, where `project_content_hash` is the canonical-encoding hash owned by DATA (contracts §3 "content hash"). | `err:app.precondition_failed`, details `expected = h` (text), `actual` (text) |
| `DocumentHead { document, revision }` | `state.session.documents[document]` exists, and `head_of(&state.session.persistence, branch)` (PER, ADR-0090 item 3) is `Some(r)` with `r.id == revision`, where `branch` is `branch_for(&state.session, &env.actor, document)` (state-model §2.2, ADR-0867): the binding of the envelope's actor for `document`, or the document's `branch` when no binding exists. | `err:app.precondition_failed`, details `expected = revision` (text), `actual` (head as text, or `"none"`); when the document is not open, `actual = "document_not_open"` |

A precondition that is `None` is not checked. A precondition is never a reason to change state.

### 3.1 Project gate

`check_project_gate(state, command)` runs after the precondition (step 3b) and before dispatch. It applies to every command whose payload has a field `project: Id<Project>`, except the namespaces `project` and `autosave`, which maintain the open set. `eidovra-macros` derives the accessor `project() -> Option<Id<Project>>` of each payload enum from that field, like the name tables of commands.md §1.2. The checks run in this order, and the first failure is returned:

| Order | Check | Code on failure |
|---|---|---|
| 1 | `project` is a key of `state.project.projects` | `err:project.not_found` (PER; details as PER defines them) |
| 2 | `project` is a member of `state.session.open_projects` | `err:validate.project_not_open` (DATA's code, details `project`; `data-model/errors.md` §2) |

The gate never returns `err:project.opening`. That code is returned by the PER commands that open or load for a location whose open is in progress, and a project whose pipeline is in progress is not a member of the open set (state-model S20, REQ-PER-028), so a command that names it returns `err:validate.project_not_open`. For `cmd:txn.apply` the gate runs once per sub-command, before that sub-command's handler, and its error carries the path prefix `Index(i)` (§4.1). The gate is a function of the state and the payload only. Queries are not gated: they read a closed project (`data-model/project-document.md` §1.2).


### 3.2 Live gate

`check_live_gate(state, command)` runs after the project gate (step 3c, ADR-1603 item 7). When `state.session.live` is `None` it passes. When it is `Some`, and the room class of the command (`collaboration/index.md` §4, `live.room_class`) is `Refused`, it returns `err:live.not_in_room` (COL). It is a function of the state and the command only, and is inert outside a room. For `cmd:txn.apply` it runs once per sub-command, as the project gate does.

## 4. Transactions

`cmd:txn.apply` (commands.md §6) applies a list of commands atomically.

### 4.1 Semantics

- Input: `commands: Vec<Command>`, length `0..=4096` (`TXN_COMMANDS_MAX = 4096`), canonical
  encoding at most 4 MiB.
- The working state starts as the input state. Sub-commands apply in index order, each through
  `dispatch` (§2.2) with its handler's own rules and with the outer command's `CommandContext`.
  Sub-commands are not individually envelope-checked and do not bump `last_command_per_actor` or
  `epoch`; only the outer command does. Each sub-command's `Effect::Job` is numbered by its position in the flattened effect list.
- The first sub-command error aborts the transaction. The result is `Err` with the sub-command's
  `CommandError`, its `path` prefixed by `PathSegment::Index(i)` (commands.md §4 rule E4), and the
  input state is returned unchanged by the caller.
- On success the outer `transition` applies §2.3 once, at the end.
- Atomicity follows from the representation: `AppState` is immutable, so the working state is a
  new value and discarding it restores the input exactly. No rollback log exists.
- Effects: concatenated in index order (§2.2), then the finalisation effects, then one
  `CommandApplied` event for the outer command.

### 4.2 Rejections before any sub-command runs

The three checks run before the first sub-command is dispatched.

1. Length: `commands.len() > 4096` returns `err:txn.too_many_commands` with details
   `limit = 4096`, `actual = len`.
2. Nesting: each element of the outer list is inspected once. Nesting is only possible as a
   `Command::Transaction` element of the outer list, because `Command::Transaction` is the only variant
   that holds other commands. The first such element returns `err:txn.nested_transaction` with path
   `[Index(i)]`. The check is one pass over at most 4096 elements, O(n) in the number of sub-commands,
   and needs no recursion.
3. Commands that cannot run inside a transaction (ADR-1170): the first element that is `Command::Sim(SimCommand::Step(..))` returns `err:txn.command_not_allowed` with path `[Index(i)]`, before any sub-command runs. The check is the same single pass.

ADR-0101 records why nesting is forbidden rather than flattened.

### 4.3 Undo grouping

A transaction is one top-level command. PER records exactly one revision for it when it changes the
project, so one undo step reverts the whole transaction (PER owns the revision rule; ARCH provides
the single application point in `apply`).

## 4.3 Latency

The latency of `transition`, undo, redo and query is not restated here. The stage bounds are the PERF criteria of `performance/budgets-interactive.md`: AC-PERF-011.3 (stage bounds on `HW-A`), AC-PERF-012.1 (stroke commit) and AC-PERF-013.1 (undo and redo). ARCH adds no timing rule of its own; AC-ARCH-013.1 and TEST-ARCH-070 are structural.

## 5. Dry run

`ExecutionMode::DryRun` runs the same algorithm, §2 steps 1–10, and returns the same `AppState` and the
same effect list that `Execute` returns (ADR-0111). Nothing is executed.

- The runtime never passes the effects of a dry run to the `EffectRunner`, and keeps the dry-run result
  only as a preview (R4 in runtime.md §2, REQ-ARCH-074).
- `describe_effects(&[Effect]) -> Vec<EffectDescription>` (effects-jobs.md §1.2) gives the
  human-readable description of each effect for previews. It is pure. A preview shows its descriptions;
  the state is never shown as a replacement for the effects.
- The reading that the effects are unchanged and that descriptions are derived is the decision of
  ADR-0111, which closes CI-ARCH-01.

## 6. Determinism

For equal `(state, envelope)` the result is bit-identical on every platform. This follows from
contracts §10 and from the fact that the algorithm uses only ordered collections (ADR-0009):
`timers`, `documents` and the registries are ordered, and `min` over them is taken in key or name
order.

## 7. Error codes owned by the transition

Table rows define each code (identifiers.md §3.2). Details keys are fixed here (commands.md E3).

| Code | Condition | Details keys |
|---|---|---|
| `err:app.invalid_envelope` | §2.1 checks 1–3, and the reserved actor rule of ADR-0118 | `field` (text) |
| `err:app.stale_command_id` | §2.1 check 4 | `last` (id), `given` (id) |
| `err:app.precondition_failed` | §3 | `expected` (text), `actual` (text) |
| `err:app.invalid_payload` | A command payload or a query envelope fails its JSON or range rules (commands.md §2 J1 to J7), exceeds `COMMAND_JSON_DEPTH` or `PARSE_FUEL_MAX` (ADR-0092 item 2) | `field` (text), `limit` (int, when a size limit applies) |
| `err:project.not_found` and `err:validate.project_not_open` | §3.1 checks 1 and 2; defined by PER and DATA | as their owners define |
| Effect egress refusal (`err:permission.denied` of SEC) | §2 step 5c, `authorize_effects` | none for an agent caller |
| `err:app.actor_limit` | §2 step 6 would add an actor entry beyond `ACTORS_MAX` (state-model §5) | `limit` (1024), `actual` (int) |
| Effect in-flight limit: [err:effect.in_flight_limit](effects-jobs.md) | §2.3 step 2a would exceed `EFFECTS_IN_FLIGHT_MAX`; defined in effects-jobs.md §6 | `limit`, `actual` |
| Job table full: [err:job.table_full](effects-jobs.md) | §2.3 step 2a with `JOB_RECORDS_MAX` reached and no finished record, or the actor already has 64 active jobs; defined in effects-jobs.md §6 | `limit`, `actual` |
| `err:txn.too_many_commands` | §4.2 check 1 | `limit` (int), `actual` (int) |
| `err:txn.nested_transaction` | §4.2 check 2 | none |
| `err:txn.command_not_allowed` | §4.2 check 3 | none |
| `err:app.unsaved_changes` | `app.quit` with a dirty open document | `documents` (list of ids) |
| `err:app.timer_key_invalid` | A timer key fails the `TimerKey` shape | `key` |
| `err:app.timer_limit` | `TIMERS_MAX` reached when adding a new key | `limit` (256), `actual` |

The codes returned by `authorize` (§2.4) are owned by SEC and are returned unchanged.

## 8. Requirements

### REQ-ARCH-040 — transition is the only state changer and is total
- **Statement:** For every `AppState` and every `CommandEnvelope` the transition returns `Ok` or `Err` and never panics, and an `Err` leaves the caller's state unchanged.
- **Priority:** must

#### AC-ARCH-040.1 — No panic on arbitrary input
- **Criterion:** A fuzz target feeding arbitrary bytes through JSON deserialization and then `transition` runs for 10 minutes on the stack verification run with zero panics and zero aborts.
- **Verification:** fuzz (TEST-ARCH-040)
- **Class:** exact

```formal
statement := all(B, bytes,
        holds((\+ arch.panics(arch.transition_after_json(B))) and (\+ arch.aborts(arch.transition_after_json(B))))).
evidence := timed(gen.ArbitraryBytes, 600).
```

#### AC-ARCH-040.2 — Err leaves input intact
- **Criterion:** For 10 000 random (state, envelope) pairs that return `Err`, the input state's canonical encoding hash is identical before and after the call.
- **Verification:** property (TEST-ARCH-041)
- **Class:** exact

```formal
statement := all(P, arch.state_envelope_case,
        (holds(arch.is_err(transition.run(state(P), envelope(P)))) => holds(arch.state_hash(arch.caller_state_after(P)) == arch.state_hash(state(P))))).
evidence := sampled(gen.StateEnvelopeCase, 10000).
```

### REQ-ARCH-041 — Envelope validation order and codes
- **Statement:** Envelope checks of §2.1 run in the stated order and return the stated codes.
- **Priority:** must

#### AC-ARCH-041.1 — First failing check wins
- **Criterion:** For each of the 16 subsets S of the checks {1, 2, 3, 4}, an envelope is constructed that fails the checks of S (where the checks can be failed independently; the empty subset is a valid envelope). For each of the 15 non-empty subsets the returned code is the code of the lowest-numbered check in S, and for the empty subset the result is `Ok` or the next failure. 16 of 16 cases, zero exceptions.
- **Verification:** exhaustive (TEST-ARCH-042)
- **Class:** exact
- **Formal:** ? For the empty subset the criterion requires the result to be `Ok` or "the next failure", but it names no failure: is `Ok` the only outcome, or is it a failure of a named later step (a precondition of section 3, a step error of section 2.5, a handler error), and which code? The other fifteen subsets are clear; the empty-subset clause is not.

### REQ-ARCH-042 — Preconditions are checked before dispatch
- **Statement:** A failing precondition returns `err:app.precondition_failed` and no handler runs.
- **Priority:** must

#### AC-ARCH-042.1 — Handler not called on precondition failure
- **Criterion:** With a counting test double substituted for a handler, a failing precondition leaves the counter at 0; a passing one leaves it at 1. Zero exceptions over 100 cases.
- **Verification:** unit (TEST-ARCH-043)
- **Class:** exact

```formal
statement := all(C, arch.precondition_case,
        holds(arch.handler_calls(C) == (arch.precondition_passes(C) -> 1 ; 0))).
evidence := sampled(gen.PreconditionCase, 100).
```

### REQ-ARCH-043 — Transactions are atomic and flat
- **Statement:** A transaction applies all of its sub-commands or none, and nested transactions are rejected before any sub-command runs.
- **Priority:** must

#### AC-ARCH-043.1 — Failure at index i returns the input state
- **Criterion:** For 10 000 random transactions of length 1–50 with exactly one failing sub-command at index i, the caller's state hash is unchanged and the error path begins with `Index(i)`. Zero violations.
- **Verification:** property (TEST-ARCH-031)
- **Class:** exact

```formal
statement := all(T, arch.failing_transaction_case,
        (holds(1 =< arch.sub_command_count(T) and arch.sub_command_count(T) =< 50 and arch.failing_count(T) == 1) => holds(arch.state_hash(arch.caller_state_after(T)) == arch.state_hash(state(T)) and arch.error_path_head(T) == Index(arch.failing_index(T))))).
evidence := sampled(gen.FailingTransactionCase, 10000).
```

### REQ-ARCH-044 — Dry run changes nothing and matches execute
- **Statement:** For every envelope, `transition` with `DryRun` returns a state and effect list equal to those of `Execute`, and the runtime never passes dry-run effects to the runner.
- **Priority:** must

#### AC-ARCH-044.1 — Dry run equals execute
- **Criterion:** For 10 000 random envelopes, the canonical encodings of the states and the effect lists from `DryRun` and `Execute` are byte-identical. Zero differences.
- **Verification:** property (TEST-ARCH-044)
- **Class:** exact

```formal
statement := all(E, arch.state_envelope_case,
        holds(canon.encode(arch.dry_run_state(E)) == canon.encode(arch.execute_state(E)) and canon.encode(arch.dry_run_effects(E)) == canon.encode(arch.execute_effects(E)))).
evidence := sampled(gen.StateEnvelopeCase, 10000).
```

#### AC-ARCH-044.2 — Runner not invoked in dry run
- **Criterion:** A test runner that counts invocations records zero calls after 1000 dry-run commands through `apply`.
- **Verification:** unit (TEST-ARCH-044)
- **Class:** exact

```formal
statement := holds(arch.runner_calls_after_dry_run_commands(1000) == 0).
evidence := concrete.
```

### REQ-ARCH-045 — Finalisation keeps the wake time consistent
- **Statement:** After every successful top-level command, `armed_wake` equals the minimum over the timer due times and the wake sources (state-model S7, ADR-0116), and a `WakeAt` or `Cancel` effect is emitted exactly when it changed.
- **Priority:** must

#### AC-ARCH-045.1 — Wake effect emitted on change only
- **Criterion:** Over 10 000 random sequences of `app.timer_set` and `app.timer_clear`, S7 holds after every step and the number of `Timer` effects equals the number of changes of `armed_wake`. Zero violations.
- **Verification:** property (TEST-ARCH-045)
- **Class:** exact

```formal
statement := all(S, arch.timer_command_sequence,
        all(I, u64, holds(I < arch.step_count(S)) => holds(arch.session_rule("S7", arch.state_after_step(S, I))))
      & holds(arch.timer_effect_count(S) == arch.armed_wake_change_count(S))).
evidence := sampled(gen.TimerCommandSequence, 10000).
```

### REQ-ARCH-046 — Determinism of transition
- **Statement:** `transition` returns identical results for identical inputs on every supported platform.
- **Priority:** must

#### AC-ARCH-046.1 — Cross-platform identical output
- **Criterion:** A corpus of 1000 recorded (state, envelope) pairs produces identical canonical output hashes on native x86-64, native aarch64 and wasm32. Zero differences. The corpus is generated by `eidovra-conformance` from `Seed(0x4549_444F_5652_4101)` with `StreamKey("arch.transition.corpus")`, stored as a committed file, and each state in it carries its own `DerivedStore.policy` (ADR-0117).
- **Verification:** conformance (TEST-ARCH-046)
- **Class:** exact

```test
kind := conformance.
given := [arch.transition_corpus(1000, seed("0x4549_444F_5652_4101"), stream_key("arch.transition.corpus"))].
reference := [native_x86_64(), native_aarch64(), wasm32()].
expect := [arch.canonical_output_hash_differences() == 0, arch.states_carry_own_policy()].
tolerance := exact.
```

### REQ-ARCH-047 — Authorization precedes preconditions and dispatch
- **Statement:** For every envelope, `authorize` runs before envelope validation, the precondition check, post-transition steps and dispatch, in both modes, and a refusal leaves the state unchanged (ADR-1000, rulings-r1 R2.3).
- **Priority:** must

#### AC-ARCH-047.1 — Ordering and refusal
- **Criterion:** With a counting handler and an envelope that is both unauthorized and has a failing precondition, the result is the authorization error, the precondition is not checked, and the handler count is 0. With authorization granted and a failing precondition, the result is `err:app.precondition_failed`. Both checks hold in `Execute` and in `DryRun`. 100 of 100 cases.
- **Verification:** unit (TEST-ARCH-047)
- **Class:** exact

```formal
statement := all(C, arch.authorization_case,
        (holds(arch.is_unauthorized(C) and arch.precondition_fails(C)) => holds(arch.is_authorization_error(arch.result(C)) and arch.precondition_checked(C) == false and arch.handler_count(C) == 0))
    & (holds(arch.is_granted(C) and arch.precondition_fails(C)) => holds(arch.result(C) == Err("app.precondition_failed")))).
evidence := sampled(gen.AuthorizationCase, 100).
```

### REQ-ARCH-048 — Post-transition steps run inside the transition
- **Statement:** Every step of `POST_TRANSITION_STEPS` (§2.5) runs once, in name order, inside the same transition as the command that changed its inputs, in both modes; a step error leaves the input state unchanged.
- **Priority:** must

#### AC-ARCH-048.1 — Reconciliation is part of the same transition
- **Criterion:** For 1000 random commands that change an input of `edit.reconcile`, the transition returns one state in which the step has run, and the `DryRun` state and effect list are byte-identical to the `Execute` ones. Zero differences.
- **Verification:** property (TEST-ARCH-044)
- **Class:** exact

```formal
statement := all(C, arch.reconcile_input_change_case,
        (arch.execute_state(C) ~~ fst(edit.reconcile(arch.dispatched_state(C), arch.command_context(C))))
        & holds(canon.encode(arch.dry_run_state(C)) == canon.encode(arch.execute_state(C)) and canon.encode(arch.dry_run_effects(C)) == canon.encode(arch.execute_effects(C)))).
evidence := sampled(gen.ReconcileInputChangeCase, 1000).
```

## 9. Invariants

### INV-ARCH-007 — Success advances the actor's last command id
- **Statement:** After a successful top-level command from actor `a` with id `i`, `session.last_command_per_actor[a] == i`, and `session.epoch` has increased by exactly 1. For the actor `system`, the entry is recorded but check 4 does not apply.
- **Verification:** property (TEST-ARCH-041)
- **Formal:** ? The first sentence (a successful command from actor `a` with id `i` records `i` as `last_command_per_actor[a]` and advances `epoch` by exactly one) is clear. The second sentence, "for the actor `system` the entry is recorded but check 4 does not apply", has no claim of its own beyond the exemption already stated in transition.md section 2.1: is a separate check meant (for example, a system envelope whose id is not above the recorded one is not refused as stale), or only that exemption?

## 10. Platform, security, testing

- Platform: identical on all targets (REQ-ARCH-046).
- Security: the envelope's `issued_at` is metadata only (the due time of a keyed timer set by `cmd:app.timer_set` is its payload field `due`, commands.md; contracts §8, state-model.md §2.4); it never selects a generated, rendered, simulated or exported value and is never used to decide an authorization. Authorization is the pure `authorize` of §2.4.
- Testing: TEST-ARCH-040 to TEST-ARCH-047 in [tests.md](tests.md).
- Resource limits: 4096 sub-commands per transaction; 4 MiB encoding; envelope JSON at most 4 MiB (commands.md §9).

## 11. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-040 to REQ-ARCH-047 in §8.
