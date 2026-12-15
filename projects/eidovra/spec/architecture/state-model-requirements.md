# State model: requirements (continued)

Owner: ARCH. Subsystem index: [index.md](index.md). The definitions these requirements verify are in [state-model.md](state-model.md); its section 5 points here. REQ-ARCH-010 to REQ-ARCH-012 are the first requirements below.

## Requirements

### REQ-ARCH-010 — AppState has exactly four layers
- **Statement:** `AppState` consists of the fields `project`, `session`, `ui` and `derived`, of the types of section 1, in that declaration order.
- **Priority:** must

#### AC-ARCH-010.1 — Field set is fixed
- **Criterion:** The `AppState` struct in `eidovra-core` has exactly the four named fields with the listed types, verified by a compile-time test that destructures `AppState { project, session, ui, derived }` with no `..`.
- **Verification:** unit (the destructuring test TEST-ARCH-010)
- **Class:** exact

```formal
statement := holds(arch.app_state_field_names() == ["project", "session", "ui", "derived"] and arch.app_state_field_type_names() == ["project_state", "session_state", "ui_state", "derived_store"]).
evidence := concrete.
```

#### AC-ARCH-010.2 — Session commands leave the project layer unchanged
- **Criterion:** A property test applies 1000 random top-level commands drawn from the session namespaces (`app.*`, `diag.*`, `selection.*`, `prefs.*`) to a state and asserts `project` is byte-identical before and after each command that does not touch `project` (compared by canonical encoding, the `ContentHash` of `project`).
- **Verification:** property (TEST-ARCH-011)
- **Class:** exact

```formal
statement := all(K, arch.state_command_case,
        (holds(arch.is_session_command(command(K)) and (\+ arch.touches_project(command(K)))) => holds(project.scope_hash(project(state(K))) == project.scope_hash(project(arch.state_after_result(K)))))).
evidence := sampled(gen.StateCommandCase, 1000).
```

### REQ-ARCH-011 — SessionState holds the session data of contracts §3 only
- **Statement:** `SessionState` contains exactly the fields listed in §2 of this document, and every field of `DocumentView` and `JobRecord` as listed there.
- **Priority:** must

#### AC-ARCH-011.1 — Session rules S1–S24 hold after every transition
- **Criterion:** For every transition in the property suite of TEST-ARCH-012 (10 000 random sequences of 20 commands each, fixed seed), rules S1–S24 of §2.1 hold on the resulting state. Zero violations.
- **Verification:** property (TEST-ARCH-012)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, all(I, u64,
        (holds(I < array.len(steps(Q)))
            => all(R, session_rule, (holds(array.any(session.rules_s1_to_s24(), Same(R))) => holds(session.rule_holds(R, arch.state_after_step(Q, I)))))))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 10000).
```

#### AC-ARCH-011.3 — An open document is stored in its branch's project
- **Criterion:** For every transition in the property suite of TEST-ARCH-012 (10 000 random sequences of 20 commands each, fixed seed) and every key `D` of `documents` of the resulting state, the branch `documents[D].branch` has a definition in `ProjectState.branches.defs`, the `project` of that definition is a member of `open_projects`, and that project's `documents` holds `D` (rule S24). Zero violations.
- **Verification:** property (TEST-ARCH-012)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, all(I, u64, all(D, id(document),
        ((holds(I < array.len(steps(Q))) & holds(map.has(documents(session(arch.state_after_step(Q, I))), D)))
            => (holds(map.has(defs(branches(project(arch.state_after_step(Q, I)))), branch(map.get(documents(session(arch.state_after_step(Q, I))), D))))
                & holds(set.has(open_projects(session(arch.state_after_step(Q, I))), project(session.document_branch_def(arch.state_after_step(Q, I), D))))
                & holds(map.has(documents(map.get(projects(project(arch.state_after_step(Q, I))), project(session.document_branch_def(arch.state_after_step(Q, I), D)))), D))))))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 10000).
```

