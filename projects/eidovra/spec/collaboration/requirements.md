# Requirements of live editing

Owner: COL. Model: [index.md](index.md), [live-undo.md](live-undo.md). Decisions: ADR-1603, ADR-1610. Every criterion is checked
by the room harness of TEST-COL-001: a room runtime and two to eight client runtimes in one process, connected by an in-memory
channel that can delay, reorder between connections (never within one), drop connections and partition clients, driven by
generated proposals.

## 1. Ordering and durability

### REQ-COL-001 — The room totally orders project changes and makes each durable before announcing it

- **Statement:** For one project, the accepted proposals that change the project receive sequence numbers 1, 2, 3, ... with no gap and no repeat, across room restarts, and no client receives a sequenced revision that is not durable in the server store.
- **Priority:** must

#### AC-COL-001.1 — Gapless order across restarts

- **Criterion:** For 2,000 generated room runs of 2 to 8 clients and up to 500 proposals each, with the room process killed and restarted at 0 to 5 random points, the sequence numbers recorded in the room log are exactly 1 to n in order, every `Sequenced` message any client received names a record of that log with the same revision, and no two records share a number, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, room_run(clients(2, 8), max_proposals(500), room_kills(0, 5)))].
do := [run_room(), read_room_log(), collect_client_messages()].
expect := [room_log_seqs == array.tabulate(room_log_len, I, I + 1), every_received_sequenced_in_log == true, duplicate_seq_count == 0].
```

#### AC-COL-001.2 — Durable before broadcast

- **Criterion:** For 1,000 generated runs in which the server store's append fails at a random proposal, no client receives a `Sequenced` message for the number the failed append would have taken, the proposer receives `err:room.store_unavailable`, and after the store recovers the next accepted proposal takes that number, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, room_run(clients(2, 4), store_append_failure(random_proposal)))].
do := [run_room(), recover_store(), propose(next_change)].
expect := [received_sequenced_with(failed_number) == 0, proposer_result == Err("room.store_unavailable"), seq_of(next_change) == failed_number].
```

### INV-COL-001 — Each sequenced revision starts from the previous one's root

- **Statement:** For every room and every sequence number n > 1, the `pre_root` of the revision of n equals the `root` of the revision of n - 1, and the `pre_root` of the first revision after a room open equals the durable root the room opened on.
- **Verification:** property

```formal
statement := all(L, room_log,
        all(N, room_seq,
            holds(live.log_has(L, N) and live.log_has(L, N - 1)) => holds(live.pre_root_at(L, N) == live.root_at(L, N - 1)))).
evidence := sampled(gen.RoomLog, 2000).
```

### REQ-COL-007 — A retried proposal is applied at most once

- **Statement:** A proposal keeps its `origin` across retries and reconnects; the room answers a proposal whose origin is already in its log with `Accepted { seq: Some(n) }` from the log and evaluates nothing, on the catch-up path, the snapshot path and after a room restart; so a proposal whose `Accepted` was lost is never sequenced twice and never refused for having been applied.
- **Priority:** must

#### AC-COL-007.1 — Lost answers and retries

- **Criterion:** For 3,000 generated runs of 2 to 6 clients in which the connection of a client is cut at a random point after the room made a proposal durable and before the client received any answer, with the room restarted in half of the runs and the rejoin on the catch-up path, on the snapshot path and with a fresh replica, every pending proposal of the client is sequenced exactly once, the retry of a sequenced proposal is answered `Accepted` with the original number and changes no root, the ids of the unsequenced remainder equal the ids of the client's prediction when the replica was reused, and no proposal is refused for an id its own earlier copy created, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(3000, room_run(clients(2, 6), cut_connection(after_durable_append, before_answer), room_restart(maybe), rejoin(catch_up, snapshot, fresh_replica)))].
do := [run_room(), rejoin_and_retry_pending()].
expect := [sequenced_count_per_origin == 1, retry_answer == Accepted(original_seq), root_change_by_retry == false, remainder_ids_equal_predicted_when_replica_reused == true, refused_for_own_earlier_copy == 0].
```

## 2. Room classes and the decision of a proposal

### REQ-COL-002 — Commands are proposed, kept local or refused by their room class

- **Statement:** In a room, a command of room class `Shared` is decided by the room, a `Local` command is never sequenced and the room refuses it with `err:live.not_shareable`, and a `Refused` command (head-moving undo, checkout, fast-forward or revert of a shared branch, the project lifecycle commands) is refused by the client's core and by the room with `err:live.not_in_room` and changes nothing; outside a room the `live.*` commands are refused with `err:live.not_in_room`.
- **Priority:** must

#### AC-COL-002.1 — Class table

- **Criterion:** For every command of the command registry and 20 generated payloads each, run in a room client, in the room and in a runtime without a room, the outcome follows the class of index.md §4: `Refused` commands return `err:live.not_in_room` in the client and in the room with an unchanged project root, `Local` commands proposed to the room (`live.bind` among them) return `err:live.not_shareable`, a `txn.apply` that holds a `Local` sub-command, a `live.*` command or a command with `inputs` (`branch.merge`, `revision.revert`) returns `err:live.not_shareable` and a `txn.apply` that holds a `Refused` sub-command returns `err:live.not_in_room`, a `Private` command is never proposed by the client's core, and every `live.*` command outside a room returns `err:live.not_in_room`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, room_class_case,
        (holds(live.room_class(state(C), command(C)) == Refused()) => holds(live.client_outcome(C) == Err("live.not_in_room") and live.room_outcome(C) == Err("live.not_in_room") and live.root_after(C) == live.root_before(C)))
        & (holds(live.room_class(state(C), command(C)) == Local()) => holds(live.room_outcome(C) == Err("live.not_shareable")))
        & (holds(live.room_class(state(C), command(C)) == Private()) => holds(live.proposals_sent_by_client(C) == 0))
        & (holds(live.txn_holds_refused(command(C))) => holds(live.room_outcome(C) == Err("live.not_in_room")))
        & (holds(live.is_live_namespace(command(C))) => holds(live.outcome_outside_room(C) == Err("live.not_in_room")))).
evidence := sampled(gen.RoomClassCase, 20000).
```

