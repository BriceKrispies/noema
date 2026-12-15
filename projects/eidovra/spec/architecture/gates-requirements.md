# Gates, historic inputs, host-answered queries and start-up: requirements and tests

Owner: ARCH. Subsystem index: [index.md](index.md). The rules these requirements verify are in [transition.md](transition.md) (§2 step 5c, §2.5, §2.6, §3.1), [state-model.md](state-model.md) (§2.5, rules S20 to S22), [queries.md](queries.md) (§7), [runtime.md](runtime.md) (§1.3), [effects-jobs.md](effects-jobs.md) (rule P8, row L2) and [domain-events.md](domain-events.md) (§7.2). Decisions: ADR-0090, ADR-0092, ADR-0094. Test runs are stack checks (tests.md).

## Requirements

### REQ-ARCH-160 — The project gate runs after the precondition and before dispatch
- **Statement:** For every command whose payload names a project, outside the namespaces `project` and `autosave`, `transition` returns `err:project.not_found` when the project is not a key of `ProjectState.projects`, then `err:validate.project_not_open` when it is not a member of `SessionState.open_projects`, before any handler runs and after the precondition check; the gate never returns `err:project.opening`.
- **Priority:** must

#### AC-ARCH-160.1 — Order and codes
- **Criterion:** For 1 000 generated states and a DATA command naming (a) an unknown project, (b) a known project that is not open, (c) an open project, the results are `err:project.not_found`, `err:validate.project_not_open` and the handler's result; a counting handler double is called 0, 0 and 1 times; with a failing precondition and an unknown project the result is `err:app.precondition_failed`. The code `err:project.opening` appears in none of the 3 000 results. Zero deviations.
- **Verification:** unit (TEST-ARCH-160)
- **Class:** exact

```formal
statement := all(S, app_state, holds(arch.gate_outcome(S, arch.unknown_project_command(S)) == Err("project.not_found") and arch.gate_outcome(S, arch.closed_project_command(S)) == Err("validate.project_not_open") and arch.gate_outcome(S, arch.open_project_command(S)) == arch.handler_outcome(S) and arch.handler_calls(S, arch.unknown_project_command(S)) == 0 and arch.handler_calls(S, arch.closed_project_command(S)) == 0 and arch.handler_calls(S, arch.open_project_command(S)) == 1 and arch.gate_outcome(S, arch.failing_unknown_project_command(S)) == Err("app.precondition_failed") and arch.gate_outcome(S, arch.unknown_project_command(S)) \== Err("project.opening") and arch.gate_outcome(S, arch.closed_project_command(S)) \== Err("project.opening") and arch.gate_outcome(S, arch.open_project_command(S)) \== Err("project.opening"))).
evidence := sampled(gen.AppState, 1000).
```

#### AC-ARCH-160.2 — Gate inside a transaction and the open set
- **Criterion:** For 500 transactions whose sub-command at index `i` names a closed project, the result is `Err` with the path `[Index(i)]` and the code `err:validate.project_not_open`, and the input state is unchanged. For 500 generated sequences of project open and close commands, rule S20 holds after every step (members are keys of `projects`; a project during its open pipeline is not a member).
- **Verification:** property (TEST-ARCH-160)
- **Class:** exact

```formal
statement := all(T, arch.closed_index_transaction, holds(arch.transaction_outcome(T) == Err("validate.project_not_open") and arch.error_path(T) == [Index(arch.closed_index(T))] and arch.state_unchanged(T)))
        & all(Q, arch.open_close_sequence,
            all(I, u64, (holds(I < array.len(arch.steps(Q)))
                => all(P, project_id, (holds(array.any(arch.open_projects_after(Q, I), Same(P)))
                    => holds(map.has(arch.projects_after(Q, I), P) and (\+ arch.in_open_pipeline_after(Q, I, P)))))))).
evidence := [sampled(gen.ClosedIndexTransaction, 500), sampled(gen.OpenCloseSequence, 500)].
```

### REQ-ARCH-161 — Effect egress is checked before any effect leaves the transition
- **Statement:** After the handler and the post-transition steps have returned their effects, and before the bookkeeping of step 6, `transition` runs `authorize_effects`; a refusal returns `err:permission.denied`, leaves the state unchanged and returns no effect, in `Execute` and in `DryRun`.
- **Priority:** must