#### AC-ARCH-011.2 — Session fields match the owners' types
- **Criterion:** The field types of `SessionState` named in §2 are the types of the owners listed there (`SelectionSet` UI, `ToolId`, `ToolSettings`, `ColorState`, `AnimPlayback` ANI, `SimSession` PHY, `PoseEdit` RIG, `AgentSession` MCP, `PermissionState` SEC, `PersistenceSession` PER, `RuntimeStartup` ARCH, `OrdSet<Id<Project>>` for `open_projects` with `Project` DATA); the compile-time test of TEST-ARCH-010 names each type, so a rename in an owner fails the build. Zero mismatches.
- **Verification:** unit (TEST-ARCH-010)
- **Class:** exact
- **Formal:** ? Does "the field types of `SessionState` named in §2" cover every field of `SessionState`, and which type belongs to which field? The list gives `ToolId`, which is the key type of `tool_settings` and not a field type, and gives `OrdSet<Id<Project>>` for `open_projects`, so the field-to-type mapping is not fully stated.

### REQ-ARCH-012 — Session collections have fixed upper bounds
- **Statement:** Session collections are bounded by the constants below. When a bound would be exceeded, the rule named is applied and no error is returned for the bound itself unless the rule says so.
- **Priority:** must

| Constant | Value | Bounded collection | Rule when full |
|---|---|---|---|
| `CANCELLED_EFFECTS_MAX` | 1024 | `cancelled_effects` | Remove oldest (S2) |
| `JOB_RECORDS_MAX` | 4096 | `jobs` | Remove oldest finished record; if none is finished, return `err:job.table_full` from the command that would add a job |
| `TIMERS_MAX` | 256 | `timers` | `cmd:app.timer_set` returns `err:app.timer_limit` |
| `DIAG_RING_CAPACITY` | 1024 | `diag.records` | Remove oldest, increment `dropped` |
| `AGENT_SESSIONS_MAX` | 64 | `agent_sessions` | Returned by MCP session creation (MCP area); ARCH only fixes the number |
| `SELECTION_ITEMS_MAX` | 4096 | items of one `SelectionSet` (one `(actor, document)` entry); the constant is UI's (`selection-commands.md` §1) and ARCH records it | `selection.*` (UI) returns `err:selection.limit_exceeded`; ARCH only fixes the number |
| `ACTORS_MAX` | 1024 | `last_command_per_actor` | A new actor when full: `err:app.actor_limit` (details `limit`, `actual`). The only eviction is `evict_actor` (state-model.md §2.5, ADR-0094), called for the actor of each closed agent session record that `agent.open` removes, so agent traffic alone never fills the map. |
| `EFFECTS_IN_FLIGHT_MAX` | 4096 | `effects_in_flight` | A transition that would exceed it returns `err:effect.in_flight_limit` (details `limit`, `actual`) and leaves the state unchanged. |
| `DOCUMENTS_PER_SESSION_MAX` | 256 | `documents`, and `dirty_documents` of `qry:app.status` | The document-opening command of PER returns its own error; ARCH only fixes the number. |

#### AC-ARCH-012.1 — Constants are enforced
- **Criterion:** A test that issues `TIMERS_MAX + 1` distinct `cmd:app.timer_set` commands observes `err:app.timer_limit` on the last one and no state change on it; a test issuing 1025 `effect.result` commands for cancelled jobs leaves `cancelled_effects.len() == 1024`.
- **Verification:** unit (TEST-ARCH-013)
- **Class:** exact

```formal
statement := holds(arch.timer_set_outcome(limit.timers_max + 1) == Err("app.timer_limit") and canon.encode(arch.state_after_timer_set(limit.timers_max + 1)) == canon.encode(arch.state_before_timer_set(limit.timers_max + 1)) and arch.cancelled_effects_len(arch.apply_cancelled_results(1025)) == 1024).
evidence := concrete.
```