### REQ-COL-003 — A proposal is decided on the room's state when it is sequenced

- **Statement:** The outcome of a proposal is the outcome of `transition` on the room's state at its position in the inbox, with the envelope of index.md §6.2; a refused proposal changes nothing and consumes no sequence number; an accepted proposal that changes no project data is answered without a sequence number; the concurrency cases of index.md §8 follow.
- **Priority:** must

#### AC-COL-003.1 — Sequencing equals sequential application

- **Criterion:** For 5,000 generated runs of 2 to 8 clients proposing concurrently, the room's project root after the run equals the root of applying, in one runtime and in room-log order, the commands of the accepted proposals with their recorded envelopes; every refused proposal leaves the room root unchanged and has no log record; every proposal answered `Accepted { seq: None }` leaves the root unchanged, in 100% of runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, room_run,
        holds(live.room_root_after(R) == live.sequential_root(live.log_envelopes(R)))
        & all(P, live_proposal,
            holds(array.any(proposals(R), Same(P)) and live.was_refused(R, P)) => holds(live.root_change_of(R, P) == false and live.has_log_record(R, P) == false))
        & all(P, live_proposal,
            holds(array.any(proposals(R), Same(P)) and live.accepted_without_seq(R, P)) => holds(live.root_change_of(R, P) == false))).
evidence := sampled(gen.RoomRun(2, 8), 5000).
```

#### AC-COL-003.2 — The concurrency cases

- **Criterion:** For each of the ten rows of index.md §8, 200 generated instances with the two proposals sequenced in both orders give the outcome of the row (both applied, second value stands, refused with the named code, or no id collision), in 100% of instances.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, concurrency_case(rows(1, 10), orders(both)))].
do := [propose_both(), sequence()].
expect := [outcome == row_outcome(row), id_collisions == 0].
```

## 3. Convergence and desync

### REQ-COL-004 — Every client reaches the room's state after every sequence number

- **Statement:** A project-scoped client that has applied sequence number n has the confirmed `ProjectRoot` hash and the `state_hash` of the room after n; a document-scoped client has, for each document of its view, the room's document value after n; this holds under any delay, reconnect and catch-up or snapshot path.
- **Priority:** must

#### AC-COL-004.1 — Same root and state hash at every step

- **Criterion:** For 5,000 generated room runs of 2 to 8 project-scoped clients with up to 500 proposals, random message delays, 0 to 10 disconnects per client and rejoins through both catch-up and snapshot, after every sequence number each client applies, its confirmed root equals the room's root at that number and its `state_hash` (ADR-1109) equals the room's, in 100% of steps.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(5000, room_run(clients(2, 8), max_proposals(500), delays(random), disconnects(0, 10), rejoin(catch_up, snapshot)))].
do := [run_room(), after_each_applied_seq(compare(client_root, room_root_at(seq)), compare(client_state_hash, room_state_hash_at(seq)))].
expect := [root_mismatches == 0, state_hash_mismatches == 0].
```

#### AC-COL-004.2 — Prediction never reaches the confirmed state

- **Criterion:** For the runs of AC-COL-004.1, every client's confirmed state is independent of its pending proposals: running the same message stream into a client with its pending list emptied gives the same confirmed roots, and when every proposal of a client is answered its predicted state's project layer equals its confirmed state's, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(5000, room_run(clients(2, 8), max_proposals(500), delays(random)))].
do := [replay_client_stream(with_pending), replay_client_stream(without_pending)].
expect := [confirmed_roots(with_pending) == confirmed_roots(without_pending), predicted_project_when_all_answered == confirmed_project].
```

