# Commands, envelopes and errors: requirements

Owner: ARCH. Subsystem index: [index.md](index.md). The definitions these requirements verify are in [commands.md](commands.md).

## Requirements

### REQ-ARCH-020 — One variant per namespace, mapped mechanically
- **Statement:** The `Command` enum has one variant per namespace of contracts §9.1 (73 namespaces; the count is the namespaces of §9.1, not a fixed list kept here) and the three exceptions E1–E3, and every command identifier maps to exactly one variant by §1.1.
- **Priority:** must

#### AC-ARCH-020.1 — Variant table is complete
- **Criterion:** The generated name table of `Command` (§1.2) equals the set of `cmd:` identifiers in `spec/traceability/registry.json` with the same ids, zero differences, verified on the stack tip.
- **Verification:** static-analysis (archlint ARCH-LINT-018)
- **Class:** exact

```formal
statement := holds(command.name_table() == registry.cmd_ids()).
evidence := static("archlint ARCH-LINT-018").
```

#### AC-ARCH-020.2 — Every namespace of §9.1 has a variant
- **Criterion:** The `Command` enum has exactly <!--n:variants:Command-->73 variants, one per distinct namespace of contracts §9.1 (the 5 ARCH namespaces `app`, `txn`, `effect`, `diag`, `job` and the 68 others). Of these, `txn` is `Transaction` (E1) and `effect` is `EffectResult` (E2). The count is checked by a test that compares the enum's variant count with the number of namespaces in §9.1.
- **Verification:** unit (TEST-ARCH-020)
- **Class:** exact

```formal
statement := holds(command.variant_count() == 73
        and command.variant_count() == array.len(contracts.namespaces())
        and array.len(command.arch_namespaces()) == 5
        and array.as_set(command.arch_namespaces()) == array.as_set(["app", "txn", "effect", "diag", "job"])
        and array.len(command.other_namespaces()) == 68
        and command.variant_for("txn") == Transaction()
        and command.variant_for("effect") == EffectResult()).
evidence := concrete.
```

### REQ-ARCH-021 — JSON shape is fixed
- **Statement:** Commands serialize and deserialize exactly as §2 specifies.
- **Priority:** must

#### AC-ARCH-021.1 — Round trip of every command
- **Criterion:** For every variant, a generated sample value serializes to JSON, deserializes back to an equal value, and re-serializes to identical bytes. Zero failures over all variants.
- **Verification:** round-trip (TEST-ARCH-021)
- **Class:** exact

```test
kind := round_trip.
given := [command_samples(all_variants, generated)].
forward := command.serialize_all(command_samples(all_variants, generated)).
backward := command.deserialize_all(forward).
expect := [command.deserialize_all(forward) == command_samples(all_variants, generated), command.serialize_all(command.deserialize_all(forward)) == forward, round_trip_failures(all_variants, generated) == 0].
```

#### AC-ARCH-021.2 — Unknown and missing fields rejected
- **Criterion:** A payload with one extra field, or with one required field removed, fails deserialization with `err:app.invalid_payload` whose `path` names the field; for 100 % of command variants in the suite.
- **Verification:** unit (TEST-ARCH-021)
- **Class:** exact

```formal
statement := all(V, command_variant, holds(command.deserialize(command.with_extra_field(V)) == Err("app.invalid_payload") and array.any(command.error_path(command.deserialize(command.with_extra_field(V))), Same(Field(command.extra_field_name(V)))))) & all(V, command_variant, holds(command.deserialize(command.without_required_field(V)) == Err("app.invalid_payload") and array.any(command.error_path(command.deserialize(command.without_required_field(V))), Same(Field(command.removed_field_name(V)))))).
evidence := [exhaustive, exhaustive].
```

#### AC-ARCH-021.3 — Large integers are strings
- **Criterion:** Serializing `CommandId(2^53)` yields `"9007199254740992"` (a JSON string); serializing `ReplicaId` yields a JSON string.
- **Verification:** unit (TEST-ARCH-021)
- **Class:** exact

```formal
statement := holds(command.serialize(command_id(9007199254740992)) == json.string("9007199254740992")) & all(R, replica_id, holds(json.is_string(command.serialize(R)))).
evidence := [concrete, universal].
```

### REQ-ARCH-022 — Envelope validation
- **Statement:** Envelope fields are validated before dispatch, with the codes of §3.
- **Priority:** must

#### AC-ARCH-022.1 — Invalid ids rejected
- **Criterion:** `CommandId(0)`, an `ActorId` of length 65, an uppercase `ActorId`, and a stale id each produce the code of §3 and leave the state unchanged. Zero exceptions over the 4 cases.
- **Verification:** unit (TEST-ARCH-022)
- **Class:** exact