#### AC-ARCH-012.3 — Actor, in-flight and document bounds
- **Criterion:** With `ACTORS_MAX` distinct actors already recorded, a command from a new actor returns `err:app.actor_limit` with `details.limit == 1024` and leaves the state unchanged, while a known actor still applies. With 4096 effects in flight, the next effect-producing command returns `err:effect.in_flight_limit` with `details.limit == 4096`. With 256 open documents, a document-opening command is refused with the owner's error. Zero exceptions over the three cases. After 1 100 open-and-close cycles of agent sessions through `agent.open` and `agent.close` on one state, the entries of `last_command_per_actor` number at most 64 agent actors plus the fixed actors, no entry of `branch_bindings`, `selection` or `sim` has an actor that is absent from `last_command_per_actor` and is not `system` (rule S10, S15), and no `err:app.actor_limit` occurs.
- **Verification:** unit (TEST-ARCH-013)
- **Class:** exact

```formal
statement := holds(arch.new_actor_outcome(limit.actors_max) == Err("app.actor_limit") and arch.error_details_limit(arch.new_actor_outcome(limit.actors_max)) == 1024 and canon.encode(arch.state_after_new_actor(limit.actors_max)) == canon.encode(arch.state_before_new_actor(limit.actors_max)) and arch.known_actor_applies(limit.actors_max) and arch.effect_outcome_at_in_flight(4096) == Err("effect.in_flight_limit") and arch.error_details_limit(arch.effect_outcome_at_in_flight(4096)) == 4096 and arch.open_document_refused(256) and arch.last_command_entries_after_agent_cycles(1100) =< 64 + arch.fixed_actor_count() and arch.orphan_actor_entries_after_agent_cycles(1100) == 0 and arch.actor_limit_errors_after_agent_cycles(1100) == 0).
evidence := concrete.
```

#### AC-ARCH-012.2 — Diagnostics ring trims deterministically
- **Criterion:** After appending 1030 records to an empty ring of capacity 1024, `records.len() == 1024`, `dropped == 6`, and the first record is the 7th appended.
- **Verification:** unit (TEST-ARCH-013)
- **Class:** exact

```formal
statement := holds(arch.diag_records_len(arch.ring_after_appends(1030, 1024)) == 1024 and arch.diag_dropped(arch.ring_after_appends(1030, 1024)) == 6 and arch.diag_first_record(arch.ring_after_appends(1030, 1024)) == arch.appended_record(7)).
evidence := concrete.
```

### REQ-ARCH-013 — Session mutation is part of the transition
- **Statement:** Every change to `SessionState` happens through a transition. The host never writes to `session` directly; it only submits commands and reads query results.
- **Priority:** must

#### AC-ARCH-013.1 — No session writer outside transition
- **Criterion:** archlint finds zero writes to fields of `SessionState` or `AppState` outside `eidovra-core` and `eidovra-runtime`'s `apply` function. Zero hits.
- **Verification:** static-analysis (archlint rule ARCH-LINT-012)
- **Class:** exact

```formal
statement := holds(arch.session_writes_outside_core_and_apply() == 0).
evidence := static("archlint rule ARCH-LINT-012").
```

### REQ-ARCH-014 — DerivedStore is content addressed and bounded
- **Statement:** `DerivedStore` is keyed by `ContentHash`, holds only immutable values, and its total estimated size never exceeds the budget of its eviction policy after a transition.
- **Priority:** must

#### AC-ARCH-014.1 — Budget holds after each transition
- **Criterion:** After every transition in TEST-ARCH-012's sequences `derived.total_bytes <= policy.max_bytes` (the policy of incremental-computation.md §4).
- **Verification:** property (TEST-ARCH-012)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, all(I, u64,
        (holds(I < array.len(steps(Q)))
            => holds(derived_store.total_bytes(derived(arch.state_after_step(Q, I))) =< policy.max_bytes(derived(arch.state_after_step(Q, I))))))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 10000).