#### AC-COL-004.3 — Document-scoped members converge per document

- **Criterion:** For 1,000 generated runs with one project-scoped and two document-scoped clients, after each `DocumentAdvanced` a document-scoped client applies, the content hash of its document value equals the room's value of that document at that number, and the client received no `Sequenced` message and no `Revision` or `ProjectRoot` object, in 100% of steps.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, room_run(project_scoped(1), document_scoped(2)))].
do := [run_room(), after_each_document_advanced(compare(client_document_hash, room_document_hash_at(seq)))].
expect := [document_mismatches == 0, sequenced_received_by_document_scoped == 0, revision_or_root_objects_received_by_document_scoped == 0].
```

### INV-COL-002 — A client applies each sequence number once and in order

- **Statement:** The sequence numbers a client applies to its confirmed state over the life of a connection and its reconnects are strictly increasing by one, starting at the number its confirmed state was loaded at plus one.
- **Verification:** property

```formal
statement := all(H, client_apply_history,
        holds(live.applied_seqs(H) == array.tabulate(array.len(live.applied_seqs(H)), I, live.loaded_at(H, I) + 1 + I - live.reload_offset(H, I)))).
evidence := sampled(gen.ClientApplyHistory, 2000).
```

### REQ-COL-005 — A desync is detected at the step where it occurs and repaired from the room's root

- **Statement:** When a client's replay result, `pre_root` check, sequence order or replay outcome disagrees with the room, the client detects it at that sequence number, reports it, loads the room's root, keeps its pending proposals, and resumes; after `limit.desync_resyncs_max` resyncs within `limit.desync_window_ms` it stops editing and keeps its pending proposals.
- **Priority:** must

#### AC-COL-005.1 — Injected divergence is found and repaired

- **Criterion:** For 2,000 generated runs in which one client's replay is corrupted at a random sequence number (a flipped field of the replayed result, a dropped message, or a duplicated message), the client detects the desync at that number or the next it receives, sends one `DesyncReport` naming that number, reaches the room's root before applying any later number, keeps every pending proposal, and its confirmed roots equal the room's for every later number, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, room_run(clients(2, 6), corruption(one_client, random_seq, kinds(flipped_field, dropped_message, duplicated_message))))].
do := [run_room()].
expect := [detected_at =< corrupted_seq + 1, desync_reports_for(corrupted_seq) == 1, root_before_next_apply == room_root_at(detected_at), pending_after == pending_before, later_root_mismatches == 0].
```

#### AC-COL-005.2 — Repeated desync stops editing

- **Criterion:** For 500 generated runs in which a client desyncs at every sequenced revision, the client resyncs exactly `limit.desync_resyncs_max` times within the window, then sends no further proposal, shows the stop notice, and keeps every pending proposal, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, room_run(clients(2, 3), corruption(one_client, every_seq, kinds(flipped_field))))].
do := [run_room()].
expect := [resync_count == limit.desync_resyncs_max, proposals_after_stop == 0, stop_notice_shown == true, pending_after == pending_before].
```

#### AC-COL-005.3 — Forged and flooded desync reports

- **Criterion:** For 500 generated runs in which one client sends 1 to 1,000 `DesyncReport` messages, with a forged `expected`, a correct `expected` or a flood, the room keeps at most `limit.desync_resyncs_max` reports per account per `limit.desync_window_ms`, drops every report whose `expected` is not its root at the named number, relays no report to another client, and changes no room state because of any report, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, room_run(clients(2, 4), desync_report_stream(forged, correct, flood)))].
do := [run_room()].
expect := [kept_reports_per_window =< limit.desync_resyncs_max, kept_forged_reports == 0, reports_relayed_to_clients == 0, room_root_change_by_reports == false].
```

## 4. Authority, identity and rates

### REQ-COL-006 — The room acts with the authenticated actor and the member's current grants

- **Statement:** The room refuses a proposal whose actor or replica is not the connection's, refuses writes from view-only connections, authorizes every proposal inside `transition` with the member's grants at the time it is sequenced, and closes a revoked member's connections within `limit.revocation_close_ms` of the service committing the revocation.
- **Priority:** must

#### AC-COL-006.1 — Identity and grants

- **Criterion:** For 2,000 generated proposals with a forged actor, a forged replica, a view-only role, a role without the command's grant, or a valid editor grant, the room returns `err:room.identity_mismatch` and closes the connection for the forged cases, `err:permission.denied` for the two unauthorized cases, and decides the valid case by its own table, with no room-root change for every refused case, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, room_authority_case,
        (holds(live.forged_actor(P) or live.forged_replica(P)) => holds(live.room_outcome_of(P) == Err("room.identity_mismatch") and live.connection_closed(P)))
        & (holds(live.view_only(P) or live.lacks_grant(P)) => holds(live.room_outcome_of(P) == Err("permission.denied")))
        & (holds(live.room_outcome_of(P) \== live.table_outcome_of(P)) => holds(live.root_unchanged(P)))).