```formal
statement := holds(command.submit(command.envelope_with_id(0)) == Err("app.invalid_envelope") and command.submit_leaves_state(command.envelope_with_id(0))
    and command.submit(command.envelope_with_actor(actor_id_of_length(65))) == Err("app.invalid_envelope") and command.submit_leaves_state(command.envelope_with_actor(actor_id_of_length(65)))
    and command.submit(command.envelope_with_actor(actor_id_uppercase())) == Err("app.invalid_envelope") and command.submit_leaves_state(command.envelope_with_actor(actor_id_uppercase()))
    and command.submit(command.stale_envelope()) == Err("app.stale_command_id") and command.submit_leaves_state(command.stale_envelope())).
evidence := concrete.
```

### REQ-ARCH-023 — Command errors carry typed details
- **Statement:** Every error is a `CommandError` with a code from an `err:` table, a message, a path and details whose keys are those of its table row.
- **Priority:** must

#### AC-ARCH-023.1 — Details keys match the table
- **Criterion:** For each `err:` row in this specification, the sample error generated by its owner's test has details keys exactly equal to the keys named in the row. Zero mismatches.
- **Verification:** unit (TEST-ARCH-020)
- **Class:** exact

```formal
statement := all(R, err_row, holds(error.details_keys(command.sample_error(R)) == error_row.detail_keys(R))).
evidence := exhaustive.
```

### REQ-ARCH-030 — Quit requires a clean session
- **Statement:** `app.quit` refuses to quit while documents have unsaved changes. The payload has no `force` flag (ADR-0869), so a quit with unsaved documents is reachable only after each dirty project has been closed with `confirmed = true`.
- **Priority:** must

#### AC-ARCH-030.1 — Dirty documents block quit
- **Criterion:** With two open documents, one dirty, `cmd:app.quit` returns `err:app.unsaved_changes` listing exactly the dirty document id, and `quit_requested` stays `false`. After `cmd:project.close` with `confirmed = true` for the project of the dirty document (a Human-trust actor), `cmd:app.quit` returns `Ok` and `quit_requested == true`. A payload that names `force` is rejected as an unknown field (`err:app.invalid_payload`). No sequence of commands that never sets `confirmed = true` reaches `quit_requested == true` while a document is dirty.
- **Verification:** unit (TEST-ARCH-030)
- **Class:** exact

```formal
statement := all(C, quit_case,
        holds(arch.open_documents(C) == 2 and arch.dirty_documents(C) == [arch.dirty_document_id(C)])
        => (holds(cmd:app.quit(state(C)) == Err("app.unsaved_changes") and arch.error_dirty_documents(cmd:app.quit(state(C))) == [arch.dirty_document_id(C)] and arch.quit_requested(arch.state_after_outcome(cmd:app.quit(state(C)))) == false)
            & holds(is_ok(cmd:app.quit(arch.state_after_close(C))) and arch.quit_requested(arch.state_after_outcome(cmd:app.quit(arch.state_after_close(C)))) == true)))
    & all(C, quit_force_case, holds(arch.quit_payload_with_force_result(C) == Err("app.invalid_payload")))
    & all(Q, command_sequence_from_initial,
        (holds(array.all(steps(Q), arch.never_sets_confirmed) and arch.any_document_dirty(arch.final_state(Q)))
            => holds(arch.quit_requested(arch.final_state(Q)) == false))).
evidence := [universal, universal, sampled(gen.CommandSequenceFromInitial(20), 10000)].
```

### REQ-ARCH-031 — Transactions are atomic
- **Statement:** A transaction either applies all sub-commands or leaves the state unchanged, and its error names the failing index.
- **Priority:** must

#### AC-ARCH-031.1 — Failure leaves state unchanged
- **Criterion:** For random transactions of length 1–50 in which exactly one sub-command at index i fails, the returned state is the input state (same `ContentHash`) and the error path begins with `Index(i)`. 10 000 random cases, zero violations.
- **Verification:** property (TEST-ARCH-031)
- **Class:** exact

```formal
statement := all(C, txn_case, holds(array.len(txn.commands(C)) >= 1 and array.len(txn.commands(C)) =< 50 and txn.exactly_one_fails(C)) => holds(command.leaves_state_unchanged(cmd:txn.apply(txn.commands(C))) and array.starts_with(command.error_path(cmd:txn.apply(txn.commands(C))), [Index(txn.failing_index(C))]))).
evidence := sampled(gen.TxnApply, 10000).
```

### REQ-ARCH-032 — Nested transactions, oversize transactions and `sim.step` in a transaction are rejected
- **Statement:** A transaction containing a transaction is rejected; a transaction longer than 4096 commands is rejected before any sub-command runs; a transaction containing `sim.step` is rejected before any sub-command runs (ADR-1170).
- **Priority:** must