#### AC-ARCH-161.1 — Refusal returns nothing
- **Criterion:** For an actor that lacks the `host.user` right and a handler double that returns a `PickFile`, an `OpenExternal` or a clipboard read, 300 cases in each mode return `err:permission.denied`, the canonical hash of the input state is unchanged, the effect list is not returned, and the runner double is called 0 times. For an actor with the right the same envelopes apply. A command whose effects are `Timer`, `Emit` and `Job` only is never refused by this step. Zero deviations.
- **Verification:** unit (TEST-ARCH-161)
- **Class:** exact

```formal
statement := all(M, run_mode, all(C, gated_effect_case,
        (holds((\+ actor.has_right(actor(C), "host.user")) and array.any(["PickFile", "OpenExternal", "ClipboardRead"], Same(effect_kind(C))))
            => holds(arch.transition_result(C, M) == Err("permission.denied")
                     and state.content_hash(arch.state_after_run(C, M)) == state.content_hash(state(C))
                     and array.len(arch.returned_effects(C, M)) == 0 and arch.runner_calls(C, M) == 0))
      & (holds(actor.has_right(actor(C), "host.user") and array.any(["PickFile", "OpenExternal", "ClipboardRead"], Same(effect_kind(C))))
            => holds(not_err(arch.transition_result(C, M), "permission.denied") and arch.returned_effects(C, M) == arch.handler_effects(C)))
      & (holds(array.all(arch.handler_effects(C), E => array.any(["Timer", "Emit", "Job"], Same(effect_kind_of(E)))))
            => holds(not_err(arch.transition_result(C, M), "permission.denied"))))).
evidence := sampled_each(gen.GatedEffectCaseOfMode, 300).
```

### REQ-ARCH-162 — Merge and Revert read history through one path
- **Statement:** The handlers of `Merge` and `Revert` read revision history only from `state.session.persistence.revisions`, and a live run and a replay of the same revision read the same entries.
- **Priority:** must

#### AC-ARCH-162.1 — Live equals replay
- **Criterion:** For 200 generated histories with merges and reverts, the state returned by `transition` after the runtime has loaded the entries (rule R8 of runtime.md) equals, by canonical hash, the state returned by the replay driver that loads only the `inputs` of the revision. A store double that fails on every read during `transition` records zero reads. Zero differences.
- **Verification:** property (TEST-ARCH-162)
- **Class:** exact

```formal
statement := all(H, arch.merge_revert_history, holds(arch.canonical_hash(arch.live_state(H)) == arch.canonical_hash(arch.replay_state(H)))) & all(H, arch.merge_revert_history, holds(arch.store_reads_in_transition(H) == 0)).
evidence := [sampled(gen.MergeRevertHistory, 200), sampled(gen.MergeRevertHistory, 200)].
```

### REQ-ARCH-163 — Registered step errors fail the whole transition
- **Statement:** A code returned by a registered post-transition step makes `transition` return that error with the input state unchanged, and a command need not list it.
- **Priority:** must

#### AC-ARCH-163.1 — Step error
- **Criterion:** With a step double that returns `err:validate.id_exhausted` after any of 100 different commands, each result is that `Err`, the input state's hash is unchanged, and no effect is returned; the `Errors` line of the 100 commands does not have to list the code, which commands.md §4.1 lists as a gate. Zero deviations.
- **Verification:** unit (TEST-ARCH-163)
- **Class:** exact

```formal
statement := all(C, command, holds(arch.transition_outcome(C) == Err("validate.id_exhausted") and arch.state_hash_after(C) == arch.state_hash_before(C) and arch.returned_effects(C) == [])).
evidence := sampled(gen.Command, 100).
```

### REQ-ARCH-164 — Host-answered queries are outside QueryRequest and are authorized first
- **Statement:** The `qry:` identifiers of `HOST_ANSWERED_QUERIES` have no variant in `QueryRequest`, and the host evaluates the right of the calling actor before it reads its data.
- **Priority:** must

#### AC-ARCH-164.1 — Class rules H1 to H5
- **Criterion:** The list `HOST_ANSWERED_QUERIES` equals `["agent.audit", "agent.bridge"]`, sorted; `QueryRequest::Agent(AgentQuery)` has no audit variant and no bridge variant; a host test with 100 actors without the right (`read.agent` for `qry:agent.audit`, `host.user` for `qry:agent.bridge`) receives `err:permission.denied` and the log double and the pairing-state double record 0 reads, and with the right receives the page or the `BridgeState`; the canonical hash of `AppState` is unchanged in all 200 calls of each of the two queries. The registry comparison of REQ-ARCH-053 holds without the class. Zero deviations.
- **Verification:** unit (TEST-ARCH-164)
- **Class:** exact