evidence := sampled(gen.RoomAuthorityCase, 2000).
```

#### AC-COL-006.2 — Revocation closes the connection

- **Criterion:** For 500 generated runs in which a member is revoked while proposing continuously, every connection of the member receives `err:room.revoked` and is closed within `limit.revocation_close_ms` of the revocation's commit, every proposal of the member sequenced after the revocation input is refused, every proposal sequenced before it stands, and no message other than `err:room.revoked` is sent to the member's connections after the revocation input, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, room_run(revoke_member_while_proposing))].
do := [run_room(), revoke(member)].
expect := [close_delay_ms =< limit.revocation_close_ms, accepted_after_revocation_input == 0, removed_before_revocation_input == 0, messages_to_member_after_revocation_input == 1].
```

### REQ-COL-017 — Agents never take part in a room

- **Statement:** A room refuses a connection whose session is an agent session with `err:room.agent_not_allowed`, sends no presence to any agent, and an agent's work reaches a shared branch only through a member's `branch.merge` proposal.
- **Priority:** must

#### AC-COL-017.1 — Agent connection and agent writes

- **Criterion:** For 500 generated projects with agent sessions, every agent attempt to join a room is refused with `err:room.agent_not_allowed`, no presence message is delivered to an agent session or readable by an MCP tool, and every revision on a shared branch whose `actor` is an agent actor count is zero, in 100% of projects.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated(500, project_with_agent_sessions())].
do := [agent_join_room(), read_presence_through_mcp_tools(), run_room_with_members()].
expect := [agent_join_result == Err("room.agent_not_allowed"), presence_delivered_to_agents == 0, shared_branch_revisions_with_agent_actor == 0].
```

### REQ-COL-018 — A document-scoped member learns nothing about documents outside its view

- **Statement:** A connection whose view is a set of documents receives no `Sequenced` message, no `Revision` or `ProjectRoot` object, no project root hash, no head, member name, presence, error detail or existence answer that concerns a document outside the set, from the moment of its view's last change in the room's inbox order; an operation on a document outside the set, existent or not, is answered `err:permission.denied` and nothing else.
- **Priority:** must

#### AC-COL-018.1 — View filtering

- **Criterion:** For 1,000 generated runs with one project-scoped member and two document-scoped members whose shares and roles change during the run, every message the document-scoped members receive is checked against their view at that inbox position: no message names a document, branch head, member or root outside it; proposals and undo calls that address documents outside it, existing or not, return `err:permission.denied` with identical details; conflict lists and validator issues are cut to the view; presence updates naming other documents are dropped; a `live.undo` of a revision that changed a document outside the view is refused with `err:permission.denied`; and after every sequenced change of a project-scope table that their documents read, the document-scoped member's copy of that table equals the room's (by `ScopeAdvanced`) and its `Pending` queue holds only proposals not yet sequenced, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, room_run(project_scoped(1), document_scoped(2), share_changes(random), probes(outside_documents(existing, absent))))].
do := [run_room(), probe_from_document_scoped_members()].
expect := [messages_outside_view == 0, probe_result == Err("permission.denied"), probe_details_equal_for_existing_and_absent == true, error_details_outside_view == 0, presence_outside_view == 0, undo_of_outside_revision == Err("permission.denied"), read_tables_equal_room_after_each_seq == true, pending_holds_sequenced == 0].
```

### INV-COL-003 — A replica has one writer and its ids never collide

- **Statement:** At every moment at most one open room connection uses a replica, the room never reuses a replica whose lease names private allocations or whose counters do not contain the room's counter, and no two entities of the shared branches ever receive the same authored id, including ids allocated by pending and offline-queued commands and after a reconnect that kept the replica.
- **Verification:** property

```formal
statement := all(R, room_run,
        holds(live.max_connections_per_replica(R) =< 1)
        & holds(live.reused_with_counter_mismatch(R) == 0)
        & holds(live.duplicate_authored_ids(R) == 0)).
evidence := sampled(gen.RoomRun(2, 8), 5000).
```

### REQ-COL-011 — Rates and sizes are bounded per connection and per room

- **Statement:** The room refuses proposals beyond the token bucket of index.md §10.4 (a proposal costs one token plus one per `limit.room_proposal_cost_bytes` of command, and `limit.room_heavy_cost` for `live.undo`, `live.redo`, `branch.merge` and `revision.revert`) with `err:room.rate_limited`, serves connections in turn so one flooding connection cannot starve the others, refuses commands larger than the 4 MiB of `commands.md` §5, refuses joins beyond `limit.room_connections_max` or `limit.room_editors_max` with `err:room.full`, and a client never holds more than `limit.room_pending_max` unanswered proposals.
- **Priority:** must