```

#### AC-ARCH-014.2 — Same request, same key
- **Criterion:** Two requests with identical canonical encodings produce the identical `ContentHash`, and the second store insertion of that key does not change `total_bytes`. Checked over 10 000 random inputs.
- **Verification:** property (TEST-ARCH-014)
- **Class:** exact

```formal
statement := all(P, arch.request_pair,
        (holds(canon.encode(fst(P)) == canon.encode(snd(P))) => holds(derived.request_key(fst(P)) == derived.request_key(snd(P)))))
    & all(I, arch.store_insert_case,
        holds(total_bytes(derived(arch.after_second_insert(I))) == total_bytes(derived(arch.after_first_insert(I))))).
evidence := [sampled(gen.RequestPair, 10000), sampled(gen.StoreInsertCase, 10000)].
```

### REQ-ARCH-015 — Session view commands change only their own field
- **Statement:** The session view commands `cmd:onion.set`, `cmd:frame.play`, `cmd:frame.stop`, `cmd:frame.seek` and `cmd:tilemap.set_edit_mode` change the `DocumentView` fields of one document that the command names and no others: `onion`, `sprite_playback` (for the three frame commands), and, for `cmd:tilemap.set_edit_mode`, exactly the two fields `tile_edit` and `tileset_edit` (its payload carries `mode` and `tileset_mode`, ASE tilemaps/tilemap-edit.md). No other `DocumentView` field and no other layer changes.
- **Priority:** must

#### AC-ARCH-015.1 — Each view command changes only its field
- **Criterion:** For each of the five commands, over 1000 random valid payloads applied to random states, the canonical encodings of `project` and `ui` are identical before and after; `session` differs from its input only in the named `DocumentView` field of the named document (for `cmd:tilemap.set_edit_mode` the two fields `tile_edit` and `tileset_edit`), in `epoch` and `last_command_per_actor` (transition.md §2 step 6), and in `armed_wake` and the `Timer` effect when the wake rule of transition.md §2.3 changes them. Zero violations.
- **Verification:** property (TEST-ARCH-133)
- **Class:** exact

```formal
statement := all(K, arch.onion_set_case, holds(canon.encode(project(arch.state_before(K))) == canon.encode(project(arch.state_after_result(K)))
          and canon.encode(ui(arch.state_before(K))) == canon.encode(ui(arch.state_after_result(K)))
          and array.subset(arch.changed_session_fields(K), ["onion", "epoch", "last_command_per_actor", "armed_wake"])
          and array.subset(arch.effect_names(K), ["Timer"])))
    & all(K, arch.frame_play_case, holds(canon.encode(project(arch.state_before(K))) == canon.encode(project(arch.state_after_result(K)))
          and canon.encode(ui(arch.state_before(K))) == canon.encode(ui(arch.state_after_result(K)))
          and array.subset(arch.changed_session_fields(K), ["sprite_playback", "epoch", "last_command_per_actor", "armed_wake"])
          and array.subset(arch.effect_names(K), ["Timer"])))
    & all(K, arch.frame_stop_case, holds(canon.encode(project(arch.state_before(K))) == canon.encode(project(arch.state_after_result(K)))
          and canon.encode(ui(arch.state_before(K))) == canon.encode(ui(arch.state_after_result(K)))
          and array.subset(arch.changed_session_fields(K), ["sprite_playback", "epoch", "last_command_per_actor", "armed_wake"])
          and array.subset(arch.effect_names(K), ["Timer"])))
    & all(K, arch.frame_seek_case, holds(canon.encode(project(arch.state_before(K))) == canon.encode(project(arch.state_after_result(K)))
          and canon.encode(ui(arch.state_before(K))) == canon.encode(ui(arch.state_after_result(K)))
          and array.subset(arch.changed_session_fields(K), ["sprite_playback", "epoch", "last_command_per_actor", "armed_wake"])
          and array.subset(arch.effect_names(K), ["Timer"])))
    & all(K, arch.tilemap_edit_mode_case, holds(canon.encode(project(arch.state_before(K))) == canon.encode(project(arch.state_after_result(K)))
          and canon.encode(ui(arch.state_before(K))) == canon.encode(ui(arch.state_after_result(K)))
          and array.subset(arch.changed_session_fields(K), ["tile_edit", "tileset_edit", "epoch", "last_command_per_actor", "armed_wake"])
          and array.subset(arch.effect_names(K), ["Timer"]))).