```formal
statement := holds(host_answered_queries() == ["agent.audit", "agent.bridge"] and array.is_sorted(host_answered_queries()))
        & holds(arch.agent_query_has_variant("audit") == false and arch.agent_query_has_variant("bridge") == false)
        & all(C, arch.host_query_case,
            (holds((\+ arch.actor_has_right(C))) => holds(arch.host_query_result(C) == Err("permission.denied") and arch.store_reads(C) == 0))
          & (holds(arch.actor_has_right(C)) => holds(arch.host_query_result(C) == Ok(arch.expected_page_or_bridge_state(C))))
          & holds(app_state.canonical_hash(arch.state_before(C)) == app_state.canonical_hash(arch.state_after_result(C))))
        & holds(arch.registry_comparison_without_host_class() == true).
evidence := [concrete, concrete, sampled(gen.HostQueryCase, 400), concrete].
```

### REQ-ARCH-165 — The start-up input is one value and the initial state is a pure function of it
- **Statement:** `AppState::initial(&RuntimeStartup)` is pure and total, stores the report and the limits in `session.startup`, and `startup` is excluded from the conformance state hash.
- **Priority:** must

#### AC-ARCH-165.1 — Initial state
- **Criterion:** For 100 generated `RuntimeStartup` values, two calls of `AppState::initial` give equal states; two values that differ only in `capabilities` and `gpu_limits` give states with equal conformance hashes; `gpu_limits` is `None` exactly when `capabilities.gpu_backend` is `None`; a conformance replay of the corpus of REQ-ARCH-046 starts from `initial` of each platform and gives identical hashes on three targets. Zero differences.
- **Verification:** property (TEST-ARCH-165)
- **Class:** exact
- **Formal:** ? Two readings. (a) "two calls of `AppState::initial` give equal states" is `f(X) == f(X)` for a pure function, a tautology with no statement form: drop it, or state it against an independent second evaluation. (b) the replay "on three targets" is a cross-target conformance check (the corpus of TEST-ARCH-046), not a property of generated values. Which treatment is meant for each?

### REQ-ARCH-166 — Job running time and fuel are recorded as data
- **Statement:** `JobRecord.running_since` is `None` while a job is `Queued`, is set once by the `cmd:job.progress` that moves it to `Running`, and is returned by `qry:job.list`; a job that exceeds `TOOL_FUEL_MAX` for a synchronous MCP call becomes `Failed` with `err:job.fuel_exhausted`.
- **Priority:** must

#### AC-ARCH-166.1 — Running since
- **Criterion:** For 300 jobs with progress commands at recorded `issued_at` values, `running_since` equals the `issued_at` of the first progress command, does not change by later progress, is `None` for every `Queued` job, and `qry:job.list` returns it for all 300 records. Zero deviations.
- **Verification:** unit (TEST-ARCH-166)
- **Class:** exact

```formal
statement := all(J, arch.job_with_progress, holds(arch.running_since(J) == Some(arch.first_progress_issued_at(J)) and arch.running_since_after_later_progress(J) == arch.running_since(J) and arch.listed_running_since(J) == arch.running_since(J)) & (holds(arch.job_status(J) == Queued()) => holds(arch.running_since(J) == None()))).
evidence := sampled(gen.JobWithProgress, 300).
```

#### AC-ARCH-166.2 — Fuel exhaustion
- **Criterion:** A job double whose steps charge 2^20 units each is run for a synchronous call; after the step that makes the sum exceed 500 000 000 the adapter reports `err:job.fuel_exhausted` with `charged` greater than 500 000 000 and `budget == 500000000`, the job is `Failed` (row L4) and no derived entry exists. Exact over 20 job kinds, one case each.
- **Verification:** unit (TEST-ARCH-166)
- **Class:** exact

```formal
statement := all(K, job_kind, holds(arch.step_charge(K) == 1048576 and arch.fuel_result(K) == Err("job.fuel_exhausted") and arch.fuel_charged(K) > 500000000 and arch.fuel_budget(K) == 500000000 and arch.job_status(K) == Failed() and (\+ arch.derived_has_entry(K)))).
evidence := exhaustive.
```