#### AC-COL-011.1 — Bucket and caps

- **Criterion:** For 1,000 generated proposal streams of 1 to 1,000 proposals per second per connection, of commands of 100 bytes to 4 MiB and of the heavy commands, the token cost the room accepts for evaluation in any window of 1 second is at most `limit.room_proposals_per_second` plus the bucket's remaining tokens, every other proposal is refused with `err:room.rate_limited`, a connection that sends 1,000 proposals per second delays the first proposal of another connection by at most one input per round, and no client has more than `limit.room_pending_max` unanswered proposals; for joins beyond the caps the result is `err:room.full`, in 100% of streams.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, proposal_stream,
        holds(live.max_evaluated_cost_per_second(S) =< limit.room_proposals_per_second + limit.room_proposal_burst)
        & holds(live.refusals_not_rate_limited_among_excess(S) == 0)
        & holds(live.max_inputs_before_other_connection_served(S) =< 1)
        & holds(live.max_pending(S) =< limit.room_pending_max)).
evidence := sampled(gen.ProposalStream, 1000).
```

## 5. Join, build, restart

### REQ-COL-008 — Join catches up from the log or loads a snapshot

- **Statement:** A client whose confirmed number and root match the room and lie within `limit.room_replay_window` receives exactly the sequenced messages after its number; any other client loads the room's root; in both cases it then holds the room's state and its pending proposals are proposed again without duplication.
- **Priority:** must

#### AC-COL-008.1 — Catch-up and snapshot paths

- **Criterion:** For 2,000 generated rejoins with confirmed numbers inside and outside the window, with matching and non-matching roots, and with replica leases that match, mismatch, name private allocations, are held by a stale connection of the same account (the stale connection is closed with `err:room.replaced`) or belong to another account (refused with `err:room.replica_not_owned`; a counter that is not in the lease's counters, or a lease with private allocations, gets a fresh replica), the room answers with catch-up exactly when the number is inside the window and the root matches, the client's root after join equals the room's, and no pending proposal is sequenced twice, in 100% of rejoins.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, rejoin_case(confirmed(inside_window, outside_window), root(matching, non_matching), pending(0, 50), lease(matching_prefix, mismatch, private_allocations, stale_connection, foreign)))].
do := [join_room()].
expect := [foreign_lease_result == Err("room.replica_not_owned"), stale_connection_result == Err("room.replaced"), mismatched_counter_gets_fresh_replica == true, private_allocations_get_fresh_replica == true, used_catch_up == (inside_window and root_matches), client_root_after_join == room_root, pending_sequenced_twice == 0].
```

### REQ-COL-009 — Every runtime of a room runs the same core build

- **Statement:** The room refuses a join whose `CoreBuildId` differs from its own with `err:room.build_mismatch`, and a room never sequences proposals from two builds.
- **Priority:** must

#### AC-COL-009.1 — Build mismatch

- **Criterion:** For 200 generated joins with equal and different build ids, the join succeeds exactly when the ids are equal and is otherwise refused with `err:room.build_mismatch`, and a room serving a deployment change keeps its build until it is drained, in 100% of joins.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, join_with_build(equal, different)), deployment_change_during_room()].
do := [join_room(), deploy_new_build()].
expect := [join_result_when_different == Err("room.build_mismatch"), join_ok == builds_equal, room_build_after_deploy == room_build_before_deploy, sequenced_builds_per_room == 1].
```

### REQ-COL-012 — A room restart, drain or fault loses no sequenced revision

- **Statement:** After a room stops for any reason, the next room of the project starts from the durable root of the last log record with the next sequence number; a proposal that made the room fault is quarantined and refused with `err:room.proposal_faulted`; an idle room closes after `limit.room_idle_close_ms`.
- **Priority:** must

#### AC-COL-012.1 — Restart from the log

- **Criterion:** For 1,000 generated runs killed at a random point, including between the durable append and the broadcast, the restarted room's root equals the root of its last log record, its next number is that record's plus one, every client's confirmed number is at most that record's, and a proposal whose evaluation was made to panic is refused with `err:room.proposal_faulted` when proposed again, as is every proposal of an account that caused `limit.room_faults_max` faults within `limit.room_fault_window_ms`, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, room_run(kill_at(random_point, including(after_append_before_broadcast))), panicking_proposal(), varied_panicking_proposals(account_faults(0, 5)))].
do := [restart_room(), propose_again(panicking_proposal())].
expect := [restarted_root == last_log_root, next_seq == last_log_seq + 1, max_client_confirmed =< last_log_seq, repeated_panicking_result == Err("room.proposal_faulted"), varied_panicking_after_fault_limit == Err("room.proposal_faulted")].
```

## 6. Offline

### REQ-COL-010 — Offline work is proposed again in order or saved to a branch