evidence := [sampled(gen.OnionSetCase, 1000), sampled(gen.FramePlayCase, 1000), sampled(gen.FrameStopCase, 1000), sampled(gen.FrameSeekCase, 1000), sampled(gen.TilemapEditModeCase, 1000)].
```

### REQ-ARCH-126 — Wake contributions are owner-named and withdrawn by state change
- **Statement:** The armed wake is the minimum over `timers` and over the `WakeSource` contributions (section 2.4, ADR-0149). No owner emits a `TimerRequest` to withdraw its own contribution.
- **Priority:** must

#### AC-ARCH-126.1 — Pause does not clear another owner's wake
- **Criterion:** For 10 000 random sequences of `anim.play`, `anim.pause` and `anim.stop` interleaved with the contribution of a second test `WakeSource`, `armed_wake` equals the minimum of the remaining contributions after every step, and no `TimerRequest::Cancel` is emitted while any contribution is `Some`. Zero violations.
- **Verification:** property (TEST-ARCH-135)
- **Class:** exact

```formal
statement := all(S, arch.anim_wake_sequence,
        all(I, u64, holds(I < arch.step_count(S))
            => (holds(arch.armed_wake_after(S, I) == arch.min_contribution(arch.contributions_after(S, I)))
                & (holds(arch.any_contribution_some(arch.contributions_after(S, I))) => holds((\+ arch.cancel_emitted_at(S, I))))))).
evidence := sampled(gen.AnimWakeSequence, 10000).
```

### REQ-ARCH-128 — Selection and the live simulation are per actor
- **Statement:** `SessionState.selection` holds one `SelectionSet` per `(actor, document)` and `SessionState.sim` holds at most one `SimSession` per actor. A command of one actor reads and writes only its own entries, and an actor that has no entry sees the empty selection and the stopped simulation (rulings-r1 R10.1, ADR-0148).
- **Priority:** must

#### AC-ARCH-128.1 — One actor's selection never disturbs another's
- **Criterion:** For 1000 random sequences in which actors `human` and `agent-a` issue `selection.*` commands on one document, the `SelectionSet` of each actor after each command equals the set obtained by applying only that actor's commands to an empty set, and the canonical encoding of the other actor's entry is identical before and after the command. Zero violations. Closing the document leaves no `selection` key with that document, for any actor.
- **Verification:** property (TEST-ARCH-136)
- **Class:** exact

```formal
statement := all(S, arch.selection_sequence,
        all(I, u64, holds(I < arch.command_count(S))
            => all(A, str, holds(A == "human" or A == "agent-a")
                => (holds(arch.selection_after(S, I, A) == arch.selection_from_own_commands(S, I, A))
                    & (holds(arch.command_actor(S, I) \== A)
                        => holds(canon.encode(arch.selection_entry_after(S, I, A)) == canon.encode(arch.selection_entry_before(S, I, A)))))))
      & holds(array.len(arch.selection_keys_of_closed_document(S)) == 0)).