### REQ-ARCH-167 — Owned events are emitted by their area and PER's events map to DetailValue
- **Statement:** A command emits an `Owned` event only of a namespace of its own area, and each of the six PER events is carried as `DomainEvent::Owned` with the payload mapping of domain-events.md §7.2.
- **Priority:** should

#### AC-ARCH-167.1 — Emission and payload mapping
- **Criterion:** ARCH-LINT-022 finds, for every `evt:` row of the workspace specifications, an emitting command of the same area as the event's namespace: zero events whose row names a command of another area. For each of the six PER events, a payload built by the PER handler double encodes to the `DetailValue::Map` of the table with the stated keys and value kinds, round-trips through the canonical encoder, and holds no path outside the project. Zero deviations.
- **Verification:** static-analysis (TEST-ARCH-167)
- **Class:** exact

```formal
statement := holds(array.len(arch.cross_area_event_rows()) == 0)
        & all(E, arch.per_event,
            holds(arch.payload_detail_keys(E) == arch.table_detail_keys(E)
                  and arch.payload_detail_kinds(E) == arch.table_detail_kinds(E)
                  and canon.decode(canon.encode(arch.payload(E))) == arch.payload(E)
                  and array.len(arch.payload_paths_outside_project(E)) == 0)).
evidence := [static("ARCH-LINT-022"), exhaustive].
```

### REQ-ARCH-168 — The receipt enum has one variant per namespace that returns a receipt
- **Statement:** `CommandReceipt` has one variant for each namespace whose owner returns a value, including `Geometry(GeometryReceipt)`.
- **Priority:** must

#### AC-ARCH-168.1 — Variant per receipt owner
- **Criterion:** The set of variants of `CommandReceipt` equals the set of namespaces whose owner's specification names a receipt type, read from the `_interfaces.md` Provides rows; the variant `Geometry` holds `GeometryReceipt` with the variants `None`, `VertexMap` and `VertexMaps`; `triangles_add`, `remove_triangles`, `extrude_triangles` and `subdivide` deliver it through `DomainEvent::Receipt`. Zero differences.
- **Verification:** static-analysis (TEST-ARCH-168)
- **Class:** exact

```formal
statement := holds(arch.receipt_variant_names() == arch.receipt_owner_namespaces()) & holds(arch.receipt_variant_type("Geometry") == "GeometryReceipt" and arch.geometry_receipt_variant_names() == ["None", "VertexMap", "VertexMaps"]) & all(C, arch.geometry_receipt_command, holds(arch.delivers_receipt_event(C))).
evidence := [static("_interfaces.md Provides rows"), static("CommandReceipt variants"), exhaustive].
```

### REQ-ARCH-169 — A handler calls owner functions, never other handlers
- **Statement:** A handler may call a pure state function exported by an owner crate that its own crate may depend on, and may not call or dispatch another top-level handler.
- **Priority:** must

#### AC-ARCH-169.1 — Allowed and rejected call forms
- **Criterion:** Over the 20 handler doubles of a test build, a handler that calls a pure owner function (no `Command`, no `Effect` in its result) runs inside one transition with one undo entry and returns the function's error unchanged; a handler whose crate has no dependency edge to the owner crate in crate-graph §3 fails ARCH-LINT-020 (the dependency edge rule), and a call of `transition` from a handler outside the permitted modules fails ARCH-LINT-012. A test of `cmd:bake.raster_detach` observes one undo entry. Zero deviations.
- **Verification:** static-analysis (TEST-ARCH-169)
- **Class:** exact

```formal
statement := all(H, arch.handler_double, holds(arch.calls_pure_owner_function(H)) => holds(arch.single_transition_with_one_undo(H) and arch.owner_error_unchanged(H))) & holds(arch.lint_rejects("ARCH-LINT-020", arch.fixture_without_dependency_edge())) & holds(arch.lint_rejects("ARCH-LINT-012", arch.fixture_transition_call_outside_modules())) & holds(arch.undo_entry_count("cmd:bake.raster_detach") == 1).
evidence := [sampled(gen.HandlerDouble, 20), static("ARCH-LINT-020"), static("ARCH-LINT-012"), concrete].
```