- **Statement:** Commands made without a room connection are kept in a persisted queue within `limit.offline_queue_max` and `limit.offline_queue_bytes_max`; on rejoin they are proposed in order; the first refusal pauses the queue and offers skip, save to a branch, or discard; saving to a branch creates `offline/<n>` from the shared head at the queue's base and applies the remaining commands there in the client's own runtime, never in the room; skipping a command also skips the queued commands that name the ids it allocated; a branch saved this way merges into the shared branch after the shared branch advanced; no queued command is lost or applied twice.
- **Priority:** must

#### AC-COL-010.1 — Rejoin outcomes

- **Criterion:** For 2,000 generated offline sessions of 1 to 2,000 commands with concurrent changes by other members, after rejoin each queued command is either sequenced once, refused once and shown, or present once on the `offline/<n>` branch, according to the user's generated choices; a rejoin after the project was deleted is refused with `err:room.project_gone`; the queue survives a client restart during the offline period; and with the "save to a branch" choice the branch's head document values equal those of applying the remaining commands in order to the shared head at the queue's base, no command applied to that branch is proposed to the room, and a skipped command's dependents are skipped with it and listed beforehand, in 100% of sessions.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, offline_session(commands(1, 2000), concurrent_member_changes(), client_restart_during_offline(), choices(skip, save_to_branch, discard)))].
do := [rejoin_room()].
expect := [rejoin_after_delete == Err("room.project_gone"), every_queued_command_outcome_count == 1, queue_after_restart == queue_before_restart, offline_branch_documents == sequential_apply(remaining_commands, shared_head_at_base), proposals_for_offline_branch_commands == 0, dependents_of_skipped_skipped_and_listed == true].
```

#### AC-COL-010.2 — The saved branch merges after the shared branch moved

- **Criterion:** For 1,000 generated sessions in which a client saves 1 to 200 queued commands, that allocate ids, to `offline/<n>`, other members then change the shared branch (including commands that allocate ids and `branch.create`) 1 to 300 times, and a member with the `BranchMerge` grant merges `offline/<n>` into the shared branch, the merge is decided by the table of `diff-merge.md` §3 and is never refused with `err:branch.scope_diverged`, every `id_counters[r]` of the merged root is at least the larger of the two heads' counters, a later allocation by any replica never repeats an id of the merged work, and an entity added on both sides under one id is a `BothAdded` conflict, in 100% of sessions.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, offline_session(commands(1, 200), save_to_branch(), concurrent_member_changes(1, 300), merge_by(branch_merge_member())))].
do := [rejoin_room(), merge_offline_branch()].
expect := [scope_diverged_count == 0, merged_counters_at_least_both_heads == true, repeated_ids_after_merge == 0, same_id_added_on_both_sides_is_conflict == true].
```

## 7. Presence

### REQ-COL-013 — Presence never enters the project, history or the store

- **Statement:** Presence updates are relayed at most `limit.presence_rate_hz` times per second per connection to connections whose view includes the document, are dropped when larger than `limit.presence_bytes_max` or naming more than `limit.presence_selection_max` ids, never change `AppState`, never produce a revision, a store write or an audit record, and are removed when the connection ends.
- **Priority:** must

#### AC-COL-013.1 — Presence isolation

- **Criterion:** For 2,000 generated room runs with presence traffic of 0 to 200 updates per second per connection, the project roots, the room log, every client's `AppState` (all layers) and the server store are byte-equal to the same run without presence traffic; relay rates never exceed `limit.presence_rate_hz`; no connection receives presence for a document outside its view, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(2000, room_run(presence_rate(0, 200), document_scoped_members(0, 2)))].
do := [run_room(with_presence), run_room(without_presence)].
expect := [roots(with_presence) == roots(without_presence), app_states(with_presence) == app_states(without_presence), store_bytes(with_presence) == store_bytes(without_presence), max_relay_rate =< limit.presence_rate_hz, presence_outside_view == 0].
```

### INV-COL-004 — No command reads presence

- **Statement:** No decision table, query or noema block of the specification names a `PresenceState` value or the presence held by the boundary; presence reaches only the interface through `HostSnapshot`.
- **Verification:** static-analysis

```formal
statement := holds(live.presence_readers_outside_view() == []).
evidence := static("archlint: no core crate depends on the presence types").
```

### INV-COL-005 — A sequenced command's outcome depends on nothing the revision does not name

- **Statement:** For every revision of a room, replay in a fresh replay session (`persistence/replay-determinism.md` §3.1 with the `session.live` of index.md §7.2) from its `pre_root`, its stored command and envelope fields and its `inputs` alone reproduces its `root`, whatever the room's `last_command_per_actor`, residency, grants, loaded chain of revisions and bindings of other actors were when the room decided it; this holds for `live.undo`, `live.redo` and for every `Shared` command.
- **Verification:** property

```formal
statement := all(R, room_revision,
        holds(live.fresh_replay_root(R) == live.stored_root(R))).