evidence := sampled(gen.SelectionSequence, 1000).
```

#### AC-ARCH-128.2 — The live simulation is a per-actor session
- **Criterion:** After `cmd:sim.init` by actor `a`, `sim` has exactly the key `a`; `cmd:sim.stop` by `a` removes it; a `cmd:sim.step` by actor `b` with no entry of its own returns `err:sim.not_initialised` and leaves `sim[a]` byte-identical. 1000 random interleavings of two actors, zero violations.
- **Verification:** property (TEST-ARCH-136)
- **Class:** exact

```formal
statement := all(I, arch.sim_interleaving,
        holds(arch.sim_keys_after_init(I) == [arch.actor_a(I)]
              and array.len(arch.sim_keys_after_stop(I)) == 0
              and arch.foreign_sim_step_outcome(I) == Err("sim.not_initialised")
              and canon.encode(arch.sim_entry_after_foreign_step(I)) == canon.encode(arch.sim_entry_before_foreign_step(I)))).
evidence := sampled(gen.SimInterleaving, 1000).
```

### REQ-ARCH-129 — Closed-document retention and the tiled mode are session state
- **Statement:** `SessionState.closed_documents` holds at most 16 closed-document records, newest first, and the tick of `cmd:app.tick` removes every record whose age on tick time reaches `closed_retention_min` minutes and releases its undo information. `SessionState.tiled_mode` holds the per-sprite tiled preview mode, is removed with its document, and is read by no export, render or derived-cache input (REQ-ASE-801, REQ-ASE-809).
- **Priority:** must

#### AC-ARCH-129.1 — Expiry runs on the tick and depends on tick times only
- **Criterion:** For 200 generated sequences of `document.close` and `app.tick` commands with `closed_retention_min` in {0, 1, 15, 1440}, after every tick no record of `closed_documents` has `now' - closed_at >= closed_retention_min * 60_000` ms, a record one millisecond younger than the limit is kept, the list never exceeds 16 records, and replaying the recorded envelope log gives an identical canonical state. Zero violations.
- **Verification:** property (TEST-ARCH-139)
- **Class:** exact

```formal
statement := all(Q, arch.closed_retention_sequence,
        all(I, u64, holds(I < arch.tick_count(Q))
            => all(R, closed_record, (holds(array.any(arch.closed_documents_after_tick(Q, I), Same(R)))
                    => holds(arch.now_at_tick(Q, I) - closed_at(R) < arch.closed_retention_min(Q) * 60000)))
              & holds(array.len(arch.closed_documents_after_tick(Q, I)) =< 16)
              & all(R, closed_record, (holds(array.any(arch.closed_documents_before_expiry(Q, I), Same(R)) and arch.now_at_tick(Q, I) - closed_at(R) == arch.closed_retention_min(Q) * 60000 - 1)
                    => holds(array.any(arch.closed_documents_after_tick(Q, I), Same(R))))))
      & holds(canon.encode(arch.replayed_state(Q)) == canon.encode(arch.final_state(Q)))).
evidence := sampled(gen.ClosedRetentionSequence, 800).
```

#### AC-ARCH-129.2 — The tiled mode is session state and never an output input
- **Criterion:** For 200 generated documents, changing `tiled_mode` of a sprite leaves the canonical `DerivationKey` encoding of every derived request, the export bytes of every profile and the golden render bytes identical, and closing the document removes every `tiled_mode` entry of it. Zero differences.
- **Verification:** property (TEST-ARCH-139)
- **Class:** exact

```formal
statement := all(D, arch.tiled_document_case,
        holds(canon.encode(arch.derivation_keys_after_tiled_change(D)) == canon.encode(arch.derivation_keys_before_tiled_change(D)) and canon.encode(arch.export_bytes_after_tiled_change(D)) == canon.encode(arch.export_bytes_before_tiled_change(D)) and canon.encode(arch.golden_render_after_tiled_change(D)) == canon.encode(arch.golden_render_before_tiled_change(D)) and arch.tiled_entries_after_close(D) == 0)).
evidence := sampled(gen.TiledDocumentCase, 200).
```