### REQ-ARCH-170 — A transaction above the inline bound applies in an off-frame turn in the single-writer order
- **Statement:** In the native app, a `cmd:txn.apply` envelope of more than `UI_INLINE_TXN_COMMANDS_MAX` sub-commands is applied by `Runtime::apply` on the turn thread of runtime.md §2.1, never inside an eframe `update` call, and the inbox order of rule R1 holds.
- **Priority:** must

#### AC-ARCH-170.1 — Off-frame turn rules O1 to O4
- **Criterion:** Over 1000 frames with 20 large transactions (101, 200 and 4096 sub-commands) interleaved with 5000 ordinary commands, the trace shows zero `apply` calls of a large transaction on the frame thread, every `apply` of every input in inbox order (zero reorderings), zero overlapping `apply` calls, and a frame snapshot that equals the state before the turn until the turn returns. A transaction of exactly 100 sub-commands applies in the frame loop. Zero deviations.
- **Verification:** integration (TEST-ARCH-170)
- **Class:** exact

```test
kind := integration.
given := [frames(1000), large_transactions(20, [101, 200, 4096]), ordinary_commands(5000), runtime_double("apply trace")].
do := [submit_between_ordinary_commands, run_frames(1000)].
expect := [frame_thread_large_applies == 0, inbox_reorderings == 0, overlapping_apply_calls == 0, frame_snapshot_equals_pre_turn_until_return == true, transaction_of_100_applied_in_frame_loop == true].
```

## Tests

### TEST-ARCH-160 — Project gate
- **Verifies:** AC-ARCH-160.1, AC-ARCH-160.2
- **Method:** Unit and property tests over generated `AppState` values with a counting handler double: the three project situations, the precondition ordering, 500 transactions with a closed project at index `i`, and 500 open and close sequences checked against rule S20 with `check_session_rules`.

### TEST-ARCH-161 — Effect egress
- **Verifies:** AC-ARCH-161.1
- **Method:** Unit test with a handler double that returns the three right-gated effect kinds, an actor with and without `host.user`, both modes, and a runner double that counts calls.

### TEST-ARCH-162 — Merge and Revert inputs
- **Verifies:** AC-ARCH-162.1
- **Method:** Property test over 200 generated histories: the live path (runtime loads, `transition` reads) against the replay driver of `persistence/replay-determinism.md` §3, with a store double that fails on any read inside `transition`.

### TEST-ARCH-163 — Registered step errors
- **Verifies:** AC-ARCH-163.1
- **Method:** Unit test with a step double registered in the test build that returns `err:validate.id_exhausted`; 100 commands of different namespaces; hash of the input state before and after.

### TEST-ARCH-164 — Host-answered class
- **Verifies:** AC-ARCH-164.1
- **Method:** Unit test of the list and of the `QueryRequest` variant set, plus a host test with an audit-log double, a pairing-state double and a state-hash check around 200 calls per query.

### TEST-ARCH-165 — Start-up input
- **Verifies:** AC-ARCH-165.1
- **Method:** Property test over 100 generated `RuntimeStartup` values; the cross-target part runs inside the conformance corpus of TEST-ARCH-046.

### TEST-ARCH-166 — Job running time and fuel
- **Verifies:** AC-ARCH-166.1, AC-ARCH-166.2
- **Method:** Unit tests with job doubles and a recorded sequence of progress commands; one fuel case for each of the 20 `JobKind` variants.

### TEST-ARCH-167 — Owned event emission and payload mapping
- **Verifies:** AC-ARCH-167.1
- **Method:** Static check by archlint rule ARCH-LINT-022 over the registry, and a round-trip test of the six PER payloads through the canonical encoder.

### TEST-ARCH-168 — Receipt enum variants
- **Verifies:** AC-ARCH-168.1
- **Method:** Static comparison of the `CommandReceipt` variant list with the Provides rows of the owners' `_interfaces.md`, and a unit test of the four geometry receipts.

### TEST-ARCH-169 — Owner functions and handler calls
- **Verifies:** AC-ARCH-169.1
- **Method:** Archlint fixture pairs for the allowed and the rejected call forms, and a unit test of the single transition and single undo entry of a command that calls owner functions.

### TEST-ARCH-170 — Large transaction turn
- **Verifies:** AC-ARCH-170.1
- **Method:** Integration test with a headless frame driver over 1000 frames, a `Runtime` double that records the thread and the order of every `apply`, and a transaction of 101 sub-commands (and one of 4096) submitted between ordinary commands; the trace is compared with the arrival order and with the frame numbers.