evidence := sampled(gen.RoomRevisionWithNoisySession, 5000).
```

## 8. Undo

### REQ-COL-014 — Live undo and redo act only on the caller's own revisions on the shared branch

- **Statement:** `live.undo` succeeds only for a loaded, undoable revision of kind `Edit`, `Transaction`, `Merge`, `Revert`, or `Undo` made by `live.redo`, whose actor is the caller and whose `moved` list names the shared branch (or the `project` branch) of the named document, and for which the caller holds the write right on every document and table it changed; `live.redo` only for a revision of kind `Undo` made by `live.undo`; the decision reads the target and the state only and never a chain of revisions, so replay reaches it; every other target is refused with the code of its row.
- **Priority:** must

#### AC-COL-014.1 — Target rules

- **Criterion:** For 5,000 generated targets (another actor's revision, a baseline, a registry revision, an `Undo` revision made by `live.undo` given to `live.undo` and to `live.redo`, an `Undo` revision made by `live.redo` given to `live.undo` and to `live.redo`, a revision of another branch, a revision of a private branch of the caller, an unloaded revision, a valid own revision), each command returns the error of the first decision-table row that applies, and succeeds only for the valid cases, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, live_undo_target_case,
        (holds(live.target_actor(T) \== live.caller(T)) => holds(live.undo_outcome(T) == Err("live.undo_not_own")))
        & (holds(live.target_actor(T) == live.caller(T) and (live.target_kind_is_baseline_or_registry(T) or live.target_is_undo_made_by_undo(T))) => holds(live.undo_outcome(T) == Err("live.undo_kind")))
        & (holds(live.target_actor(T) == live.caller(T) and (live.target_kind_is_not_undo(T) or live.target_is_undo_made_by_redo(T))) => holds(live.redo_outcome(T) == Err("live.redo_not_undo")))
        & (holds(live.target_on_other_branch(T)) => holds(live.undo_outcome(T) == Err("live.undo_not_on_branch") or live.undo_outcome(T) == Err("live.undo_not_own")))).
evidence := sampled(gen.LiveUndoTargetCase, 5000).
```

### REQ-COL-015 — Live undo reverts exactly the caller's change and keeps everyone else's, or refuses

- **Statement:** The values after `live.undo` of target T are the three-way merge of live-undo.md §1 (base T's after value, ours the current value, theirs T's before value) for every document and project-scope table entry T changed; any conflict refuses the whole undo with the conflict list; a merge equal to the current values is refused as nothing to undo; an invalid result is refused; the registry and the id counters never change; `live.redo` of the undo revision restores T's effect by the same rule.
- **Priority:** must

#### AC-COL-014.2 — Authorization on the changed documents, and replay of the decision

- **Criterion:** For 2,000 generated shared histories in which the caller's rights on documents change after the target was made (a share narrowed, a role lowered, a table made read-only), `live.undo` and `live.redo` of a revision that changed a document or table the caller can no longer write return `err:permission.denied` with no detail about the target, and for 2,000 generated undo and redo revisions, replay in a fresh replay session with only `pre_root`, the command and `inputs` makes the same decision and reproduces the stored root, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, undo_rights_history,
        (holds(live.lacks_write_on_changed(H)) => holds(live.undo_outcome_of(H) == Err("permission.denied") and live.redo_outcome_of(H) == Err("permission.denied") and live.denied_details(H) == []))
        & holds(live.fresh_replay_decision(H) == live.room_decision(H))).
evidence := sampled(gen.UndoRightsHistory, 2000).
```

#### AC-COL-015.1 — Undo of my change with others' later changes

- **Criterion:** For 10,000 generated shared histories of 2 to 6 actors and up to 300 revisions, and one own target per history: when no other revision after the target changed a key the target changed, the undo succeeds and its result equals the state obtained by removing the target from the sequence and replaying the rest (on every key, and the other actors' later changes are all present); when another later revision changed such a key to a different value or edited inside a container the target created, the undo returns `err:live.undo_conflict` listing exactly those keys and changes nothing; the registry and `id_counters` are unchanged by every undo, and the ordering values of every container whose merged values were already unique are unchanged by the undo (a person's later undo of another revision that set an order value is not refused because of an earlier undo of someone else), in 100% of histories.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, shared_history_with_target,
        (holds(\+ live.later_conflicting_change(H)) => holds(live.undo_values(H) == live.values_without_target(H) and live.other_actor_changes_kept(H)))
        & (holds(live.later_conflicting_change(H)) => holds(live.undo_outcome_of(H) == Err("live.undo_conflict") and live.conflict_keys(H) == live.later_conflicting_keys(H) and live.state_unchanged(H)))
        & holds(live.registry_after_undo(H) == live.registry_before_undo(H) and live.id_counters_after_undo(H) == live.id_counters_before_undo(H))
        & holds(live.order_values_changed_without_collision(H) == [])).
evidence := sampled(gen.SharedHistoryWithTarget(6, 300), 10000).
```