#### AC-ARCH-032.1 — Nested rejected at its index
- **Criterion:** `[cmd_a, txn.apply([cmd_b]), cmd_c]` returns `err:txn.nested_transaction` with path `[Index(1)]`, and no sub-command is applied (state unchanged).
- **Verification:** unit (TEST-ARCH-032)
- **Class:** exact

```formal
statement := holds(command.result(cmd:txn.apply([fixture_command("cmd_a"), cmd:txn.apply([fixture_command("cmd_b")]), fixture_command("cmd_c")])) == Err("txn.nested_transaction") and command.error_path(cmd:txn.apply([fixture_command("cmd_a"), cmd:txn.apply([fixture_command("cmd_b")]), fixture_command("cmd_c")])) == [Index(1)] and command.leaves_state_unchanged(cmd:txn.apply([fixture_command("cmd_a"), cmd:txn.apply([fixture_command("cmd_b")]), fixture_command("cmd_c")])) and command.dispatched_count(cmd:txn.apply([fixture_command("cmd_a"), cmd:txn.apply([fixture_command("cmd_b")]), fixture_command("cmd_c")])) == 0).
evidence := concrete.
```

#### AC-ARCH-032.2 — Oversize rejected before run
- **Criterion:** A transaction of 4097 no-op commands returns `err:txn.too_many_commands` with `details.limit == 4096` and `details.actual == 4097`, and the state is unchanged; the check is performed before the first sub-command is dispatched (verified by a sub-command that would otherwise change state).
- **Verification:** unit (TEST-ARCH-032)
- **Class:** exact

```formal
statement := holds(command.result(cmd:txn.apply(command.noop_commands(4097))) == Err("txn.too_many_commands") and command.error_detail(cmd:txn.apply(command.noop_commands(4097)), "limit") == 4096 and command.error_detail(cmd:txn.apply(command.noop_commands(4097)), "actual") == 4097 and command.leaves_state_unchanged(cmd:txn.apply(command.noop_commands(4097))) and command.dispatched_count(cmd:txn.apply(command.noop_commands(4097))) == 0).
evidence := concrete.
```

#### AC-ARCH-032.3 — `sim.step` in a transaction rejected at its index
- **Criterion:** `[cmd_a, sim.step(count 1), cmd_c]` as a `txn.apply` returns `err:txn.command_not_allowed` with path `[Index(1)]`, and no sub-command is applied (state unchanged, no effect); the same `sim.step` issued on its own is accepted.
- **Verification:** unit (TEST-ARCH-032)
- **Class:** exact

```formal
statement := holds(command.result(cmd:txn.apply([fixture_command("cmd_a"), cmd:sim.step(1), fixture_command("cmd_c")])) == Err("txn.command_not_allowed") and command.error_path(cmd:txn.apply([fixture_command("cmd_a"), cmd:sim.step(1), fixture_command("cmd_c")])) == [Index(1)] and command.leaves_state_unchanged(cmd:txn.apply([fixture_command("cmd_a"), cmd:sim.step(1), fixture_command("cmd_c")])) and command.effect_count(cmd:txn.apply([fixture_command("cmd_a"), cmd:sim.step(1), fixture_command("cmd_c")])) == 0 and is_ok(command.result(cmd:sim.step(1)))).
evidence := concrete.
```

### REQ-ARCH-033 — Timers are keyed, bounded and deterministic
- **Statement:** Keyed timers fire on the first tick whose `now` is at or after their due time, in key order.
- **Priority:** must

#### AC-ARCH-033.1 — Firing order and boundary
- **Criterion:** Timers `b@100`, `a@100`, `c@101` with ticks at 99, 100, 101 fire as: none, `[a, b]`, `[c]`, in that key order at tick 100 and tick 101.
- **Verification:** unit (TEST-ARCH-033)
- **Class:** exact

```formal
statement := holds(timer.ticks_fired(timer.with_timers([timer.due("b", 100), timer.due("a", 100), timer.due("c", 101)]), [99, 100, 101]) == [[], ["a", "b"], ["c"]]).
evidence := concrete.
```

### REQ-ARCH-036 — The quit command is the only way to request exit
- **Statement:** The core never exits the process. Exit is requested only by `quit_requested` becoming `true`, observed by the host.
- **Priority:** must

#### AC-ARCH-036.1 — No exit path in core
- **Criterion:** archlint finds no call to `std::process::exit`, `abort` or `Command::new` in core or runtime crates. Zero hits.
- **Verification:** static-analysis (archlint ARCH-LINT-008)
- **Class:** exact

```formal
statement := holds(archlint.call_hits("core or runtime crates", ["std::process::exit", "abort", "Command::new"]) == 0).
evidence := static("archlint ARCH-LINT-008").
```