#### AC-COL-015.2 — Redo round trip and double undo

- **Criterion:** For 5,000 generated histories, `live.redo` of an undo revision U of target T, with no other change in between, restores every key T changed to its value after T; a second `live.undo` of T (T already undone, no other change) returns `err:live.nothing_to_undo`; a transaction target is undone across all its documents in one revision or not at all, in 100% of histories.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, undo_redo_history,
        holds(live.values_after_redo(H) == live.values_after_target(H))
        & holds(live.second_undo_outcome(H) == Err("live.nothing_to_undo"))
        & holds(live.transaction_undo_documents(H) == live.transaction_documents(H) or live.transaction_undo_documents(H) == [])).
evidence := sampled(gen.UndoRedoHistory, 5000).
```

#### AC-COL-015.3 — Undo revisions replay

- **Criterion:** For the histories of AC-COL-015.1 and AC-COL-015.2, every revision of kind `Undo` replays from its `pre_root` with `inputs = [T]` to its stored `root` (REQ-PER-096), in 100% of revisions.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(10000, shared_history_with_undo_revisions())].
do := [replay(each(undo_revision))].
expect := [every_replayed_root == stored_root_of(revision)].
```

### REQ-COL-016 — The undo and redo lists are a function of the chain and the actor

- **Statement:** `qry:live.undo_stack` returns the lists of the fold of live-undo.md §3 over the caller's revisions on the shared branch's chain, newest first, limited to the undo limit, each entry with the status of what its operation would do now (`Ready`, `Blocked` or `Unknown`) and without the entries whose operation would change nothing and without entries that changed documents outside the caller's view; every runtime holding the same chain returns the same lists for the same actor.
- **Priority:** must

#### AC-COL-016.1 — Lists by the fold, equal everywhere

- **Criterion:** For 5,000 generated shared histories with interleaved changes, undos and redos by 2 to 6 actors, the lists returned to each actor equal the fold's lists, are equal on the room and on every client after the same sequence number, every entry marked `Ready` succeeds when its command is issued at once and every entry dropped as dead would have returned `err:live.nothing_to_undo` or `err:live.nothing_to_redo`, and pressing Undo n times then Redo n times with no other actor's change in between restores the root before the first Undo, in 100% of histories.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, shared_undo_history,
        holds(live.query_lists(H) == live.fold_lists(H))
        & holds(live.lists_on_every_runtime_equal(H))
        & holds(live.root_after_undo_then_redo(H) == live.root_before_undo(H))
        & holds(live.ready_entries_that_fail(H) == [] and live.dropped_entries_that_would_succeed(H) == [])).
evidence := sampled(gen.SharedUndoHistory, 5000).
```

## 9. Tests

### TEST-COL-001 — The room harness

- **Verifies:** AC-COL-001.1, AC-COL-001.2, AC-COL-003.2, AC-COL-004.1, AC-COL-004.2, AC-COL-004.3, AC-COL-005.1, AC-COL-005.2, AC-COL-005.3, AC-COL-006.2, AC-COL-007.1, AC-COL-008.1, AC-COL-009.1, AC-COL-010.1, AC-COL-010.2, AC-COL-012.1, AC-COL-013.1, AC-COL-015.3
- **Method:** one process runs a room runtime and 2 to 8 client runtimes of the same build over an in-memory channel with seeded delay, disconnect, partition, corruption and kill injection; the server store is an in-memory store with seeded append failures. Every run is reproducible from its seed (ADR-0110).

### TEST-COL-002 — Live undo properties

- **Verifies:** AC-COL-014.1, AC-COL-014.2, AC-COL-015.1, AC-COL-015.2, AC-COL-016.1, INV-COL-001, INV-COL-002, INV-COL-003, INV-COL-005
- **Method:** property tests over generated shared histories drawn from `eidovra-seed` (ADR-0110), checked against a reference model that removes the target revision from the sequence and replays the rest.

### TEST-COL-003 — Room classes, authority and rates

- **Verifies:** AC-COL-002.1, AC-COL-003.1, AC-COL-006.1, AC-COL-011.1, AC-COL-017.1, INV-COL-004
- **Method:** property tests over the command registry and generated proposal streams; INV-COL-004 by archlint (`architecture/archlint.md`).

### TEST-COL-004 — Privacy of document-scoped members

- **Verifies:** AC-COL-018.1
- **Method:** the room harness of TEST-COL-001 with one project-scoped and two document-scoped clients, share and role changes injected at seeded inbox positions, and a recorder on every message the room sends to each connection, checked against the connection's view at the inbox position of the message.
